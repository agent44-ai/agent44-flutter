import '../core/device_context.dart';
import '../core/exceptions.dart';
import '../core/http.dart';
import '../core/identity.dart';
import '../core/json.dart';
import '../core/log.dart';
import '../models/help.dart';

/// The workspace's help center: published articles only, already filtered to this
/// device's platform and app version.
class HelpApi {
  HelpApi(this._http, this._device, this._identity);

  final Agent44Http _http;
  final DeviceContext Function() _device;
  final IdentityStore _identity;

  /// Platform and app version: the server filters articles by them, so they belong in
  /// the URL (and the ETag cache key). No identifier is ever in a URL (LR-21): the
  /// server reads the user id from the `X-A44-User-Id` header that every request
  /// carries, for search, Ask AI, feedback and events too. Reads don't vary per user,
  /// so a cached body is the same for anyone on the device; search isn't cached.
  Map<String, String?> _reader([Map<String, String?> extra = const {}]) => {..._device().targeting(), ...extra};

  /// Null when the workspace has no help center for the app (a 404). Throws
  /// [Agent44Exception] for any other error, offline for example.
  Future<HelpCenterInfo?> info() async {
    try {
      return HelpCenterInfo.fromJson(await _http.getJson('/v1/help'));
    } on Agent44Exception catch (e) {
      if (e.isNotFound) return null;
      rethrow;
    }
  }

  /// All collections of a tab (default: the first), flat; nest them by `parentId`.
  /// Throws [Agent44Exception] when agent44 can't be reached or returns an error.
  Future<List<HelpCollection>> collections({String? tabId}) async {
    final json = await _http.getJson('/v1/help/collections', query: _reader({'tab': tabId}));
    return list(json['collections'], HelpCollection.fromJson);
  }

  /// The articles of a tab or collection, or the featured ones. Throws
  /// [Agent44Exception] when agent44 can't be reached or returns an error.
  Future<List<HelpArticleSummary>> articles({String? tabId, String? collectionId, bool featured = false}) async {
    final json = await _http.getJson(
      '/v1/help/articles',
      query: _reader({'tab': tabId, 'collection': collectionId, 'featured': featured ? '1' : null}),
    );
    return list(json['articles'], HelpArticleSummary.fromJson);
  }

  /// One article with its body. Throws [Agent44Exception] when agent44 can't be
  /// reached or returns an error, a 404 one when the article isn't for this device.
  Future<HelpArticle> article(String id) async {
    final json = await _http.getJson('/v1/help/articles/${Uri.encodeComponent(id)}', query: _reader());
    final article = HelpArticle.fromJson(json);
    if (article == null) throw const Agent44Exception('Article not found', statusCode: 404);
    return article;
  }

  /// Full-text search; up to 20 results. A query under 2 characters returns no
  /// results without asking agent44. Throws [Agent44Exception] when agent44 can't be
  /// reached or returns an error.
  Future<List<HelpArticleSummary>> search(String query) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    final json = await _http.getJson('/v1/help/search', query: _reader({'q': q.length > 200 ? q.substring(0, 200) : q}), cache: false);
    return list(json['results'], HelpArticleSummary.fromJson);
  }

  /// "Was this helpful?": -1, 0 or 1. One per device per article; a later one replaces it.
  /// [rating] is clamped to that range. Throws [Agent44Exception] when agent44 can't
  /// be reached or returns an error.
  Future<void> feedback(String articleId, int rating, {String? comment}) => _http.postJson(
    '/v1/help/articles/${Uri.encodeComponent(articleId)}/feedback',
    body: {
      'rating': rating.clamp(-1, 1),
      'device_id': _identity.anonymousId,
      if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim(),
    },
  );

  /// Records that the article was read. Never throws: a failure is only logged (and
  /// reported to `Agent44.configure`'s `onError`).
  Future<void> trackView(String articleId) => _event('article_view', articleId);

  /// Records a tap on "contact us" (from [articleId], if any). Never throws: a failure
  /// is only logged (and reported to `Agent44.configure`'s `onError`).
  Future<void> trackContactClick([String? articleId]) => _event('contact_click', articleId);

  Future<void> _event(String type, String? articleId) => _http
      .postJson('/v1/help/events', body: {'type': type, 'article_id': ?articleId})
      .then(
        (_) {},
        onError: (Object e, StackTrace stack) => sdkError(Agent44ErrorContext.tracking, e, stack, 'agent44: recording $type failed: $e'),
      );

  /// Ask AI: an answer from the help center, streamed. Always ends with exactly one
  /// [AskDone] or [AskFailed], and never with an error: a dropped connection, a
  /// stall or a stream that closes mid-answer is an [AskFailed] with its [AskFailure].
  Stream<AskEvent> ask(String question) async* {
    final q = question.trim();
    if (q.length < 3) {
      yield const AskFailed(limited: false, message: 'Ask a question of at least 3 characters');
      return;
    }
    AskFailed failed;
    try {
      await for (final event in _http.postNdjson(
        '/v1/help/ask',
        query: _reader(),
        body: {'question': q.length > 300 ? q.substring(0, 300) : q, 'device_id': _identity.anonymousId},
      )) {
        // Null for lines the SDK doesn't know, such as the `{"status":"thinking"}` heartbeat.
        final parsed = parseAskEvent(event);
        if (parsed == null) continue;
        yield parsed;
        if (parsed is AskDone || parsed is AskFailed) return;
      }
      // The server closed the stream without saying it was done: the answer is unfinished.
      failed = const AskFailed(limited: false, message: 'The answer was cut off', reason: AskFailure.interrupted);
      sdkError(Agent44ErrorContext.askAi, const Agent44Exception('The answer was cut off'), null, 'agent44: an Ask AI answer was cut off');
    } on Agent44Exception catch (e, stack) {
      failed = AskFailed(limited: e.isRateLimited, message: e.message, reason: e.isNetworkError ? AskFailure.network : AskFailure.rejected);
      // Over the limits is the help center working as set up, not a failure.
      if (!e.isRateLimited) sdkError(Agent44ErrorContext.askAi, e, stack, 'agent44: Ask AI failed: $e');
    } catch (e, stack) {
      // postNdjson only throws Agent44Exception; this keeps anything else (a bug, a
      // custom http.Client) from escaping as an uncaught error in the host app.
      failed = const AskFailed(limited: false, message: 'Something went wrong', reason: AskFailure.unexpected);
      sdkError(Agent44ErrorContext.askAi, e, stack, 'agent44: Ask AI failed: $e');
    }
    yield failed;
  }

  /// One NDJSON line of `/v1/help/ask` as an event.
  static AskEvent? parseAskEvent(Json json) {
    if (json['sources'] is List) return AskSources(list(json['sources'], AskSource.fromJson));
    if (json['delta'] is String) return AskDelta(json['delta'] as String);
    if (json['done'] == true) return AskDone(answered: boolean(json['answered']), answerId: str(json['answerId']));
    if (json['error'] is String) {
      return AskFailed(limited: json['error'] == 'limit', message: strOr(json['message'], 'AI answers are unavailable right now'));
    }
    return null;
  }
}
