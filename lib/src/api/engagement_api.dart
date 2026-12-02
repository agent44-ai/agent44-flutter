import '../content/doc.dart';
import '../core/device_context.dart';
import '../core/exceptions.dart';
import '../core/http.dart';
import '../core/identity.dart';
import '../core/json.dart';
import '../core/log.dart';
import '../models/conversation.dart';
import '../models/engagement.dart';

/// Changelog, posts and in-app messages (force updates, What's New, announcements, chats).
class EngagementApi {
  EngagementApi(this._http, this._device, this._identity);

  final Agent44Http _http;
  final DeviceContext Function() _device;
  final IdentityStore _identity;

  /// What this app can show beyond the basics, sent to `/v1/prompts` as `caps`: agent44
  /// leaves out a message that needs one that isn't here. `Agent44.configure` sets the
  /// ones its screens handle (`survey`, `triggers`, `deep_link` with deep link schemes,
  /// `push_prompt` with a permission callback). Drawing messages yourself? Add what you
  /// handle.
  Set<String> capabilities = const {};

  /// Whether this device already allows notifications: messages whose button asks for
  /// that permission are then left out.
  bool Function() pushGranted = _never;
  static bool _never() => false;

  /// Newest first. Pass [ChangelogPage.nextBefore] as [before] for the next page.
  /// Throws [Agent44Exception] when agent44 can't be reached or returns an error.
  Future<ChangelogPage> changelog({String? before, int limit = 10, bool withDoc = true}) async {
    final json = await _http.getJson(
      '/v1/changelog',
      query: {..._device().targeting(), 'before': before, 'limit': '${limit.clamp(1, 30)}', 'doc': withDoc ? null : '0'},
    );
    return ChangelogPage.fromJson(json);
  }

  /// One changelog entry. Throws [Agent44Exception] when agent44 can't be reached or
  /// returns an error, a 404 one when the entry isn't for this device.
  Future<(ChangelogEntry, MediaResolver)> changelogEntry(String id) async {
    final json = await _http.getJson('/v1/changelog/${Uri.encodeComponent(id)}', query: _device().targeting());
    final entry = ChangelogEntry.fromJson(json);
    if (entry == null) throw const Agent44Exception('Entry not found', statusCode: 404);
    return (entry, MediaResolver.fromJson(json));
  }

  /// The posts for this device. Throws [Agent44Exception] when agent44 can't be
  /// reached or returns an error.
  Future<(List<Post>, MediaResolver)> posts({bool withDoc = false}) async {
    final json = await _http.getJson('/v1/posts', query: {..._device().targeting(), 'doc': withDoc ? null : '0'});
    return (list(json['posts'], Post.fromJson), MediaResolver.fromJson(json));
  }

  /// One post. Throws [Agent44Exception] when agent44 can't be reached or returns an
  /// error, a 404 one when the post isn't for this device.
  Future<(Post, MediaResolver)> post(String id) async {
    final json = await _http.getJson('/v1/posts/${Uri.encodeComponent(id)}', query: _device().targeting());
    final post = Post.fromJson(json);
    if (post == null) throw const Agent44Exception('Post not found', statusCode: 404);
    return (post, MediaResolver.fromJson(json));
  }

  /// The in-app messages to show now, most important first (show only the first).
  ///
  /// Sends the device's system (`os_version`, and `os_api_level` on Android), so the
  /// server leaves out an update whose new build this device can't install: a force
  /// update would otherwise lock the user out. Servers that don't know them ignore them.
  /// Throws [Agent44Exception] when agent44 can't be reached or returns an error.
  Future<List<InAppMessage>> inAppMessages() async {
    final device = _device();
    final json = await _http.getJson(
      '/v1/prompts',
      query: {
        'platform': device.platform,
        'app_version': device.appVersion,
        'previous_version': _identity.previousVersion,
        'os_version': device.osVersion,
        'os_api_level': device.osApiLevel?.toString(),
        'caps': capabilities.isEmpty ? null : (capabilities.toList()..sort()).join(','),
        'push': pushGranted() ? 'granted' : null,
      },
    );
    final media = MediaResolver.fromJson(json);
    return list(json['prompts'], (j) => InAppMessage.fromJson(j, media));
  }

  /// Records what the viewer did. Never throws: events are best effort, and a failure
  /// is only logged (and reported to `Agent44.configure`'s `onError`).
  Future<void> track(String messageId, InAppMessageEvent event) => _http
      .postJson(
        '/v1/prompts/${Uri.encodeComponent(messageId)}/events',
        body: {'type': event.name, if (_device().appVersion != null) 'app_version': _device().appVersion},
      )
      .then(
        (_) {},
        onError: (Object e, StackTrace stack) =>
            sdkError(Agent44ErrorContext.tracking, e, stack, 'agent44: recording ${event.name} for in-app message $messageId failed: $e'),
      );

  /// Sends the viewer's answer to a survey message: [score] for an NPS (0–10) or a
  /// rating (1–5), [choice] the index of the option picked, [comment] what they wrote.
  /// At least one of them. A second call adds what the first left out (a comment after
  /// the score). agent44 counts it as the message's click, so don't [track] one too.
  ///
  /// Throws [ArgumentError] with nothing to send, and [Agent44Exception] when agent44
  /// can't be reached or refuses the answer (422 when it doesn't fit the survey).
  Future<void> respondToSurvey(String messageId, {int? score, int? choice, String? comment}) async {
    final text = comment?.trim();
    if (score == null && choice == null && (text == null || text.isEmpty)) {
      throw ArgumentError('Give a score, a choice or a comment.');
    }
    await _http.postJson(
      '/v1/prompts/${Uri.encodeComponent(messageId)}/response',
      body: {
        'score': ?score,
        'choice': ?choice,
        if (text != null && text.isNotEmpty) 'comment': text,
        if (_device().appVersion != null) 'app_version': _device().appVersion,
      },
    );
  }

  /// What this session has already reported for analytics (`<kind>:<id>:<event>`).
  final _reported = <String>{};

  /// Counts a changelog update for the dashboard's analytics: [InAppMessageEvent.shown]
  /// when it's on screen (in the list, or as the home's card), [InAppMessageEvent.clicked]
  /// when the user opens it. Each is sent once per update and session. Never throws.
  Future<void> trackChangelog(String entryId, InAppMessageEvent event) {
    if (event == InAppMessageEvent.dismissed || !_reported.add('changelog:$entryId:${event.name}')) return Future.value();
    return _http
        .postJson(
          '/v1/changelog/${Uri.encodeComponent(entryId)}/events',
          body: {'type': event.name, if (_device().appVersion != null) 'app_version': _device().appVersion},
        )
        .then(
          (_) {},
          onError: (Object e, StackTrace stack) {
            // A workspace whose server doesn't count changelog views yet: not a failure.
            if (e is Agent44Exception && e.statusCode == 404) return;
            sdkError(Agent44ErrorContext.tracking, e, stack, 'agent44: recording ${event.name} for changelog update $entryId failed: $e');
          },
        );
  }

  /// Counts a post the same way: `shown` when its card is on screen, `clicked` when it's
  /// opened. Once per post and session. Never throws.
  Future<void> trackPost(String postId, InAppMessageEvent event) =>
      _reported.add('post:$postId:${event.name}') ? track(postId, event) : Future.value();

  /// Replies to a chat message: opens a conversation (the teammate's message, then this).
  /// Throws [Agent44Exception] when agent44 can't be reached or returns an error.
  Future<ConversationThread> replyToChat(String messageId, String body) async {
    final json = await _http.postJson('/v1/prompts/${Uri.encodeComponent(messageId)}/reply', body: {'body': body});
    final thread = json == null ? null : ConversationThread.fromJson(json);
    if (thread == null) throw const Agent44Exception('Unexpected response');
    return thread;
  }
}
