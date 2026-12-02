import '../content/doc.dart';
import '../core/json.dart';

/// A changelog update (`/v1/changelog`).
class ChangelogEntry {
  const ChangelogEntry({
    required this.id,
    required this.title,
    this.excerpt,
    required this.labels,
    this.version,
    required this.publishedAt,
    this.image,
    this.url,
    this.doc,
  });

  final String id;
  final String title;
  final String? excerpt;

  /// `new`, `improved` and/or `fixed`.
  final List<String> labels;
  final String? version;
  final DateTime publishedAt;

  /// The update's main image, shown above its title: an absolute URL, or null.
  final String? image;

  /// The web page, when the public changelog is on.
  final String? url;

  /// The body; null when listed with `doc: false`.
  final Doc? doc;

  static ChangelogEntry? fromJson(Json json) {
    final id = str(json['id']);
    if (id == null) return null;
    return ChangelogEntry(
      id: id,
      title: strOr(json['title'], ''),
      excerpt: str(json['excerpt']),
      labels: strings(json['labels']),
      version: str(json['version']),
      publishedAt: date(json['published_at']) ?? DateTime.now(),
      image: str(json['image']),
      url: str(json['url']),
      doc: json['doc'] == null ? null : Doc.fromJson(json['doc']),
    );
  }
}

class ChangelogPage {
  const ChangelogPage({required this.entries, this.nextBefore, required this.media});
  final List<ChangelogEntry> entries;

  /// Pass as `before` for the next page; null when there's no more.
  final String? nextBefore;
  final MediaResolver media;

  factory ChangelogPage.fromJson(Json json) => ChangelogPage(
    entries: list(json['entries'], ChangelogEntry.fromJson),
    nextBefore: str(json['next_before']),
    media: MediaResolver.fromJson(json),
  );
}

enum PostDisplay { snippet, full }

/// News shown on the messenger's home (`/v1/posts`).
class Post {
  const Post({required this.id, required this.title, this.excerpt, required this.display, required this.publishedAt, this.image, this.doc});
  final String id;
  final String title;
  final String? excerpt;

  /// `full` opens the post by itself once.
  final PostDisplay display;
  final DateTime publishedAt;

  /// The post's main image, shown above its title: an absolute URL, or null.
  final String? image;
  final Doc? doc;

  static Post? fromJson(Json json) {
    final id = str(json['id']);
    if (id == null) return null;
    return Post(
      id: id,
      title: strOr(json['title'], ''),
      excerpt: str(json['excerpt']),
      display: json['display'] == 'full' ? PostDisplay.full : PostDisplay.snippet,
      publishedAt: date(json['published_at']) ?? DateTime.now(),
      image: str(json['image']),
      doc: json['doc'] == null ? null : Doc.fromJson(json['doc']),
    );
  }
}

/// What an in-app message is. On the wire these come from `/v1/prompts`.
enum InAppMessageKind { forceUpdate, recommendedUpdate, whatsNew, announcement, chat, survey }

/// How it's drawn.
enum InAppMessageStyle { modal, sheet, banner }

/// How often it may show: the server already filters by the viewer's history.
enum InAppMessageFrequency { once, everyLaunch, untilClicked }

/// What the primary button does. [deepLink] opens `url` with the app's own scheme;
/// [requestPush] asks the system for notification permission; [openChat] opens the messenger
/// on a new chat, where the workspace's AI agent answers first when it's on.
enum InAppMessageAction { dismiss, openStore, url, openChangelog, deepLink, requestPush, openChat }

/// What a survey asks for: a 0–10 score, 1–5 stars, one of its options, or words.
enum InAppSurveyKind { nps, rating, choice, text }

/// The question a survey message asks (its `title` is the question).
class InAppSurvey {
  const InAppSurvey({required this.kind, this.options = const [], this.comment = false, this.storeThreshold});

  final InAppSurveyKind kind;

  /// The choices of a [InAppSurveyKind.choice] survey; an answer is the index of one.
  final List<String> options;

  /// Whether to offer an optional written follow-up.
  final bool comment;

  /// A [InAppSurveyKind.rating] at or above this (4 or 5) is offered the store page
  /// afterwards; null never offers it.
  final int? storeThreshold;

  /// The lowest and highest score, or null when the survey takes none.
  (int, int)? get scoreRange => switch (kind) {
    InAppSurveyKind.nps => (0, 10),
    InAppSurveyKind.rating => (1, 5),
    _ => null,
  };

  static InAppSurvey? fromJson(Object? value) {
    final json = obj(value);
    if (json == null) return null;
    final kind = switch (json['kind']) {
      'nps' => InAppSurveyKind.nps,
      'rating' => InAppSurveyKind.rating,
      'choice' => InAppSurveyKind.choice,
      'text' => InAppSurveyKind.text,
      _ => null,
    };
    if (kind == null) return null;
    final options = strings(json['options']);
    // A choice with nothing to choose from can't be answered.
    if (kind == InAppSurveyKind.choice && options.isEmpty) return null;
    final threshold = json['store_threshold'];
    return InAppSurvey(
      kind: kind,
      options: options,
      comment: boolean(json['comment'], false),
      storeThreshold: kind == InAppSurveyKind.rating && (threshold == 4 || threshold == 5) ? threshold as int : null,
    );
  }
}

class InAppMessageButton {
  const InAppMessageButton({required this.label, this.action = InAppMessageAction.dismiss, this.url});
  final String label;
  final InAppMessageAction action;
  final String? url;
}

class InAppMessageSender {
  const InAppMessageSender({required this.name, this.avatarUrl});
  final String name;
  final String? avatarUrl;
}

/// The changelog update a What's New message shows.
class InAppMessageEntry {
  const InAppMessageEntry({required this.id, required this.title, this.version, required this.labels, required this.doc, this.url});
  final String id;
  final String title;
  final String? version;
  final List<String> labels;
  final Doc doc;
  final String? url;
}

/// An in-app message: a force or recommended update, What's New, an announcement
/// (modal, sheet or banner) or a chat from a teammate. Text is plain, never HTML.
class InAppMessage {
  const InAppMessage({
    required this.id,
    required this.kind,
    required this.style,
    required this.title,
    required this.body,
    this.imageUrl,
    required this.primary,
    this.secondary,
    required this.dismissible,
    required this.frequency,
    this.latestVersion,
    this.storeUrl,
    this.sender,
    this.entry,
    this.triggerEvent,
    this.survey,
    required this.media,
  });

  final String id;
  final InAppMessageKind kind;
  final InAppMessageStyle style;
  final String title;
  final String body;
  final String? imageUrl;
  final InAppMessageButton primary;
  final InAppMessageButton? secondary;

  /// False only for force updates: no close button, no back gesture.
  final bool dismissible;
  final InAppMessageFrequency frequency;
  final String? latestVersion;
  final String? storeUrl;
  final InAppMessageSender? sender;
  final InAppMessageEntry? entry;

  /// When set, the message isn't for launch: it shows when the app tracks an event with
  /// this name (`Agent44.trackEvent`), compared without case.
  final String? triggerEvent;

  /// The question, for [InAppMessageKind.survey].
  final InAppSurvey? survey;
  final MediaResolver media;

  static InAppMessage? fromJson(Json json, MediaResolver media) {
    final id = str(json['id']);
    final kind = switch (json['kind']) {
      'force_update' => InAppMessageKind.forceUpdate,
      'recommended_update' => InAppMessageKind.recommendedUpdate,
      'whats_new' => InAppMessageKind.whatsNew,
      'announcement' => InAppMessageKind.announcement,
      'chat' => InAppMessageKind.chat,
      'survey' => InAppMessageKind.survey,
      _ => null,
    };
    // A kind this SDK version doesn't know is skipped rather than drawn wrong.
    if (id == null || kind == null) return null;
    final survey = kind == InAppMessageKind.survey ? InAppSurvey.fromJson(json['survey']) : null;
    // A survey whose question this SDK version can't ask is skipped too.
    if (kind == InAppMessageKind.survey && survey == null) return null;
    final primary = obj(json['primary']) ?? const {};
    final secondary = obj(json['secondary']);
    final sender = obj(json['sender']);
    final entry = obj(json['entry']);
    return InAppMessage(
      id: id,
      kind: kind,
      style: switch (json['style']) {
        'sheet' => InAppMessageStyle.sheet,
        'banner' => InAppMessageStyle.banner,
        _ => InAppMessageStyle.modal,
      },
      title: strOr(json['title'], ''),
      body: strOr(json['body'], ''),
      imageUrl: str(json['image_url']),
      primary: InAppMessageButton(
        label: strOr(primary['label'], 'OK'),
        action: switch (primary['action']) {
          'open_store' => InAppMessageAction.openStore,
          'url' => InAppMessageAction.url,
          'open_changelog' => InAppMessageAction.openChangelog,
          'deep_link' => InAppMessageAction.deepLink,
          'request_push' => InAppMessageAction.requestPush,
          'open_chat' => InAppMessageAction.openChat,
          _ => InAppMessageAction.dismiss,
        },
        url: str(primary['url']),
      ),
      secondary: secondary == null ? null : InAppMessageButton(label: strOr(secondary['label'], 'Not now')),
      dismissible: boolean(json['dismissible'], kind != InAppMessageKind.forceUpdate),
      frequency: switch (json['frequency']) {
        'every_launch' => InAppMessageFrequency.everyLaunch,
        'until_clicked' => InAppMessageFrequency.untilClicked,
        _ => InAppMessageFrequency.once,
      },
      latestVersion: str(json['latest_version']),
      storeUrl: str(json['store_url']),
      sender: sender == null ? null : InAppMessageSender(name: strOr(sender['name'], ''), avatarUrl: str(sender['avatar_url'])),
      entry: entry == null || str(entry['id']) == null
          ? null
          : InAppMessageEntry(
              id: str(entry['id'])!,
              title: strOr(entry['title'], ''),
              version: str(entry['version']),
              labels: strings(entry['labels']),
              doc: Doc.fromJson(entry['doc']),
              url: str(entry['url']),
            ),
      triggerEvent: str(obj(json['trigger'])?['event']),
      survey: survey,
      media: media,
    );
  }
}

/// What a viewer did with an in-app message or post.
enum InAppMessageEvent { shown, clicked, dismissed }
