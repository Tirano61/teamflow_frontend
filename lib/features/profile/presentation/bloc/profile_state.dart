import '../../domain/entities/user_profile.dart';

enum ProfileLoadStatus {
  initial,

  /// Primera carga (o reintento tras un fallo) sin perfil visible.
  loading,
  loaded,

  /// No hay perfil que mostrar: se ofrece reintentar.
  failure,
}

enum ProfileSaveStatus {
  idle,

  /// `PATCH /me/profile` en curso: bloquea nuevos envios.
  saving,

  /// Nombre guardado.
  saved,

  /// El nombre no se guardo (validacion, nada que cambiar, sesion o error
  /// del servidor).
  rejected,

  /// No se sabe si se guardo (sin conexion, timeout, 5xx). No se reintenta
  /// solo: actualizar el perfil lo muestra.
  outcomeUnknown,
}

class ProfileState {
  const ProfileState({
    this.loadStatus = ProfileLoadStatus.initial,
    this.profile,
    this.loadErrorMessage = '',
    this.isRefreshing = false,
    this.refreshErrorMessage = '',
    this.saveStatus = ProfileSaveStatus.idle,
    this.saveMessage = '',
    this.saveResultVersion = 0,
  });

  final ProfileLoadStatus loadStatus;

  /// Ultimo perfil recibido del backend. No se guarda en almacenamiento.
  final UserProfile? profile;

  /// Motivo del fallo de la carga sin perfil visible.
  final String loadErrorMessage;

  /// Actualizacion manual en curso con el perfil visible.
  final bool isRefreshing;

  /// Fallo de la ultima actualizacion manual: el perfil anterior sigue.
  final String refreshErrorMessage;

  final ProfileSaveStatus saveStatus;
  final String saveMessage;

  /// Cambia con cada resultado de guardado, para avisos de una sola vez.
  final int saveResultVersion;

  bool get isSaving => saveStatus == ProfileSaveStatus.saving;

  bool get isLoading => loadStatus == ProfileLoadStatus.loading;

  /// Hay una request del perfil en curso: no se superponen cargas y
  /// guardados (una lectura vieja podria pisar el nombre recien guardado).
  bool get isBusy => isLoading || isRefreshing || isSaving;

  ProfileState copyWith({
    ProfileLoadStatus? loadStatus,
    UserProfile? profile,
    String? loadErrorMessage,
    bool? isRefreshing,
    String? refreshErrorMessage,
    ProfileSaveStatus? saveStatus,
    String? saveMessage,
    int? saveResultVersion,
  }) {
    return ProfileState(
      loadStatus: loadStatus ?? this.loadStatus,
      profile: profile ?? this.profile,
      loadErrorMessage: loadErrorMessage ?? this.loadErrorMessage,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      refreshErrorMessage: refreshErrorMessage ?? this.refreshErrorMessage,
      saveStatus: saveStatus ?? this.saveStatus,
      saveMessage: saveMessage ?? this.saveMessage,
      saveResultVersion: saveResultVersion ?? this.saveResultVersion,
    );
  }
}
