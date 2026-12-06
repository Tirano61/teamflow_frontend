import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/network/auth_token_provider.dart';
import '../../../../core/organization/active_organization_resolver.dart';
import '../../../memberships/domain/entities/membership_role.dart';
import '../../../notifications/domain/usecases/revoke_device_token.dart';
import '../../../notifications/domain/usecases/unregister_device.dart';
import '../../../user_context/domain/entities/user_context.dart';
import '../../../user_context/domain/entities/user_context_change.dart';
import '../../../user_context/domain/entities/user_organization.dart';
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
    on<AuthUserContextSyncRequested>(_onUserContextSyncRequested);
    on<AuthOrganizationRenamed>(_onOrganizationRenamed);
    on<AuthPendingInvitationRejected>(_onPendingInvitationRejected);
    on<AuthSessionRequiredDetected>(_onSessionRequiredDetected);
    on<AuthSessionExpiredDetected>(_onSessionExpiredDetected);
    on<AuthSessionEndedElsewhereDetected>(_onSessionEndedElsewhereDetected);
    on<AuthPasswordChangedDetected>(_onPasswordChangedDetected);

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
        case AuthSessionSignalType.passwordChanged:
          add(AuthPasswordChangedDetected(signal.message));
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

  /// Cambia cada vez que la sesion deja de ser la misma (logout, sesion
  /// vencida o cerrada en otra pestana). Una carga de `/me/context` iniciada
  /// con otra generacion es de una sesion anterior (o de otra cuenta) y se
  /// descarta sin tocar el estado ni la organizacion activa.
  int _sessionGeneration = 0;

  /// Numero de la ultima carga de `/me/context` iniciada. Solo se aplica la
  /// respuesta de la ultima: una respuesta vieja nunca pisa a una mas nueva.
  int _contextRequestSequence = 0;

  /// Ultima actividad de carga de `/me/context` (de cualquier tipo): su
  /// inicio y, al llegar la respuesta, su fin. Limita las actualizaciones en
  /// segundo plano; contar el fin evita repetir la carga cuando la anterior
  /// tardo (por ejemplo, el selector que se abre despues de un login lento).
  DateTime? _lastContextRequestAt;

  /// Cola de las secciones que modifican la organizacion activa
  /// (`OrganizationContext` + preferencia persistida + estado). Los handlers
  /// de AuthBloc corren en paralelo: sin esta cola, una seleccion de
  /// organizacion y la aplicacion de un contexto podrian intercalarse entre
  /// sus `await` y dejar el runtime y el estado apuntando a organizaciones
  /// distintas. Las secciones son cortas (memoria y almacenamiento local),
  /// nunca incluyen requests al backend y no se anidan.
  Future<void> _organizationMutationTail = Future<void>.value();

  /// Hay que volver a pedir `/me/context` cuando termine la carga en curso.
  ///
  /// Lo marca una accion del usuario (renombrar, rechazar, un fallo al
  /// responder una invitacion) que termino mientras otra carga estaba en
  /// vuelo: esa carga pudo salir antes de la accion y no reflejarla. Es una
  /// sola marca, no una cola: varias acciones seguidas piden una sola carga.
  bool _isFollowUpSyncQueued = false;

  /// Numero de la ultima carga de `/me/context` iniciada cuando se aplico en
  /// memoria un cambio confirmado por el backend (renombrado, rechazo). Una
  /// actualizacion en segundo plano con numero menor o igual pudo leer el
  /// contexto antes del cambio: no se aplica para no volver a mostrar el dato
  /// viejo, y la actualizacion de seguimiento trae el dato real.
  int _locallyAppliedChangeSequence = 0;

  /// Minimo entre actualizaciones disparadas al volver a primer plano: en
  /// Android las notificaciones, los dialogos del sistema o alternar apps
  /// generan varios regresos seguidos, y en Web cada cambio de pestana.
  static const Duration _resumeSyncInterval = Duration(seconds: 30);

  /// Minimo entre una carga y la actualizacion por abrir el selector: el
  /// selector posterior al login aparece justo despues de cargar el contexto
  /// y no necesita pedirlo otra vez.
  static const Duration _selectorSyncInterval = Duration(seconds: 5);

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
        // La sesion cambio mientras se cargaba el contexto: el flujo que la
        // cambio ya emitio su estado.
        if (resolution.isStale) {
          return;
        }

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
      if (resolution.isStale) {
        return;
      }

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
    // Desde aca cualquier `/me/context` en curso es de la sesion que se cierra.
    _sessionGeneration++;
    try {
      if (state.isAuthenticated) {
        await _recordLogoutIntent();

        final unregistered = await _unregisterDeviceBestEffort();
        if (!unregistered) {
          await _revokeDeviceTokenBestEffort();
        }
      }

      await _logoutUseCase();
      emit(await _unauthenticatedState(infoMessage: event.infoMessage));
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

    await _runOrganizationMutation(() async {
      // Se vuelve a comprobar dentro de la cola: un contexto aplicado mientras
      // tanto pudo cambiar la organizacion activa o la lista.
      if (!state.isAuthenticated ||
          state.activeOrganizationId == organizationId) {
        return;
      }

      // Solo se acepta una organizacion a la que el usuario pertenece segun
      // el ultimo `/me/context`.
      final belongsToUser = state.organizations.any(
        (organization) => organization.id == organizationId,
      );
      if (!belongsToUser) {
        return;
      }

      await _activeOrganizationResolver.select(organizationId);
      emit(state.copyWith(activeOrganizationId: organizationId));
    });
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

    final generation = _sessionGeneration;
    final resolution = await _resolveUserContext();

    // La sesion pudo caer mientras se recargaba el contexto (401, logout,
    // cambio de cuenta): en ese caso manda el flujo de sesion existente, que
    // ya reinicio el estado, y no se pisa nada.
    if (generation != _sessionGeneration || !state.isAuthenticated) {
      return;
    }

    // Superada por una carga posterior de la misma sesion: esa carga aplica
    // su resultado; aca solo se libera la marca de recarga.
    if (resolution.isStale) {
      emit(state.copyWith(isUserContextLoading: false));
      return;
    }

    emit(
      state.copyWith(
        userContext: resolution.userContext,
        clearUserContext: resolution.userContext == null,
        activeOrganizationId: resolution.activeOrganizationId,
        userContextErrorMessage: resolution.errorMessage,
        isUserContextLoading: false,
        // Una recarga correcta tambien resuelve un fallo anterior de la
        // actualizacion en segundo plano.
        userContextSyncErrorMessage: resolution.userContext == null ? null : '',
      ),
    );
  }

  /// Actualizacion de `/me/context` en segundo plano.
  ///
  /// - No limpia la organizacion activa mientras espera: el Workspace sigue
  ///   funcionando y las requests tenant en curso no se interrumpen.
  /// - Si falla (red, 5xx, timeout) conserva el contexto anterior, que sigue
  ///   siendo valido, y solo deja el error en
  ///   `userContextSyncErrorMessage`. Un 401 lo resuelve el flujo de sesion
  ///   (renovacion o cierre); nunca se cierra la sesion por un error de red.
  /// - Si la organizacion activa sigue en el contexto nuevo no se toca; si
  ///   desaparecio, se aplica la regla de seleccion de siempre
  ///   ([ActiveOrganizationResolver.resolveForUserContext]) y el listener
  ///   central de la app reinicia la navegacion.
  /// - No se superpone con otra carga: si hay una recarga o una actualizacion
  ///   en curso, esta se descarta (la que esta en curso ya trae datos
  ///   nuevos).
  Future<void> _onUserContextSyncRequested(
    AuthUserContextSyncRequested event,
    Emitter<AuthState> emit,
  ) async {
    if (!state.isAuthenticated || _isLoggingOut) {
      return;
    }

    if (state.isUserContextBusy) {
      // La carga en curso pudo empezar antes de la accion: en vez de
      // descartar el pedido, se repite una vez al terminar (ver `onChange`).
      if (event.trigger == UserContextSyncTrigger.actionResult) {
        _isFollowUpSyncQueued = true;
      }
      return;
    }

    if (!_isSyncDue(event.trigger)) {
      return;
    }

    emit(
      state.copyWith(
        isUserContextSyncing: true,
        userContextSyncErrorMessage: '',
      ),
    );

    final load = await _requestUserContext();

    // Logout, sesion vencida o cambio de cuenta mientras tanto: el estado ya
    // lo reinicio ese flujo (incluido `isUserContextSyncing`).
    if (load.generation != _sessionGeneration || !state.isAuthenticated) {
      return;
    }

    // Una recarga posterior (por ejemplo, despues de aceptar una invitacion)
    // trae datos mas nuevos, o la carga salio antes de un cambio ya aplicado
    // en memoria (renombrado, rechazo): esta respuesta se descarta.
    if (load.sequence != _contextRequestSequence ||
        _predatesLocalChange(load)) {
      emit(state.copyWith(isUserContextSyncing: false));
      return;
    }

    final result = load.result;
    if (result is FailureResult<UserContext>) {
      final failure = result.failure;
      final sessionLost =
          failure is UnauthorizedFailure || failure is SessionRequiredFailure;
      emit(
        state.copyWith(
          isUserContextSyncing: false,
          // La perdida de sesion la informa su propio flujo (senal de sesion).
          userContextSyncErrorMessage: sessionLost
              ? ''
              : _syncFailureMessage(failure),
        ),
      );
      return;
    }

    if (result is! Success<UserContext>) {
      emit(state.copyWith(isUserContextSyncing: false));
      return;
    }

    final userContext = result.data;

    // Defensa adicional contra respuestas de otra cuenta: el contexto debe
    // ser del usuario de la sesion actual.
    final sessionUserId = state.session?.user.id.trim() ?? '';
    if (sessionUserId.isNotEmpty &&
        userContext.user.id.trim() != sessionUserId) {
      emit(state.copyWith(isUserContextSyncing: false));
      return;
    }

    await _runOrganizationMutation(() async {
      if (load.generation != _sessionGeneration || !state.isAuthenticated) {
        return;
      }

      if (load.sequence != _contextRequestSequence ||
          _predatesLocalChange(load)) {
        emit(state.copyWith(isUserContextSyncing: false));
        return;
      }

      final previous = state;
      final keptOrganizationId = _activeOrganizationResolver.keepIfStillValid(
        previous.activeOrganizationId,
        userContext,
      );
      final activeOrganizationId =
          keptOrganizationId ??
          await _activeOrganizationResolver.resolveForUserContext(userContext);

      // `resolveForUserContext` espera el almacenamiento local: la sesion
      // pudo cerrarse en ese lapso (su borrado espera en la cola y queda
      // como ultima palabra).
      if (load.generation != _sessionGeneration || !state.isAuthenticated) {
        return;
      }

      final change = UserContextChange.between(
        previousContext: previous.userContext,
        previousActiveOrganizationId: previous.activeOrganizationId,
        currentContext: userContext,
        currentActiveOrganizationId: activeOrganizationId,
      );
      final notice = _noticeFor(change);

      emit(
        state.copyWith(
          userContext: userContext,
          activeOrganizationId: activeOrganizationId,
          isUserContextSyncing: false,
          userContextSyncErrorMessage: '',
          userContextErrorMessage: '',
          userContextNotice: notice.isEmpty ? null : notice,
          userContextNoticeVersion: notice.isEmpty
              ? null
              : state.userContextNoticeVersion + 1,
          workspaceResetVersion: change.permissionsReduced
              ? state.workspaceResetVersion + 1
              : null,
        ),
      );
    });
  }

  /// Aplica en memoria un renombrado confirmado por el backend.
  ///
  /// - Solo si el evento es de la sesion actual: una respuesta tardia de una
  ///   sesion anterior (o de otra cuenta) no toca nada.
  /// - Busca la organizacion por el `id` de la respuesta: si ya no esta en el
  ///   contexto (suspendida, abandonada, eliminada) no se agrega.
  /// - No cambia `activeOrganizationId` ni `workspaceResetVersion`: el
  ///   Workspace y sus blocs siguen en pantalla con el nombre nuevo.
  /// - Despues pide `/me/context` para confirmar (y corregir si hiciera
  ///   falta) con los datos del backend.
  Future<void> _onOrganizationRenamed(
    AuthOrganizationRenamed event,
    Emitter<AuthState> emit,
  ) async {
    if (!_isCurrentSession(event.sessionId)) {
      return;
    }

    await _runOrganizationMutation(() async {
      if (!_isCurrentSession(event.sessionId)) {
        return;
      }

      final updated = state.userContext?.withOrganizationRenamed(
        event.organizationId,
        event.name,
      );
      if (updated == null) {
        return;
      }

      _locallyAppliedChangeSequence = _contextRequestSequence;
      emit(state.copyWith(userContext: updated));
    });

    _requestFollowUpSync();
  }

  /// Aplica en memoria un rechazo de invitacion confirmado por el backend.
  ///
  /// Quita la invitacion de las pendientes (lista y contador). No agrega
  /// organizaciones ni toca la organizacion activa. Mismas garantias de sesion
  /// y misma confirmacion posterior que [_onOrganizationRenamed].
  Future<void> _onPendingInvitationRejected(
    AuthPendingInvitationRejected event,
    Emitter<AuthState> emit,
  ) async {
    if (!_isCurrentSession(event.sessionId)) {
      return;
    }

    await _runOrganizationMutation(() async {
      if (!_isCurrentSession(event.sessionId)) {
        return;
      }

      final updated = state.userContext?.withoutPendingInvitation(
        event.invitationId,
      );
      if (updated == null) {
        return;
      }

      _locallyAppliedChangeSequence = _contextRequestSequence;
      emit(state.copyWith(userContext: updated));
    });

    _requestFollowUpSync();
  }

  /// [sessionId] es el de la sesion autenticada actual y no hay un logout en
  /// curso.
  bool _isCurrentSession(String sessionId) {
    final id = sessionId.trim();
    return id.isNotEmpty &&
        !_isLoggingOut &&
        state.isAuthenticated &&
        state.session?.sessionId == id;
  }

  /// Pide `/me/context` despues de una accion del usuario. Si ya hay una
  /// carga en curso, se repite una vez al terminar (ver [onChange]).
  void _requestFollowUpSync() {
    if (!state.isAuthenticated || _isLoggingOut) {
      return;
    }

    add(
      const AuthUserContextSyncRequested(UserContextSyncTrigger.actionResult),
    );
  }

  /// La carga empezo antes de un cambio ya aplicado en memoria.
  bool _predatesLocalChange(_UserContextLoad load) =>
      load.sequence <= _locallyAppliedChangeSequence;

  /// Lanza la actualizacion encolada cuando termina la carga de
  /// `/me/context` que estaba en curso (cualquiera sea su resultado).
  @override
  void onChange(Change<AuthState> change) {
    super.onChange(change);

    final loadFinished =
        change.currentState.isUserContextBusy &&
        !change.nextState.isUserContextBusy;
    if (!_isFollowUpSyncQueued || !loadFinished) {
      return;
    }

    _isFollowUpSyncQueued = false;
    if (change.nextState.isAuthenticated && !_isLoggingOut) {
      add(
        const AuthUserContextSyncRequested(UserContextSyncTrigger.actionResult),
      );
    }
  }

  /// Limita las actualizaciones en segundo plano segun su motivo. Cuenta
  /// cualquier carga anterior de `/me/context` (arranque, login, recarga o
  /// actualizacion), haya terminado bien o no.
  bool _isSyncDue(UserContextSyncTrigger trigger) {
    final Duration minimumInterval;
    switch (trigger) {
      case UserContextSyncTrigger.manual:
      case UserContextSyncTrigger.actionResult:
        return true;
      case UserContextSyncTrigger.appResumed:
        minimumInterval = _resumeSyncInterval;
      case UserContextSyncTrigger.selectorOpened:
        minimumInterval = _selectorSyncInterval;
    }

    final last = _lastContextRequestAt;
    return last == null || DateTime.now().difference(last) >= minimumInterval;
  }

  /// Mensaje breve para el aviso de actualizacion fallida.
  ///
  /// El detalle tecnico del cliente HTTP (URL, CORS, `Failed to fetch`) no
  /// sirve al usuario: queda solo en el log de depuracion. Los mensajes del
  /// resto de la app no cambian (no se toca el mapeo global de errores).
  String _syncFailureMessage(Failure failure) {
    if (kDebugMode) {
      // Los mensajes de `Failure` no incluyen credenciales.
      debugPrint(
        '[CONTEXT] sync failed: ${failure.runtimeType}: ${failure.message}',
      );
    }

    if (failure is NetworkFailure) {
      return 'No hay conexion con el servidor. '
          'Revisa tu conexion e intentalo de nuevo.';
    }

    if (failure is ServerFailure) {
      if (failure.statusCode == 429) {
        return 'Demasiados intentos. Espera unos instantes y vuelve a '
            'intentarlo.';
      }

      if (failure.statusCode >= 500) {
        return 'El servidor no esta disponible en este momento. '
            'Intentalo de nuevo en unos instantes.';
      }
    }

    return 'No se pudo completar la actualizacion. Intentalo de nuevo.';
  }

  /// Texto del aviso para un cambio detectado en segundo plano. Vacio si no
  /// hay nada que avisar.
  String _noticeFor(UserContextChange change) {
    final lost = change.lostOrganization;
    if (lost != null) {
      final lostLabel = _organizationLabel(lost, 'la organizacion activa');
      final replacement = change.replacementOrganization;
      if (replacement == null) {
        return 'Ya no tienes acceso a $lostLabel.';
      }

      final replacementLabel = _organizationLabel(
        replacement,
        'otra organizacion',
      );
      return 'Ya no tienes acceso a $lostLabel. '
          'Ahora trabajas en $replacementLabel.';
    }

    final organization = change.roleChangedOrganization;
    if (organization != null) {
      final roleLabel =
          MembershipRole.fromApiValue(organization.role)?.label ??
          organization.role.trim();
      final label = _organizationLabel(organization, 'la organizacion');
      return 'Tu rol en $label ahora es $roleLabel.';
    }

    return '';
  }

  static String _organizationLabel(
    UserOrganization organization,
    String fallback,
  ) {
    final name = organization.displayName;
    return name.isEmpty ? fallback : '"$name"';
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

  /// Cambio de contrasena confirmado por el backend desde esta sesion.
  ///
  /// Igual que una sesion vencida: el gestor de sesion ya borro las
  /// credenciales de esta sesion (sin revocacion pendiente) y aca se limpia
  /// el contexto del usuario y la organizacion activa, tambien la persistida,
  /// como en un logout. Al salir de `authenticated`, NotificationBloc descarta
  /// su estado del usuario; los dispositivos FCM de las sesiones revocadas ya
  /// los borro el backend en la misma transaccion. Cualquier `/me/context` en
  /// curso queda descartado por la generacion.
  Future<void> _onPasswordChangedDetected(
    AuthPasswordChangedDetected event,
    Emitter<AuthState> emit,
  ) async {
    if (_ignoresSessionSignals) {
      return;
    }

    emit(await _unauthenticatedState(infoMessage: event.message));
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
    // Toda carga de `/me/context` en curso queda descartada: era de esta
    // sesion y no puede restaurar su contexto despues de cerrarla. Tampoco
    // queda pendiente ninguna actualizacion pedida por esta sesion.
    _sessionGeneration++;
    _isFollowUpSyncQueued = false;

    // En la cola: si se estaba aplicando un contexto, termina antes y este
    // borrado queda como ultima palabra.
    await _runOrganizationMutation(() async {
      if (preserveOrganizationPreference) {
        _activeOrganizationResolver.clearRuntime();
      } else {
        await _activeOrganizationResolver.clear();
      }
    });

    return state.copyWith(
      status: AuthStatus.unauthenticated,
      clearSession: true,
      clearUserContext: true,
      activeOrganizationId: '',
      errorMessage: errorMessage,
      infoMessage: infoMessage,
      userContextErrorMessage: '',
      isUserContextLoading: false,
      isUserContextSyncing: false,
      userContextSyncErrorMessage: '',
      userContextNotice: '',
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

    final load = await _requestUserContext();

    // Respuesta de una sesion anterior o superada por una carga posterior:
    // no se aplica ni toca la organizacion activa ni la preferencia guardada.
    if (!_isCurrentLoad(load)) {
      return const _UserContextResolution(isStale: true);
    }

    final result = load.result;

    if (result is Success<UserContext>) {
      final userContext = result.data;
      return _runOrganizationMutation(() async {
        if (!_isCurrentLoad(load)) {
          return const _UserContextResolution(isStale: true);
        }

        final organizationId = await _activeOrganizationResolver
            .resolveForUserContext(userContext);

        // La sesion pudo cerrarse mientras se esperaba el almacenamiento
        // local: su borrado espera en la cola y queda como ultima palabra.
        if (!_isCurrentLoad(load)) {
          return const _UserContextResolution(isStale: true);
        }

        return _UserContextResolution(
          userContext: userContext,
          activeOrganizationId: organizationId,
        );
      });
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

  /// Pide `/me/context` registrando su numero de carga, la sesion en la que
  /// empezo y el momento en que termino. La renovacion del Access Token (si hace falta) la resuelve el
  /// cliente HTTP de forma compartida, sin cargas duplicadas.
  Future<_UserContextLoad> _requestUserContext() async {
    final sequence = ++_contextRequestSequence;
    final generation = _sessionGeneration;
    _lastContextRequestAt = DateTime.now();

    final result = await _loadUserContext();
    _lastContextRequestAt = DateTime.now();

    return _UserContextLoad(
      sequence: sequence,
      generation: generation,
      result: result,
    );
  }

  /// La carga es de la sesion actual y es la ultima iniciada.
  bool _isCurrentLoad(_UserContextLoad load) =>
      load.generation == _sessionGeneration &&
      load.sequence == _contextRequestSequence;

  /// Ejecuta [action] despues de las secciones de organizacion anteriores.
  Future<T> _runOrganizationMutation<T>(Future<T> Function() action) {
    final previous = _organizationMutationTail;
    final done = Completer<void>();
    _organizationMutationTail = done.future;

    return previous.then((_) => action()).whenComplete(done.complete);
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
    this.isStale = false,
  });

  final UserContext? userContext;

  /// `/me/context` respondio que la sesion ya no es valida.
  final bool sessionLost;

  /// Organizacion aplicada a `OrganizationContext`, o vacio si quedo sin
  /// resolver (0 organizaciones, varias organizaciones o error de carga).
  final String activeOrganizationId;
  final String errorMessage;

  /// La respuesta llego tarde (otra sesion u otra carga posterior) y no se
  /// aplico: quien llamo no debe emitir nada.
  final bool isStale;
}

/// Una carga de `/me/context` con los datos para saber si sigue vigente.
class _UserContextLoad {
  const _UserContextLoad({
    required this.sequence,
    required this.generation,
    required this.result,
  });

  final int sequence;
  final int generation;
  final Result<UserContext> result;
}
