sealed class OrganizationRenameEvent {
  const OrganizationRenameEvent();
}

/// El usuario confirmo `Guardar` en el formulario de nombre.
class OrganizationRenameSubmitted extends OrganizationRenameEvent {
  const OrganizationRenameSubmitted(this.name);

  /// Texto del campo tal como esta: el bloc lo recorta y lo valida.
  final String name;
}
