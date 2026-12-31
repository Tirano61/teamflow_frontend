import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/app_router.dart';
import '../bloc/auth_bloc.dart';
import '../bloc/auth_event.dart';
import '../bloc/auth_state.dart';
import 'password_recovery_route_result.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Iniciar sesión')),
      body: Center(
        // Con scroll: el teclado o una pantalla baja no desbordan el
        // formulario.
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: BlocConsumer<AuthBloc, AuthState>(
                // La navegacion posterior al login la centraliza el listener de
                // AuthBloc en `MyApp` junto con `AuthGatePage`.
                listener: (context, state) {
                  if (state.errorMessage.isNotEmpty) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(state.errorMessage)));
                  }
                },
                builder: (context, state) {
                  final isSubmitting =
                      state.status == AuthStatus.authenticating ||
                      state.status == AuthStatus.checking;

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        AppConstants.appName,
                        style: Theme.of(context).textTheme.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Inicia sesión para acceder a tu espacio de trabajo',
                        style: Theme.of(context).textTheme.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Correo electrónico',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _passwordController,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Contraseña',
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _submitLogin(context),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: isSubmitting
                            ? null
                            : () => _submitLogin(context),
                        child: Text(
                          isSubmitting ? 'Ingresando...' : 'Iniciar sesión',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: isSubmitting
                            ? null
                            : () => _openPasswordRecovery(context),
                        child: const Text('¿Olvidaste tu contraseña?'),
                      ),
                      TextButton(
                        onPressed: isSubmitting
                            ? null
                            : () => _openRegistration(context),
                        child: const Text('Crear cuenta'),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Abre el registro. Si vuelve con el email de una cuenta (creada o ya
  /// existente), lo precarga para iniciar sesion con `POST /auth/session/login`
  /// como siempre: el registro no crea sesion.
  Future<void> _openRegistration(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.of(context).pushNamed(AppRoutes.register);
    if (!mounted || result is! String || result.trim().isEmpty) {
      return;
    }

    _emailController.text = result.trim();
    _passwordController.clear();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Ingresa tu contraseña para iniciar sesión.'),
        ),
      );
  }

  /// Abre la recuperacion de contrasena con el correo escrito (en memoria,
  /// no en la URL). Al volver precarga el correo y, segun como termino,
  /// explica con que contrasena entrar. La recuperacion no crea sesion.
  Future<void> _openPasswordRecovery(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    // Un aviso anterior del login no debe quedar sobre el flujo.
    messenger.hideCurrentSnackBar();
    final result = await Navigator.of(
      context,
    ).pushNamed(AppRoutes.passwordRecovery, arguments: _emailController.text);
    if (!mounted || result is! PasswordRecoveryRouteResult) {
      return;
    }

    if (result.email.isNotEmpty) {
      _emailController.text = result.email;
    }

    final String notice;
    switch (result.exit) {
      case PasswordRecoveryExit.cancelled:
        return;
      case PasswordRecoveryExit.succeeded:
        notice = 'Contraseña actualizada. Inicia sesión con la nueva.';
      case PasswordRecoveryExit.outcomeUnknown:
        notice =
            'No pudimos confirmar si tu contraseña cambió. Prueba con la '
            'nueva; si no funciona, con la anterior. Si ninguna funciona, '
            'pide otro código desde "¿Olvidaste tu contraseña?".';
    }

    _passwordController.clear();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(notice),
          duration: result.exit == PasswordRecoveryExit.outcomeUnknown
              ? const Duration(seconds: 12)
              : const Duration(seconds: 6),
        ),
      );
  }

  void _submitLogin(BuildContext context) {
    context.read<AuthBloc>().add(
      AuthLoginSubmitted(
        email: _emailController.text,
        password: _passwordController.text,
      ),
    );
  }
}
