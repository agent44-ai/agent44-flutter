import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/core/http.dart';
import 'package:agent44/src/core/identity.dart';
import 'package:agent44/src/core/log.dart' show debugAgent44ReleaseMode;
import 'package:flutter/foundation.dart' show DebugPrintCallback, debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api.dart' show ndjsonThen;

const key = 'a44_pub_0123456789abcdef0123456789abcdef0123456789abcdef';
const device = DeviceContext(
  platform: 'ios',
  appVersion: '4.2.1',
  build: '431',
  osVersion: '18.1',
  deviceModel: 'iPhone 16',
  locale: 'en-GB',
);

void main() {
  group('Agent44Http', () {
    test('sends the key and identity headers', () async {
      late http.Request seen;
      final api = Agent44Http(
        baseUri: Uri.parse('https://api.example.test/'),
        publicKey: key,
        identityHeaders: () => {'X-A44-Anonymous-Id': 'anon12345', 'X-A44-User-Id': 'u_1'},
        platform: 'ios',
        client: MockClient((request) async {
          seen = request;
          return http.Response('{"ok":true}', 200);
        }),
      );
      await api.getJson('/v1/messenger');
      expect(seen.headers['X-A44-SDK'], 'flutter');
      expect(seen.headers['X-A44-SDK-Version'], sdkVersion);
      expect(seen.headers['X-A44-Platform'], 'ios');
      expect(seen.url.toString(), 'https://api.example.test/v1/messenger');
      expect(seen.headers['Authorization'], 'Bearer $key');
      expect(seen.headers['X-A44-Anonymous-Id'], 'anon12345');
      expect(seen.headers['X-A44-User-Id'], 'u_1');
    });

    test('drops empty query values and encodes the rest', () {
      final api = Agent44Http(baseUri: Uri.parse('https://api.example.test'), publicKey: key, identityHeaders: () => {});
      final url = api.uri('/v1/conversations/x', {'since': '2026-11-19T10:00:00.123456+00:00', 'empty': '', 'none': null});
      expect(url.query, 'since=2026-11-19T10%3A00%3A00.123456%2B00%3A00');
    });

    test('remembers ETags and returns the cached body on 304', () async {
      var calls = 0;
      final api = Agent44Http(
        baseUri: Uri.parse('https://api.example.test'),
        publicKey: key,
        identityHeaders: () => {},
        client: MockClient((request) async {
          calls++;
          if (request.headers['If-None-Match'] == 'W/"abc"') return http.Response('', 304);
          return http.Response('{"value":1}', 200, headers: {'etag': 'W/"abc"'});
        }),
      );
      expect(await api.getJson('/v1/help'), {'value': 1});
      expect(await api.getJson('/v1/help'), {'value': 1});
      expect(calls, 2);
    });

    test('turns {"error"} into Agent44Exception with the status', () async {
      final api = Agent44Http(
        baseUri: Uri.parse('https://api.example.test'),
        publicKey: key,
        identityHeaders: () => {},
        client: MockClient((_) async => http.Response('{"error":"You\'re sending messages too fast. Wait a moment."}', 429)),
      );
      final error = await api
          .postJson('/v1/conversations/1/messages', body: {'body': 'hi'})
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(error, isA<Agent44Exception>());
      final e = error! as Agent44Exception;
      expect(e.statusCode, 429);
      expect(e.isRateLimited, isTrue);
      expect(e.message, startsWith('You\'re sending messages too fast'));
    });

    test('retries GETs on 5xx but never retries writes', () async {
      var gets = 0, posts = 0;
      final api = Agent44Http(
        baseUri: Uri.parse('https://api.example.test'),
        publicKey: key,
        identityHeaders: () => {},
        backoff: (_) => Duration.zero,
        client: MockClient((request) async {
          if (request.method == 'GET') {
            gets++;
            return gets < 3 ? http.Response('{"error":"down"}', 503) : http.Response('{}', 200);
          }
          posts++;
          return http.Response('{"error":"down"}', 503);
        }),
      );
      await api.getJson('/v1/help');
      expect(gets, 3);
      await expectLater(api.postJson('/v1/conversations', body: {}), throwsA(isA<Agent44Exception>()));
      expect(posts, 1);
    });

    test('DELETE sends a JSON body, never retries, and fails with Agent44Exception', () async {
      final seen = <http.Request>[];
      var status = 204;
      final api = Agent44Http(
        baseUri: Uri.parse('https://api.example.test'),
        publicKey: key,
        identityHeaders: () => {'X-A44-User-Id': 'u_1'},
        backoff: (_) => Duration.zero,
        client: MockClient((request) async {
          seen.add(request);
          return status == 204 ? http.Response('', 204) : http.Response('{"error":"down"}', status);
        }),
      );
      await api.delete('/v1/push/devices', body: {'token': 'tok'});
      final request = seen.single;
      expect(request.method, 'DELETE');
      expect(request.url.toString(), 'https://api.example.test/v1/push/devices');
      expect(request.headers['Content-Type'], startsWith('application/json'));
      expect(request.headers['X-A44-User-Id'], 'u_1');
      expect(jsonDecode(request.body), {'token': 'tok'});

      status = 503;
      await expectLater(api.delete('/v1/push/devices', body: {'token': 'tok'}), throwsA(isA<Agent44Exception>()));
      expect(seen, hasLength(2), reason: 'writes never retry');

      await expectLater(api.delete('/v1/push/devices', body: {'at': DateTime(2026)}), throwsArgumentError);
      expect(seen, hasLength(2), reason: 'a body that can\'t be encoded is never sent');

      final offline = Agent44Http(
        baseUri: Uri.parse('https://api.example.test'),
        publicKey: key,
        identityHeaders: () => {},
        client: MockClient((_) async => throw http.ClientException('offline')),
      );
      await expectLater(
        offline.delete('/v1/push/devices', body: {'token': 'tok'}),
        throwsA(isA<Agent44Exception>().having((e) => e.isNetworkError, 'isNetworkError', isTrue)),
      );
    });

    test('reads newline-delimited JSON', () async {
      final api = Agent44Http(
        baseUri: Uri.parse('https://api.example.test'),
        publicKey: key,
        identityHeaders: () => {},
        client: MockClient.streaming(
          (request, _) async => http.StreamedResponse(
            Stream.fromIterable(['{"sources":[]}\n{"del', 'ta":"Hi"}\n\n{"done":true,"answered":true}\n'].map(utf8.encode)),
            200,
          ),
        ),
      );
      final events = await api.postNdjson('/v1/help/ask', body: {}).toList();
      expect(events, [
        {'sources': <Object?>[]},
        {'delta': 'Hi'},
        {'done': true, 'answered': true},
      ]);
    });

    // A body that sends [first], then nothing, without ever closing.
    Agent44Http stalling({String first = '{"sources":[]}\n', int status = 200, void Function()? onCancel}) => Agent44Http(
      baseUri: Uri.parse('https://api.example.test'),
      publicKey: key,
      identityHeaders: () => {},
      streamIdleTimeout: const Duration(milliseconds: 50),
      client: MockClient.streaming((request, _) async {
        final body = StreamController<List<int>>(onCancel: onCancel);
        body.add(utf8.encode(first));
        return http.StreamedResponse(body.stream, status);
      }),
    );

    test('ends a stalled NDJSON body with a network-error Agent44Exception', () async {
      var cancelled = false;
      final events = <Map<String, dynamic>>[];
      final error = await stalling(onCancel: () => cancelled = true)
          .postNdjson('/v1/help/ask', body: {})
          .forEach(events.add)
          .then<Object?>((_) => null, onError: (Object e) => e)
          .timeout(const Duration(seconds: 5));
      expect(events, [
        {'sources': <Object?>[]},
      ]);
      expect(error, isA<Agent44Exception>());
      final e = error! as Agent44Exception;
      expect(e.isNetworkError, isTrue);
      expect(e.message, 'Couldn\'t reach agent44');
      expect(e.cause, isA<TimeoutException>());
      expect(cancelled, isTrue, reason: 'the stalled response is released');
    });

    test('times out a stalled error body too', () async {
      final error = await stalling(first: '{"err', status: 500)
          .postNdjson('/v1/help/ask', body: {})
          .drain<void>()
          .then<Object?>((_) => null, onError: (Object e) => e)
          .timeout(const Duration(seconds: 5));
      expect(error, isA<Agent44Exception>());
      expect((error! as Agent44Exception).isNetworkError, isTrue);
    });

    test('the idle timeout is between chunks, not for the whole body', () async {
      final api = Agent44Http(
        baseUri: Uri.parse('https://api.example.test'),
        publicKey: key,
        identityHeaders: () => {},
        streamIdleTimeout: const Duration(milliseconds: 100),
        client: MockClient.streaming(
          (request, _) async =>
              http.StreamedResponse(Stream.periodic(const Duration(milliseconds: 30), (i) => utf8.encode('{"delta":"$i"}\n')).take(8), 200),
        ),
      );
      expect(await api.postNdjson('/v1/help/ask', body: {}).length, 8);
    });

    Agent44Http streaming(Stream<List<int>> Function() body, {int status = 200}) => Agent44Http(
      baseUri: Uri.parse('https://api.example.test'),
      publicKey: key,
      identityHeaders: () => {},
      client: MockClient.streaming((request, _) async => http.StreamedResponse(body(), status)),
    );

    test('a connection dropped mid-body is a network-error Agent44Exception', () async {
      final events = <Map<String, dynamic>>[];
      final error = await streaming(() async* {
        yield utf8.encode('{"delta":"Hi"}\n');
        throw http.ClientException('Connection reset by peer');
      }).postNdjson('/v1/help/ask', body: {}).forEach(events.add).then<Object?>((_) => null, onError: (Object e) => e);
      expect(events, [
        {'delta': 'Hi'},
      ]);
      expect(error, isA<Agent44Exception>());
      final e = error! as Agent44Exception;
      expect(e.isNetworkError, isTrue);
      expect(e.cause, isA<http.ClientException>());
    });

    test('a connection dropped while reading an error body is a network-error Agent44Exception', () async {
      final error = await streaming(() async* {
        yield utf8.encode('{"err');
        throw http.ClientException('Connection reset by peer');
      }, status: 500).postNdjson('/v1/help/ask', body: {}).drain<void>().then<Object?>((_) => null, onError: (Object e) => e);
      expect(error, isA<Agent44Exception>());
      expect((error! as Agent44Exception).isNetworkError, isTrue);
    });

    test('bytes that aren\'t UTF-8 are replaced, not fatal', () async {
      final events = await streaming(
        () => Stream.fromIterable([
          [...utf8.encode('{"delta":"a'), 0xff, ...utf8.encode('b"}\n')],
          utf8.encode('{"done":true}\n'),
        ]),
      ).postNdjson('/v1/help/ask', body: {}).toList();
      expect(events, [
        {'delta': 'a\u{FFFD}b'},
        {'done': true},
      ]);
    });

    group('a reply that isn\'t JSON (LR-55)', () {
      const portal = '<html><body>Sign in to the hotel Wi-Fi</body></html>';
      Agent44Http answering(http.Response Function() reply) => Agent44Http(
        baseUri: Uri.parse('https://api.example.test'),
        publicKey: key,
        identityHeaders: () => {},
        backoff: (_) => Duration.zero,
        client: MockClient((_) async => reply()),
      );
      final unexpected = isA<Agent44Exception>()
          .having((e) => e.message, 'message', 'Unexpected response')
          .having((e) => e.statusCode, 'statusCode', 200)
          .having((e) => e.isNetworkError, 'isNetworkError', isFalse);

      test('an HTML 200 is an Agent44Exception, not a FormatException', () async {
        final api = answering(() => http.Response(portal, 200, headers: {'content-type': 'text/html'}));
        await expectLater(api.getJson('/v1/messenger'), throwsA(unexpected));
        await expectLater(api.postJson('/v1/identify', body: {}), throwsA(unexpected));
        await expectLater(
          api.upload('/v1/attachments', field: 'file', bytes: Uint8List(1), filename: 'a.png', contentType: 'image/png'),
          throwsA(unexpected),
        );
        await expectLater(api.getPublicJson(Uri.parse('https://itunes.example.test/lookup')), throwsA(unexpected));
      });

      test('bytes that aren\'t UTF-8 are an Agent44Exception, also with a UTF-8 charset', () async {
        final api = answering(
          () => http.Response.bytes(
            [0x7b, 0x22, 0xff, 0x22, 0x3a, 0x31, 0x7d],
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        );
        await expectLater(api.getJson('/v1/messenger'), throwsA(unexpected));
        await expectLater(api.postJson('/v1/identify', body: {}), throwsA(unexpected));
        await expectLater(api.getPublicJson(Uri.parse('https://itunes.example.test/lookup')), throwsA(unexpected));
      });

      test('JSON that isn\'t an object is an Agent44Exception', () async {
        final api = answering(() => http.Response('[1, 2]', 200));
        await expectLater(api.getJson('/v1/messenger'), throwsA(unexpected));
      });

      test('an error page that isn\'t UTF-8 keeps its status', () async {
        final api = answering(() => http.Response.bytes([0xff, 0xfe], 403, headers: {'content-type': 'text/html; charset=utf-8'}));
        await expectLater(
          api.postJson('/v1/identify', body: {}),
          throwsA(isA<Agent44Exception>().having((e) => e.statusCode, 'statusCode', 403)),
        );
      });
    });

    test('a body that can\'t be encoded as JSON is an ArgumentError through the future, and isn\'t sent', () async {
      var sent = 0;
      final api = Agent44Http(
        baseUri: Uri.parse('https://api.example.test'),
        publicKey: key,
        identityHeaders: () => {},
        client: MockClient((_) async {
          sent++;
          return http.Response('{}', 200);
        }),
      );
      final future = api.postJson('/v1/identify', body: {'when': DateTime.utc(2026, 11, 22)});
      await expectLater(future, throwsA(isA<ArgumentError>().having((e) => e.invalidValue, 'invalidValue', isA<DateTime>())));
      await expectLater(api.postNdjson('/v1/help/ask', body: {'when': DateTime.utc(2026)}).toList(), throwsArgumentError);
      expect(sent, 0);
    });
  });

  group('IdentityStore', () {
    test('keeps one anonymous id per device and rotates it on reset', () async {
      final storage = MemoryStorage();
      final first = IdentityStore(storage);
      await first.load();
      final id = first.anonymousId;
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(id), isTrue);

      final again = IdentityStore(storage);
      await again.load();
      expect(again.anonymousId, id);

      await again.setUserId('  u_42 ');
      expect(again.headers(), {'X-A44-Anonymous-Id': id, 'X-A44-User-Id': 'u_42'});

      await again.reset();
      expect(again.userId, isNull);
      expect(again.anonymousId, isNot(id));
    });

    test('previousVersion is the last launch\'s version', () async {
      final storage = MemoryStorage();
      final launch1 = IdentityStore(storage);
      await launch1.recordLaunch('4.1.0');
      expect(launch1.previousVersion, isNull);
      final launch2 = IdentityStore(storage);
      await launch2.recordLaunch('4.2.0');
      expect(launch2.previousVersion, '4.1.0');
    });
  });

  group('SecureIdentityStorage', () {
    const hash = '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';
    late MemoryStorage plain;
    late _FlakyStorage secure;

    setUp(() {
      plain = MemoryStorage();
      secure = _FlakyStorage();
    });

    Future<IdentityStore> launch() async {
      final identity = IdentityStore(SecureIdentityStorage(secure: secure, storage: plain));
      await identity.load();
      return identity;
    }

    test('keeps the user id and hash in secure storage only, and the rest in plain storage', () async {
      final identity = await launch();
      await identity.recordLaunch('4.2.0');
      await identity.setUserId('u_1', signature: hash);
      expect(secure.values, {'user_id': 'u_1', 'user_hash': hash});
      expect(plain.values.keys, containsAll(['anonymous_id', 'last_app_version']));
      expect(plain.values.keys, isNot(contains('user_id')));
      expect(plain.values.keys, isNot(contains('user_hash')));

      final relaunched = await launch();
      expect(relaunched.userId, 'u_1');
      expect(relaunched.userHash, hash);
      expect(relaunched.anonymousId, identity.anonymousId);
    });

    test('moves a user stored by an earlier version, who stays signed in', () async {
      plain = MemoryStorage({'anonymous_id': 'abcdef0123456789', 'user_id': 'u_1', 'user_hash': hash});
      final identity = await launch();
      expect(identity.userId, 'u_1');
      expect(identity.userHash, hash);
      expect(identity.anonymousId, 'abcdef0123456789');
      expect(secure.values, {'user_id': 'u_1', 'user_hash': hash});
      expect(plain.values.keys, isNot(contains('user_hash')));
      expect(plain.values.keys, isNot(contains('user_id')));

      final relaunched = await launch();
      expect(relaunched.userId, 'u_1');
      expect(relaunched.userHash, hash);
    });

    test('a move that fails keeps the user where they were, and finishes on a later launch', () async {
      plain = MemoryStorage({'anonymous_id': 'abcdef0123456789', 'user_id': 'u_1', 'user_hash': hash});
      secure.failWrites = true;
      final identity = await launch();
      expect(identity.userId, 'u_1');
      expect(identity.userHash, hash);
      expect(plain.values['user_hash'], hash);

      secure.failWrites = false;
      final relaunched = await launch();
      expect(relaunched.userHash, hash);
      expect(secure.values, {'user_id': 'u_1', 'user_hash': hash});
      expect(plain.values.keys, isNot(contains('user_hash')));
    });

    test('a first move clears a hash a previous install left in secure storage', () async {
      secure.values.addAll({'user_id': 'u_old', 'user_hash': 'old'});
      plain = MemoryStorage({'anonymous_id': 'abcdef0123456789', 'user_id': 'u_1'});
      final identity = await launch();
      expect(identity.userId, 'u_1');
      expect(identity.userHash, isNull);
      expect(secure.values, {'user_id': 'u_1'});
    });

    test('ignores what a previous install left in secure storage (iOS keeps Keychain items)', () async {
      secure.values.addAll({'user_id': 'u_1', 'user_hash': hash});
      final identity = await launch();
      expect(identity.userId, isNull);
      expect(identity.headers().keys, ['X-A44-Anonymous-Id']);
    });

    test('logout clears the user from secure storage and any plain copy', () async {
      final identity = await launch();
      await identity.setUserId('u_1', signature: hash);
      plain.values['user_hash'] = hash; // as if an earlier version had left one
      await identity.reset();
      expect(secure.values, isEmpty);
      expect(plain.values.keys, isNot(contains('user_hash')));
      expect((await launch()).userId, isNull);
    });

    test('a secure store that can\'t be read leaves the user signed out for that launch', () async {
      final identity = await launch();
      await identity.setUserId('u_1', signature: hash);
      secure.failReads = true;
      final locked = await launch();
      expect(locked.userId, isNull);

      secure.failReads = false;
      expect((await launch()).userHash, hash);
    });

    test('a sign-out holds even when secure storage can\'t delete', () async {
      final identity = await launch();
      await identity.setUserId('u_1', signature: hash);
      secure.failWrites = true;
      await identity.reset();
      expect(secure.values, isNotEmpty, reason: 'the delete failed');
      expect((await launch()).userId, isNull);

      secure.failWrites = false;
      await identity.setUserId('u_2', signature: hash);
      final relaunched = await launch();
      expect(relaunched.userId, 'u_2');
      expect(relaunched.userHash, hash);
    });

    test('works as the SDK\'s storage', () async {
      final client = await Agent44Client.create(
        publicKey: key,
        storage: SecureIdentityStorage(secure: secure, storage: plain),
        device: device,
        httpClient: MockClient((request) async => http.Response('', 204)),
      );
      await client.identify(const Agent44User(userId: 'u_1', signature: hash));
      expect(client.http.headers()['X-A44-User-Hash'], hash);
      expect(secure.values['user_hash'], hash);
      await client.logout();
      expect(secure.values, isEmpty);
      expect(client.http.headers().containsKey('X-A44-User-Hash'), isFalse);
    });
  });

  group('Agent44Client', () {
    test('identify sends both ids, device attributes and custom ones', () async {
      final bodies = <Map<String, dynamic>>[];
      final client = await Agent44Client.create(
        publicKey: key,
        storage: MemoryStorage(),
        device: device,
        httpClient: MockClient((request) async {
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response('', 204);
        }),
      );
      await client.identify(const Agent44User(userId: 'u_1', email: 'a@b.test', attributes: {'plan': 'pro', 'trial': null}));
      final body = bodies.single;
      expect(body['external_user_id'], 'u_1');
      expect(body['anonymous_id'], client.identity.anonymousId);
      expect(body['email'], 'a@b.test');
      final attributes = body['attributes'] as Map<String, dynamic>;
      expect(attributes['platform'], 'ios');
      expect(attributes['app_version'], '4.2.1');
      expect(attributes['sdk'], 'flutter');
      expect(attributes['plan'], 'pro');
      expect(attributes.containsKey('trial'), isTrue);
      expect(attributes['trial'], isNull);
    });

    group('a signature in plain storage', () {
      const hash = '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';
      late List<String> logged;
      late DebugPrintCallback print;

      setUp(() {
        TestWidgetsFlutterBinding.ensureInitialized();
        SharedPreferences.setMockInitialValues({});
        logged = [];
        print = debugPrint;
        debugPrint = (message, {wrapWidth}) => logged.add(message ?? '');
        debugAgent44ReleaseMode = false;
      });
      tearDown(() {
        debugPrint = print;
        debugAgent44ReleaseMode = null;
      });

      Future<Agent44Client> create(Agent44Storage? storage) => Agent44Client.create(
        publicKey: key,
        storage: storage,
        device: device,
        httpClient: MockClient((request) async => http.Response('', 204)),
      );
      List<String> warnings() => logged.where((l) => l.contains('plain SharedPreferences')).toList();

      test('warns once with the default storage, pointing to SecureIdentityStorage', () async {
        final client = await create(null);
        await client.identify(const Agent44User(userId: 'u_1', signature: hash));
        await client.identify(const Agent44User(userId: 'u_1', signature: hash));
        expect(warnings(), hasLength(1));
        expect(warnings().single, contains('SecureIdentityStorage'));
        expect(warnings().single, isNot(contains(hash)));
      });

      test('says nothing without a signature, with secure storage, or in a release build', () async {
        await (await create(null)).identify(const Agent44User(userId: 'u_1'));
        await (await create(
          SecureIdentityStorage(secure: MemoryStorage(), storage: MemoryStorage()),
        )).identify(const Agent44User(userId: 'u_1', signature: hash));
        await (await create(MemoryStorage())).identify(const Agent44User(userId: 'u_1', signature: hash));
        debugAgent44ReleaseMode = true;
        await (await create(SharedPreferencesStorage())).identify(const Agent44User(userId: 'u_1', signature: hash));
        expect(warnings(), isEmpty);
      });
    });

    group('when agent44 can\'t be reached', () {
      const hash = '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';
      late MemoryStorage storage;
      late List<http.Request> requests;
      late http.Response? failure; // a server refusal; null fails like an offline device
      late bool offline;
      late Agent44Client client;
      late int identityChanges;

      setUp(() async {
        storage = MemoryStorage();
        requests = [];
        failure = null;
        offline = false;
        identityChanges = 0;
        client = await Agent44Client.create(
          publicKey: key,
          storage: storage,
          device: device,
          httpClient: MockClient((request) async {
            requests.add(request);
            if (offline) throw http.ClientException('offline', request.url);
            return failure ?? http.Response('', 204);
          }),
        );
        client.identityChanges.listen((_) => identityChanges++);
      });

      Future<void> settle() => Future<void>.delayed(Duration.zero);

      test('logout still signs out on the device and doesn\'t throw', () async {
        await client.identify(const Agent44User(userId: 'u_1', signature: hash));
        final anonymousBefore = client.identity.anonymousId;
        client.showMessage(const TextContent('Hello'));
        offline = true;

        await client.logout();
        await settle();
        expect(client.identity.userId, isNull);
        expect(client.identity.userHash, isNull);
        expect(client.identity.anonymousId, isNot(anonymousBefore));
        expect(storage.values.containsKey('user_id'), isFalse);
        expect(storage.values.containsKey('user_hash'), isFalse);
        expect(storage.values['anonymous_id'], client.identity.anonymousId);
        expect(client.localMessages, isEmpty);
        expect(client.http.headers().containsKey('X-A44-User-Id'), isFalse);
        expect(identityChanges, 2, reason: 'identify, then logout');
        expect(requests.last.url.path, '/v1/identify', reason: 'the ping after sign-out was attempted');
      });

      test('a failed identify keeps the anonymous identity, and a retry signs in', () async {
        final anonymousId = client.identity.anonymousId;
        offline = true;
        await expectLater(client.identify(const Agent44User(userId: 'u_1', signature: hash)), throwsA(isA<Agent44Exception>()));
        await settle();
        expect(requests.single.headers['X-A44-User-Id'], 'u_1', reason: 'the sign-in itself is sent as the new user');
        expect(client.identity.userId, isNull);
        expect(client.identity.userHash, isNull);
        expect(client.identity.anonymousId, anonymousId);
        expect(storage.values.containsKey('user_id'), isFalse);
        expect(storage.values.containsKey('user_hash'), isFalse);
        expect(client.identity.headers(), {'X-A44-Anonymous-Id': anonymousId}, reason: 'never a user id agent44 didn\'t learn about');
        expect(identityChanges, 0);

        offline = false;
        await client.identify(const Agent44User(userId: 'u_1', signature: hash));
        await settle();
        final retry = requests.last;
        expect(retry.headers['X-A44-User-Id'], 'u_1');
        expect(retry.headers['X-A44-User-Hash'], hash);
        expect(jsonDecode(retry.body), allOf(containsPair('external_user_id', 'u_1'), containsPair('anonymous_id', anonymousId)));
        expect(client.identity.userId, 'u_1');
        expect(storage.values['user_id'], 'u_1');
        expect(storage.values['user_hash'], hash);
        expect(identityChanges, 1);
      });

      test('a refused identify keeps the user signed in before', () async {
        await client.identify(const Agent44User(userId: 'u_1', signature: hash));
        failure = http.Response('{"error":"Invalid user hash"}', 401);
        await expectLater(client.identify(const Agent44User(userId: 'u_2')), throwsA(isA<Agent44Exception>()));
        expect(requests.last.headers['X-A44-User-Id'], 'u_2');
        expect(requests.last.headers.containsKey('X-A44-User-Hash'), isFalse, reason: 'not u_1\'s signature');
        expect(client.identity.userId, 'u_1');
        expect(client.identity.userHash, hash);
        expect(storage.values['user_id'], 'u_1');
        expect(storage.values['user_hash'], hash);
        expect(client.http.headers()['X-A44-User-Id'], 'u_1');

        final relaunched = IdentityStore(storage);
        await relaunched.load();
        expect(relaunched.userId, 'u_1');
        expect(relaunched.userHash, hash);
      });
    });

    group('a reply that isn\'t JSON, or a value that can\'t be sent (LR-55)', () {
      late List<http.Request> requests;
      late http.Response Function() reply;
      late Agent44Client client;

      setUp(() async {
        requests = [];
        reply = () => http.Response('', 204);
        client = await Agent44Client.create(
          publicKey: key,
          storage: MemoryStorage(),
          device: device,
          httpClient: MockClient((request) async {
            requests.add(request);
            return reply();
          }),
        );
      });

      const portal = '<!doctype html><title>Airport Wi-Fi</title><p>Accept the terms to continue</p>';
      final notNetwork = isA<Agent44Exception>()
          .having((e) => e.isNetworkError, 'isNetworkError', isFalse)
          .having((e) => e.statusCode, 'statusCode', 200)
          .having((e) => e.message, 'message', 'Unexpected response');

      test('an HTML 200 on identify is an Agent44Exception, and the user isn\'t signed in', () async {
        reply = () => http.Response(portal, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        await expectLater(client.identify(const Agent44User(userId: 'u_1')), throwsA(notNetwork));
        expect(client.identity.userId, isNull);
      });

      test('an HTML 200 on conversations.list is an Agent44Exception', () async {
        reply = () => http.Response(portal, 200, headers: {'content-type': 'text/html'});
        await expectLater(client.conversations.list(), throwsA(notNetwork));
      });

      test('a DateTime attribute is an ArgumentError, not a network error, and nothing is sent', () async {
        await expectLater(client.setAttributes({'renewed_at': DateTime.utc(2026, 11, 22)}), throwsArgumentError);
        await expectLater(
          client.identify(Agent44User(userId: 'u_1', attributes: {'renewed_at': DateTime.utc(2026, 11, 22)})),
          throwsArgumentError,
        );
        expect(requests, isEmpty);
        expect(client.identity.userId, isNull);
      });

      test('trackEvent with data that can\'t be encoded still never throws', () async {
        await client.users.trackEvent('Checkout failed', data: {'at': DateTime.utc(2026, 11, 22)});
        expect(requests, isEmpty);
      });
    });

    test('rejects a key that isn\'t a public SDK key', () {
      for (final bad in [
        '',
        'a44_sec_0123456789abcdef0123456789abcdef',
        'a44_pub_short',
        'a44_pub_0123456789abcdef 0123',
        'pk_0123456789abcdef',
      ]) {
        expect(
          () => Agent44Client.create(publicKey: bad, storage: MemoryStorage(), device: device),
          throwsArgumentError,
          reason: bad,
        );
      }
    });

    test('accepts any well-formed public key, so a new key format keeps working', () async {
      for (final good in [key, 'a44_pub_ABCdef0123456789_-xyz', 'a44_pub_${'a' * 64}']) {
        final client = await Agent44Client.create(publicKey: good, storage: MemoryStorage(), device: device);
        client.close();
      }
    });
  });

  test('compareVersions matches the server', () {
    expect(compareVersions('4.2', '4.2.0'), 0);
    expect(compareVersions('4.2.1 (431)', '4.2.1'), 0);
    expect(compareVersions('4.10', '4.9'), 1);
    expect(compareVersions('3.9.9', '4.0'), -1);
  });

  group('MediaResolver', () {
    const media = MediaResolver(base: 'https://akmi.agent44.ai/help-center/media/', prefix: '/media/help/c1/');
    test('maps the prefix to the base and picks a width', () {
      expect(media.resolve('/media/help/c1/f1'), 'https://akmi.agent44.ai/help-center/media/f1');
      expect(media.resolve('/media/help/c1/f1', width: 300, pixelRatio: 3), 'https://akmi.agent44.ai/help-center/media/f1?w=1024');
    });
    test('ignores paths outside the prefix', () {
      expect(media.resolve('/media/help/other/f1'), isNull);
      expect(media.resolve('https://cdn.example.test/a.png', width: 100), 'https://cdn.example.test/a.png');
    });
  });

  group('HelpApi', () {
    Future<(HelpApi, List<http.BaseRequest>)> helpApi({
      Duration streamIdleTimeout = const Duration(seconds: 30),
      http.StreamedResponse Function()? ask,
    }) async {
      final identity = IdentityStore(MemoryStorage());
      await identity.load();
      await identity.setUserId('u_1');
      final requests = <http.BaseRequest>[];
      final api = Agent44Http(
        baseUri: Uri.parse('https://api.example.test'),
        publicKey: key,
        identityHeaders: identity.headers,
        streamIdleTimeout: streamIdleTimeout,
        client: MockClient.streaming((request, _) async {
          requests.add(request);
          if (request.url.path == '/v1/help/ask') {
            if (ask != null) return ask();
            // The answer starts, then stalls.
            final body = StreamController<List<int>>()..add(utf8.encode('{"sources":[]}\n'));
            return http.StreamedResponse(body.stream, 200);
          }
          final json = switch (request.url.path) {
            '/v1/help/collections' => '{"collections":[]}',
            '/v1/help/articles' => '{"articles":[]}',
            '/v1/help/search' => '{"results":[]}',
            '/v1/help/articles/abc123def4' => '{"id":"abc123def4","title":"Refunds","doc":{"type":"doc","content":[]}}',
            _ => '',
          };
          // Search answers with an ETag, to show the SDK doesn't cache it (or send If-None-Match).
          final etag = request.url.path == '/v1/help/search' ? {'etag': 'W/"s1"'} : <String, String>{};
          return http.StreamedResponse(Stream.value(utf8.encode(json)), json.isEmpty ? 204 : 200, headers: etag);
        }),
      );
      return (HelpApi(api, () => device, identity), requests);
    }

    test('a stalled answer ends in AskFailed', () async {
      final (help, _) = await helpApi(streamIdleTimeout: const Duration(milliseconds: 50));
      final events = await help.ask('How do refunds work?').toList().timeout(const Duration(seconds: 5));
      expect(events, hasLength(2));
      expect(events.first, isA<AskSources>());
      expect(events.last, isA<AskFailed>());
      expect((events.last as AskFailed).limited, isFalse);
      expect((events.last as AskFailed).reason, AskFailure.network);
    });

    test('a connection dropped mid-answer ends in AskFailed, without an error', () async {
      final (help, _) = await helpApi(
        ask: () => ndjsonThen([
          {'sources': <Object>[]},
          {'delta': 'Open Settings'},
        ], error: http.ClientException('Connection reset by peer')),
      );
      final events = await help.ask('How do refunds work?').toList();
      expect(events.map((e) => e.runtimeType), [AskSources, AskDelta, AskFailed]);
      final failed = events.last as AskFailed;
      expect(failed.reason, AskFailure.network);
      expect(failed.limited, isFalse);
    });

    test('an answer the server closes before it\'s done ends in AskFailed', () async {
      final (help, _) = await helpApi(
        ask: () => ndjsonThen([
          {'sources': <Object>[]},
          {'delta': 'Open Settings'},
        ]),
      );
      final events = await help.ask('How do refunds work?').toList();
      expect(events.map((e) => e.runtimeType), [AskSources, AskDelta, AskFailed]);
      expect((events.last as AskFailed).reason, AskFailure.interrupted);
    });

    test('heartbeats are ignored and a finished answer ends with AskDone', () async {
      final (help, _) = await helpApi(
        ask: () => ndjsonThen([
          {'status': 'thinking'},
          {'sources': <Object>[]},
          {'status': 'thinking'},
          {'delta': 'Hi'},
          {'done': true, 'answered': true},
          {'delta': 'ignored after done'},
        ]),
      );
      final events = await help.ask('How do refunds work?').toList();
      expect(events.map((e) => e.runtimeType), [AskSources, AskDelta, AskDone]);
    });

    test('a rate limit is a limited AskFailed with the server\'s message', () async {
      final (help, _) = await helpApi(
        ask: () => ndjsonThen([
          {'error': 'You\'ve asked a lot of questions. Try again later.'},
        ], statusCode: 429),
      );
      final failed = (await help.ask('How do refunds work?').toList()).single as AskFailed;
      expect(failed.limited, isTrue);
      expect(failed.reason, AskFailure.rejected);
      expect(failed.message, 'You\'ve asked a lot of questions. Try again later.');

      final (lineLimited, _) = await helpApi(
        ask: () => ndjsonThen([
          {'error': 'limit', 'message': 'Slow down'},
        ]),
      );
      final line = (await lineLimited.ask('How do refunds work?').toList()).single as AskFailed;
      expect(line.limited, isTrue);
      expect(line.reason, AskFailure.rejected);
      expect(line.message, 'Slow down');
    });

    test('an unexpected error is an AskFailed too', () async {
      final identity = IdentityStore(MemoryStorage());
      await identity.load();
      final help = HelpApi(_BrokenStreamHttp(), () => device, identity);
      final events = await help.ask('How do refunds work?').toList();
      expect(events.map((e) => e.runtimeType), [AskDelta, AskFailed]);
      expect((events.last as AskFailed).reason, AskFailure.unexpected);
    });

    test('reads keep the user id out of their URLs; it goes in the header', () async {
      final (help, requests) = await helpApi();
      await help.collections(tabId: 't1');
      await help.articles(collectionId: 'c1');
      await help.article('abc123def4');
      expect(requests, hasLength(3));
      for (final request in requests) {
        expect(request.url.queryParameters.containsKey('user_id'), isFalse, reason: '${request.url}');
        expect(request.url.queryParameters['platform'], 'ios');
        expect(request.url.queryParameters['app_version'], '4.2.1');
        expect(request.headers['X-A44-User-Id'], 'u_1');
      }
    });

    test('search, Ask AI, feedback and events send the user id in the header only (LR-21)', () async {
      final (help, requests) = await helpApi(streamIdleTimeout: const Duration(milliseconds: 50));
      await help.search('refunds');
      await help.ask('How do refunds work?').drain<void>();
      await help.feedback('abc123def4', 1);
      await help.trackView('abc123def4');
      await help.trackContactClick('abc123def4');
      expect(requests.map((r) => r.url.path), [
        '/v1/help/search',
        '/v1/help/ask',
        '/v1/help/articles/abc123def4/feedback',
        '/v1/help/events',
        '/v1/help/events',
      ]);
      for (final request in requests) {
        expect(request.url.queryParameters.containsKey('user_id'), isFalse, reason: '${request.url}');
        expect(request.url.toString(), isNot(contains('u_1')), reason: '${request.url}');
        expect(request.headers['X-A44-User-Id'], 'u_1', reason: '${request.url}');
      }
    });

    test('search is never answered from the ETag cache', () async {
      final (help, requests) = await helpApi();
      await help.search('refunds');
      await help.search('refunds');
      final searches = requests.where((r) => r.url.path == '/v1/help/search').toList();
      expect(searches, hasLength(2));
      for (final request in searches) {
        expect(request.headers.containsKey('If-None-Match'), isFalse);
        expect(request.url.queryParameters, {'platform': 'ios', 'app_version': '4.2.1', 'q': 'refunds'});
      }
    });
  });

  group('Ask AI events', () {
    test('parses each line type', () {
      final sources = HelpApi.parseAskEvent({
        'sources': [
          {
            'n': 1,
            'articleId': 'uuid',
            'publicId': 'abc123def4',
            'title': 'Refunds',
            'href': 'https://x/help-center/articles/abc123def4-refunds',
          },
        ],
      });
      expect(sources, isA<AskSources>());
      expect((sources! as AskSources).sources.single.articleId, 'abc123def4');
      expect(HelpApi.parseAskEvent({'delta': 'Hi'}), isA<AskDelta>());
      expect((HelpApi.parseAskEvent({'done': true, 'answered': false})! as AskDone).answered, isFalse);
      expect((HelpApi.parseAskEvent({'error': 'limit', 'message': 'Slow down'})! as AskFailed).limited, isTrue);
    });
    test('falls back to the id in the URL', () {
      expect(publicArticleId('https://akmi.agent44.ai/help-center/articles/abc123def4-how-to#steps'), 'abc123def4');
      expect(publicArticleId('https://akmi.agent44.ai/help-center'), isNull);
    });
  });
}

/// A [MemoryStorage] whose reads or writes can be made to fail, like a locked Keychain.
class _FlakyStorage extends MemoryStorage {
  bool failReads = false;
  bool failWrites = false;

  @override
  Future<String?> read(String key) async => failReads ? throw StateError('locked') : super.read(key);

  @override
  Future<void> write(String key, String? value) async => failWrites ? throw StateError('locked') : super.write(key, value);
}

/// An [Agent44Http] whose stream fails with something other than [Agent44Exception].
class _BrokenStreamHttp extends Agent44Http {
  _BrokenStreamHttp() : super(baseUri: Uri.parse('https://api.example.test'), publicKey: key, identityHeaders: () => {});

  @override
  Stream<Map<String, dynamic>> postNdjson(String path, {Object? body, Map<String, String?>? query}) async* {
    yield {'delta': 'Hi'};
    throw StateError('a bug');
  }
}
