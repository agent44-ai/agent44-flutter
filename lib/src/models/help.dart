import '../content/doc.dart';
import '../core/json.dart';

/// The help center's name and look (`GET /v1/help`).
class HelpCenterInfo {
  const HelpCenterInfo({
    required this.name,
    required this.locale,
    required this.url,
    this.brandColor,
    required this.heroTitle,
    required this.searchPlaceholder,
    required this.aiAnswers,
    required this.aiIntro,
    this.contactUrl,
    required this.contactLabel,
    required this.tabs,
  });

  final String name;
  final String locale;
  final String url;
  final String? brandColor;
  final String heroTitle;
  final String searchPlaceholder;

  /// Ask AI is on for this help center.
  final bool aiAnswers;
  final String aiIntro;
  final String? contactUrl;
  final String contactLabel;

  /// Sections of the help center; the first is home. One tab means no tab bar.
  final List<HelpTab> tabs;

  factory HelpCenterInfo.fromJson(Json json) => HelpCenterInfo(
    name: strOr(json['name'], 'Help'),
    locale: strOr(json['locale'], 'en'),
    url: strOr(json['url'], ''),
    brandColor: str(json['brand_color']),
    heroTitle: strOr(json['hero_title'], 'How can we help?'),
    searchPlaceholder: strOr(json['search_placeholder'], 'Search for articles'),
    aiAnswers: boolean(json['ai_answers']),
    aiIntro: strOr(json['ai_intro'], ''),
    contactUrl: str(json['contact_url']),
    contactLabel: strOr(json['contact_label'], 'Contact us'),
    tabs: list(json['tabs'], HelpTab.fromJson),
  );
}

class HelpTab {
  const HelpTab({required this.id, required this.name});
  final String id;
  final String name;

  static HelpTab? fromJson(Json json) {
    final id = str(json['id']);
    return id == null ? null : HelpTab(id: id, name: strOr(json['name'], ''));
  }
}

class HelpCollection {
  const HelpCollection({
    required this.id,
    this.tabId,
    this.parentId,
    required this.name,
    this.description,
    this.icon,
    required this.articleCount,
  });

  final String id;
  final String? tabId;

  /// The parent collection for a sub-collection (up to three levels).
  final String? parentId;
  final String name;
  final String? description;
  final String? icon;
  final int articleCount;

  static HelpCollection? fromJson(Json json) {
    final id = str(json['id']);
    if (id == null) return null;
    return HelpCollection(
      id: id,
      tabId: str(json['tab_id']),
      parentId: str(json['parent_id']),
      name: strOr(json['name'], ''),
      description: str(json['description']),
      icon: str(json['icon']),
      articleCount: integer(json['article_count']) ?? 0,
    );
  }
}

/// An article in a list or search result.
class HelpArticleSummary {
  const HelpArticleSummary({
    required this.id,
    required this.title,
    this.excerpt,
    this.tabId,
    this.collectionId,
    required this.featured,
    this.updatedAt,
    required this.url,
    this.snippet,
  });

  /// The article's public id (10 characters).
  final String id;
  final String title;
  final String? excerpt;
  final String? tabId;
  final String? collectionId;
  final bool featured;
  final DateTime? updatedAt;

  /// The article's web page.
  final String url;

  /// Search results only: text around the match, with matches between « and ».
  final String? snippet;

  static HelpArticleSummary? fromJson(Json json) {
    final id = str(json['id']);
    if (id == null) return null;
    return HelpArticleSummary(
      id: id,
      title: strOr(json['title'], ''),
      excerpt: str(json['excerpt']),
      tabId: str(json['tab_id']),
      collectionId: str(json['collection_id']),
      featured: boolean(json['featured']),
      updatedAt: date(json['updated_at']),
      url: strOr(json['url'], ''),
      snippet: str(json['snippet']),
    );
  }
}

class HelpHeading {
  const HelpHeading({required this.id, required this.text, required this.level});
  final String id;
  final String text;
  final int level;

  static HelpHeading? fromJson(Json json) {
    final id = str(json['id']);
    return id == null ? null : HelpHeading(id: id, text: strOr(json['text'], ''), level: integer(json['level']) ?? 2);
  }
}

/// A whole article, ready to render natively with [DocView].
class HelpArticle {
  const HelpArticle({required this.summary, this.author, required this.headings, required this.doc, required this.media});

  final HelpArticleSummary summary;
  final String? author;
  final List<HelpHeading> headings;
  final Doc doc;
  final MediaResolver media;

  String get id => summary.id;
  String get title => summary.title;

  static HelpArticle? fromJson(Json json) {
    final summary = HelpArticleSummary.fromJson(json);
    if (summary == null) return null;
    final author = json['author'];
    return HelpArticle(
      summary: summary,
      author: author is String ? author : str(obj(author)?['name']),
      headings: list(json['headings'], HelpHeading.fromJson),
      doc: Doc.fromJson(json['doc']),
      media: MediaResolver.fromJson(json),
    );
  }
}

/// One event of an Ask AI answer, as it streams in.
sealed class AskEvent {
  const AskEvent();
}

/// The articles the answer is drawn from. A second, empty [AskSources] after text has
/// streamed means the model declined: clear what was shown.
class AskSources extends AskEvent {
  const AskSources(this.sources);
  final List<AskSource> sources;
}

/// More answer text. Cites sources as `[n]`.
class AskDelta extends AskEvent {
  const AskDelta(this.text);
  final String text;
}

class AskDone extends AskEvent {
  const AskDone({required this.answered, this.answerId});

  /// False when nothing in the help center answers the question: offer to contact the team.
  final bool answered;
  final String? answerId;
}

/// The answer couldn't be given. Ends the stream, like [AskDone]; any [AskDelta] text
/// before it is an unfinished answer, so offer to ask again.
class AskFailed extends AskEvent {
  const AskFailed({required this.limited, required this.message, this.reason = AskFailure.rejected});

  /// The reader asked too many questions (try again later), rather than a failure.
  final bool limited;

  /// What went wrong, in English. For [AskFailure.rejected] it's the server's own
  /// sentence, safe to show; for the others, show your own text for [reason].
  final String message;
  final AskFailure reason;
}

/// Why an Ask AI answer ended in [AskFailed].
enum AskFailure {
  /// The server turned the question down or couldn't answer it (including [AskFailed.limited]);
  /// [AskFailed.message] says why.
  rejected,

  /// agent44 couldn't be reached, or the connection dropped or stalled mid-answer.
  network,

  /// The answer stopped before it finished: the server closed the stream without a final event.
  interrupted,

  /// Something unexpected went wrong in the SDK.
  unexpected,
}

class AskSource {
  const AskSource({required this.n, required this.title, required this.href, this.heading, this.articleId});
  final int n;
  final String title;
  final String href;
  final String? heading;

  /// The article's public id, to open it with [Agent44.showArticle].
  final String? articleId;

  static AskSource? fromJson(Json json) {
    final n = integer(json['n']);
    final href = str(json['href']);
    if (n == null || href == null) return null;
    return AskSource(
      n: n,
      title: strOr(json['title'], ''),
      href: href,
      heading: str(json['heading']),
      articleId: str(json['publicId']) ?? publicArticleId(href),
    );
  }
}

final _articlePath = RegExp(r'/help-center/articles/([0-9a-z]{10})(?:-[^/?#]*)?(?:[?#].*)?$');

/// The public id in a help center article URL (`…/help-center/articles/<id>-<slug>`).
String? publicArticleId(String href) => _articlePath.firstMatch(href)?.group(1);
