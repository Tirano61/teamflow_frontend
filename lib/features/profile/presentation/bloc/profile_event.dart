sealed class ProfileEvent {
  const ProfileEvent();
}

/// Carga inicial de `GET /me/profile`, o reintento despues de un fallo.
class ProfileLoadRequested extends ProfileEvent {
  const ProfileLoadRequested();
}

/// Actualizacion manual: conserva el perfil visible mientras espera.
class ProfileRefreshRequested extends ProfileEvent {
  const ProfileRefreshRequested();
}

/// Guardar un nombre nuevo (`PATCH /me/profile`).
class ProfileFullNameSubmitted extends ProfileEvent {
  const ProfileFullNameSubmitted(this.fullName);

  final String fullName;
}
