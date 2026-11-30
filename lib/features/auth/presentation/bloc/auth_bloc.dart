import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/network/auth_token_provider.dart';
import '../../../../core/organization/active_organization_resolver.dart';
import '../../../notifications/domain/usecases/revoke_device_token.dart';
import '../../../notifications/domain/usecases/unregister_device.dart';
import '../../../user_context/domain/entities/user_context.dart';
import '../../../user_context/domain/usecases/load_user_context.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/usecases/login_usecase.dart';
import '../../domain/usecases/logout_usecase.dart';
import '../../domain/usecases/record_logout_intent.dart';
import '../../domain/usecases/restore_session_usecase.dart';
import '../../domain/usecases/retry_pending_session_revocations.dart';
import 'auth_event.dart';
import 'auth_state.dart';

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc({
    required LoginUseCase loginUseCase,
    required RestoreSessionUseCase restoreSessionUseCase,
    required LogoutUseCase logoutUseCase,
    required RecordLogoutIntent recordLogoutIntent,
    required RetryPendingSessionRevocations retryPendingSessionRevocations,
    required AuthTokenProvider authTokenProvider,
    required LoadUserContext loadUserContext,
    required ActiveOrganizationResolver activeOrganizationResolver,
    required UnregisterDevice unregisterDevice,
    required RevokeDeviceToken revokeDeviceToken,
  }) : _loginUseCase = loginUseCase,
       _restoreSessionUseCase = restoreSessionUseCase,
       _logoutUseCase = logoutUseCase,
       _recordLogoutIntent = recordLogoutIntent,
       _retryPendingSessionRevocations = retryPendingSessionRevocations,
       _authTokenProvider = authTokenProvider,
       _loadUserContext = loadUserContext,
       _activeOrganizationResolver = activeOrganizationResolver,
       _unregisterDevice = unregisterDevice,
       _revokeDeviceToken = revokeDeviceToken,
       super(const AuthState()) {
    on<AuthBootstrapRequested>(_onBootstrapRequested);
    on<AuthLoginSubmitted>(_onLoginSubmitted);
    on<AuthLogoutRequested>(_onLogoutRequested);
    on<AuthOrganizationSelected>(_onOrganizationSelected);
    on<AuthOrganizationCreated>(_onOrganizationCreated);
    // Cubre tambien `AuthUserContextRetryRequested`, que es un subtipo: se
    // registra solo el evento base para no ejecutar el handler dos veces.
    on<AuthUserContextRefreshRequested>(_onUserContextRefreshRequested);
    on<AuthSessionRequiredDetected>(_onSessionRequiredDetected);
    on<AuthSessionExpiredDetected>(_onSessionExpiredDetected);
    on<AuthSessionEndedElsewhereDetected>(_onSessionEndedElsewhereDetected);

    _sessionSignalsSubscription = _authTokenProvider.sessionSignals.listen((
      signal,
    ) {
      switch (signal.type) {
        case AuthSessionSignalType.sessionRequired:
          add(AuthSessionRequiredDetected(signal.message));
        case AuthSessionSignalType.sessionExpired:
          add(AuthSessionExpiredDetected(signal.message));
        case AuthSessionSignalType.sessionEndedElsewhere:
          add(AuthSessionEndedElsewhereDetected(signal.message));
      }
    });

    add(const AuthBootstrapRequested());
  }

  final LoginUseCase _loginUseCase;
  final RestoreSessionUseCase _restoreSessionUseCase;
  final LogoutUseCase _logoutUseCase;
  final RecordLogoutIntent _recordLogoutIntent;
  final RetryPendingSessionRevocations _retryPendingSessionRevocations;
  final AuthTokenProvider _authTokenProvider;
  final LoadUserContext _loadUserContext;
  final ActiveOrganizationResolver _activeOrganizationResolver;
  final UnregisterDevice _unregisterDevice;
  final RevokeDeviceToken _revokeDeviceToken;
  StreamSubscription<AuthSessionSignal>? _sessionSignalsSubscription;

  /// Tope para el desregistro del dispositivo durante el logout: sin red el
  /// cierre de sesion local no puede quedar esperando al backend.
  static const Duration _deviceUnregisterTimeout = Duration(seconds: 5);

  /// Logout en curso. Mientras dura, las senales de sesion que pueda emitir
  /// el propio desregistro (401 con un JWT ya vencido) no son una expiracion
  /// para el usuario: el logout ya va a dejar la sesion cerrada.
  bool _isLoggingOut = false;

  Future<void> _onBootstrapRequested(
    AuthBootstrapRequested event,
    Emitter<AuthState> emit,
  ) async {
    emit(
      state.copyWith(
        status: AuthStatus.checking,
        errorMessage: '',
        infoMessage: '',
      ),
    );

    final result = await _restoreSessionUseCase();

    // Sesiones cerradas sin conexion en una ejecucion anterior. No bloquea el
    // arranque.
    unawaited(_retryPendingSessionRevocations());

    if (result is Success<AuthSession?>) {
      final session = result.data;
      if (session != null) {
        final resolution = await _resolveUserContext();
        if (resolution.sessionLost) {
          emit(
            await _unauthenticatedState(infoMessage: resolution.errorMessage),
          );
          return;
        }

        emit(
          state.copyWith(
            status: AuthStatus.authenticated,
            session: session,
            userContext: resolution.userContext,
            clearUserContext: resolution.userContext == null,
            activeOrganizationId: resolution.activeOrganizationId,
            errorMessage: '',
            infoMessage: '',
            userContextErrorMessage: resolution.errorMessage,
            isUserContextLoading: false,
          ),
        );
        return;
      }

      emit(await _unauthenticatedState());
      return;
    }

    if (result is FailureResult<AuthSession?>) {
      final failure = result.failure;

      // Sesion del formato anterior (JWT sin expiracion): se pide un login
      // nuevo. La organizacion activa es una preferencia que se vuelve a
      // validar contra `/me/context`, asi que se conserva. El token FCM
      // registrado con ese JWT sigue enviando push del usuario a este
      // dispositivo: se revoca en Firebase, igual que en un logout que no pudo
      // desregistrarlo.
      if (failure is SessionUpgradeRequiredFailure) {
        unawaited(_revokeDeviceTokenBestEffort());
        emit(
          await _unauthenticatedState(
            infoMessage: failure.message,
            preserveOrganizationPreference: true,
          ),
        );
        return;
      }

      // Refresh Token rechazado por el backend: la sesion guardada ya no
      // sirve y sus credenciales ya se borraron.
      if (failure is UnauthorizedFailure) {
        emit(await _unauthenticatedState(infoMessage: failure.message));
        return;
      }

      emit(await _unauthenticatedState(errorMessage: failure.message));
    }
  }

  Future<void> _onLoginSubmitted(
    AuthLoginSubmitted event,
    Emitter<AuthState> emit,
  ) async {
    final email = event.email.trim();
    final password = event.password;

    if (email.isEmpty || password.trim().isEmpty) {
      emit(
        await _unauthenticatedState(
          errorMessage: 'Email y password son obligatorios.',
          preserveOrganizationPreference: true,
        ),
      );
      return;
    }

    emit(
      state.copyWith(
        status: AuthStatus.authenticating,
        errorMessage: '',
        infoMessage: '',
      ),
    );

    final result = await _loginUseCase(email: email, password: password);

    if (result is Success<AuthSession>) {
      // Revocaciones de sesiones anteriores cerradas sin conexion: ahora hay
      // red. No bloquea el login.
      unawaited(_retryPendingSessionRevocations());

      // El contexto se resuelve antes de emitir `authenticated`: la navegacion
      // al workspace ocurre recien cuando ya se analizo `/me/context`.
      final resolution = await _resolveUserContext();
      if (resolution.sessionLost) {
        emit(
          await _unauthenticatedState(errorMessage: resolution.errorMessage),
        );
        return;
      }

      emit(
        state.copyWith(
          status: AuthStatus.authenticated,
          session: result.data,
          userContext: resolution.userContext,
          clearUserContext: resolution.userContext == null,
          activeOrganizationId: resolution.activeOrganizationId,
          errorMessage: '',
          infoMessage: '',
          userContextErrorMessage: resolution.errorMessage,
          isUserContextLoading: false,
        ),
      );
      return;
    }

    if (result is FailureResult<AuthSession>) {
      // Login fallido: el usuario ya estaba sin sesion. La preferencia de
      // organizacion (por ejemplo, la conservada al descartar una sesion del
      // formato anterior) se mantiene; se valida en el proximo login.
      emit(
        await _unauthenticatedState(
          errorMessage: result.failure.message,
          preserveOrganizationPreference: true,
        ),
      );
    }
  }

  /// Cierre de sesion explicito.
  ///
  /// Orden:
  /// 0. registra el logout de forma persistente (revocacion pendiente). Desde
  ///    aca, si la app se cierra antes de terminar, la sesion no se restaura
  ///    al volver a abrirla y la revocacion sigue pendiente;
  /// 1. desregistra el token FCM con la sesion todavia vigente
  ///    (`DELETE /workspace/devices` requiere autenticacion);
  /// 2. cierra la sesion local (credenciales, renovaciones en curso) y la
  ///    organizacion persistida, y revoca la sesion en el backend en segundo
  ///    plano (`POST /auth/logout` con el Refresh Token; si no hay red queda
  ///    pendiente). Esa revocacion tambien borra en el backend los
  ///    dispositivos FCM de la sesion;
  /// 3. emite `unauthenticated`.
  ///
  /// El paso 1 es de mejor esfuerzo y tiene tope de tiempo: si falla (sin red,
  /// timeout, JWT vencido, error del backend) el logout local se completa
  /// igual. Como el token sigue asociado al usuario en el backend, se lo
  /// revoca en Firebase (`deleteToken`, sin JWT): los push siguientes de ese
  /// usuario ya no llegan a este dispositivo y el backend borra el registro
  /// cuando Firebase lo rechace. Sin conexion la revocacion queda pendiente y
  /// NotificationBloc la reintenta (al volver a primer plano, al recibir un
  /// push sin sesion o antes del proximo registro).
  Future<void> _onLogoutRequested(
    AuthLogoutRequested event,
    Emitter<AuthState> emit,
  ) async {
    if (_isLoggingOut) {
      return;
    }

    _isLoggingOut = true;
    try {
      if (state.isAuthenticated) {
        await _recordLogoutIntent();

        final unregistered = await _unregisterDeviceBestEffort();
        if (!unregistered) {
          await _revokeDeviceTokenBestEffort();
        }
      }

      await _logoutUseCase();
      emit(await _unauthenticatedState());
    } finally {
      _isLoggingOut = false;
    }
  }

  /// `true` si el backend ya no asocia el token a este usuario.
  Future<bool> _unregisterDeviceBestEffort() async {
    try {
      final result = await _unregisterDevice().timeout(
        _deviceUnregisterTimeout,
      );
      if (result is FailureResult<void>) {
        if (kDebugMode) {
          debugPrint(
            '[FCM] unregister failed during logout: ${result.failure.message}',
          );
        }
        return false;
      }

      return true;
    } on TimeoutException {
      if (kDebugMode) {
        debugPrint('[FCM] unregister timed out during logout');
      }
      return false;
    }
  }

  Future<void> _revokeDeviceTokenBestEffort() async {
    try {
      final result = await _revokeDeviceToken().timeout(
        _deviceUnregisterTimeout,
      );
      if (kDebugMode) {
        debugPrint(
          result is Success<void>
              ? '[FCM] token revoked after failed unregister'
              : '[FCM] token revocation pending (will retry)',
        );
      }
    } on TimeoutException {
      if (kDebugMode) {
        debugPrint('[FCM] token revocation timed out (will retry)');
      }
    }
  }

  /// Aplica la organizacion elegida por el usuario al contexto multiempresa.
  ///
  /// Es el unico punto que cambia la organizacion activa, tanto en la seleccion
  /// posterior al login como en el cambio desde el Workspace: actualiza
  /// `OrganizationContext` (lo que consume el Workspace), persiste el id y
  /// refleja `activeOrganizationId` en el estado.
  Future<void> _onOrganizationSelected(
    AuthOrganizationSelected event,
    Emitter<AuthState> emit,
  ) async {
    final organizationId = event.organizationId.trim();
    if (!state.isAuthenticated || organizationId.isEmpty) {
      return;
    }

    // Reelegir la organizacion ya activa no es un cambio: no se emite estado
    // para no reiniciar el Workspace sin motivo.
    if (state.activeOrganizationId == organizationId) {
      return;
    }

    // Solo se acepta una organizacion a la que el usuario pertenece segun el
    // ultimo `/me/context`.
    final belongsToUser = state.organizations.any(
      (organization) => organization.id == organizationId,
    );
    if (!belongsToUser) {
      return;
    }

    await _activeOrganizationResolver.select(organizationId);
    emit(state.copyWith(activeOrganizationId: organizationId));
  }

  /// Deja activa la organizacion recien creada en `POST /organizations`.
  ///
  /// No asume la membership ni el rol: la creacion ya la confirmo el backend,
  /// pero la pertenencia y el role (`OWNER`) los devuelve `/me/context`. Por
  /// eso el id solo se guarda como preferencia y la seleccion real la decide
  /// [ActiveOrganizationResolver] con el contexto recien cargado, igual que
  /// cualquier otra organizacion persistida.
  ///
  /// Si la recarga falla no se reintenta la creacion: queda el error de
  /// contexto con su reintento, que solo vuelve a pedir `/me/context`.
  Future<void> _onOrganizationCreated(
    AuthOrganizationCreated event,
    Emitter<AuthState> emit,
  ) async {
    if (!state.isAuthenticated || state.isUserContextLoading) {
      return;
    }

    final organizationId = event.organizationId.trim();
    if (organizationId.isNotEmpty) {
      await _activeOrganizationResolver.prefer(organizationId);
    }

    await _refreshUserContext(emit);
  }

  /// Recarga `GET /me/context` y vuelve a aplicar la regla de organizacion
  /// activa.
  ///
  /// Es el unico punto de recarga del contexto: lo usan el reintento manual
  /// tras un fallo y las acciones que cambian la pertenencia del usuario
  /// (crear organizacion, aceptar invitacion). La guarda de
  /// `isUserContextLoading` evita recargas superpuestas.
  Future<void> _onUserContextRefreshRequested(
    AuthUserContextRefreshRequested event,
    Emitter<AuthState> emit,
  ) async {
    if (!state.isAuthenticated || state.isUserContextLoading) {
      return;
    }

    await _refreshUserContext(emit);
  }

  /// Cuerpo compartido de la recarga de contexto.
  ///
  /// Lo usan el refresh/reintento y la creacion de organizacion: la diferencia
  /// entre ambos es solo la preferencia guardada antes, nunca una segunda
  /// forma de resolver la organizacion activa.
  Future<void> _refreshUserContext(Emitter<AuthState> emit) async {
    emit(
      state.copyWith(isUserContextLoading: true, userContextErrorMessage: ''),
    );

    final resolution = await _resolveUserContext();

    // La sesion pudo caer mientras se recargaba el contexto (401): en ese caso
    // manda el flujo de sesion existente y no se pisa el estado.
    if (!state.isAuthenticated) {
      return;
    }

    emit(
      state.copyWith(
        userContext: resolution.userContext,
        clearUserContext: resolution.userContext == null,
        activeOrganizationId: resolution.activeOrganizationId,
        userContextErrorMessage: resolution.errorMessage,
        isUserContextLoading: false,
      ),
    );
  }

  /// Las credenciales ya las borro el gestor de sesion antes de emitir la
  /// senal: aca solo se sale del estado autenticado.
  Future<void> _onSessionRequiredDetected(
    AuthSessionRequiredDetected event,
    Emitter<AuthState> emit,
  ) async {
    if (_ignoresSessionSignals) {
      return;
    }

    emit(await _unauthenticatedState(infoMessage: event.message));
  }

  Future<void> _onSessionExpiredDetected(
    AuthSessionExpiredDetected event,
    Emitter<AuthState> emit,
  ) async {
    if (_ignoresSessionSignals) {
      return;
    }

    emit(await _unauthenticatedState(infoMessage: event.message));
  }

  /// Otra pestana cerro la sesion o inicio otra: lo persistido (credenciales y
  /// organizacion preferida) es de esa pestana y no se toca.
  Future<void> _onSessionEndedElsewhereDetected(
    AuthSessionEndedElsewhereDetected event,
    Emitter<AuthState> emit,
  ) async {
    if (_ignoresSessionSignals) {
      return;
    }

    emit(
      await _unauthenticatedState(
        infoMessage: event.message,
        preserveOrganizationPreference: true,
      ),
    );
  }

  /// Una senal de sesion solo cierra una sesion ya establecida. Durante un
  /// logout, con la sesion ya cerrada, o mientras el arranque o el login
  /// todavia resuelven la sesion (esos flujos interpretan el error ellos
  /// mismos), una request rezagada no debe emitir estado ni mostrar un aviso.
  bool get _ignoresSessionSignals =>
      _isLoggingOut || state.status != AuthStatus.authenticated;

  /// Estado sin sesion: limpia el contexto multiempresa en memoria y borra la
  /// organizacion persistida.
  ///
  /// El borrado cubre todas las salidas de sesion (logout explicito, sesion
  /// expirada o ausente) para que la eleccion de un usuario nunca alcance la
  /// sesion del siguiente. Con [preserveOrganizationPreference] solo se
  /// limpia la memoria: la preferencia guardada sigue siendo solo eso y se
  /// valida contra `/me/context` en el proximo login.
  Future<AuthState> _unauthenticatedState({
    String errorMessage = '',
    String infoMessage = '',
    bool preserveOrganizationPreference = false,
  }) async {
    if (preserveOrganizationPreference) {
      _activeOrganizationResolver.clearRuntime();
    } else {
      await _activeOrganizationResolver.clear();
    }

    return state.copyWith(
      status: AuthStatus.unauthenticated,
      clearSession: true,
      clearUserContext: true,
      activeOrganizationId: '',
      errorMessage: errorMessage,
      infoMessage: infoMessage,
      userContextErrorMessage: '',
      isUserContextLoading: false,
    );
  }

  /// Carga `/me/context` y delega la regla de organizacion activa en
  /// [ActiveOrganizationResolver]:
  /// - exactamente 1 organizacion: se selecciona automaticamente y se persiste;
  /// - varias: se restaura la persistida si sigue en el contexto, o queda vacio
  ///   para que elija el usuario;
  /// - 0: queda vacio y se borra cualquier organizacion persistida.
  ///
  /// Es el unico punto de resolucion: lo comparten el bootstrap, el login y el
  /// refresh, asi que la regla no se duplica ni se puede desincronizar.
  Future<_UserContextResolution> _resolveUserContext() async {
    // Mientras se recarga el contexto no debe quedar ningun tenant activo. Solo
    // se limpia memoria: la preferencia persistida se decide con el resultado.
    _activeOrganizationResolver.clearRuntime();

    final result = await _loadUserContext();

    if (result is Success<UserContext>) {
      final userContext = result.data;
      final organizationId = await _activeOrganizationResolver
          .resolveForUserContext(userContext);

      return _UserContextResolution(
        userContext: userContext,
        activeOrganizationId: organizationId,
      );
    }

    if (result is FailureResult<UserContext>) {
      final failure = result.failure;

      // La sesion dejo de ser valida mientras se cargaba el contexto (sus
      // credenciales ya se borraron): no hay contexto que reintentar.
      if (failure is UnauthorizedFailure || failure is SessionRequiredFailure) {
        return _UserContextResolution(
          errorMessage: failure.message,
          sessionLost: true,
        );
      }

      // El contexto no se pudo validar: no se restaura ni se borra la
      // organizacion persistida, queda intacta para el proximo intento valido.
      return _UserContextResolution(errorMessage: failure.message);
    }

    return const _UserContextResolution();
  }

  @override
  Future<void> close() async {
    await _sessionSignalsSubscription?.cancel();
    return super.close();
  }
}

/// Resultado interno de resolver `/me/context` tras autenticar.
class _UserContextResolution {
  const _UserContextResolution({
    this.userContext,
    this.activeOrganizationId = '',
    this.errorMessage = '',
    this.sessionLost = false,
  });

  final UserContext? userContext;

  /// `/me/context` respondio que la sesion ya no es valida.
  final bool sessionLost;

  /// Organizacion aplicada a `OrganizationContext`, o vacio si quedo sin
  /// resolver (0 organizaciones, varias organizaciones o error de carga).
  final String activeOrganizationId;
  final String errorMessage;
}
