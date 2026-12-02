import '../core/json.dart';
import 'conversation.dart' show SenderKind, senderKindFromJson;
import 'message_content.dart';

/// Which side of the screen the launcher sits on (Settings › Messenger).
enum LauncherPosition { left, right }

/// A teammate shown in the chat's header.
class TeamMember {
  const TeamMember({required this.name, this.avatarUrl});
  final String name;
  final String? avatarUrl;

  static TeamMember? fromJson(Json json) {
    final name = str(json['name']);
    return name == null ? null : TeamMember(name: name, avatarUrl: str(json['avatar_url']));
  }
}

/// How long the team usually takes to reply, as set in Settings › Inbox.
enum ReplyTime { minutes, hour, hours, day }

/// The workspace's messenger: name, look and availability (`GET /v1/messenger`).
class MessengerSettings {
  const MessengerSettings({
    required this.name,
    this.logoUrl,
    this.brandColor,
    required this.teamOnline,
    required this.replyTime,
    required this.expectedReply,
    this.aiAgentName,
    required this.csat,
    required this.greeting,
    required this.intro,
    required this.showHelp,
    this.showUpdates = true,
    this.helpCenter,
    this.team = const [],
    this.position = LauncherPosition.right,
    this.idempotentSends = false,
    this.starter,
  });

  final String name;
  final String? logoUrl;

  /// Lowercase hex such as `#2f6bff`, or null for the default.
  final String? brandColor;

  /// Someone is within office hours right now.
  final bool teamOnline;
  final ReplyTime replyTime;

  /// A ready-made sentence such as "Usually replies in a few minutes".
  final String expectedReply;

  /// The AI agent's name when it answers first, else null.
  final String? aiAgentName;

  /// Closed conversations ask for a rating.
  final bool csat;
  final String greeting;
  final String intro;
  final bool showHelp;

  /// Whether the messenger has an Updates tab (Design studio › Messenger). The newest
  /// update still shows on the home either way. True from a server that doesn't send it.
  final bool showUpdates;
  final MessengerHelpCenter? helpCenter;

  /// Up to three teammates to show in the chat's header (the most recently active).
  final List<TeamMember> team;
  final LauncherPosition position;

  /// Whether agent44 stores a message once per client id ([ConversationsApi.send]'s
  /// `clientId`), so a send can be made again when no answer came without sending it
  /// twice. False from a server that doesn't yet: don't retry a send by yourself then.
  final bool idempotentSends;

  /// What a new chat opens with: a workflow's greeting and a question with quick
  /// replies (AI agent › Workflows). Null when the workspace has none for this app.
  final WorkflowStarter? starter;

  /// Whether [intro] already says when the team replies ("The team usually replies in
  /// a few hours"), so a note with [expectedReply] under it would say it twice.
  bool get introMentionsReplyTime {
    final text = _words(intro);
    if (text.isEmpty) return false;
    final expected = _words(expectedReply);
    if (expected.isNotEmpty && text.contains(expected)) return true;
    return _replyWords.hasMatch(text) && _timeWords.hasMatch(text);
  }

  static String _words(String text) => text.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();
  static final _replyWords = RegExp(r'\b(repl(y|ies|ied)|respond(s|ed)?|response|answer(s|ed)?|get back)\b');
  static final _timeWords = RegExp(
    r'\b(minutes?|mins?|hours?|days?|business day|soon|shortly|moment|instantly|right away|asap|within|same day|today)\b',
  );

  factory MessengerSettings.fromJson(Json json) {
    final team = obj(json['team']) ?? const {};
    final messenger = obj(json['messenger']) ?? const {};
    final help = obj(json['help_center']);
    return MessengerSettings(
      name: strOr(json['name'], ''),
      logoUrl: str(json['logo_url']),
      brandColor: str(json['brand_color']),
      teamOnline: boolean(team['online']),
      replyTime: ReplyTime.values.firstWhere((v) => v.name == team['reply_time'], orElse: () => ReplyTime.hours),
      expectedReply: strOr(team['expected_reply'], ''),
      aiAgentName: str(obj(json['ai_agent'])?['name']),
      csat: boolean(json['csat']),
      greeting: strOr(messenger['greeting'], ''),
      intro: strOr(messenger['intro'], ''),
      showHelp: boolean(messenger['show_help'], true),
      showUpdates: boolean(messenger['show_updates'], true),
      team: list(team['avatars'], TeamMember.fromJson).take(3).toList(),
      position: messenger['position'] == 'left' ? LauncherPosition.left : LauncherPosition.right,
      idempotentSends: boolean(json['idempotent_sends']),
      starter: WorkflowStarter.fromJson(json['starter']),
      helpCenter: help == null
          ? null
          : MessengerHelpCenter(
              name: strOr(help['name'], ''),
              url: strOr(help['url'], ''),
              aiAnswers: boolean(help['ai_answers']),
              searchPlaceholder: strOr(help['search_placeholder'], 'Search for help'),
            ),
    );
  }
}

class MessengerHelpCenter {
  const MessengerHelpCenter({required this.name, required this.url, required this.aiAnswers, required this.searchPlaceholder});
  final String name;
  final String url;
  final bool aiAnswers;
  final String searchPlaceholder;
}

/// What a new chat opens with (`starter` on `GET /v1/messenger`): a workflow's greeting,
/// then a question whose choices are quick replies. It's the same for every user of the
/// app, and nothing is stored until the user answers: send [answer] with the chat's
/// first message ([ConversationsApi.create]'s `starter`), and agent44 writes the
/// greeting, the question and what the workflow says next into the new conversation.
class WorkflowStarter {
  const WorkflowStarter({
    required this.workflow,
    required this.version,
    required this.senderName,
    required this.senderKind,
    required this.messages,
  });

  /// The workflow's id (its slug).
  final String workflow;

  /// The published version shown, sent back so agent44 knows which one the user saw.
  final int version;

  /// Who the messages are from: the AI agent's name, or the workspace's.
  final String senderName;
  final SenderKind senderKind;

  /// The greeting's contents, then the question ([question]).
  final List<MessageContent> messages;

  /// The last message: the question whose choices the chat offers as quick replies.
  PickerContent? get question => switch (messages.lastOrNull) {
    final PickerContent picker => picker,
    _ => null,
  };

  /// What to send back with the first message: [choice] is the tapped quick reply's
  /// value, or null when the user typed (agent44 then matches the text to a choice's label).
  StarterAnswer answer({String? choice}) => StarterAnswer(workflow: workflow, version: version, choice: choice);

  /// Null unless [value] is a starter this SDK can draw.
  static WorkflowStarter? fromJson(Object? value) {
    final json = obj(value);
    if (json == null) return null;
    final workflow = str(json['workflow']);
    final version = integer(json['version']);
    final sender = obj(json['sender']) ?? const {};
    final messages = list(json['messages'], MessageContent.fromJson);
    if (workflow == null || version == null || messages.isEmpty) return null;
    return WorkflowStarter(
      workflow: workflow,
      version: version,
      senderName: strOr(sender['name'], ''),
      senderKind: senderKindFromJson(sender['kind']) ?? SenderKind.workflow,
      messages: messages,
    );
  }
}

/// A [WorkflowStarter] the user answered, sent with the chat's first message.
class StarterAnswer {
  const StarterAnswer({required this.workflow, required this.version, this.choice});

  final String workflow;
  final int version;

  /// The tapped quick reply's value, or null when the user typed their message.
  final String? choice;

  Map<String, Object?> toJson() => {'workflow': workflow, 'version': version, 'choice': choice};

  static StarterAnswer? fromJson(Object? value) {
    final json = obj(value);
    final workflow = json == null ? null : str(json['workflow']);
    final version = json == null ? null : integer(json['version']);
    if (workflow == null || version == null) return null;
    return StarterAnswer(workflow: workflow, version: version, choice: str(json!['choice']));
  }
}
