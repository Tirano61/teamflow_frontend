import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../domain/validation/profile_rules.dart';
import '../bloc/profile_bloc.dart';
import '../bloc/profile_event.dart';
import '../bloc/profile_state.dart';
import 'profile_notice.dart';

/// Edicion del nombre completo (`PATCH /me/profile`).
///
/// Solo el nombre es editable: el correo y los roles no se modifican desde
/// aca. El boton se habilita cuando el nombre recortado es valido y distinto
/// del guardado.
class FullNameSection extends StatefulWidget {
  const FullNameSection({super.key});

  @override
  State<FullNameSection> createState() => _FullNameSectionState();
}

class _FullNameSectionState extends State<FullNameSection> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _controller = TextEditingController();

  /// Nombre del perfil con el que se lleno el campo. Si el usuario no lo
  /// edito, una actualizacion del perfil lo reemplaza.
  String _syncedName = '';

  @override
  void initState() {
    super.initState();
    _syncFromProfile(context.read<ProfileBloc>().state, force: true);
    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {});

  void _syncFromProfile(ProfileState state, {bool force = false}) {
    final name = state.profile?.fullName;
    if (name == null) {
      return;
    }

    final untouched = _controller.text == _syncedName;
    if (force || untouched) {
      _controller.text = name;
    }
    _syncedName = name;
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ProfileBloc, ProfileState>(
      listenWhen: (previous, current) =>
          previous.profile != current.profile ||
          previous.saveResultVersion != current.saveResultVersion,
      listener: (context, state) {
        final saved =
            state.saveStatus == ProfileSaveStatus.saved &&
            state.profile != null;
        _syncFromProfile(state, force: saved);
      },
      builder: (context, state) {
        final profile = state.profile;
        final normalized = ProfileRules.normalizeFullName(_controller.text);
        final isValid = ProfileRules.validateFullName(_controller.text) == null;
        final hasChanges = profile != null && normalized != profile.fullName;
        final canSave = hasChanges && isValid && !state.isBusy;

        return Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _controller,
                enabled: !state.isSaving,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                maxLength: ProfileRules.fullNameMaxLength,
                decoration: const InputDecoration(
                  labelText: 'Nombre completo',
                  border: OutlineInputBorder(),
                ),
                validator: ProfileRules.validateFullName,
                onFieldSubmitted: (_) {
                  if (canSave) {
                    _submit();
                  }
                },
              ),
              ..._buildFeedback(state),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  onPressed: canSave ? _submit : null,
                  child: Text(
                    state.isSaving ? 'Guardando...' : 'Guardar nombre',
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildFeedback(ProfileState state) {
    final ProfileNotice? notice;
    switch (state.saveStatus) {
      case ProfileSaveStatus.rejected:
        notice = ProfileNotice(
          color: AppColors.error,
          icon: Icons.error_outline,
          message: state.saveMessage,
        );
      case ProfileSaveStatus.outcomeUnknown:
        notice = ProfileNotice(
          color: AppColors.warning,
          icon: Icons.help_outline,
          message: state.saveMessage,
          actionLabel: 'Actualizar perfil',
          isActionBusy: state.isRefreshing,
          onAction: () =>
              context.read<ProfileBloc>().add(const ProfileRefreshRequested()),
        );
      case ProfileSaveStatus.idle:
      case ProfileSaveStatus.saving:
      case ProfileSaveStatus.saved:
        notice = null;
    }

    if (notice == null || state.saveMessage.isEmpty) {
      return const <Widget>[];
    }

    return <Widget>[const SizedBox(height: AppSpacing.sm), notice];
  }

  void _submit() {
    final bloc = context.read<ProfileBloc>();
    if (bloc.state.isBusy) {
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    FocusScope.of(context).unfocus();
    bloc.add(ProfileFullNameSubmitted(_controller.text));
  }
}
