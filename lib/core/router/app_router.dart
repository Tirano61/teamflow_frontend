import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/work_modules/presentation/bloc/work_module_bloc.dart';
import '../../features/work_modules/presentation/pages/modules_page.dart';
import '../../features/auth/presentation/bloc/password_recovery_bloc.dart';
import '../../features/auth/presentation/bloc/registration_bloc.dart';
import '../../features/auth/presentation/pages/login_page.dart';
import '../../features/auth/presentation/pages/password_recovery_page.dart';
import '../../features/auth/presentation/pages/register_page.dart';
import '../../features/branding/presentation/pages/branding_splash_page.dart';
import '../../features/discussions/domain/entities/discussion.dart';
import '../../features/discussions/presentation/bloc/discussion_bloc.dart';
import '../../features/discussions/presentation/pages/discussion_detail_page/discussion_detail_page.dart';
import '../../features/discussions/presentation/pages/discussion_editor_page/discussion_editor_page.dart';
import '../../features/discussions/presentation/pages/discussion_route_args.dart';
import '../../features/discussions/presentation/pages/discussions_page/discussions_page.dart';
import '../../features/discussion_messages/presentation/bloc/discussion_message_bloc.dart';
import '../../features/components/presentation/bloc/component_bloc.dart';
import '../../features/components/presentation/pages/components_page.dart';
import '../../features/memberships/presentation/bloc/membership_bloc.dart';
import '../../features/memberships/presentation/pages/organization_members_management_page.dart';
import '../../features/organization_invitations/presentation/bloc/organization_invitation_bloc.dart';
import '../../features/organization_invitations/presentation/pages/invite_member_page.dart';
import '../../features/organization_invitations/presentation/pages/organization_invitations_page.dart';
import '../../features/organizations/presentation/bloc/organization_deletion_bloc.dart';
import '../../features/organizations/presentation/pages/organization_settings_page.dart';
import '../../features/profile/presentation/bloc/active_sessions_bloc.dart';
import '../../features/profile/presentation/bloc/active_sessions_event.dart';
import '../../features/profile/presentation/bloc/password_change_bloc.dart';
import '../../features/profile/presentation/bloc/profile_bloc.dart';
import '../../features/profile/presentation/bloc/profile_event.dart';
import '../../features/profile/presentation/pages/active_sessions_page.dart';
import '../../features/profile/presentation/pages/profile_page.dart';
import '../../features/share_intent/presentation/pages/share_intent_compose_page.dart';
import '../../features/share_intent/presentation/pages/share_intent_route_args.dart';
import '../../features/tags/presentation/bloc/tag_bloc.dart';
import '../../features/tags/presentation/pages/tags_page.dart';
import '../../features/user_context/presentation/pages/organization_selection_page.dart';
import '../di/service_locator.dart';
import '../navigation/auth_gate_page.dart';
import '../navigation/session_restore_gate.dart';
import '../network/auth_token_provider.dart';
import '../widgets/app_placeholder_page.dart';

class AppRoutes {
  const AppRoutes._();

  static const String home = '/';
  static const String splash = '/splash';
  static const String login = '/login';

  /// Registro de cuenta nueva. Se abre desde el login y vuelve a el.
  static const String register = '/register';

  /// Recuperacion de contrasena por email. Publica: se abre desde el login
  /// sin sesion ni organizacion y vuelve a el. El codigo y las contrasenas no
  /// viajan en la URL ni en los argumentos.
  static const String passwordRecovery = '/password-recovery';
  static const String workModules = '/workModules';
  static const String components = '/components';
  static const String tags = '/tags';
  static const String discussions = '/discussions';
  static const String discussionDetail = '/discussions/detail';

  /// Ubicacion del detalle de una Discussion con su id en la URL
  /// (`/discussions/detail?id=...`).
  ///
  /// Los argumentos de la ruta no sobreviven a una recarga de Flutter Web; el
  /// id en la URL permite reconstruir el detalle desde la barra de direcciones.
  static String discussionDetailLocation(String discussionId) {
    return Uri(
      path: discussionDetail,
      queryParameters: <String, String>{'id': discussionId},
    ).toString();
  }

  static const String discussionCreate = '/discussions/create';
  static const String shareIntentCompose = '/share-intent/compose';
  static const String organizationSwitch = '/organizations/switch';
  static const String organizationSettings = '/organizations/settings';
  static const String organizationMembersManage =
      '/organizations/members/manage';
  static const String organizationInvite = '/organizations/invite';
  static const String organizationInvitations = '/organizations/invitations';

  /// `Mi perfil`: datos propios, nombre y contrasena. Es global (no depende
  /// de la organizacion activa).
  static const String profile = '/profile';

  /// `Mis sesiones` (desde `Mi perfil`): sesiones activas propias. Global.
  static const String profileSessions = '/profile/sessions';
}

class AppRouter {
  const AppRouter._();

  static final ValueNotifier<bool> isBrandingSplashActive = ValueNotifier<bool>(
    false,
  );

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();
  static final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  static final RouteObserver<ModalRoute<dynamic>> routeObserver =
      RouteObserver<ModalRoute<dynamic>>();

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    // Se compara solo el path: el detalle lleva el id como query.
    switch (Uri.parse(settings.name ?? '').path) {
      case AppRoutes.splash:
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const BrandingSplashPage(),
        );
      case AppRoutes.login:
        return _buildLoginRoute(settings);
      case AppRoutes.register:
        return _buildRegisterRoute(settings);
      case AppRoutes.passwordRecovery:
        return _buildPasswordRecoveryRoute(settings);
      case AppRoutes.workModules:
        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => MultiBlocProvider(
            providers: [
              BlocProvider<WorkModuleBloc>(create: (_) => sl<WorkModuleBloc>()),
              BlocProvider<ComponentBloc>(create: (_) => sl<ComponentBloc>()),
              BlocProvider<TagBloc>(create: (_) => sl<TagBloc>()),
            ],
            child: const WorkModulesPage(),
          ),
        );
      case AppRoutes.components:
        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => MultiBlocProvider(
            providers: [
              BlocProvider<WorkModuleBloc>(create: (_) => sl<WorkModuleBloc>()),
              BlocProvider<ComponentBloc>(create: (_) => sl<ComponentBloc>()),
              BlocProvider<TagBloc>(create: (_) => sl<TagBloc>()),
            ],
            child: const ComponentsPage(),
          ),
        );
      case AppRoutes.tags:
        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => MultiBlocProvider(
            providers: [
              BlocProvider<WorkModuleBloc>(create: (_) => sl<WorkModuleBloc>()),
              BlocProvider<ComponentBloc>(create: (_) => sl<ComponentBloc>()),
              BlocProvider<TagBloc>(create: (_) => sl<TagBloc>()),
            ],
            child: const TagsPage(),
          ),
        );
      case AppRoutes.discussions:
        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => MultiBlocProvider(
            providers: [
              BlocProvider<DiscussionBloc>(create: (_) => sl<DiscussionBloc>()),
              BlocProvider<DiscussionMessageBloc>(
                create: (_) => sl<DiscussionMessageBloc>(),
              ),
              BlocProvider<WorkModuleBloc>(create: (_) => sl<WorkModuleBloc>()),
              BlocProvider<ComponentBloc>(create: (_) => sl<ComponentBloc>()),
              BlocProvider<TagBloc>(create: (_) => sl<TagBloc>()),
              // Directorio del panel `Miembros` (`GET .../members`).
              BlocProvider<MembershipBloc>(create: (_) => sl<MembershipBloc>()),
            ],
            child: const DiscussionsPage(),
          ),
        );
      case AppRoutes.discussionDetail:
        final discussionId = _readDiscussionId(settings);
        final boardDiscussionBloc = _readBoardDiscussionBloc(
          settings.arguments,
        );
        final detailCatalogBlocs = _readDetailCatalogBlocs(settings.arguments);
        if (discussionId == null || discussionId.isEmpty) {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const AppPlaceholderPage(
              title: 'Discussion Detail',
              description:
                  'Falta un discussionId valido para abrir la pantalla de detalle.',
            ),
          );
        }

        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => MultiBlocProvider(
            providers: [
              // Abierto desde el tablero: reutiliza su bloc (lo cierra la
              // ruta del tablero). Abierto desde una notificacion o un
              // share-intent: bloc propio de la ruta.
              if (boardDiscussionBloc != null)
                BlocProvider<DiscussionBloc>.value(value: boardDiscussionBloc)
              else
                BlocProvider<DiscussionBloc>(
                  create: (_) => sl<DiscussionBloc>(),
                ),
              BlocProvider<DiscussionMessageBloc>(
                create: (_) => sl<DiscussionMessageBloc>(),
              ),
              ..._discussionCatalogProviders(detailCatalogBlocs),
            ],
            child: DiscussionDetailPage(discussionId: discussionId),
          ),
        );
      case AppRoutes.discussionCreate:
        final editorArgs = _readEditorArgs(settings.arguments);
        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => MultiBlocProvider(
            providers: [
              BlocProvider<DiscussionBloc>(create: (_) => sl<DiscussionBloc>()),
              BlocProvider<DiscussionMessageBloc>(
                create: (_) => sl<DiscussionMessageBloc>(),
              ),
              ..._discussionCatalogProviders(editorArgs.catalogBlocs),
            ],
            child: DiscussionEditorPage(
              initialDiscussion: editorArgs.discussion,
              discussionId: editorArgs.discussionId,
            ),
          ),
        );
      case AppRoutes.shareIntentCompose:
        final args = _readShareIntentArgs(settings.arguments);
        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => ShareIntentComposePage(routeArgs: args),
        );
      case AppRoutes.organizationMembersManage:
        // Administracion: carga `GET .../members/manage`. La entrada solo se
        // pinta para OWNER/ADMIN y el backend responde 403 al resto. Usa una
        // instancia propia del bloc: el listado administrativo no comparte
        // estado con el directorio.
        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => BlocProvider<MembershipBloc>(
            create: (_) => sl<MembershipBloc>(),
            child: const OrganizationMembersManagementPage(),
          ),
        );
      case AppRoutes.organizationInvite:
        // El bloc vive lo que dura el flujo: al cerrarlo no queda ni la
        // busqueda ni el destinatario elegido.
        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => BlocProvider<OrganizationInvitationBloc>(
            create: (_) => sl<OrganizationInvitationBloc>(),
            child: const InviteMemberPage(),
          ),
        );
      case AppRoutes.organizationInvitations:
        // Bloc tenant con alcance de ruta: al cambiar de organizacion la pila
        // se reinicia sobre `home` y esta ruta se descarta con las invitaciones
        // que tenia cargadas.
        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => BlocProvider<OrganizationInvitationBloc>(
            create: (_) => sl<OrganizationInvitationBloc>(),
            child: const OrganizationInvitationsPage(),
          ),
        );
      case AppRoutes.organizationSettings:
        // Configuracion de la organizacion activa, abierta a cualquier
        // Membership ACTIVE: la pantalla decide cada seccion segun el rol que
        // lee del `AuthBloc` global. El bloc de miembros solo atiende
        // `Abandonar organizacion` y el de eliminacion `Eliminar
        // organizacion`; ambos son tenant con alcance de ruta y se cierran
        // cuando la pila se reinicia al cambiar (abandonar o eliminar) la
        // organizacion.
        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => MultiBlocProvider(
            providers: [
              BlocProvider<MembershipBloc>(create: (_) => sl<MembershipBloc>()),
              BlocProvider<OrganizationDeletionBloc>(
                create: (_) => sl<OrganizationDeletionBloc>(),
              ),
            ],
            child: const OrganizationSettingsPage(),
          ),
        );
      case AppRoutes.organizationSwitch:
        // Mismo selector que el posterior al login, en modo cambio: no crea
        // ningun bloc tenant, asi que salir de aca no deja estado colgado.
        return _buildProtectedRoute(
          settings: settings,
          builder: (_) => const OrganizationSelectionPage(
            mode: OrganizationSelectionMode.switchOrganization,
          ),
        );
      case AppRoutes.profile:
        // Global: no espera una organizacion activa (un usuario sin
        // organizaciones tambien administra su cuenta) y no crea blocs
        // tenant. Los blocs del perfil viven lo que dura la ruta; al cerrar
        // la sesion la pila se reinicia y se descartan.
        return _buildProtectedRoute(
          settings: settings,
          waitForWorkspace: false,
          builder: (_) => MultiBlocProvider(
            providers: [
              BlocProvider<ProfileBloc>(
                create: (_) =>
                    sl<ProfileBloc>()..add(const ProfileLoadRequested()),
              ),
              BlocProvider<PasswordChangeBloc>(
                create: (_) => sl<PasswordChangeBloc>(),
              ),
            ],
            child: const ProfilePage(),
          ),
        );
      case AppRoutes.profileSessions:
        // Global como el perfil: no espera organizacion activa ni crea blocs
        // tenant. El bloc vive lo que dura la ruta; al cerrar la sesion (o
        // cambiar de cuenta) la pila se reinicia y se descarta.
        return _buildProtectedRoute(
          settings: settings,
          waitForWorkspace: false,
          builder: (_) => BlocProvider<ActiveSessionsBloc>(
            create: (_) =>
                sl<ActiveSessionsBloc>()
                  ..add(const ActiveSessionsLoadRequested()),
            child: const ActiveSessionsPage(),
          ),
        );
      case AppRoutes.home:
        // El destino real (workspace, seleccion de organizacion, onboarding o
        // error de contexto) lo resuelve AuthGatePage.
        //
        // El `MembershipBloc` alimenta el panel `Miembros` del Workspace
        // (directorio, `GET .../members`). Es lazy: no se crea ni carga hasta
        // que el panel se abre, y como toda ruta tenant se descarta al cambiar
        // de organizacion, porque la pila se reinicia sobre `home`.
        //
        // No espera la restauracion de sesion: AuthGatePage ya muestra la
        // espera y el destino que corresponda.
        return _buildProtectedRoute(
          settings: settings,
          waitForWorkspace: false,
          builder: (_) => BlocProvider<MembershipBloc>(
            create: (_) => sl<MembershipBloc>(),
            child: const AuthGatePage(),
          ),
        );
      default:
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const AppPlaceholderPage(
            title: 'TeamFlow',
            description: 'Ruta no encontrada en la configuracion de AppRouter.',
          ),
        );
    }
  }

  static Route<dynamic> _buildLoginRoute(RouteSettings settings) {
    if (_hasAuthenticatedSession()) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => const AuthGatePage(),
      );
    }

    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => const LoginPage(),
    );
  }

  /// Registro: solo tiene sentido sin sesion. Con sesion se resuelve como el
  /// login (destino posterior al login), para no ofrecer crear otra cuenta
  /// estando autenticado.
  static Route<dynamic> _buildRegisterRoute(RouteSettings settings) {
    if (_hasAuthenticatedSession()) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => const AuthGatePage(),
      );
    }

    // `Object?`: la pagina devuelve al login el email de la cuenta creada.
    return MaterialPageRoute<Object?>(
      settings: settings,
      builder: (_) => BlocProvider<RegistrationBloc>(
        create: (_) => sl<RegistrationBloc>(),
        child: const RegisterPage(),
      ),
    );
  }

  /// Recuperacion de contrasena: como el registro, solo sin sesion. Con
  /// sesion se resuelve como el login (la contrasena propia se cambia desde
  /// `Mi perfil`).
  ///
  /// El bloc vive lo que dura la ruta: al salir se cierra, una respuesta
  /// tardia ya no cambia nada y no queda nada del flujo en memoria.
  static Route<dynamic> _buildPasswordRecoveryRoute(RouteSettings settings) {
    if (_hasAuthenticatedSession()) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => const AuthGatePage(),
      );
    }

    // Argumento opcional: el correo escrito en el login (en memoria, no en la
    // URL). La pagina devuelve al login un `PasswordRecoveryRouteResult`.
    final initialEmail = settings.arguments is String
        ? settings.arguments as String
        : '';

    return MaterialPageRoute<Object?>(
      settings: settings,
      builder: (_) => BlocProvider<PasswordRecoveryBloc>(
        create: (_) => sl<PasswordRecoveryBloc>(),
        child: PasswordRecoveryPage(initialEmail: initialEmail),
      ),
    );
  }

  /// Ruta que exige sesion.
  ///
  /// Con [waitForWorkspace] la pagina no se construye hasta que la sesion y la
  /// organizacion activa esten resueltas ([SessionRestoreGate]): al recargar
  /// Flutter Web la ruta se reconstruye desde la URL antes de que termine
  /// `GET /me/context`.
  static Route<dynamic> _buildProtectedRoute({
    required RouteSettings settings,
    required WidgetBuilder builder,
    bool waitForWorkspace = true,
  }) {
    if (!_hasAuthenticatedSession()) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => const LoginPage(),
      );
    }

    if (!waitForWorkspace) {
      return MaterialPageRoute<void>(settings: settings, builder: builder);
    }

    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => SessionRestoreGate(builder: builder),
    );
  }

  /// Ruta visible en la cima de la pila, sin parametros de query.
  ///
  /// `popUntil` con un predicado que acepta la primera ruta no saca ninguna:
  /// solo recorre la cima para leer su nombre.
  static String? currentRoutePath() {
    String? name;
    navigatorKey.currentState?.popUntil((route) {
      name = route.settings.name;
      return true;
    });

    final current = name;
    return current == null ? null : Uri.parse(current).path;
  }

  /// Indica si la pila actual se puede conservar al restaurar una sesion.
  ///
  /// Es el caso de una recarga de Flutter Web sobre una ruta del Workspace: la
  /// pila se reconstruyo desde la URL y sus rutas esperan en
  /// [SessionRestoreGate]. El splash y el login nunca se conservan.
  static bool canKeepRestoredStack() {
    final path = currentRoutePath();
    return path != null && path != AppRoutes.splash && path != AppRoutes.login;
  }

  static bool _hasAuthenticatedSession() {
    if (!sl.isRegistered<AuthTokenProvider>()) {
      return false;
    }

    return sl<AuthTokenProvider>().hasAccessToken;
  }

  /// Id del detalle: de los argumentos si la ruta se abrio desde la app, o de
  /// la query `id` si se reconstruyo desde la URL (recarga, atras/adelante).
  static String? _readDiscussionId(RouteSettings settings) {
    final args = settings.arguments;
    if (args is DiscussionDetailRouteArgs) {
      return args.discussionId;
    }

    if (args is String) {
      return args;
    }

    return Uri.parse(settings.name ?? '').queryParameters['id']?.trim();
  }

  /// Catalogos de la ruta: los que ya cargo el tablero si quien abre la ruta
  /// los comparte (no se cierran aca), o instancias propias si no.
  static List<BlocProvider> _discussionCatalogProviders(
    DiscussionCatalogBlocs? shared,
  ) {
    if (shared != null) {
      return [
        BlocProvider<WorkModuleBloc>.value(value: shared.workModuleBloc),
        BlocProvider<ComponentBloc>.value(value: shared.componentBloc),
        BlocProvider<TagBloc>.value(value: shared.tagBloc),
      ];
    }

    return [
      BlocProvider<WorkModuleBloc>(create: (_) => sl<WorkModuleBloc>()),
      BlocProvider<ComponentBloc>(create: (_) => sl<ComponentBloc>()),
      BlocProvider<TagBloc>(create: (_) => sl<TagBloc>()),
    ];
  }

  static DiscussionCatalogBlocs? _readDetailCatalogBlocs(Object? args) {
    if (args is DiscussionDetailRouteArgs) {
      return args.catalogBlocs;
    }

    return null;
  }

  static DiscussionBloc? _readBoardDiscussionBloc(Object? args) {
    if (args is DiscussionDetailRouteArgs) {
      return args.discussionBloc;
    }

    return null;
  }

  static DiscussionEditorRouteArgs _readEditorArgs(Object? args) {
    if (args is DiscussionEditorRouteArgs) {
      return args;
    }

    if (args is Discussion) {
      return DiscussionEditorRouteArgs(discussion: args, discussionId: args.id);
    }

    if (args is String) {
      return DiscussionEditorRouteArgs(discussionId: args);
    }

    return const DiscussionEditorRouteArgs();
  }

  static ShareIntentComposeRouteArgs _readShareIntentArgs(Object? args) {
    if (args is ShareIntentComposeRouteArgs) {
      return args;
    }

    return const ShareIntentComposeRouteArgs();
  }
}
