import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/presentation/bloc/auth_event.dart';
import '../../../auth/presentation/bloc/auth_state.dart';
import '../../../memberships/domain/entities/membership_role.dart';
import '../../../user_context/domain/entities/user_organization.dart';
import '../../domain/entities/organization_name_rules.dart';
import '../bloc/organization_rename_bloc.dart';
import '../bloc/organization_rename_event.dart';
import '../bloc/organization_rename_state.dart';

/// Abre el formulario `Cambiar nombre` de la organizacion activa.
///
/// El formulario tiene su propio `OrganizationRenameBloc` (factory): se
/// cierra con el dialogo. Al cerrarse con un resultado (exito o permisos
/// perdidos) se muestra un aviso breve en el `ScaffoldMessenger` de quien lo
/// abrio.
Future<void> showRenameOrganizationDialog(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);

  final message = await showDialog<String>(
    context: context,
    builder: (_) => BlocProvider<OrganizationRenameBloc>(
      create: (_) => sl<OrganizationRenameBloc>(),
      child: const _RenameOrganizationDialog(),
    ),
  );

  final text = message?.trim() ?? '';
  if (text.isEmpty) {
    return;
  }

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

class _RenameOrganizationDialog extends StatefulWidget {
  const _RenameOrganizationDialog();

  @override
  State<_RenameOrganizationDialog> createState() =>
      _RenameOrganizationDialogState();
}

class _RenameOrganizationDialogState extends State<_RenameOrganizationDialog> {
  static const double _dialogContentWidth = 420;

  late final TextEditingController _nameController;

  /// Organizacion y sesion para las que se abrio el formulario. Solo se usan
  /// para comprobar que siguen siendo las actuales: la request resuelve la
  /// organizacion por su cuenta contra `OrganizationContext`.
  late final String _organizationId;
  late final String _sessionId;

  /// El usuario ya edito el campo: desde ahi se muestran los errores de
  /// validacion mientras escribe.
  bool _isEdited = false;

  @override
  void initState() {
    super.initState();
    final authState = context.read<AuthBloc>().state;
    _organizationId = authState.activeOrganizationId;
    _sessionId = authState.session?.sessionId ?? '';
    _nameController = TextEditingController(
      text: authState.activeOrganization?.name.trim() ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// La organizacion del formulario, si el usuario todavia puede renombrarla:
  /// misma sesion, sigue activa y con rol OWNER en el ultimo `/me/context`.
  UserOrganization? _renamableOrganization(AuthState authState) {
    final organization = authState.activeOrganization;
    if (!authState.isAuthenticated ||
        authState.session?.sessionId != _sessionId ||
        organization == null ||
        organization.id != _organizationId ||
        !MembershipRole.canRenameOrganization(organization.role)) {
      return null;
    }

    return organization;
  }

  void _submit() {
    context.read<OrganizationRenameBloc>().add(
      OrganizationRenameSubmitted(_nameController.text),
    );
  }

  void _onRenameStateChanged(
    BuildContext context,
    OrganizationRenameState state,
  ) {
    final authBloc = context.read<AuthBloc>();
    final navigator = Navigator.of(context);

    switch (state.status) {
      case OrganizationRenameStatus.success:
        final organization = state.renamedOrganization;
        if (organization != null) {
          // `AuthBloc` aplica el nombre solo si la sesion sigue siendo la
          // misma y la organizacion de la respuesta esta en el contexto.
          authBloc.add(
            AuthOrganizationRenamed(
              sessionId: _sessionId,
              organizationId: organization.id,
              name: organization.name,
            ),
          );
        }
        navigator.pop('Nombre de la organizacion actualizado.');
      case OrganizationRenameStatus.failure:
        switch (state.failureKind) {
          case OrganizationRenameFailureKind.permissionDenied:
            // El rol, la membership o la organizacion cambiaron: el contexto
            // actualizado decide si el Workspace sigue en pantalla.
            authBloc.add(
              const AuthUserContextSyncRequested(
                UserContextSyncTrigger.actionResult,
              ),
            );
            navigator.pop(state.errorMessage);
          case OrganizationRenameFailureKind.uncertain:
            // El formulario queda abierto: cuando llega el contexto, el
            // nombre actual muestra si el cambio se guardo.
            authBloc.add(
              const AuthUserContextSyncRequested(
                UserContextSyncTrigger.actionResult,
              ),
            );
          case OrganizationRenameFailureKind.sessionLost:
            // El flujo de sesion ya vuelve al login.
            navigator.pop();
          case OrganizationRenameFailureKind.none:
          case OrganizationRenameFailureKind.validation:
          case OrganizationRenameFailureKind.other:
            break;
        }
      case OrganizationRenameStatus.idle:
      case OrganizationRenameStatus.saving:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    final organization = _renamableOrganization(authState);

    return BlocConsumer<OrganizationRenameBloc, OrganizationRenameState>(
      listenWhen: (previous, current) =>
          previous.status != current.status ||
          previous.failureKind != current.failureKind,
      listener: _onRenameStateChanged,
      builder: (context, renameState) {
        final isSaving = renameState.isSaving;

        return PopScope(
          // Cancelar o tocar fuera no corta un `PATCH` en curso.
          canPop: !isSaving,
          child: AlertDialog(
            scrollable: true,
            title: const Text('Cambiar nombre'),
            // Ancho fijo: sin el, `AlertDialog` toma el ancho intrinseco del
            // campo y el dialogo crece con cada letra de un nombre largo. En
            // pantallas angostas los margenes del dialogo lo achican.
            content: SizedBox(
              width: _dialogContentWidth,
              child: _RenameForm(
                controller: _nameController,
                organization: organization,
                renameState: renameState,
                isEdited: _isEdited,
                onChanged: (_) => setState(() => _isEdited = true),
                onSubmitted: _submit,
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(context).pop(),
                child: const Text('Cancelar'),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _nameController,
                builder: (context, value, _) {
                  final canSave = _RenameForm.canSave(
                    text: value.text,
                    organization: organization,
                    isSaving: isSaving,
                  );

                  return ElevatedButton(
                    onPressed: canSave ? _submit : null,
                    child: isSaving
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Guardar'),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Campo de nombre y mensajes del formulario.
class _RenameForm extends StatelessWidget {
  const _RenameForm({
    required this.controller,
    required this.organization,
    required this.renameState,
    required this.isEdited,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;

  /// `null` si el usuario ya no puede renombrar la organizacion.
  final UserOrganization? organization;
  final OrganizationRenameState renameState;
  final bool isEdited;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  /// `Guardar` habilitado: nombre valido, distinto del actual, con permisos y
  /// sin otro envio en curso.
  static bool canSave({
    required String text,
    required UserOrganization? organization,
    required bool isSaving,
  }) {
    if (isSaving || organization == null) {
      return false;
    }

    if (OrganizationNameRules.validate(text) != null) {
      return false;
    }

    return OrganizationNameRules.normalize(text) != organization.name.trim();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final current = organization;
    final isSaving = renameState.isSaving;

    final localError = isEdited
        ? OrganizationNameRules.validate(controller.text)
        : null;
    final isValidationFailure =
        renameState.status == OrganizationRenameStatus.failure &&
        renameState.failureKind == OrganizationRenameFailureKind.validation;
    final fieldError =
        localError ?? (isValidationFailure ? renameState.errorMessage : null);

    final requestError =
        renameState.status == OrganizationRenameStatus.failure &&
            !isValidationFailure
        ? renameState.errorMessage.trim()
        : '';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (current == null)
          Text(
            'Ya no puedes cambiar el nombre de esta organizacion: solo el '
            'propietario (OWNER) puede hacerlo y tu acceso cambio.',
            style: textTheme.bodySmall?.copyWith(color: colorScheme.error),
          )
        else ...[
          Text(
            'Nombre actual: ${current.name.trim()}',
            style: textTheme.bodySmall,
          ),
          if (current.slug.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'El identificador @${current.slug.trim()} no cambia.',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
        const SizedBox(height: AppSpacing.lg),
        TextField(
          controller: controller,
          autofocus: true,
          enabled: current != null && !isSaving,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.words,
          maxLength: OrganizationNameRules.maxLength,
          // El contador se muestra, pero se deja escribir de mas: el limite
          // se cuenta sin los espacios exteriores y lo explica el error.
          maxLengthEnforcement: MaxLengthEnforcement.none,
          decoration: InputDecoration(
            labelText: 'Nombre',
            errorText: fieldError,
            errorMaxLines: 3,
          ),
          onChanged: onChanged,
          onSubmitted: (value) {
            if (canSave(
              text: value,
              organization: current,
              isSaving: isSaving,
            )) {
              onSubmitted();
            }
          },
        ),
        if (requestError.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            requestError,
            style: textTheme.bodySmall?.copyWith(color: colorScheme.error),
          ),
        ],
      ],
    );
  }
}
