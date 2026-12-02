import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../domain/validation/registration_rules.dart';
import '../bloc/registration_bloc.dart';
import '../bloc/registration_event.dart';
import '../bloc/registration_state.dart';

/// Registro de una cuenta nueva (`POST /auth/register`).
///
/// No inicia sesion: al terminar vuelve al login devolviendo el email (como
/// resultado de la ruta) para que el usuario entre con
/// `POST /auth/session/login`. Desde ahi sigue el onboarding de siempre
/// (`AuthGatePage`: crear organizacion, aceptar invitacion o elegir una).
///
/// Las contrasenas solo viven en los controladores mientras la pantalla esta
/// abierta; no se guardan.
class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmationController = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmation = true;

  /// Los errores por campo se muestran recien despues del primer intento de
  /// envio; desde ahi se revalidan mientras el usuario escribe.
  AutovalidateMode _autovalidateMode = AutovalidateMode.disabled;

  @override
  void dispose() {
    _fullNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<RegistrationBloc, RegistrationState>(
      listenWhen: (previous, current) => previous.status != current.status,
      listener: (context, state) {
        if (state.isSucceeded) {
          // La cuenta ya existe: las contrasenas no hacen falta mas.
          _passwordController.clear();
          _confirmationController.clear();
        }
      },
      builder: (context, state) {
        return PopScope<Object?>(
          // Mientras viaja la request no se sale (dura como maximo el timeout
          // del cliente HTTP). Tras crear la cuenta, volver atras equivale a
          // "Ir a iniciar sesion": se devuelve el email al login.
          canPop: !state.isSubmitting && !state.isSucceeded,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && state.isSucceeded) {
              _returnToLogin(state.registeredEmail);
            }
          },
          child: Scaffold(
            appBar: AppBar(title: const Text('Crear cuenta')),
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: state.isSucceeded
                        ? _RegistrationSuccessView(
                            email: state.registeredEmail,
                            onGoToLogin: () =>
                                _returnToLogin(state.registeredEmail),
                          )
                        : _buildForm(context, state),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildForm(BuildContext context, RegistrationState state) {
    final textTheme = Theme.of(context).textTheme;
    final isSubmitting = state.isSubmitting;

    return Form(
      key: _formKey,
      autovalidateMode: _autovalidateMode,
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
            'Crea tu cuenta. Después podrás crear una organización o aceptar '
            'una invitación.',
            style: textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _fullNameController,
            enabled: !isSubmitting,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            decoration: const InputDecoration(
              labelText: 'Nombre completo',
              border: OutlineInputBorder(),
            ),
            validator: RegistrationRules.validateFullName,
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            controller: _emailController,
            enabled: !isSubmitting,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(
              labelText: 'Correo electrónico',
              border: OutlineInputBorder(),
            ),
            validator: RegistrationRules.validateEmail,
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            controller: _passwordController,
            enabled: !isSubmitting,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              labelText: 'Contraseña',
              helperText:
                  'Entre ${RegistrationRules.passwordMinLength} y '
                  '${RegistrationRules.passwordMaxLength} caracteres, con una '
                  'mayúscula, una minúscula y un número o símbolo.',
              helperMaxLines: 3,
              errorMaxLines: 3,
              border: const OutlineInputBorder(),
              suffixIcon: _VisibilityToggle(
                obscured: _obscurePassword,
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            validator: RegistrationRules.validatePassword,
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            controller: _confirmationController,
            enabled: !isSubmitting,
            obscureText: _obscureConfirmation,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              labelText: 'Confirmar contraseña',
              border: const OutlineInputBorder(),
              suffixIcon: _VisibilityToggle(
                obscured: _obscureConfirmation,
                onPressed: () => setState(
                  () => _obscureConfirmation = !_obscureConfirmation,
                ),
              ),
            ),
            validator: (value) =>
                RegistrationRules.validatePasswordConfirmation(
                  _passwordController.text,
                  value,
                ),
            onFieldSubmitted: (_) => _submit(),
          ),
          ..._buildFeedback(state),
          const SizedBox(height: AppSpacing.lg),
          ElevatedButton(
            onPressed: isSubmitting ? null : _submit,
            child: Text(isSubmitting ? 'Creando cuenta...' : 'Crear cuenta'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton(
            onPressed: isSubmitting ? null : () => _returnToLogin(null),
            child: const Text('¿Ya tienes cuenta? Inicia sesión'),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildFeedback(RegistrationState state) {
    final _RegistrationNotice? notice;
    switch (state.status) {
      case RegistrationStatus.emailAlreadyRegistered:
        notice = _RegistrationNotice(
          color: AppColors.warning,
          icon: Icons.info_outline,
          message: state.message,
          actionLabel: 'Ir a iniciar sesión',
          onAction: () => _returnToLogin(_emailController.text.trim()),
        );
      case RegistrationStatus.outcomeUnknown:
        notice = _RegistrationNotice(
          color: AppColors.warning,
          icon: Icons.help_outline,
          message:
              '${state.message}\n\nSi no puedes entrar, vuelve a enviar el '
              'registro: si la cuenta ya existía, te avisaremos que el correo '
              'está registrado y no se creará otra.',
          actionLabel: 'Ir a iniciar sesión',
          onAction: () => _returnToLogin(_emailController.text.trim()),
        );
      case RegistrationStatus.rejected:
        notice = _RegistrationNotice(
          color: AppColors.error,
          icon: Icons.error_outline,
          message: state.message,
        );
      case RegistrationStatus.idle:
      case RegistrationStatus.submitting:
      case RegistrationStatus.succeeded:
        notice = null;
    }

    if (notice == null || state.message.isEmpty) {
      return const <Widget>[];
    }

    return <Widget>[const SizedBox(height: AppSpacing.lg), notice];
  }

  void _submit() {
    final bloc = context.read<RegistrationBloc>();
    if (bloc.state.isSubmitting || bloc.state.isSucceeded) {
      return;
    }

    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) {
      setState(() => _autovalidateMode = AutovalidateMode.onUserInteraction);
      return;
    }

    FocusScope.of(context).unfocus();
    bloc.add(
      RegistrationSubmitted(
        fullName: _fullNameController.text,
        email: _emailController.text,
        password: _passwordController.text,
        passwordConfirmation: _confirmationController.text,
      ),
    );
  }

  /// Vuelve al login. Con [email] el login lo precarga.
  ///
  /// `Navigator.pop` no consulta el `PopScope`: es la salida explicita.
  void _returnToLogin(String? email) {
    final navigator = Navigator.of(context);
    final result = (email ?? '').trim();

    if (navigator.canPop()) {
      navigator.pop(result.isEmpty ? null : result);
      return;
    }

    // Abierta sin el login debajo (por ejemplo, una recarga de Flutter Web en
    // `/register`).
    navigator.pushReplacementNamed(AppRoutes.login);
  }
}

class _VisibilityToggle extends StatelessWidget {
  const _VisibilityToggle({required this.obscured, required this.onPressed});

  final bool obscured;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: obscured ? 'Mostrar contraseña' : 'Ocultar contraseña',
      onPressed: onPressed,
      icon: Icon(
        obscured ? Icons.visibility_outlined : Icons.visibility_off_outlined,
      ),
    );
  }
}

class _RegistrationNotice extends StatelessWidget {
  const _RegistrationNotice({
    required this.color,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final Color color;
  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final action = actionLabel;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          if (action != null && onAction != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: onAction, child: Text(action)),
            ),
          ],
        ],
      ),
    );
  }
}

class _RegistrationSuccessView extends StatelessWidget {
  const _RegistrationSuccessView({
    required this.email,
    required this.onGoToLogin,
  });

  final String email;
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
          'Cuenta creada',
          style: textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'La cuenta $email está lista. Inicia sesión con tu correo y '
          'contraseña para continuar: después podrás crear una organización o '
          'aceptar una invitación.',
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
