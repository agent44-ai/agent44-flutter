import '../core/json.dart';
import 'message_content.dart';

enum ConversationStatus { open, closed }

/// Who wrote a message: the app's user, the AI agent, or a teammate.
enum MessageAuthor { user, agent, teammate }

MessageAuthor? _author(Object? value) => switch (value) {
  'user' => MessageAuthor.user,
  'agent' => MessageAuthor.agent,
  'teammate' => MessageAuthor.teammate,
  _ => null,
};

/// Who a message from [MessageAuthor.agent] is: the AI agent, or the workspace speaking
/// through a scripted workflow (`sender_kind`). People's messages have none.
enum SenderKind {
  /// The AI agent: its own answers, and a workflow set to speak as it. Drawn with the
  /// AI agent's face and the AI label.
  aiAgent,

  /// A workflow speaking under the workspace's name: an initials tile, never the AI
  /// agent's face or the AI label.
  workflow,
}

SenderKind? senderKindFromJson(Object? value) => switch (value) {
  'ai_agent' => SenderKind.aiAgent,
  'workflow' => SenderKind.workflow,
  _ => null,
};

/// Who is writing a reply right now ([Conversation.typing]).
class ConversationTyping {
  const ConversationTyping({required this.author, required this.name});

  /// [MessageAuthor.agent] for the AI agent (label it as AI, like its messages), else a person.
  final MessageAuthor author;

  /// The AI agent's name, or the teammate's.
  final String name;

  bool get isAgent => author == MessageAuthor.agent;

  /// Null unless [value] names someone. An author this SDK doesn't know is shown as a person.
  static ConversationTyping? fromJson(Object? value) {
    final json = obj(value);
    final name = json == null ? null : str(json['name'])?.trim();
    if (json == null || name == null || name.isEmpty) return null;
    final author = _author(json['author']);
    return ConversationTyping(author: author == MessageAuthor.agent ? MessageAuthor.agent : MessageAuthor.teammate, name: name);
  }
}

class Conversation {
  const Conversation({
    required this.id,
    this.subject,
    required this.status,
    required this.channel,
    required this.createdAt,
    required this.lastMessageAt,
    this.lastMessagePreview,
    this.lastMessageAuthor,
    required this.unread,
    this.rating,
    required this.ratingRequested,
    this.typing,
    this.askEmail = false,
  });

  final String id;
  final String? subject;
  final ConversationStatus status;

  /// `sdk`, `web` or `email`.
  final String channel;
  final DateTime createdAt;
  final DateTime lastMessageAt;
  final String? lastMessagePreview;
  final MessageAuthor? lastMessageAuthor;

  /// The last message is from the team and the user hasn't read it.
  final bool unread;

  /// The user's 1–5 rating, once given.
  final int? rating;

  /// Closed, the workspace asks for ratings, and there's none yet.
  final bool ratingRequested;

  /// Who is writing a reply right now: the AI agent while it works on an answer to the
  /// user's latest message, else null (also from a server that doesn't say). It's as of
  /// the last time the conversation was loaded: read it again with each check.
  final ConversationTyping? typing;

  /// agent44 asks for the user's email address here, so the team's reply reaches them
  /// after they've left: the user has no address, the conversation is open and waits on the
  /// team, and the workspace asks. Save one with `ConversationsApi.saveEmail`.
  final bool askEmail;

  bool get isClosed => status == ConversationStatus.closed;

  static Conversation? fromJson(Json json) {
    final id = str(json['id']);
    if (id == null) return null;
    final created = date(json['created_at']) ?? DateTime.now();
    return Conversation(
      id: id,
      subject: str(json['subject']),
      status: json['status'] == 'closed' ? ConversationStatus.closed : ConversationStatus.open,
      channel: strOr(json['channel'], 'sdk'),
      createdAt: created,
      lastMessageAt: date(json['last_message_at']) ?? created,
      lastMessagePreview: str(json['last_message_preview']),
      lastMessageAuthor: _author(json['last_message_author']),
      unread: boolean(json['unread']),
      rating: integer(json['rating']),
      ratingRequested: boolean(json['rating_requested']),
      typing: ConversationTyping.fromJson(json['typing']),
      askEmail: boolean(json['ask_email']),
    );
  }
}

/// An address saved with `ConversationsApi.saveEmail`.
class SavedEmail {
  const SavedEmail({required this.email, required this.confirmed});

  /// The address the team's replies go to: the one sent, or one the contact already had confirmed.
  final String email;

  /// The user has already clicked the link agent44 emails to confirm it.
  final bool confirmed;
}

class Message {
  const Message({
    required this.id,
    required this.author,
    this.authorName,
    this.authorAvatarUrl,
    this.senderKind,
    required this.body,
    this.attachments = const [],
    this.sources = const [],
    this.content,
    this.clientId,
    required this.createdAt,
    required this.createdAtRaw,
  });

  final String id;
  final MessageAuthor author;

  /// The AI agent's name, a teammate's first name, or null for the user.
  final String? authorName;
  final String? authorAvatarUrl;

  /// For [MessageAuthor.agent]: the AI agent or a workflow (`sender_kind`). Null for
  /// people, and from a server that doesn't say (then an agent message is the AI agent).
  final SenderKind? senderKind;

  /// Plain text, may contain newlines.
  final String body;
  final List<Attachment> attachments;

  /// Help articles the AI agent cited as `[n]`.
  final List<MessageSource> sources;

  /// Rich content (a picker, a field, a carousel…), from a workflow.
  final MessageContent? content;

  /// For the user's own messages, the id the app sent it with
  /// ([ConversationsApi.send]'s `clientId`), in lowercase: match it to the bubble you
  /// showed while it was on its way. Null for everyone else's messages, for messages
  /// sent without one, and from a server that doesn't return it.
  final String? clientId;
  final DateTime createdAt;

  /// `created_at` exactly as the server sent it (microseconds), for `?since=` and `?before=`.
  final String createdAtRaw;

  bool get isFromUser => author == MessageAuthor.user;

  /// Written by the AI agent: label it as AI and give it the AI agent's face. False for a
  /// workflow's messages ([SenderKind.workflow]), which speak as the workspace.
  bool get isFromAiAgent => author == MessageAuthor.agent && senderKind != SenderKind.workflow;

  static Message? fromJson(Json json) {
    final id = str(json['id']);
    final author = _author(json['author']);
    final created = str(json['created_at']);
    if (id == null || author == null || created == null) return null;
    return Message(
      id: id,
      author: author,
      authorName: str(json['author_name']),
      authorAvatarUrl: str(json['author_avatar_url']),
      senderKind: author == MessageAuthor.agent ? senderKindFromJson(json['sender_kind']) : null,
      body: strOr(json['body'], ''),
      attachments: list(json['attachments'], Attachment.fromJson),
      sources: list(json['sources'], MessageSource.fromJson),
      content: _content(json['content']),
      clientId: str(json['client_id'])?.toLowerCase(),
      createdAt: DateTime.tryParse(created) ?? DateTime.now(),
      createdAtRaw: created,
    );
  }

  /// This message under [clientId], when the server didn't say which send it was.
  Message withClientId(String clientId) => this.clientId != null
      ? this
      : Message(
          id: id,
          author: author,
          authorName: authorName,
          authorAvatarUrl: authorAvatarUrl,
          senderKind: senderKind,
          body: body,
          attachments: attachments,
          sources: sources,
          content: content,
          clientId: clientId,
          createdAt: createdAt,
          createdAtRaw: createdAtRaw,
        );
}

MessageContent? _content(Object? value) {
  final json = obj(value);
  return json == null ? null : MessageContent.fromJson(json);
}

class Attachment {
  const Attachment({required this.id, required this.name, required this.type, required this.size, required this.url});

  final String id;
  final String name;

  /// The content type, e.g. `image/png`.
  final String type;
  final int size;

  /// A signed link that expires within two hours; reload the conversation for a fresh one.
  final String url;

  bool get isImage => type.startsWith('image/');

  static Attachment? fromJson(Json json) {
    final id = str(json['id']);
    final url = str(json['url']);
    if (id == null || url == null) return null;
    return Attachment(
      id: id,
      name: strOr(json['name'], 'file'),
      type: strOr(json['type'], 'application/octet-stream'),
      size: integer(json['size']) ?? 0,
      url: url,
    );
  }
}

class MessageSource {
  const MessageSource({required this.n, required this.title, required this.url});
  final int n;
  final String title;
  final String url;

  static MessageSource? fromJson(Json json) {
    final n = integer(json['n']);
    final url = str(json['url']);
    return n == null || url == null ? null : MessageSource(n: n, title: strOr(json['title'], ''), url: url);
  }
}

/// A file uploaded with `POST /v1/attachments`, to send with a message.
class UploadedAttachment {
  const UploadedAttachment({required this.id, required this.name, required this.type, required this.size});
  final String id;
  final String name;
  final String type;
  final int size;

  factory UploadedAttachment.fromJson(Json json) => UploadedAttachment(
    id: strOr(json['id'], ''),
    name: strOr(json['name'], 'file'),
    type: strOr(json['type'], 'application/octet-stream'),
    size: integer(json['size']) ?? 0,
  );
}

/// A conversation with a page of its messages (oldest first).
class ConversationThread {
  const ConversationThread({required this.conversation, required this.messages, this.hasMore = false, this.pollAfter});
  final Conversation conversation;
  final List<Message> messages;

  /// The page left messages out. For the latest page and a `before` page, that means
  /// older messages exist: page back with `ConversationsApi.get`'s `before` and
  /// `beforeId`, from the first (oldest) message. For a `since` poll, more newer ones
  /// came than fit. Always false from a server without conversation paging, which
  /// doesn't send `has_more`.
  final bool hasMore;

  /// How soon agent44 suggests polling this conversation again (its `X-A44-Poll-After`
  /// header): short while a reply is likely, longer while it's quiet or closed. Only
  /// set by [ConversationsApi.get], and null from a server that doesn't send it.
  final Duration? pollAfter;

  static ConversationThread? fromJson(Json json, {Duration? pollAfter}) {
    final conversation = obj(json['conversation']);
    final parsed = conversation == null ? null : Conversation.fromJson(conversation);
    if (parsed == null) return null;
    return ConversationThread(
      conversation: parsed,
      messages: list(json['messages'], Message.fromJson),
      hasMore: boolean(json['has_more']),
      pollAfter: pollAfter,
    );
  }
}
