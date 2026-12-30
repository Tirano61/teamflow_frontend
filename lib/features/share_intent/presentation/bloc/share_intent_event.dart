import 'package:receive_sharing_intent/receive_sharing_intent.dart';

sealed class ShareIntentEvent {
  const ShareIntentEvent();
}

class InitializeShareIntentEvent extends ShareIntentEvent {
  const InitializeShareIntentEvent();
}

/// Cambio del contexto de sesion: autenticacion, disponibilidad del
/// Workspace o organizacion activa.
///
/// Cada evento representa un contexto nuevo: las discussions cargadas para el
/// contexto anterior dejan de valer. No lleva el `organizationId`: los
/// datasources tenant lo resuelven contra `OrganizationContext`.
class ShareIntentAuthStatusChangedEvent extends ShareIntentEvent {
  const ShareIntentAuthStatusChangedEvent({
    required this.isAuthenticated,
    required this.isWorkspaceReady,
  });

  final bool isAuthenticated;

  /// Hay organizacion activa validada y la app puede navegar al Workspace:
  /// recien ahi se abre el composer con el contenido pendiente.
  final bool isWorkspaceReady;
}

class ShareIntentMediaReceivedEvent extends ShareIntentEvent {
  const ShareIntentMediaReceivedEvent({
    required this.files,
    required this.origin,
  });

  final List<SharedMediaFile> files;
  final String origin;
}

/// Empieza un recorrido nuevo del selector: descarta las paginas cargadas y
/// pide la primera (sin cursor). Tambien es el reintento de una primera pagina
/// fallida.
class ShareIntentLoadDiscussionsEvent extends ShareIntentEvent {
  const ShareIntentLoadDiscussionsEvent({
    this.preferredDiscussionId,
    this.isCursorRecovery = false,
  });

  /// Discussion abierta al llegar el contenido: se preselecciona si sigue
  /// accesible en la organizacion activa y el usuario no eligio otra.
  final String? preferredDiscussionId;

  /// La recarga la pide el bloc porque el backend rechazo el cursor. No
  /// habilita otra recarga automatica.
  final bool isCursorRecovery;
}

/// Pide la pagina siguiente del recorrido vigente con su `nextCursor`, o
/// reintenta la que fallo. Se ignora si no hay mas paginas o ya hay una en
/// curso.
class ShareIntentLoadMoreDiscussionsEvent extends ShareIntentEvent {
  const ShareIntentLoadMoreDiscussionsEvent();
}

class ShareIntentSearchChangedEvent extends ShareIntentEvent {
  const ShareIntentSearchChangedEvent(this.query);

  final String query;
}

/// Eleccion del usuario. Solo se acepta una discussion del recorrido vigente
/// (la organizacion activa); `null` quita la seleccion.
class ShareIntentDiscussionSelectedEvent extends ShareIntentEvent {
  const ShareIntentDiscussionSelectedEvent(this.discussionId);

  final String? discussionId;
}

class ShareIntentSendRequestedEvent extends ShareIntentEvent {
  const ShareIntentSendRequestedEvent();
}

class ShareIntentCancelEvent extends ShareIntentEvent {
  const ShareIntentCancelEvent();
}

class ShareIntentMessageConsumedEvent extends ShareIntentEvent {
  const ShareIntentMessageConsumedEvent();
}
