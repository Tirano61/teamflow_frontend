import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../auth/domain/validation/registration_rules.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/presentation/bloc/auth_event.dart';
import '../../domain/validation/profile_rules.dart';
import '../bloc/password_change_bloc.dart';
import '../bloc/password_change_event.dart';
import '../bloc/password_change_state.dart';
import 'profile_notice.dart';

/// Cambio de la contrasena propia (`POST /me/password`).
///
/// Las contrasenas solo viven en los controladores mientras la pantalla esta
/// abierta: no se guardan, no van al estado del bloc ni a los logs. Al
/// confirmarse el cambio la sesion se cierra y `AuthBloc` vuelve al login.
class PasswordChangeSection extends StatefulWidget {
  const PasswordChangeSection({super.key});

  @override
  State<PasswordChangeSection> createState() => _PasswordChangeSectionState();
}

class _PasswordChangeSectionState extends State<PasswordChangeSection> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _currentController = TextEditingController();
  final TextEditingController _newController = TextEditingController();
  final TextEditingController _confirmationController = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirmation = true;

  /// Los errores por campo se muestran recien despues del primer intento de
  /// envio; desde ahi se revalidan mientras el usuario escribe.
  AutovalidateMode _autovalidateMode = AutovalidateMode.disabled;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  void _clearPasswords() {
    _currentController.clear();
    _newController.clear();
    _confirmationController.clear();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PasswordChangeBloc, PasswordChangeState>(
      listenWhen: (previous, current) =>
          previous.resultVersion != current.resultVersion,
      listener: (context, state) {
        switch (state.status) {
          case PasswordChangeStatus.succeeded:
          case PasswordChangeStatus.sessionLost:
          case PasswordChangeStatus.conflict:
            // La sesion termino o va a terminar: las contrasenas no hacen
            // falta mas.
            _clearPasswords();
          case PasswordChangeStatus.idle:
          case PasswordChangeStatus.submitting:
          case PasswordChangeStatus.rejected:
          case PasswordChangeStatus.rateLimited:
          case PasswordChangeStatus.outcomeUnknown:
          case PasswordChangeStatus.checkingOutcome:
          case PasswordChangeStatus.outcomeUnknownSessionActive:
            break;
        }
      },
      builder: (context, state) {
        final isLocked = state.isLocked;

        return Form(
          key: _formKey,
          autovalidateMode: _autovalidateMode,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Al cambiar la contraseña se cerrarán todas tus sesiones, '
                  'incluida esta, también en otros dispositivos. Después '
                  'tendrás que iniciar sesión con la contraseña nueva.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _currentController,
                  enabled: !isLocked,
                  obscureText: _obscureCurrent,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: 'Contraseña actual',
                    border: const OutlineInputBorder(),
                    suffixIcon: _VisibilityToggle(
                      obscured: _obscureCurrent,
                      onPressed: () =>
                          setState(() => _obscureCurrent = !_obscureCurrent),
                    ),
                  ),
                  validator: ProfileRules.validateCurrentPassword,
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _newController,
                  enabled: !isLocked,
                  obscureText: _obscureNew,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: InputDecoration(
                    labelText: 'Contraseña nueva',
                    helperText:
                        'Entre ${RegistrationRules.passwordMinLength} y '
                        '${RegistrationRules.passwordMaxLength} caracteres, '
                        'con una mayúscula, una minúscula y un número o '
                        'símbolo.',
                    helperMaxLines: 3,
                    errorMaxLines: 3,
                    border: const OutlineInputBorder(),
                    suffixIcon: _VisibilityToggle(
                      obscured: _obscureNew,
                      onPressed: () =>
                          setState(() => _obscureNew = !_obscureNew),
                    ),
                  ),
                  validator: (value) => ProfileRules.validateNewPassword(
                    _currentController.text,
                    value,
                  ),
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
                    errorMaxLines: 2,
                    border: const OutlineInputBorder(),
                    suffixIcon: _VisibilityToggle(
                      obscured: _obscureConfirmation,
                      onPressed: () => setState(
                        () => _obscureConfirmation = !_obscureConfirmation,
                      ),
                    ),
                  ),
                  validator: (value) =>
                      ProfileRules.validateNewPasswordConfirmation(
                        _newController.text,
                        value,
                      ),
                  onFieldSubmitted: (_) => _submit(),
                ),
                ..._buildFeedback(state),
                const SizedBox(height: AppSpacing.md),
                Align(
                  alignment: Alignment.centerRight,
                  child: ElevatedButton(
                    onPressed: isLocked ? null : _submit,
                    child: Text(
                      state.isSubmitting
                          ? 'Cambiando contraseña...'
                          : 'Cambiar contraseña',
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildFeedback(PasswordChangeState state) {
    final ProfileNotice? notice;
    switch (state.status) {
      case PasswordChangeStatus.rejected:
      case PasswordChangeStatus.rateLimited:
        notice = ProfileNotice(
          color: AppColors.error,
          icon: Icons.error_outline,
          message: state.message,
        );
      case PasswordChangeStatus.conflict:
        // La sesion sigue vigente en el backend: se cierra con el logout de
        // siempre, que tambien la revoca.
        notice = ProfileNotice(
          color: AppColors.warning,
          icon: Icons.info_outline,
          message: state.message,
          actionLabel: 'Ir a iniciar sesión',
          onAction: () =>
              context.read<AuthBloc>().add(const AuthLogoutRequested()),
        );
      case PasswordChangeStatus.outcomeUnknown:
      case PasswordChangeStatus.checkingOutcome:
      case PasswordChangeStatus.outcomeUnknownSessionActive:
        // Dos salidas, ninguna envia otro cambio: comprobar la sesion (se
        // puede repetir) o cerrarla con el logout de siempre, que la revoca
        // si todavia estaba vigente. El login posterior muestra cual
        // contrasena vale.
        final checkedOnce =
            state.status == PasswordChangeStatus.outcomeUnknownSessionActive;
        notice = ProfileNotice(
          color: AppColors.warning,
          icon: Icons.help_outline,
          message: state.message,
          actionLabel: state.isCheckingOutcome
              ? 'Comprobando sesión...'
              : checkedOnce
              ? 'Comprobar de nuevo'
              : 'Comprobar sesión',
          isActionBusy: state.isCheckingOutcome,
          onAction: () => context.read<PasswordChangeBloc>().add(
            const PasswordChangeOutcomeCheckRequested(),
          ),
          secondaryActionLabel: 'Cerrar sesión',
          onSecondaryAction: () => context.read<AuthBloc>().add(
            const AuthLogoutRequested(
              infoMessage: PasswordChangeBloc.unconfirmedLogoutNotice,
            ),
          ),
        );
      case PasswordChangeStatus.sessionLost:
        notice = ProfileNotice(
          color: AppColors.warning,
          icon: Icons.info_outline,
          message: state.message,
        );
      case PasswordChangeStatus.idle:
      case PasswordChangeStatus.submitting:
      case PasswordChangeStatus.succeeded:
        notice = null;
    }

    if (notice == null || state.message.isEmpty) {
      return const <Widget>[];
    }

    return <Widget>[const SizedBox(height: AppSpacing.md), notice];
  }

  void _submit() {
    final bloc = context.read<PasswordChangeBloc>();
    if (bloc.state.isLocked) {
      return;
    }

    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) {
      setState(() => _autovalidateMode = AutovalidateMode.onUserInteraction);
      return;
    }

    FocusScope.of(context).unfocus();
    bloc.add(
      PasswordChangeSubmitted(
        currentPassword: _currentController.text,
        newPassword: _newController.text,
        confirmation: _confirmationController.text,
      ),
    );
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
