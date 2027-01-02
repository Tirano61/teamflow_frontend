import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';

import '../../features/work_modules/data/datasources/work_module_remote_data_source.dart';
import '../../features/work_modules/data/repositories/work_module_repository_impl.dart';
import '../../features/work_modules/domain/repositories/work_module_repository.dart';
import '../../features/work_modules/domain/usecases/create_work_module.dart';
import '../../features/work_modules/domain/usecases/get_work_module_components.dart';
import '../../features/work_modules/domain/usecases/get_work_module.dart';
import '../../features/work_modules/domain/usecases/get_work_modules.dart';
import '../../features/work_modules/domain/usecases/associate_component_to_work_module.dart';
import '../../features/work_modules/domain/usecases/remove_component_from_work_module.dart';
import '../../features/work_modules/domain/usecases/set_work_module_active.dart';
import '../../features/work_modules/domain/usecases/update_work_module.dart';
import '../../features/work_modules/presentation/bloc/work_module_bloc.dart';
import '../../features/auth/data/datasources/auth_local_data_source.dart';
import '../../features/auth/data/datasources/auth_remote_data_source.dart';
import '../../features/auth/data/datasources/password_recovery_remote_data_source.dart';
import '../../features/auth/data/repositories/auth_repository_impl.dart';
import '../../features/auth/data/repositories/password_recovery_repository_impl.dart';
import '../../features/auth/domain/repositories/auth_repository.dart';
import '../../features/auth/domain/repositories/password_recovery_repository.dart';
import '../../features/auth/domain/usecases/login_usecase.dart';
import '../../features/auth/domain/usecases/logout_usecase.dart';
import '../../features/auth/domain/usecases/register_usecase.dart';
import '../../features/auth/domain/usecases/request_password_recovery.dart';
import '../../features/auth/domain/usecases/reset_password_with_code.dart';
import '../../features/auth/domain/usecases/restore_session_usecase.dart';
import '../../features/auth/domain/usecases/retry_pending_session_revocations.dart';
import '../../features/auth/domain/usecases/record_logout_intent.dart';
import '../../features/auth/data/session/auth_session_manager.dart';
import '../../features/auth/data/session/session_revocation_queue.dart';
import '../../features/auth/presentation/bloc/auth_bloc.dart';
import '../../features/auth/presentation/bloc/password_recovery_bloc.dart';
import '../../features/auth/presentation/bloc/registration_bloc.dart';
import '../../features/discussions/data/datasources/discussion_remote_data_source.dart';
import '../../features/discussions/data/repositories/discussion_repository_impl.dart';
import '../../features/discussions/domain/repositories/discussion_repository.dart';
import '../../features/discussions/domain/usecases/add_discussion_assignments.dart';
import '../../features/discussions/domain/usecases/create_discussion.dart';
import '../../features/discussions/domain/usecases/get_assignable_developers.dart';
import '../../features/discussions/domain/usecases/get_discussion.dart';
import '../../features/discussions/domain/usecases/get_discussions.dart';
import '../../features/discussions/domain/usecases/mark_discussion_as_read.dart';
import '../../features/discussions/domain/usecases/remove_discussion_assignment.dart';
import '../../features/discussions/domain/usecases/replace_discussion_assignments.dart';
import '../../features/discussions/domain/usecases/update_discussion.dart';
import '../../features/discussions/domain/usecases/update_discussion_status.dart';
import '../../features/discussions/presentation/bloc/discussion_bloc.dart';
import '../../features/discussion_messages/data/datasources/discussion_message_remote_data_source.dart';
import '../../features/discussion_messages/data/repositories/discussion_message_repository_impl.dart';
import '../../features/discussion_messages/data/repositories/in_memory_pending_message_send_store.dart';
import '../../features/discussion_messages/domain/repositories/discussion_message_repository.dart';
import '../../features/discussion_messages/domain/repositories/pending_message_send_store.dart';
import '../../features/discussion_messages/domain/usecases/create_discussion_message.dart';
import '../../features/discussion_messages/domain/usecases/delete_discussion_message.dart';
import '../../features/discussion_messages/domain/usecases/get_discussion_messages.dart';
import '../../features/discussion_messages/domain/usecases/send_discussion_message.dart';
import '../../features/discussion_messages/domain/usecases/upload_discussion_message_attachment.dart';
import '../../features/discussion_messages/domain/usecases/update_discussion_message.dart';
import '../../features/discussion_messages/presentation/bloc/discussion_message_bloc.dart';
import '../../features/profile/data/datasources/profile_remote_data_source.dart';
import '../../features/profile/data/datasources/sessions_remote_data_source.dart';
import '../../features/profile/data/repositories/profile_repository_impl.dart';
import '../../features/profile/data/repositories/sessions_repository_impl.dart';
import '../../features/profile/domain/repositories/profile_repository.dart';
import '../../features/profile/domain/repositories/sessions_repository.dart';
import '../../features/profile/domain/usecases/change_own_password.dart';
import '../../features/profile/domain/usecases/check_session_after_password_change.dart';
import '../../features/profile/domain/usecases/get_active_sessions.dart';
import '../../features/profile/domain/usecases/get_own_profile.dart';
import '../../features/profile/domain/usecases/revoke_other_session.dart';
import '../../features/profile/domain/usecases/update_own_full_name.dart';
import '../../features/profile/presentation/bloc/active_sessions_bloc.dart';
import '../../features/profile/presentation/bloc/password_change_bloc.dart';
import '../../features/profile/presentation/bloc/profile_bloc.dart';
import '../../features/components/data/datasources/component_remote_data_source.dart';
import '../../features/components/data/repositories/component_repository_impl.dart';
import '../../features/components/domain/repositories/component_repository.dart';
import '../../features/components/domain/usecases/create_component.dart';
import '../../features/components/domain/usecases/get_component_work_modules.dart';
import '../../features/components/domain/usecases/get_component.dart';
import '../../features/components/domain/usecases/get_components.dart';
import '../../features/components/domain/usecases/set_component_active.dart';
import '../../features/components/domain/usecases/update_component.dart';
import '../../features/components/presentation/bloc/component_bloc.dart';
import '../../features/memberships/data/datasources/membership_remote_data_source.dart';
import '../../features/memberships/data/repositories/membership_repository_impl.dart';
import '../../features/memberships/domain/repositories/membership_repository.dart';
import '../../features/memberships/domain/usecases/change_member_role.dart';
import '../../features/memberships/domain/usecases/get_organization_members.dart';
import '../../features/memberships/domain/usecases/get_organization_members_for_management.dart';
import '../../features/memberships/domain/usecases/leave_organization.dart';
import '../../features/memberships/domain/usecases/reactivate_member.dart';
import '../../features/memberships/domain/usecases/suspend_member.dart';
import '../../features/memberships/presentation/bloc/membership_bloc.dart';
import '../../features/organizations/data/datasources/organization_remote_data_source.dart';
import '../../features/organizations/data/repositories/organization_repository_impl.dart';
import '../../features/organizations/domain/repositories/organization_repository.dart';
import '../../features/organizations/domain/usecases/create_organization.dart';
import '../../features/organizations/domain/usecases/delete_organization.dart';
import '../../features/organizations/domain/usecases/rename_organization.dart';
import '../../features/organizations/domain/usecases/request_organization_deletion_code.dart';
import '../../features/organizations/domain/usecases/verify_organization_deletion_code.dart';
import '../../features/organizations/presentation/bloc/organization_bloc.dart';
import '../../features/organizations/presentation/bloc/organization_deletion_bloc.dart';
import '../../features/organizations/presentation/bloc/organization_rename_bloc.dart';
import '../../features/organization_invitations/data/datasources/organization_invitation_remote_data_source.dart';
import '../../features/organization_invitations/data/repositories/organization_invitation_repository_impl.dart';
import '../../features/organization_invitations/domain/repositories/organization_invitation_repository.dart';
import '../../features/organization_invitations/domain/usecases/accept_organization_invitation.dart';
import '../../features/organization_invitations/domain/usecases/cancel_organization_invitation.dart';
import '../../features/organization_invitations/domain/usecases/create_organization_invitation.dart';
import '../../features/organization_invitations/domain/usecases/get_organization_invitations.dart';
import '../../features/organization_invitations/domain/usecases/reject_organization_invitation.dart';
import '../../features/organization_invitations/presentation/bloc/organization_invitation_bloc.dart';
import '../../features/users/data/datasources/user_remote_data_source.dart';
import '../../features/users/data/repositories/user_repository_impl.dart';
import '../../features/users/domain/repositories/user_repository.dart';
import '../../features/users/domain/usecases/search_users.dart';
import '../../features/notifications/data/datasources/firebase_messaging_data_source.dart';
import '../../features/notifications/data/datasources/notification_device_remote_data_source.dart';
import '../../features/notifications/data/datasources/notification_local_data_source.dart';
import '../../features/notifications/data/repositories/notification_device_repository_impl.dart';
import '../../features/notifications/domain/repositories/notification_device_repository.dart';
import '../../features/notifications/domain/usecases/reconcile_device_token.dart';
import '../../features/notifications/domain/usecases/register_device.dart';
import '../../features/notifications/domain/usecases/revoke_device_token.dart';
import '../../features/notifications/domain/usecases/unregister_device.dart';
import '../../features/notifications/presentation/bloc/notification_bloc.dart';
import '../../features/share_intent/data/datasources/share_intent_data_source.dart';
import '../../features/share_intent/presentation/bloc/share_intent_bloc.dart';
import '../../features/tags/data/datasources/tag_remote_data_source.dart';
import '../../features/tags/data/repositories/tag_repository_impl.dart';
import '../../features/tags/domain/repositories/tag_repository.dart';
import '../../features/tags/domain/usecases/create_tag.dart';
import '../../features/tags/domain/usecases/get_tags.dart';
import '../../features/tags/domain/usecases/set_tag_active.dart';
import '../../features/tags/domain/usecases/update_tag.dart';
import '../../features/tags/presentation/bloc/tag_bloc.dart';
import '../../features/user_context/data/datasources/user_context_remote_data_source.dart';
import '../../features/user_context/data/repositories/user_context_repository_impl.dart';
import '../../features/user_context/domain/repositories/user_context_repository.dart';
import '../../features/user_context/domain/usecases/load_user_context.dart';
import '../network/auth_token_provider.dart';
import '../network/http_rest_client.dart';
import '../organization/active_organization_resolver.dart';
import '../organization/active_organization_storage.dart';
import '../organization/organization_context.dart';
import '../network/http_client_factory.dart';
import '../network/network_config.dart';
import '../network/rest_client.dart';
import '../storage/credential_storage.dart';
import '../storage/temporary_copies.dart';

final GetIt sl = GetIt.instance;

Future<void> configureDependencies() async {
  if (!sl.isRegistered<NetworkConfig>()) {
    sl.registerLazySingleton<NetworkConfig>(NetworkConfig.fromEnvironment);
  }

  if (!sl.isRegistered<OrganizationContext>()) {
    sl.registerLazySingleton<OrganizationContext>(OrganizationContext.new);
  }

  if (!sl.isRegistered<http.Client>()) {
    sl.registerLazySingleton<http.Client>(createApiHttpClient);
  }

  if (!sl.isRegistered<SharedPreferences>()) {
    final preferences = await SharedPreferences.getInstance();
    sl.registerLazySingleton<SharedPreferences>(() => preferences);
  }

  // Persistencia de la organizacion activa: guarda solo el `organizationId` y
  // se valida contra `/me/context` antes de reutilizarlo.
  if (!sl.isRegistered<ActiveOrganizationStorage>()) {
    sl.registerLazySingleton<ActiveOrganizationStorage>(
      () => SharedPreferencesActiveOrganizationStorage(
        sharedPreferences: sl<SharedPreferences>(),
      ),
    );
  }

  if (!sl.isRegistered<ActiveOrganizationResolver>()) {
    sl.registerLazySingleton<ActiveOrganizationResolver>(
      () => ActiveOrganizationResolver(
        organizationContext: sl<OrganizationContext>(),
        storage: sl<ActiveOrganizationStorage>(),
      ),
    );
  }

  // Credenciales: almacenamiento seguro en Android / iOS, `localStorage` en
  // Web (ver CredentialStorage).
  if (!sl.isRegistered<CredentialStorage>()) {
    sl.registerLazySingleton<CredentialStorage>(
      createPlatformCredentialStorage,
    );
  }

  if (!sl.isRegistered<TemporaryCopies>()) {
    sl.registerLazySingleton<TemporaryCopies>(createPlatformTemporaryCopies);
  }

  if (!sl.isRegistered<AuthLocalDataSource>()) {
    final localDataSource = AuthLocalDataSourceImpl(
      credentialStorage: sl<CredentialStorage>(),
      sharedPreferences: sl<SharedPreferences>(),
    );
    await localDataSource.initialize();
    sl.registerLazySingleton<AuthLocalDataSource>(() => localDataSource);
  }

  // El cliente HTTP depende del gestor de sesion y el gestor usa el cliente
  // HTTP para renovar: el datasource remoto se resuelve recien al usarse.
  if (!sl.isRegistered<SessionRevocationQueue>()) {
    sl.registerLazySingleton<SessionRevocationQueue>(
      () => SessionRevocationQueue(
        localDataSource: sl<AuthLocalDataSource>(),
        remoteDataSource: () => sl<AuthRemoteDataSource>(),
      ),
    );
  }

  // La sesion se lee antes de `runApp`: el router la consulta al reconstruir
  // la pila desde la URL (recarga de Flutter Web).
  if (!sl.isRegistered<AuthSessionManager>()) {
    final sessionManager = AuthSessionManager(
      localDataSource: sl<AuthLocalDataSource>(),
      remoteDataSource: () => sl<AuthRemoteDataSource>(),
      revocationQueue: sl<SessionRevocationQueue>(),
    );
    await sessionManager.initialize();
    sl.registerLazySingleton<AuthSessionManager>(() => sessionManager);
  }

  if (!sl.isRegistered<AuthTokenProvider>()) {
    sl.registerLazySingleton<AuthTokenProvider>(() => sl<AuthSessionManager>());
  }

  if (!sl.isRegistered<RestClient>()) {
    sl.registerLazySingleton<RestClient>(
      () => HttpRestClient(
        client: sl<http.Client>(),
        config: sl<NetworkConfig>(),
        authTokenProvider: sl<AuthTokenProvider>(),
      ),
    );
  }

  // Contexto del usuario autenticado (`GET /me/context`): endpoint global,
  // no depende de OrganizationContext.
  sl.registerLazySingleton<UserContextRemoteDataSource>(
    () => UserContextRemoteDataSourceImpl(restClient: sl<RestClient>()),
  );
  sl.registerLazySingleton<UserContextRepository>(
    () => UserContextRepositoryImpl(
      remoteDataSource: sl<UserContextRemoteDataSource>(),
    ),
  );
  sl.registerLazySingleton<LoadUserContext>(
    () => LoadUserContext(sl<UserContextRepository>()),
  );

  // Ciclo de vida de la organizacion. Crear (`POST /organizations`) es global
  // y se usa antes de que exista una organizacion activa. La eliminacion
  // segura (`POST .../security-verifications`, `POST .../verify` y
  // `DELETE /organizations/{organizationId}`) es tenant: el datasource
  // resuelve el organizationId contra OrganizationContext en cada request. El
  // bloc de eliminacion es factory con alcance de ruta (Configuracion).
  sl.registerLazySingleton<OrganizationRemoteDataSource>(
    () => OrganizationRemoteDataSourceImpl(
      restClient: sl<RestClient>(),
      organizationContext: sl<OrganizationContext>(),
    ),
  );
  sl.registerLazySingleton<OrganizationRepository>(
    () => OrganizationRepositoryImpl(
      remoteDataSource: sl<OrganizationRemoteDataSource>(),
    ),
  );
  sl.registerLazySingleton<CreateOrganization>(
    () => CreateOrganization(sl<OrganizationRepository>()),
  );
  sl.registerFactory<OrganizationBloc>(
    () => OrganizationBloc(createOrganization: sl<CreateOrganization>()),
  );
  // Renombrado de la organizacion activa (`PATCH /organizations/{id}`). El
  // bloc es factory con alcance del formulario: el resultado lo aplica
  // AuthBloc, que es la fuente de verdad de las organizaciones del usuario.
  sl.registerLazySingleton<RenameOrganization>(
    () => RenameOrganization(sl<OrganizationRepository>()),
  );
  sl.registerFactory<OrganizationRenameBloc>(
    () => OrganizationRenameBloc(renameOrganization: sl<RenameOrganization>()),
  );
  sl.registerLazySingleton<RequestOrganizationDeletionCode>(
    () => RequestOrganizationDeletionCode(sl<OrganizationRepository>()),
  );
  sl.registerLazySingleton<VerifyOrganizationDeletionCode>(
    () => VerifyOrganizationDeletionCode(sl<OrganizationRepository>()),
  );
  sl.registerLazySingleton<DeleteOrganization>(
    () => DeleteOrganization(sl<OrganizationRepository>()),
  );
  sl.registerFactory<OrganizationDeletionBloc>(
    () => OrganizationDeletionBloc(
      requestOrganizationDeletionCode: sl<RequestOrganizationDeletionCode>(),
      verifyOrganizationDeletionCode: sl<VerifyOrganizationDeletionCode>(),
      deleteOrganization: sl<DeleteOrganization>(),
    ),
  );

  // Busqueda de usuarios (`GET /users/search`): endpoint global autenticado,
  // busca en todos los usuarios registrados y no depende de la organizacion
  // activa.
  sl.registerLazySingleton<UserRemoteDataSource>(
    () => UserRemoteDataSourceImpl(restClient: sl<RestClient>()),
  );
  sl.registerLazySingleton<UserRepository>(
    () => UserRepositoryImpl(remoteDataSource: sl<UserRemoteDataSource>()),
  );
  sl.registerLazySingleton<SearchUsers>(
    () => SearchUsers(sl<UserRepository>()),
  );

  // Invitaciones de organizacion. El datasource cubre las dos familias de
  // endpoints: aceptar y rechazar (`POST /organization-invitations/{token}/
  // accept|reject`) son globales, y crear / listar / cancelar
  // (`POST|GET /organizations/{organizationId}/invitations`,
  // `POST .../invitations/{invitationId}/cancel`) son tenant y resuelven el
  // organizationId contra OrganizationContext en cada request.
  // El bloc es factory y se crea por ruta: al cambiar de organizacion se cierra
  // con la pila y no conserva invitaciones del tenant anterior.
  sl.registerLazySingleton<OrganizationInvitationRemoteDataSource>(
    () => OrganizationInvitationRemoteDataSourceImpl(
      restClient: sl<RestClient>(),
      organizationContext: sl<OrganizationContext>(),
    ),
  );
  sl.registerLazySingleton<OrganizationInvitationRepository>(
    () => OrganizationInvitationRepositoryImpl(
      remoteDataSource: sl<OrganizationInvitationRemoteDataSource>(),
    ),
  );
  sl.registerLazySingleton<AcceptOrganizationInvitation>(
    () => AcceptOrganizationInvitation(sl<OrganizationInvitationRepository>()),
  );
  sl.registerLazySingleton<RejectOrganizationInvitation>(
    () => RejectOrganizationInvitation(sl<OrganizationInvitationRepository>()),
  );
  sl.registerLazySingleton<CreateOrganizationInvitation>(
    () => CreateOrganizationInvitation(sl<OrganizationInvitationRepository>()),
  );
  sl.registerLazySingleton<GetOrganizationInvitations>(
    () => GetOrganizationInvitations(sl<OrganizationInvitationRepository>()),
  );
  sl.registerLazySingleton<CancelOrganizationInvitation>(
    () => CancelOrganizationInvitation(sl<OrganizationInvitationRepository>()),
  );
  sl.registerFactory<OrganizationInvitationBloc>(
    () => OrganizationInvitationBloc(
      acceptOrganizationInvitation: sl<AcceptOrganizationInvitation>(),
      rejectOrganizationInvitation: sl<RejectOrganizationInvitation>(),
      searchUsers: sl<SearchUsers>(),
      createOrganizationInvitation: sl<CreateOrganizationInvitation>(),
      getOrganizationInvitations: sl<GetOrganizationInvitations>(),
      cancelOrganizationInvitation: sl<CancelOrganizationInvitation>(),
    ),
  );

  sl.registerLazySingleton<AuthRemoteDataSource>(
    () => AuthRemoteDataSourceImpl(restClient: sl<RestClient>()),
  );
  sl.registerLazySingleton<AuthRepository>(
    () => AuthRepositoryImpl(
      remoteDataSource: sl<AuthRemoteDataSource>(),
      sessionManager: sl<AuthSessionManager>(),
      revocationQueue: sl<SessionRevocationQueue>(),
    ),
  );
  sl.registerLazySingleton<RecordLogoutIntent>(
    () => RecordLogoutIntent(sl<AuthRepository>()),
  );
  sl.registerLazySingleton<RetryPendingSessionRevocations>(
    () => RetryPendingSessionRevocations(sl<AuthRepository>()),
  );
  sl.registerLazySingleton<LoginUseCase>(
    () => LoginUseCase(sl<AuthRepository>()),
  );
  // Registro publico (`POST /auth/register`). No crea sesion: el bloc es
  // factory, vive solo mientras esta abierta la pantalla de registro y no
  // depende de la organizacion activa.
  sl.registerLazySingleton<RegisterUseCase>(
    () => RegisterUseCase(sl<AuthRepository>()),
  );
  sl.registerFactory<RegistrationBloc>(
    () => RegistrationBloc(registerUseCase: sl<RegisterUseCase>()),
  );
  // Recuperacion de contrasena (`/auth/password-recovery/*`). Publica y
  // global: no usa la sesion, `AuthRepository` ni la organizacion activa. El
  // bloc es factory con alcance de la ruta de recuperacion.
  sl.registerLazySingleton<PasswordRecoveryRemoteDataSource>(
    () => PasswordRecoveryRemoteDataSourceImpl(restClient: sl<RestClient>()),
  );
  sl.registerLazySingleton<PasswordRecoveryRepository>(
    () => PasswordRecoveryRepositoryImpl(
      remoteDataSource: sl<PasswordRecoveryRemoteDataSource>(),
    ),
  );
  sl.registerLazySingleton<RequestPasswordRecovery>(
    () => RequestPasswordRecovery(sl<PasswordRecoveryRepository>()),
  );
  sl.registerLazySingleton<ResetPasswordWithCode>(
    () => ResetPasswordWithCode(sl<PasswordRecoveryRepository>()),
  );
  sl.registerFactory<PasswordRecoveryBloc>(
    () => PasswordRecoveryBloc(
      requestPasswordRecovery: sl<RequestPasswordRecovery>(),
      resetPasswordWithCode: sl<ResetPasswordWithCode>(),
    ),
  );
  sl.registerLazySingleton<RestoreSessionUseCase>(
    () => RestoreSessionUseCase(sl<AuthRepository>()),
  );
  sl.registerLazySingleton<LogoutUseCase>(
    () => LogoutUseCase(sl<AuthRepository>()),
  );
  sl.registerFactory<AuthBloc>(
    () => AuthBloc(
      loginUseCase: sl<LoginUseCase>(),
      restoreSessionUseCase: sl<RestoreSessionUseCase>(),
      logoutUseCase: sl<LogoutUseCase>(),
      recordLogoutIntent: sl<RecordLogoutIntent>(),
      retryPendingSessionRevocations: sl<RetryPendingSessionRevocations>(),
      authTokenProvider: sl<AuthTokenProvider>(),
      loadUserContext: sl<LoadUserContext>(),
      activeOrganizationResolver: sl<ActiveOrganizationResolver>(),
      unregisterDevice: sl<UnregisterDevice>(),
      revokeDeviceToken: sl<RevokeDeviceToken>(),
    ),
  );

  // Perfil propio (`/me/profile`, `/me/password`). Global: no depende de la
  // organizacion activa. Los blocs son factories con alcance de la ruta del
  // perfil. El cambio de contrasena cierra la sesion local a traves de
  // `AuthRepository` (sin `POST /auth/logout`).
  sl.registerLazySingleton<ProfileRemoteDataSource>(
    () => ProfileRemoteDataSourceImpl(restClient: sl<RestClient>()),
  );
  sl.registerLazySingleton<ProfileRepository>(
    () =>
        ProfileRepositoryImpl(remoteDataSource: sl<ProfileRemoteDataSource>()),
  );
  sl.registerLazySingleton<GetOwnProfile>(
    () => GetOwnProfile(sl<ProfileRepository>()),
  );
  sl.registerLazySingleton<UpdateOwnFullName>(
    () => UpdateOwnFullName(sl<ProfileRepository>()),
  );
  sl.registerLazySingleton<ChangeOwnPassword>(
    () => ChangeOwnPassword(
      profileRepository: sl<ProfileRepository>(),
      authRepository: sl<AuthRepository>(),
    ),
  );
  sl.registerLazySingleton<CheckSessionAfterPasswordChange>(
    () => CheckSessionAfterPasswordChange(
      profileRepository: sl<ProfileRepository>(),
      authRepository: sl<AuthRepository>(),
    ),
  );
  sl.registerFactory<ProfileBloc>(
    () => ProfileBloc(
      getOwnProfile: sl<GetOwnProfile>(),
      updateOwnFullName: sl<UpdateOwnFullName>(),
    ),
  );
  sl.registerFactory<PasswordChangeBloc>(
    () => PasswordChangeBloc(
      changeOwnPassword: sl<ChangeOwnPassword>(),
      checkSession: sl<CheckSessionAfterPasswordChange>(),
    ),
  );

  // `Mis sesiones` (`GET /auth/sessions`, `DELETE /auth/sessions/{id}`).
  // Global, sin organizationId. Los casos de uso comparan la sesion local
  // antes y despues de cada request (`AuthRepository.currentSessionId`); el
  // bloc es una factory con alcance de ruta.
  sl.registerLazySingleton<SessionsRemoteDataSource>(
    () => SessionsRemoteDataSourceImpl(restClient: sl<RestClient>()),
  );
  sl.registerLazySingleton<SessionsRepository>(
    () => SessionsRepositoryImpl(
      remoteDataSource: sl<SessionsRemoteDataSource>(),
    ),
  );
  sl.registerLazySingleton<GetActiveSessions>(
    () => GetActiveSessions(
      sessionsRepository: sl<SessionsRepository>(),
      authRepository: sl<AuthRepository>(),
    ),
  );
  sl.registerLazySingleton<RevokeOtherSession>(
    () => RevokeOtherSession(
      sessionsRepository: sl<SessionsRepository>(),
      authRepository: sl<AuthRepository>(),
    ),
  );
  sl.registerFactory<ActiveSessionsBloc>(
    () => ActiveSessionsBloc(
      getActiveSessions: sl<GetActiveSessions>(),
      revokeOtherSession: sl<RevokeOtherSession>(),
    ),
  );

  sl.registerLazySingleton<FirebaseMessagingDataSource>(() {
    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    if (isAndroid) {
      return FirebaseMessagingDataSourceImpl();
    }

    return const FirebaseMessagingNoOpDataSource();
  });
  sl.registerLazySingleton<NotificationDeviceRemoteDataSource>(
    () => NotificationDeviceRemoteDataSourceImpl(restClient: sl<RestClient>()),
  );
  sl.registerLazySingleton<NotificationLocalDataSource>(
    () => SharedPreferencesNotificationLocalDataSource(
      sharedPreferences: sl<SharedPreferences>(),
    ),
  );
  sl.registerLazySingleton<NotificationDeviceRepository>(
    () => NotificationDeviceRepositoryImpl(
      remoteDataSource: sl<NotificationDeviceRemoteDataSource>(),
      messagingDataSource: sl<FirebaseMessagingDataSource>(),
      localDataSource: sl<NotificationLocalDataSource>(),
    ),
  );
  sl.registerLazySingleton<RegisterDevice>(
    () => RegisterDevice(sl<NotificationDeviceRepository>()),
  );
  sl.registerLazySingleton<UnregisterDevice>(
    () => UnregisterDevice(sl<NotificationDeviceRepository>()),
  );
  sl.registerLazySingleton<RevokeDeviceToken>(
    () => RevokeDeviceToken(sl<NotificationDeviceRepository>()),
  );
  sl.registerLazySingleton<ReconcileDeviceToken>(
    () => ReconcileDeviceToken(sl<NotificationDeviceRepository>()),
  );
  sl.registerFactory<NotificationBloc>(
    () => NotificationBloc(
      messagingDataSource: sl<FirebaseMessagingDataSource>(),
      registerDevice: sl<RegisterDevice>(),
      reconcileDeviceToken: sl<ReconcileDeviceToken>(),
    ),
  );

  sl.registerLazySingleton<WorkModuleRemoteDataSource>(
    () => WorkModuleRemoteDataSourceImpl(
      restClient: sl<RestClient>(),
      organizationContext: sl<OrganizationContext>(),
    ),
  );
  sl.registerLazySingleton<WorkModuleRepository>(
    () => WorkModuleRepositoryImpl(
      remoteDataSource: sl<WorkModuleRemoteDataSource>(),
    ),
  );
  sl.registerLazySingleton<GetWorkModules>(
    () => GetWorkModules(sl<WorkModuleRepository>()),
  );
  sl.registerLazySingleton<GetWorkModule>(
    () => GetWorkModule(sl<WorkModuleRepository>()),
  );
  sl.registerLazySingleton<CreateWorkModule>(
    () => CreateWorkModule(sl<WorkModuleRepository>()),
  );
  sl.registerLazySingleton<UpdateWorkModule>(
    () => UpdateWorkModule(sl<WorkModuleRepository>()),
  );
  sl.registerLazySingleton<SetWorkModuleActive>(
    () => SetWorkModuleActive(sl<WorkModuleRepository>()),
  );
  sl.registerLazySingleton<GetWorkModuleComponents>(
    () => GetWorkModuleComponents(sl<WorkModuleRepository>()),
  );
  sl.registerLazySingleton<AssociateComponentToWorkModule>(
    () => AssociateComponentToWorkModule(sl<WorkModuleRepository>()),
  );
  sl.registerLazySingleton<RemoveComponentFromWorkModule>(
    () => RemoveComponentFromWorkModule(sl<WorkModuleRepository>()),
  );
  sl.registerFactory<WorkModuleBloc>(
    () => WorkModuleBloc(
      getModules: sl<GetWorkModules>(),
      getModule: sl<GetWorkModule>(),
      createModule: sl<CreateWorkModule>(),
      updateModule: sl<UpdateWorkModule>(),
      setModuleActive: sl<SetWorkModuleActive>(),
      getModuleComponents: sl<GetWorkModuleComponents>(),
      associateComponent: sl<AssociateComponentToWorkModule>(),
      removeAssociatedComponent: sl<RemoveComponentFromWorkModule>(),
    ),
  );

  sl.registerLazySingleton<ComponentRemoteDataSource>(
    () => ComponentRemoteDataSourceImpl(
      restClient: sl<RestClient>(),
      organizationContext: sl<OrganizationContext>(),
    ),
  );
  sl.registerLazySingleton<ComponentRepository>(
    () => ComponentRepositoryImpl(
      remoteDataSource: sl<ComponentRemoteDataSource>(),
    ),
  );
  sl.registerLazySingleton<GetComponents>(
    () => GetComponents(sl<ComponentRepository>()),
  );
  sl.registerLazySingleton<GetComponent>(
    () => GetComponent(sl<ComponentRepository>()),
  );
  sl.registerLazySingleton<CreateComponent>(
    () => CreateComponent(sl<ComponentRepository>()),
  );
  sl.registerLazySingleton<UpdateComponent>(
    () => UpdateComponent(sl<ComponentRepository>()),
  );
  sl.registerLazySingleton<SetComponentActive>(
    () => SetComponentActive(sl<ComponentRepository>()),
  );
  sl.registerLazySingleton<GetComponentWorkModules>(
    () => GetComponentWorkModules(sl<ComponentRepository>()),
  );
  sl.registerFactory<ComponentBloc>(
    () => ComponentBloc(
      getComponents: sl<GetComponents>(),
      getComponent: sl<GetComponent>(),
      createComponent: sl<CreateComponent>(),
      updateComponent: sl<UpdateComponent>(),
      setComponentActive: sl<SetComponentActive>(),
      getComponentModules: sl<GetComponentWorkModules>(),
      associateWorkModule: sl<AssociateComponentToWorkModule>(),
      removeWorkModule: sl<RemoveComponentFromWorkModule>(),
    ),
  );

  sl.registerLazySingleton<TagRemoteDataSource>(
    () => TagRemoteDataSourceImpl(
      restClient: sl<RestClient>(),
      organizationContext: sl<OrganizationContext>(),
    ),
  );
  sl.registerLazySingleton<TagRepository>(
    () => TagRepositoryImpl(remoteDataSource: sl<TagRemoteDataSource>()),
  );
  sl.registerLazySingleton<GetTags>(() => GetTags(sl<TagRepository>()));
  sl.registerLazySingleton<CreateTag>(() => CreateTag(sl<TagRepository>()));
  sl.registerLazySingleton<UpdateTag>(() => UpdateTag(sl<TagRepository>()));
  sl.registerLazySingleton<SetTagActive>(
    () => SetTagActive(sl<TagRepository>()),
  );
  sl.registerFactory<TagBloc>(
    () => TagBloc(
      getTags: sl<GetTags>(),
      createTag: sl<CreateTag>(),
      updateTag: sl<UpdateTag>(),
      setTagActive: sl<SetTagActive>(),
    ),
  );

  // Miembros de la organizacion activa: directorio
  // (`GET /organizations/{organizationId}/members`) y administracion
  // (`GET .../members/manage`, `PATCH .../{membershipId}/role`,
  // `POST .../{membershipId}/suspend` y `.../reactivate`) y abandono de la
  // organizacion (`POST /organizations/{organizationId}/leave`). Son endpoints
  // tenant: el datasource resuelve el organizationId contra
  // OrganizationContext en cada request. El bloc es factory con alcance de
  // ruta, como el resto de los blocs tenant: cada pantalla tiene su instancia
  // y su listado.
  sl.registerLazySingleton<MembershipRemoteDataSource>(
    () => MembershipRemoteDataSourceImpl(
      restClient: sl<RestClient>(),
      organizationContext: sl<OrganizationContext>(),
    ),
  );
  sl.registerLazySingleton<MembershipRepository>(
    () => MembershipRepositoryImpl(
      remoteDataSource: sl<MembershipRemoteDataSource>(),
    ),
  );
  sl.registerLazySingleton<GetOrganizationMembers>(
    () => GetOrganizationMembers(sl<MembershipRepository>()),
  );
  sl.registerLazySingleton<GetOrganizationMembersForManagement>(
    () => GetOrganizationMembersForManagement(sl<MembershipRepository>()),
  );
  sl.registerLazySingleton<ChangeMemberRole>(
    () => ChangeMemberRole(sl<MembershipRepository>()),
  );
  sl.registerLazySingleton<SuspendMember>(
    () => SuspendMember(sl<MembershipRepository>()),
  );
  sl.registerLazySingleton<ReactivateMember>(
    () => ReactivateMember(sl<MembershipRepository>()),
  );
  sl.registerLazySingleton<LeaveOrganization>(
    () => LeaveOrganization(sl<MembershipRepository>()),
  );
  sl.registerFactory<MembershipBloc>(
    () => MembershipBloc(
      getOrganizationMembers: sl<GetOrganizationMembers>(),
      getOrganizationMembersForManagement:
          sl<GetOrganizationMembersForManagement>(),
      changeMemberRole: sl<ChangeMemberRole>(),
      suspendMember: sl<SuspendMember>(),
      reactivateMember: sl<ReactivateMember>(),
      leaveOrganization: sl<LeaveOrganization>(),
    ),
  );

  sl.registerLazySingleton<DiscussionRemoteDataSource>(
    () => DiscussionRemoteDataSourceImpl(
      restClient: sl<RestClient>(),
      organizationContext: sl<OrganizationContext>(),
    ),
  );
  sl.registerLazySingleton<DiscussionRepository>(
    () => DiscussionRepositoryImpl(
      remoteDataSource: sl<DiscussionRemoteDataSource>(),
    ),
  );
  sl.registerLazySingleton<GetDiscussions>(
    () => GetDiscussions(sl<DiscussionRepository>()),
  );
  sl.registerLazySingleton<GetDiscussion>(
    () => GetDiscussion(sl<DiscussionRepository>()),
  );
  sl.registerLazySingleton<MarkDiscussionAsRead>(
    () => MarkDiscussionAsRead(sl<DiscussionRepository>()),
  );
  sl.registerLazySingleton<CreateDiscussion>(
    () => CreateDiscussion(sl<DiscussionRepository>()),
  );
  sl.registerLazySingleton<UpdateDiscussion>(
    () => UpdateDiscussion(sl<DiscussionRepository>()),
  );
  sl.registerLazySingleton<UpdateDiscussionStatus>(
    () => UpdateDiscussionStatus(sl<DiscussionRepository>()),
  );
  sl.registerLazySingleton<GetAssignableDevelopers>(
    () => GetAssignableDevelopers(sl<DiscussionRepository>()),
  );
  sl.registerLazySingleton<AddDiscussionAssignments>(
    () => AddDiscussionAssignments(sl<DiscussionRepository>()),
  );
  sl.registerLazySingleton<ReplaceDiscussionAssignments>(
    () => ReplaceDiscussionAssignments(sl<DiscussionRepository>()),
  );
  sl.registerLazySingleton<RemoveDiscussionAssignment>(
    () => RemoveDiscussionAssignment(sl<DiscussionRepository>()),
  );
  sl.registerFactory<DiscussionBloc>(
    () => DiscussionBloc(
      getDiscussions: sl<GetDiscussions>(),
      getDiscussion: sl<GetDiscussion>(),
      markDiscussionAsRead: sl<MarkDiscussionAsRead>(),
      createDiscussion: sl<CreateDiscussion>(),
      updateDiscussion: sl<UpdateDiscussion>(),
      updateDiscussionStatus: sl<UpdateDiscussionStatus>(),
      getAssignableDevelopers: sl<GetAssignableDevelopers>(),
      addDiscussionAssignments: sl<AddDiscussionAssignments>(),
      replaceDiscussionAssignments: sl<ReplaceDiscussionAssignments>(),
      removeDiscussionAssignment: sl<RemoveDiscussionAssignment>(),
    ),
  );

  sl.registerLazySingleton<DiscussionMessageRemoteDataSource>(
    () => DiscussionMessageRemoteDataSourceImpl(
      restClient: sl<RestClient>(),
      organizationContext: sl<OrganizationContext>(),
    ),
  );
  sl.registerLazySingleton<DiscussionMessageRepository>(
    () => DiscussionMessageRepositoryImpl(
      remoteDataSource: sl<DiscussionMessageRemoteDataSource>(),
    ),
  );
  sl.registerLazySingleton<GetDiscussionMessages>(
    () => GetDiscussionMessages(sl<DiscussionMessageRepository>()),
  );
  sl.registerLazySingleton<CreateDiscussionMessage>(
    () => CreateDiscussionMessage(sl<DiscussionMessageRepository>()),
  );
  sl.registerLazySingleton<UploadDiscussionMessageAttachment>(
    () => UploadDiscussionMessageAttachment(sl<DiscussionMessageRepository>()),
  );
  // Una instancia por ejecucion: los envios pendientes sobreviven al cierre
  // de los blocs. `app.dart` la vacia al cerrarse la sesion.
  sl.registerLazySingleton<PendingMessageSendStore>(
    () => InMemoryPendingMessageSendStore(
      organizationContext: sl<OrganizationContext>(),
      currentUserId: () => sl<AuthSessionManager>().currentSession?.id,
    ),
  );
  sl.registerLazySingleton<SendDiscussionMessage>(
    () => SendDiscussionMessage(
      createDiscussionMessage: sl<CreateDiscussionMessage>(),
      uploadAttachment: sl<UploadDiscussionMessageAttachment>(),
      pendingSends: sl<PendingMessageSendStore>(),
    ),
  );
  sl.registerLazySingleton<UpdateDiscussionMessage>(
    () => UpdateDiscussionMessage(sl<DiscussionMessageRepository>()),
  );
  sl.registerLazySingleton<DeleteDiscussionMessage>(
    () => DeleteDiscussionMessage(sl<DiscussionMessageRepository>()),
  );
  sl.registerFactory<DiscussionMessageBloc>(
    () => DiscussionMessageBloc(
      getDiscussionMessages: sl<GetDiscussionMessages>(),
      sendDiscussionMessage: sl<SendDiscussionMessage>(),
      pendingSends: sl<PendingMessageSendStore>(),
      updateDiscussionMessage: sl<UpdateDiscussionMessage>(),
      deleteDiscussionMessage: sl<DeleteDiscussionMessage>(),
    ),
  );

  // `receive_sharing_intent` solo tiene implementacion en Android e iOS. En
  // Web (y escritorio) se usa el no-op para no invocar el canal nativo.
  sl.registerLazySingleton<ShareIntentDataSource>(() {
    final isMobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (isMobile) {
      return ShareIntentDataSourceImpl();
    }

    return const ShareIntentNoOpDataSource();
  });
  sl.registerFactory<ShareIntentBloc>(
    () => ShareIntentBloc(
      shareIntentDataSource: sl<ShareIntentDataSource>(),
      getDiscussions: sl<GetDiscussions>(),
      getDiscussion: sl<GetDiscussion>(),
      sendDiscussionMessage: sl<SendDiscussionMessage>(),
      pendingSends: sl<PendingMessageSendStore>(),
      temporaryCopies: sl<TemporaryCopies>(),
    ),
  );
}
