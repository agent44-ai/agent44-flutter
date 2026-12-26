import '../core/json.dart';

/// Rich content in a chat message: what a workflow sends, or what the app shows
/// locally with [Agent44.showMessage].
///
/// On the wire it's the message's `content` object, with a `type` key.
sealed class MessageContent {
  const MessageContent();

  String get type;

  /// A plain-text version, for previews and screen readers.
  String get summary;

  Map<String, Object?> toJson();

  /// Null for an unknown or malformed type, so newer servers never crash older apps.
  static MessageContent? fromJson(Json json) => switch (json['type']) {
    'text' => TextContent.fromJson(json),
    'file' => FileContent.fromJson(json),
    'animation' => AnimationContent.fromJson(json),
    'audio' => AudioContent.fromJson(json),
    'picker' => PickerContent.fromJson(json),
    'field' => FieldContent.fromJson(json),
    'carousel' => CarouselContent.fromJson(json),
    'confirm' => ConfirmContent.fromJson(json),
    _ => null,
  };
}

class TextContent extends MessageContent {
  const TextContent(this.text);

  final String text;

  @override
  String get type => 'text';
  @override
  String get summary => text;
  @override
  Map<String, Object?> toJson() => {'type': type, 'text': text};

  static TextContent? fromJson(Json json) {
    final text = str(json['text']);
    return text == null ? null : TextContent(text);
  }
}

class FileContent extends MessageContent {
  const FileContent({required this.name, required this.url, required this.mimeType});

  final String name;
  final String url;
  final String mimeType;

  @override
  String get type => 'file';
  @override
  String get summary => name;
  @override
  Map<String, Object?> toJson() => {'type': type, 'name': name, 'url': url, 'mime_type': mimeType};

  static FileContent? fromJson(Json json) {
    final url = str(json['url']);
    if (url == null) return null;
    return FileContent(name: strOr(json['name'], 'file'), url: url, mimeType: strOr(json['mime_type'], 'application/octet-stream'));
  }
}

/// A GIF or other animated image.
class AnimationContent extends MessageContent {
  const AnimationContent({required this.url, this.mimeType = 'image/gif'});

  final String url;
  final String mimeType;

  @override
  String get type => 'animation';
  @override
  String get summary => 'GIF';
  @override
  Map<String, Object?> toJson() => {'type': type, 'url': url, 'mime_type': mimeType};

  static AnimationContent? fromJson(Json json) {
    final url = str(json['url']);
    return url == null ? null : AnimationContent(url: url, mimeType: strOr(json['mime_type'], 'image/gif'));
  }
}

class AudioContent extends MessageContent {
  const AudioContent({required this.url, required this.mimeType, required this.duration});

  final String url;
  final String mimeType;

  /// Length in seconds.
  final int duration;

  @override
  String get type => 'audio';
  @override
  String get summary => 'Audio';
  @override
  Map<String, Object?> toJson() => {'type': type, 'url': url, 'mime_type': mimeType, 'duration': duration};

  static AudioContent? fromJson(Json json) {
    final url = str(json['url']);
    if (url == null) return null;
    return AudioContent(url: url, mimeType: strOr(json['mime_type'], 'audio/mpeg'), duration: integer(json['duration']) ?? 0);
  }
}

/// How a [PickerContent] is drawn.
enum PickerStyle {
  /// Buttons inside the message (the default).
  buttons,

  /// Chips over the message box, for the newest message only, gone once answered.
  quickReplies,
}

/// A question with buttons to choose from. The user's choice is sent as their reply.
class PickerContent extends MessageContent {
  const PickerContent({
    required this.id,
    required this.text,
    required this.choices,
    this.required = false,
    this.style = PickerStyle.buttons,
  });

  /// Your id for the question, reported back in [PickerAnswered].
  final String id;
  final String text;
  final List<PickerChoice> choices;
  final bool required;

  /// Buttons in the message, or quick replies over the message box (`style`).
  final PickerStyle style;

  bool get isQuickReplies => style == PickerStyle.quickReplies;

  /// The choice already made, if any.
  PickerChoice? get selected => choices.where((c) => c.selected).firstOrNull;

  /// This picker with [value] chosen (and nothing else), as agent44 marks an answer.
  PickerContent answered(String value) => PickerContent(
    id: id,
    text: text,
    required: required,
    style: style,
    choices: [for (final c in choices) PickerChoice(value: c.value, label: c.label, icon: c.icon, selected: c.value == value)],
  );

  @override
  String get type => 'picker';
  @override
  String get summary => text;
  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'id': id,
    'text': text,
    'required': required,
    if (isQuickReplies) 'style': 'quick_replies',
    'choices': [for (final c in choices) c.toJson()],
  };

  static PickerContent? fromJson(Json json) {
    final id = str(json['id']);
    final choices = list(json['choices'], PickerChoice.fromJson);
    if (id == null || choices.isEmpty) return null;
    return PickerContent(
      id: id,
      text: strOr(json['text'], ''),
      choices: choices,
      required: boolean(json['required']),
      style: json['style'] == 'quick_replies' ? PickerStyle.quickReplies : PickerStyle.buttons,
    );
  }
}

class PickerChoice {
  const PickerChoice({required this.value, required this.label, this.selected = false, this.icon});

  final String value;
  final String label;
  final bool selected;

  /// An emoji shown before the label.
  final String? icon;

  Map<String, Object?> toJson() => {'value': value, 'label': label, 'selected': selected, if (icon != null) 'icon': icon};

  static PickerChoice? fromJson(Json json) {
    final value = str(json['value']);
    if (value == null) return null;
    return PickerChoice(value: value, label: strOr(json['label'], value), selected: boolean(json['selected']), icon: str(json['icon']));
  }
}

/// A question with a text box (an email, an order number…). The answer is sent as the
/// user's reply.
class FieldContent extends MessageContent {
  const FieldContent({required this.id, required this.text, required this.explain, this.value, this.required = false, this.format});

  /// Your id for the question, reported back in [FieldSubmitted].
  final String id;
  final String text;

  /// The text box's placeholder.
  final String explain;

  /// The answer already given, if any.
  final String? value;
  final bool required;

  /// `email` for a workflow's Email question (draw it with an email keyboard), else null.
  final String? format;

  bool get isEmail => format == 'email';

  /// The same question, answered with [answer].
  FieldContent answered(String answer) =>
      FieldContent(id: id, text: text, explain: explain, required: required, format: format, value: answer);

  @override
  String get type => 'field';
  @override
  String get summary => text;
  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'id': id,
    'text': text,
    'explain': explain,
    'required': required,
    if (value != null) 'value': value,
    if (format != null) 'format': format,
  };

  static FieldContent? fromJson(Json json) {
    final id = str(json['id']);
    if (id == null) return null;
    return FieldContent(
      id: id,
      text: strOr(json['text'], ''),
      explain: strOr(json['explain'], ''),
      value: str(json['value']),
      required: boolean(json['required']),
      format: json['format'] == 'email' ? 'email' : null,
    );
  }
}

/// Cards the user swipes through, each with links.
class CarouselContent extends MessageContent {
  const CarouselContent({required this.text, required this.targets});

  final String text;
  final List<CarouselTarget> targets;

  @override
  String get type => 'carousel';
  @override
  String get summary => text;
  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'text': text,
    'targets': [for (final t in targets) t.toJson()],
  };

  static CarouselContent? fromJson(Json json) {
    final targets = list(json['targets'], CarouselTarget.fromJson);
    return targets.isEmpty ? null : CarouselContent(text: strOr(json['text'], ''), targets: targets);
  }
}

class CarouselTarget {
  const CarouselTarget({required this.title, required this.description, this.image, this.actions = const []});

  final String title;
  final String description;

  /// An image URL for the top of the card.
  final String? image;
  final List<CarouselAction> actions;

  Map<String, Object?> toJson() => {
    'title': title,
    'description': description,
    if (image != null) 'image': image,
    'actions': [for (final a in actions) a.toJson()],
  };

  static CarouselTarget? fromJson(Json json) {
    final title = str(json['title']);
    if (title == null) return null;
    return CarouselTarget(
      title: title,
      description: strOr(json['description'], ''),
      image: str(json['image']),
      actions: list(json['actions'], CarouselAction.fromJson),
    );
  }
}

class CarouselAction {
  const CarouselAction({required this.label, required this.url});

  final String label;
  final String url;

  Map<String, Object?> toJson() => {'label': label, 'url': url};

  static CarouselAction? fromJson(Json json) {
    final url = str(json['url']);
    return url == null ? null : CarouselAction(label: strOr(json['label'], url), url: url);
  }
}

/// Where a [ConfirmContent] card stands.
enum ConfirmStatus {
  /// Waiting for the user's tap, until [ConfirmContent.expiresAt].
  waiting,

  /// The user confirmed; the action is running.
  confirmed,

  /// The action ran.
  done,

  /// The action failed; the team follows up.
  failed,

  /// The user cancelled.
  cancelled,

  /// Nobody answered in time (also any status this version doesn't know).
  expired,
}

/// The AI agent asking the user to confirm an action that changes something for them
/// (cancel a subscription, change a booking). Nothing happens until they tap
/// [confirmLabel]; typing "yes" doesn't count. Answer with
/// `ConversationsApi.confirm`, which returns the card as it then stands.
class ConfirmContent extends MessageContent {
  const ConfirmContent({
    required this.title,
    this.body = '',
    required this.confirmLabel,
    required this.cancelLabel,
    this.expiresAt,
    this.status = ConfirmStatus.waiting,
  });

  final String title;
  final String body;
  final String confirmLabel;
  final String cancelLabel;

  /// When the card stops taking an answer; null when agent44 didn't say.
  final DateTime? expiresAt;
  final ConfirmStatus status;

  /// Whether the buttons still do something at [now].
  bool isOpen([DateTime? now]) => status == ConfirmStatus.waiting && (expiresAt == null || (now ?? DateTime.now()).isBefore(expiresAt!));

  @override
  String get type => 'confirm';
  @override
  String get summary => body.isEmpty ? title : '$title\n$body';
  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'title': title,
    'body': body,
    'confirm_label': confirmLabel,
    'cancel_label': cancelLabel,
    'expires_at': ?expiresAt?.toUtc().toIso8601String(),
    'status': status.name,
  };

  static ConfirmContent? fromJson(Json json) {
    final title = str(json['title']);
    if (title == null) return null;
    final status = json['status'];
    return ConfirmContent(
      title: title,
      body: strOr(json['body'], ''),
      confirmLabel: strOr(json['confirm_label'], 'Confirm'),
      cancelLabel: strOr(json['cancel_label'], 'Cancel'),
      expiresAt: date(json['expires_at']),
      status: ConfirmStatus.values.where((s) => s.name == status).firstOrNull ?? ConfirmStatus.expired,
    );
  }
}

/// The user's answer to a picker or field, sent with their reply message.
class ContentAnswer {
  const ContentAnswer({required this.id, required this.value, this.messageId});

  /// The picker's or field's id.
  final String id;

  /// The choice's value, or the text typed.
  final String value;

  /// The server message that asked, when it came from the server (a workflow).
  final String? messageId;
}
