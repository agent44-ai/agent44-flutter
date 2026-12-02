import 'conversation.dart';

/// Something that happened in the SDK, from [Agent44.events].
///
/// ```dart
/// Agent44.events.listen((event) {
///   switch (event) {
///     case MessageReceived(:final message): analytics.log('support_reply', message.id);
///     case ChatClosed(): Agent44.refreshUnreadCount();
///     default:
///   }
/// });
/// ```
sealed class Agent44Event {
  const Agent44Event();
}

/// The SDK reached agent44 for this session: after [Agent44.configure]'s launch
/// ping, and after [Agent44.identify] or [Agent44.logout].
class SessionLoaded extends Agent44Event {
  const SessionLoaded({required this.sessionId, this.userId});

  /// This device's anonymous id ([Agent44.sessionId]).
  final String sessionId;

  /// The identified user's id, or null when anonymous.
  final String? userId;
}

/// A chat screen opened. [conversationId] is null for a new conversation.
class ChatOpened extends Agent44Event {
  const ChatOpened({this.conversationId});
  final String? conversationId;
}

/// A chat screen closed.
class ChatClosed extends Agent44Event {
  const ChatClosed({this.conversationId});
  final String? conversationId;
}

/// The user sent a message.
class MessageSent extends Agent44Event {
  const MessageSent({required this.conversationId, required this.message});
  final String conversationId;
  final Message message;
}

/// A reply from the team or the AI agent arrived while a chat was open.
class MessageReceived extends Agent44Event {
  const MessageReceived({required this.conversationId, required this.message});
  final String conversationId;
  final Message message;
}

/// An agent44 notification arrived while the app was open
/// ([Agent44.handleForegroundPush]).
class PushReceived extends Agent44Event {
  const PushReceived(this.data);
  final Map<String, dynamic> data;
}

/// The user chose an answer in a picker.
class PickerAnswered extends Agent44Event {
  const PickerAnswered({required this.pickerId, required this.value, required this.label});
  final String pickerId;
  final String value;
  final String label;
}

/// The user answered a field.
class FieldSubmitted extends Agent44Event {
  const FieldSubmitted({required this.fieldId, required this.value});
  final String fieldId;
  final String value;
}
