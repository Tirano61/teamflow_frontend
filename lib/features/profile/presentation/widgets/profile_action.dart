import 'package:flutter/material.dart';

import '../../../../core/router/app_router.dart';

/// Acceso a `Mi perfil` desde la AppBar de las pantallas principales
/// autenticadas (Workspace, seleccion de organizacion, sin organizacion y
/// error de contexto).
///
/// El perfil es global: no depende de la organizacion activa.
class ProfileAction extends StatelessWidget {
  const ProfileAction({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Mi perfil',
      onPressed: () => Navigator.pushNamed(context, AppRoutes.profile),
      icon: const Icon(Icons.account_circle_outlined),
    );
  }
}
