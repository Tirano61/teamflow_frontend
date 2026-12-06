/// Organizacion tal como la devuelven `POST /organizations` y
/// `PATCH /organizations/{organizationId}`.
///
/// Solo transporta la identidad de la organizacion creada o renombrada. La
/// pertenencia y el rol del usuario siguen viniendo de `GET /me/context`.
class Organization {
  const Organization({
    required this.id,
    required this.name,
    required this.slug,
  });

  final String id;
  final String name;
  final String slug;
}
