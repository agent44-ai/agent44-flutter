// ignore_for_file: avoid_print
// Runs the SDK client against a real agent44 API. Skipped unless both are set:
//
//   A44_LIVE_URL=http://api.agent44.localhost:5173 A44_LIVE_KEY=a44_pub_… flutter test test/live
//
// Use a local or staging workspace: it creates a contact, conversations and messages.
import 'dart:io';
import 'dart:typed_data';

import 'package:agent44/agent44.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  final url = Platform.environment['A44_LIVE_URL'];
  final key = Platform.environment['A44_LIVE_KEY'];
  final skip = url == null || key == null ? 'Set A44_LIVE_URL and A44_LIVE_KEY to run against a live API' : null;
  // The platform of the key's app: ios (default) or android.
  final platform = Platform.environment['A44_LIVE_PLATFORM'] ?? 'ios';

  // A 1×1 PNG.
  final png = Uint8List.fromList([
    137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13,
    73, //
    68, 65, 84, 120, 156, 99, 248, 15, 4, 0, 9, 251, 3, 253, 227, 85, 242, 156, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
  ]);

  test('the whole SDK API, end to end', () async {
    final storage = MemoryStorage();
    final client = await Agent44Client.create(
      publicKey: key!,
      apiBaseUrl: Uri.parse(url!),
      storage: storage,
      httpClient: _NoProxyClient(),
      device: DeviceContext(
        platform: platform,
        appVersion: '4.2.1',
        build: '431',
        osVersion: '18.1',
        deviceModel: 'Test phone',
        locale: 'en-GB',
      ),
    );
    print('anonymous id: ${client.identity.anonymousId}');

    await client.ping(attributes: {'plan': 'pro', 'trial': true});
    await client.setAttributes({'trial': null, 'seats': 3});

    final settings = await client.conversations.settings();
    expect(settings.name, isNotEmpty);

    final thread = await client.conversations.create(body: 'Live test: my purchase failed');
    expect(thread.messages.single.body, 'Live test: my purchase failed');
    final id = thread.conversation.id;

    final upload = await client.conversations.upload(bytes: png, filename: 'screenshot.png', contentType: 'image/png');
    final sent = await client.conversations.send(id, body: 'Here is a screenshot', attachmentIds: [upload.id]);
    expect(sent.attachments.single.name, 'screenshot.png');

    final full = await client.conversations.get(id);
    expect(full.messages, hasLength(2));
    final since = await client.conversations.get(id, since: full.messages.last.createdAtRaw);
    expect(since.messages, isEmpty, reason: '?since= with the exact created_at returns only newer messages');
    final again = await client.conversations.get(id);
    expect(again.messages, hasLength(2), reason: 'a 304 returns the remembered body');

    final image = await _NoProxyClient().get(Uri.parse(sent.attachments.single.url));
    expect(image.statusCode, 200);
    expect(image.headers['content-type'], 'image/png');

    await client.conversations.markRead(id);
    await expectLater(client.conversations.rate(id, 5), throwsA(isA<Agent44Exception>().having((e) => e.statusCode, 'status', 409)));

    final help = await client.help.info();
    print('help center: ${help?.name ?? 'none'}');
    final messages = await client.engagement.inAppMessages();
    print('in-app messages: ${messages.length}');
    final changelog = await client.engagement.changelog();
    print('changelog entries: ${changelog.entries.length}');

    // Push devices (/v1/push/devices): iOS registers a hex APNs token with its environment,
    // Android an FCM token without one. `kept` stays registered so its row can be checked;
    // `removed` is registered, moved to the signed-in user, then removed.
    final suffix = client.identity.anonymousId;
    final kept = platform == 'ios' ? '${suffix}aa$suffix' : 'fcm-live:kept_$suffix';
    final removed = platform == 'ios' ? '${suffix}bb$suffix' : 'fcm-live:removed_$suffix';
    final environment = platform == 'ios' ? 'sandbox' : null;
    await client.devices.register(kept, environment: environment);
    await client.devices.register(removed, environment: environment, enabled: false);
    await client.identify(
      Agent44User(userId: 'live-user-${client.identity.anonymousId.substring(0, 8)}', email: 'live-user@example.test', name: 'Live Tester'),
    );
    await client.devices.register(removed, environment: environment);
    final mine = await client.conversations.list();
    expect(mine.map((c) => c.id), contains(id), reason: 'signing in keeps the anonymous conversation');
    await client.devices.unregister(removed);
    print('push tokens: kept $kept, removed $removed');
    print('identified as ${client.identity.userId}, conversation $id');
    client.close();
  }, skip: skip);
}

/// Talks to a local server directly, past any HTTPS proxy in the environment, and
/// reaches `*.localhost` hosts (which don't resolve everywhere) on 127.0.0.1.
class _NoProxyClient extends http.BaseClient {
  final _inner = HttpClient()..findProxy = (_) => 'DIRECT';
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final local = request.url.host.endsWith('.localhost');
    // finalize() first: a multipart request sets its Content-Type (with the boundary) there.
    final bytes = await request.finalize().toBytes();
    final req = await _inner.openUrl(request.method, local ? request.url.replace(host: '127.0.0.1') : request.url);
    request.headers.forEach(req.headers.set);
    if (local) req.headers.host = request.url.host;
    req.followRedirects = false;
    req.contentLength = bytes.length;
    req.add(bytes);
    final res = await req.close();
    final headers = <String, String>{};
    res.headers.forEach((name, values) => headers[name] = values.join(','));
    return http.StreamedResponse(res, res.statusCode, headers: headers, contentLength: res.contentLength < 0 ? null : res.contentLength);
  }
}
