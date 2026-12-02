import 'dart:convert';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const testKey = 'a44_pub_0123456789abcdef0123456789abcdef0123456789abcdef';
const testDevice = DeviceContext(platform: 'ios', appVersion: '4.2.1', build: '431', bundleId: 'com.example.app');

/// An NDJSON response that sends [lines], then fails with [error] (a dropped connection)
/// or, when it's null, closes. For Ask AI streams cut off mid-answer.
http.StreamedResponse ndjsonThen(List<Object> lines, {Object? error, int statusCode = 200}) => http.StreamedResponse(() async* {
  for (final line in lines) {
    yield utf8.encode('${jsonEncode(line)}\n');
  }
  if (error != null) throw error;
}(), statusCode);

/// What a message sent from the chat posts: [fields], plus the `client_id` it was sent
/// under (a UUID the chat makes, so a retry can't send it twice).
Matcher sentBody(Map<String, Object?> fields) => allOf([
  hasLength(fields.length + 1),
  containsPair('client_id', matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'))),
  for (final MapEntry(:key, :value) in fields.entries) containsPair(key, value),
]);

/// A recorded request.
class Call {
  Call(this.method, this.path, this.query, this.body, {this.headers = const {}});
  final String method;
  final String path;
  final Map<String, String> query;
  final Object? body;

  /// The request's headers, names in lowercase.
  final Map<String, String> headers;
}

typedef Handler = Object? Function(Call call);

/// A fake agent44 API: routes are 'GET /v1/help' → JSON (or a Handler, or an http.Response).
/// A Handler may return a Future to answer late, or an http.StreamedResponse (a fresh one
/// per call) to control the body as it streams.
class FakeApi {
  FakeApi(this.routes);

  final Map<String, Object?> routes;
  final calls = <Call>[];

  /// While true, every request is recorded and then fails as if the device were offline.
  bool offline = false;

  Iterable<Call> called(String method, String path) => calls.where((c) => c.method == method && c.path == path);

  late final http.Client client = MockClient.streaming((request, bodyStream) async {
    final raw = await bodyStream.bytesToString();
    Object? body;
    if (request.headers['content-type']?.startsWith('application/json') ?? false) {
      body = raw.isEmpty ? null : jsonDecode(raw);
    }
    final call = Call(
      request.method,
      request.url.path,
      request.url.queryParameters,
      body,
      headers: {for (final h in request.headers.entries) h.key.toLowerCase(): h.value},
    );
    calls.add(call);
    if (offline) throw http.ClientException('offline', request.url);
    var route = routes['${request.method} ${request.url.path}'];
    if (route is Handler) route = route(call);
    // A handler can hold its answer back (a slow network) by returning a Future.
    if (route is Future<Object?>) route = await route;
    if (route == null) {
      if (!routes.containsKey('${request.method} ${request.url.path}')) {
        return http.StreamedResponse(Stream.value(utf8.encode('{"error":"Not found"}')), 404);
      }
      return http.StreamedResponse(const Stream.empty(), 204);
    }
    if (route is http.StreamedResponse) return route;
    if (route is http.Response) return http.StreamedResponse(Stream.value(route.bodyBytes), route.statusCode, headers: route.headers);
    if (route is List<Object>) {
      // NDJSON lines
      return http.StreamedResponse(Stream.fromIterable(route.map((l) => utf8.encode('${jsonEncode(l)}\n'))), 200);
    }
    return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(route))), 200, headers: {'content-type': 'application/json'});
  });

  Future<Agent44Client> createClient({DeviceContext device = testDevice}) =>
      Agent44Client.create(publicKey: testKey, storage: MemoryStorage(), device: device, httpClient: client);
}

/// [child] as an SDK screen in a MaterialApp.
Widget harness(Agent44Client client, Widget child, {GlobalKey<NavigatorState>? navigatorKey, void Function(BuildContext)? onContactTeam}) =>
    MaterialApp(
      navigatorKey: navigatorKey,
      home: Agent44Scope(client: client, onContactTeam: onContactTeam, child: child),
    );

const messengerJson = {
  'name': 'Akmi',
  'logo_url': null,
  'brand_color': '#2f6bff',
  'team': {'online': true, 'reply_time': 'minutes', 'expected_reply': 'Usually replies in a few minutes'},
  'ai_agent': null,
  'csat': true,
  'messenger': {'greeting': 'Hi there 👋', 'intro': 'Ask us anything.', 'position': 'right', 'show_help': true},
  'help_center': {
    'name': 'Akmi Help',
    'url': 'https://akmi.agent44.ai/help-center',
    'ai_answers': true,
    'search_placeholder': 'Search for help',
  },
};

Map<String, Object?> conversationJson({String id = 'c1', String status = 'open', bool unread = false, bool ratingRequested = false}) => {
  'id': id,
  'subject': null,
  'status': status,
  'channel': 'sdk',
  'created_at': '2026-11-19T10:00:00.000000+00:00',
  'last_message_at': '2026-11-19T10:05:00.000000+00:00',
  'last_message_preview': 'How can I help?',
  'last_message_author': 'teammate',
  'unread': unread,
  'rating': null,
  'rating_requested': ratingRequested,
};

Map<String, Object?> messageJson(
  String id,
  String author,
  String body, {
  String at = '2026-11-19T10:00:00.123456+00:00',
  List<Object> sources = const [],
  Map<String, Object?>? content,
  String? senderKind,
  String? authorName,
}) => {
  'id': id,
  'author': author,
  'author_name': authorName ?? (author == 'user' ? null : (author == 'agent' ? 'Ava' : 'Priya')),
  'sender_kind': ?senderKind,
  'author_avatar_url': null,
  'body': body,
  'attachments': <Object>[],
  'sources': sources,
  'content': ?content,
  'created_at': at,
};
