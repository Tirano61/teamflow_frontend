import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../domain/validation/password_recovery_rules.dart';
import '../../domain/validation/registration_rules.dart';
import '../bloc/password_recovery_bloc.dart';
import '../bloc/password_recovery_event.dart';
import '../bloc/password_recovery_state.dart';
import '../widgets/password_recovery_widgets.dart';
import 'password_recovery_route_result.dart';

/// Recuperacion de contrasena por email, en dos pasos dentro de una sola
/// ruta: correo -> codigo y contrasena nueva.
///
/// Se abre desde el login sin sesion y vuelve a el devolviendo el correo
/// ([PasswordRecoveryRouteResult]). No crea sesion: despues de un reset el
/// usuario inicia sesion con la contrasena nueva como siempre.
///
/// El codigo y las contrasenas solo viven en los controladores de esta
/// pantalla: se borran al volver al paso 1, al terminar, tras
/// [_sensitiveIdleTimeout] sin actividad y al cerrar la ruta. No se guardan
/// ni viajan en la URL.
class PasswordRecoveryPage extends StatefulWidget {
  const PasswordRecoveryPage({super.key, this.initialEmail = ''});

  /// Correo escrito en el login, para no pedirlo de nuevo.
  final String initialEmail;

  @override
  State<PasswordRecoveryPage> createState() => _PasswordRecoveryPageState();
}

class _PasswordRecoveryPageState extends State<PasswordRecoveryPage> {
  /// El codigo vence a los 10 minutos: pasado ese tiempo sin tocar el
  /// formulario, el codigo y las contrasenas escritas se borran.
  static const Duration _sensitiveIdleTimeout = Duration(minutes: 10);

  final GlobalKey<FormState> _emailFormKey = GlobalKey<FormState>();
  final GlobalKey<FormState> _resetFormKey = GlobalKey<FormState>();
  late final TextEditingController _emailController = TextEditingController(
    text: widget.initialEmail.trim(),
  );
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmationController = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmation = true;
  bool _sensitiveDataExpired = false;
  Timer? _idleTimer;

  /// Paso que mostraba la pantalla en el resultado anterior.
  PasswordRecoveryStep _previousStep = PasswordRecoveryStep.email;

  AutovalidateMode _emailAutovalidate = AutovalidateMode.disabled;
  AutovalidateMode _resetAutovalidate = AutovalidateMode.disabled;

  @override
  void initState() {
    super.initState();
    _codeController.addListener(_onSensitiveFieldChanged);
    _passwordController.addListener(_onSensitiveFieldChanged);
    _confirmationController.addListener(_onSensitiveFieldChanged);
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _emailController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  bool get _hasSensitiveInput =>
      _codeController.text.isNotEmpty ||
      _passwordController.text.isNotEmpty ||
      _confirmationController.text.isNotEmpty;

  /// Reinicia la espera por inactividad mientras haya datos sensibles.
  void _onSensitiveFieldChanged() {
    _idleTimer?.cancel();
    _idleTimer = null;
    if (!_hasSensitiveInput) {
      return;
    }

    if (_sensitiveDataExpired) {
      setState(() => _sensitiveDataExpired = false);
    }

    _idleTimer = Timer(_sensitiveIdleTimeout, _onSensitiveIdleTimeout);
  }

  void _onSensitiveIdleTimeout() {
    if (!mounted) {
      return;
    }

    // Con un reset en curso los valores ya viajaron; se borran al terminar.
    if (context.read<PasswordRecoveryBloc>().state.isResetting) {
      _idleTimer = Timer(_sensitiveIdleTimeout, _onSensitiveIdleTimeout);
      return;
    }

    _clearSensitiveFields();
    setState(() => _sensitiveDataExpired = true);
  }

  void _clearSensitiveFields() {
    _codeController.clear();
    _passwordController.clear();
    _confirmationController.clear();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PasswordRecoveryBloc, PasswordRecoveryState>(
      listenWhen: (previous, current) =>
          previous.step != current.step ||
          previous.resultVersion != current.resultVersion,
      listener: _onStateChanged,
      builder: (context, state) {
        return PopScope<Object?>(
          // Paso 1: atras vuelve al login. Paso 2: vuelve al paso 1, salvo con
          // un reset sin confirmar (vuelve al login con el aviso). Mientras
          // viaja el reset no se sale: dura como maximo el timeout del
          // cliente HTTP.
          canPop: state.step == PasswordRecoveryStep.email,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) {
              _onBackRequested(state);
            }
          },
          child: Scaffold(
            appBar: AppBar(title: const Text('Recuperar contraseña')),
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: switch (state.step) {
                      PasswordRecoveryStep.email => _buildEmailStep(state),
                      PasswordRecoveryStep.code => _buildCodeStep(state),
                      PasswordRecoveryStep.completed => _CompletedView(
                        onGoToLogin: () => _returnToLogin(
                          PasswordRecoveryExit.succeeded,
                          state.email,
                        ),
                      ),
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _onStateChanged(BuildContext context, PasswordRecoveryState state) {
    final previousStep = _previousStep;
    _previousStep = state.step;

    switch (state.step) {
      case PasswordRecoveryStep.completed:
        // La contrasena ya cambio: nada de lo escrito hace falta.
        _clearSensitiveFields();
      case PasswordRecoveryStep.email:
        if (previousStep == PasswordRecoveryStep.code) {
          // Volver a corregir el correo descarta el codigo y las contrasenas
          // y deja el correo del paso 2 para editarlo.
          _clearSensitiveFields();
          _emailController.text = state.email;
          setState(() {
            _resetAutovalidate = AutovalidateMode.disabled;
            _sensitiveDataExpired = false;
          });
        }
      case PasswordRecoveryStep.code:
        // Un codigo nuevo aceptado reemplaza al anterior.
        // El campo vacio no muestra error hasta el proximo envio.
        if (state.status == PasswordRecoveryStatus.codeRequested) {
          _codeController.clear();
          setState(() => _resetAutovalidate = AutovalidateMode.disabled);
        }
    }
  }

  void _onBackRequested(PasswordRecoveryState state) {
    if (state.isBusy) {
      return;
    }

    if (state.isCompleted) {
      _returnToLogin(PasswordRecoveryExit.succeeded, state.email);
      return;
    }

    if (state.hasUnconfirmedReset) {
      _returnToLogin(PasswordRecoveryExit.outcomeUnknown, state.email);
      return;
    }

    context.read<PasswordRecoveryBloc>().add(
      const PasswordRecoveryEmailChangeRequested(),
    );
  }

  // ---------------------------------------------------------------------------
  // Paso 1: correo
  // ---------------------------------------------------------------------------

  Widget _buildEmailStep(PasswordRecoveryState state) {
    final textTheme = Theme.of(context).textTheme;
    final isRequesting = state.isRequestingCode;

    return Form(
      key: _emailFormKey,
      autovalidateMode: _emailAutovalidate,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            AppConstants.appName,
            style: textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Ingresa el correo de tu cuenta. Te enviaremos un código para '
            'elegir una contraseña nueva.',
            style: textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _emailController,
            enabled: !isRequesting,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.send,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(
              labelText: 'Correo electrónico',
              border: OutlineInputBorder(),
            ),
            validator: PasswordRecoveryRules.validateEmail,
            onFieldSubmitted: (_) => _requestCode(),
          ),
          ..._buildStatusNotice(state),
          const SizedBox(height: AppSpacing.lg),
          ElevatedButton(
            onPressed: isRequesting ? null : _requestCode,
            child: Text(isRequesting ? 'Enviando...' : 'Enviar código'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton(
            onPressed: isRequesting ? null : _useExistingCode,
            child: const Text('Ya tengo un código'),
          ),
          TextButton(
            onPressed: () => _returnToLogin(
              PasswordRecoveryExit.cancelled,
              _emailController.text,
            ),
            child: const Text('Volver a iniciar sesión'),
          ),
        ],
      ),
    );
  }

  bool _validateEmailForm() {
    final isValid = _emailFormKey.currentState?.validate() ?? false;
    if (!isValid) {
      setState(() => _emailAutovalidate = AutovalidateMode.onUserInteraction);
    }

    return isValid;
  }

  void _requestCode() {
    final bloc = context.read<PasswordRecoveryBloc>();
    if (bloc.state.isBusy || !_validateEmailForm()) {
      return;
    }

    FocusScope.of(context).unfocus();
    bloc.add(PasswordRecoveryCodeRequested(email: _emailController.text));
  }

  void _useExistingCode() {
    final bloc = context.read<PasswordRecoveryBloc>();
    if (bloc.state.isBusy || !_validateEmailForm()) {
      return;
    }

    bloc.add(
      PasswordRecoveryExistingCodeSelected(email: _emailController.text),
    );
  }

  // ---------------------------------------------------------------------------
  // Paso 2: codigo y contrasena nueva
  // ---------------------------------------------------------------------------

  Widget _buildCodeStep(PasswordRecoveryState state) {
    final textTheme = Theme.of(context).textTheme;
    final isLocked = state.isResetLocked;

    return Form(
      key: _resetFormKey,
      autovalidateMode: _resetAutovalidate,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Ingresa el código',
            style: textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Código para ${state.email}',
            style: textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          Align(
            child: TextButton(
              onPressed: state.isBusy
                  ? null
                  : () => context.read<PasswordRecoveryBloc>().add(
                      const PasswordRecoveryEmailChangeRequested(),
                    ),
              child: const Text('Cambiar correo'),
            ),
          ),
          Text(
            'El código tiene ${PasswordRecoveryRules.codeLength} dígitos, '
            'vence a los ${PasswordRecoveryRules.codeLifetime.inMinutes} '
            'minutos de enviado y sirve una sola vez.',
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.lg),
          TextFormField(
            controller: _codeController,
            enabled: !isLocked,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.oneTimeCode],
            // Al pegar "123 456" quedan solo los digitos.
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(
                PasswordRecoveryRules.codeLength,
              ),
            ],
            decoration: const InputDecoration(
              labelText: 'Código',
              border: OutlineInputBorder(),
            ),
            validator: PasswordRecoveryRules.validateCode,
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            controller: _passwordController,
            enabled: !isLocked,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              labelText: 'Contraseña nueva',
              helperText:
                  'Entre ${RegistrationRules.passwordMinLength} y '
                  '${RegistrationRules.passwordMaxLength} caracteres, con una '
                  'mayúscula, una minúscula y un número o símbolo.',
              helperMaxLines: 3,
              errorMaxLines: 3,
              border: const OutlineInputBorder(),
              suffixIcon: PasswordRecoveryVisibilityToggle(
                obscured: _obscurePassword,
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            validator: PasswordRecoveryRules.validateNewPassword,
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            controller: _confirmationController,
            enabled: !isLocked,
            obscureText: _obscureConfirmation,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              labelText: 'Confirmar contraseña nueva',
              border: const OutlineInputBorder(),
              suffixIcon: PasswordRecoveryVisibilityToggle(
                obscured: _obscureConfirmation,
                onPressed: () => setState(
                  () => _obscureConfirmation = !_obscureConfirmation,
                ),
              ),
            ),
            validator: (value) =>
                PasswordRecoveryRules.validateNewPasswordConfirmation(
                  _passwordController.text,
                  value,
                ),
            onFieldSubmitted: (_) => _submitReset(),
          ),
          if (state.hasUnconfirmedReset) ...[
            const SizedBox(height: AppSpacing.lg),
            PasswordRecoveryNotice(
              color: AppColors.warning,
              icon: Icons.help_outline,
              message: PasswordRecoveryBloc.resetUncertainMessage,
              actionLabel: 'Ir a iniciar sesión',
              onAction: state.isBusy
                  ? null
                  : () => _returnToLogin(
                      PasswordRecoveryExit.outcomeUnknown,
                      state.email,
                    ),
            ),
          ],
          if (_sensitiveDataExpired) ...[
            const SizedBox(height: AppSpacing.lg),
            const PasswordRecoveryNotice(
              color: AppColors.info,
              icon: Icons.lock_clock_outlined,
              message:
                  'Por seguridad borramos el código y las contraseñas después '
                  'de 10 minutos sin actividad. Si el código venció, pide '
                  'otro.',
            ),
          ],
          ..._buildStatusNotice(state),
          const SizedBox(height: AppSpacing.lg),
          ElevatedButton(
            // Tras un 429 el boton sigue activo: el bloc responde con la
            // espera restante sin enviar nada.
            onPressed: isLocked ? null : _submitReset,
            child: Text(
              state.isResetting
                  ? 'Cambiando contraseña...'
                  : 'Cambiar contraseña',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ResendCodeButton(
            availableAt: state.requestAvailableAt,
            isSending: state.isRequestingCode,
            enabled: !state.isBusy,
            onPressed: () => context.read<PasswordRecoveryBloc>().add(
              const PasswordRecoveryCodeResendRequested(),
            ),
          ),
          TextButton(
            onPressed: state.isBusy
                ? null
                : () => _returnToLogin(
                    state.hasUnconfirmedReset
                        ? PasswordRecoveryExit.outcomeUnknown
                        : PasswordRecoveryExit.cancelled,
                    state.email,
                  ),
            child: const Text('Volver a iniciar sesión'),
          ),
        ],
      ),
    );
  }

  void _submitReset() {
    final bloc = context.read<PasswordRecoveryBloc>();
    if (bloc.state.isResetLocked) {
      return;
    }

    final isValid = _resetFormKey.currentState?.validate() ?? false;
    if (!isValid) {
      setState(() => _resetAutovalidate = AutovalidateMode.onUserInteraction);
      return;
    }

    FocusScope.of(context).unfocus();
    bloc.add(
      PasswordRecoveryResetSubmitted(
        code: _codeController.text,
        newPassword: _passwordController.text,
        confirmation: _confirmationController.text,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Avisos y salida
  // ---------------------------------------------------------------------------

  List<Widget> _buildStatusNotice(PasswordRecoveryState state) {
    if (state.message.isEmpty) {
      return const <Widget>[];
    }

    final Color color;
    final IconData icon;
    switch (state.status) {
      case PasswordRecoveryStatus.idle:
      case PasswordRecoveryStatus.codeRequested:
        color = AppColors.info;
        icon = Icons.mark_email_unread_outlined;
      case PasswordRecoveryStatus.requestUncertain:
      case PasswordRecoveryStatus.rateLimited:
        color = AppColors.warning;
        icon = Icons.info_outline;
      case PasswordRecoveryStatus.invalidCode:
      case PasswordRecoveryStatus.rejected:
        color = AppColors.error;
        icon = Icons.error_outline;
      case PasswordRecoveryStatus.resetUncertain:
      // Ya lo muestra el aviso fijo del reset sin confirmar.
      case PasswordRecoveryStatus.requestingCode:
      case PasswordRecoveryStatus.resetting:
      case PasswordRecoveryStatus.succeeded:
        return const <Widget>[];
    }

    return <Widget>[
      const SizedBox(height: AppSpacing.lg),
      PasswordRecoveryNotice(color: color, icon: icon, message: state.message),
    ];
  }

  /// Vuelve al login con el correo para precargarlo.
  ///
  /// `Navigator.pop` no consulta el `PopScope`: es la salida explicita.
  void _returnToLogin(PasswordRecoveryExit exit, String email) {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop(
        PasswordRecoveryRouteResult(email: email.trim(), exit: exit),
      );
      return;
    }

    // Abierta sin el login debajo (por ejemplo, una recarga de Flutter Web en
    // la ruta de recuperacion).
    navigator.pushReplacementNamed(AppRoutes.login);
  }
}

class _CompletedView extends StatelessWidget {
  const _CompletedView({required this.onGoToLogin});

  final VoidCallback onGoToLogin;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(
          Icons.check_circle_outline,
          size: 48,
          color: AppColors.success,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Contraseña actualizada',
          style: textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Cerramos las sesiones abiertas de tu cuenta en todos los '
          'dispositivos. Inicia sesión con tu contraseña nueva.',
          style: textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.xl),
        ElevatedButton(
          onPressed: onGoToLogin,
          child: const Text('Ir a iniciar sesión'),
        ),
      ],
    );
  }
}
