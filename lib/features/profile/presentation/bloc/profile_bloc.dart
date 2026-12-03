import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/user_profile.dart';
import '../../domain/usecases/get_own_profile.dart';
import '../../domain/usecases/update_own_full_name.dart';
import '../../domain/validation/profile_rules.dart';
import 'profile_event.dart';
import 'profile_failure_messages.dart';
import 'profile_state.dart';

/// Perfil propio (`GET /me/profile` y `PATCH /me/profile`).
///
/// Es independiente de la organizacion activa y del estado de autenticacion:
/// no toca la sesion ni `OrganizationContext`. Los 401 los resuelve el flujo
/// de sesion de siempre (renovacion o vuelta al login). Vive lo que dura la
/// pantalla del perfil (factory con alcance de ruta) y no persiste nada.
class ProfileBloc extends Bloc<ProfileEvent, ProfileState> {
  ProfileBloc({
    required GetOwnProfile getOwnProfile,
    required UpdateOwnFullName updateOwnFullName,
  }) : _getOwnProfile = getOwnProfile,
       _updateOwnFullName = updateOwnFullName,
       super(const ProfileState()) {
    on<ProfileLoadRequested>(_onLoadRequested);
    on<ProfileRefreshRequested>(_onRefreshRequested);
    on<ProfileFullNameSubmitted>(_onFullNameSubmitted);
  }

  final GetOwnProfile _getOwnProfile;
  final UpdateOwnFullName _updateOwnFullName;

  static const String _unchangedMessage = 'El nombre no cambió.';
  static const String _savedMessage = 'Nombre actualizado.';
  static const String _saveOutcomeUnknownMessage =
      'No pudimos confirmar si el nombre se guardó. Actualiza el perfil para '
      'comprobarlo antes de volver a intentarlo.';

  Future<void> _onLoadRequested(
    ProfileLoadRequested event,
    Emitter<ProfileState> emit,
  ) async {
    if (state.profile != null) {
      return _onRefreshRequested(const ProfileRefreshRequested(), emit);
    }

    if (state.isBusy) {
      return;
    }

    emit(
      state.copyWith(
        loadStatus: ProfileLoadStatus.loading,
        loadErrorMessage: '',
      ),
    );

    final result = await _getOwnProfile();
    switch (result) {
      case Success<UserProfile>(:final data):
        emit(
          state.copyWith(
            loadStatus: ProfileLoadStatus.loaded,
            profile: data,
            loadErrorMessage: '',
          ),
        );
      case FailureResult<UserProfile>(:final failure):
        emit(
          state.copyWith(
            loadStatus: ProfileLoadStatus.failure,
            loadErrorMessage: ProfileFailureMessages.forFailure(failure),
          ),
        );
    }
  }

  Future<void> _onRefreshRequested(
    ProfileRefreshRequested event,
    Emitter<ProfileState> emit,
  ) async {
    if (state.profile == null) {
      return _onLoadRequested(const ProfileLoadRequested(), emit);
    }

    if (state.isBusy) {
      return;
    }

    emit(state.copyWith(isRefreshing: true, refreshErrorMessage: ''));

    final result = await _getOwnProfile();
    switch (result) {
      case Success<UserProfile>(:final data):
        emit(
          state.copyWith(
            isRefreshing: false,
            profile: data,
            refreshErrorMessage: '',
          ),
        );
      case FailureResult<UserProfile>(:final failure):
        // El perfil anterior sigue siendo el ultimo conocido.
        emit(
          state.copyWith(
            isRefreshing: false,
            refreshErrorMessage: ProfileFailureMessages.forFailure(failure),
          ),
        );
    }
  }

  Future<void> _onFullNameSubmitted(
    ProfileFullNameSubmitted event,
    Emitter<ProfileState> emit,
  ) async {
    final current = state.profile;
    // Un guardado por vez, y nunca superpuesto a una carga.
    if (current == null || state.isBusy) {
      return;
    }

    final validationError = ProfileRules.validateFullName(event.fullName);
    if (validationError != null) {
      emit(_saveResult(ProfileSaveStatus.rejected, validationError));
      return;
    }

    // Sin cambios no se envia nada.
    final fullName = ProfileRules.normalizeFullName(event.fullName);
    if (fullName == current.fullName) {
      emit(_saveResult(ProfileSaveStatus.rejected, _unchangedMessage));
      return;
    }

    emit(state.copyWith(saveStatus: ProfileSaveStatus.saving, saveMessage: ''));

    final result = await _updateOwnFullName(fullName);
    switch (result) {
      case Success<UserProfile>(:final data):
        emit(
          state.copyWith(
            profile: data,
            saveStatus: ProfileSaveStatus.saved,
            saveMessage: _savedMessage,
            saveResultVersion: state.saveResultVersion + 1,
          ),
        );
      case FailureResult<UserProfile>(:final failure):
        emit(
          _isOutcomeUncertain(failure)
              ? _saveResult(
                  ProfileSaveStatus.outcomeUnknown,
                  _saveOutcomeUnknownMessage,
                )
              : _saveResult(
                  ProfileSaveStatus.rejected,
                  ProfileFailureMessages.forFailure(failure),
                ),
        );
    }
  }

  ProfileState _saveResult(ProfileSaveStatus status, String message) {
    return state.copyWith(
      saveStatus: status,
      saveMessage: message,
      saveResultVersion: state.saveResultVersion + 1,
    );
  }

  /// Sin conexion, timeout, 5xx o respuesta ilegible: el backend pudo haber
  /// guardado el nombre igual.
  static bool _isOutcomeUncertain(Failure failure) {
    if (failure is ServerFailure) {
      return failure.statusCode >= 500;
    }

    return failure is NetworkFailure ||
        failure is ParsingFailure ||
        failure is UnknownFailure;
  }
}
