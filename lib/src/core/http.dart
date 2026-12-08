import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;

import '../version.dart';
import 'exceptions.dart';
import 'json.dart';
import 'platform.dart';

/// The one place the SDK talks HTTP to `api.agent44.ai`.
///
/// * `Authorization: Bearer <public key>` and the identity headers on every request.
/// * GETs remember each URL's `ETag` and send `If-None-Match`; a 304 returns the
///   remembered body, so polling an unchanged conversation costs almost nothing.
/// * Errors become [Agent44Exception] with the server's `{"error"}` message. A
///   response that isn't the JSON expected (a captive portal's HTML page, bytes that
///   aren't UTF-8) is `Agent44Exception('Unexpected response')` with its status, so
///   it's never mistaken for a network error.
/// * A request body that can't be encoded as JSON (a `DateTime`, say) is an
///   [ArgumentError] through the returned future, and nothing is sent: it's a
///   mistake in the call, which retrying can't fix.
/// * GETs retry network errors, 429 and 5xx with backoff; writes never retry, so a
///   message can't be sent twice.
/// * A 401 `identity_token_expired` for a request sent as the stored identity asks
///   [onTokenExpired] for a fresh token and sends the request again, once, with the
///   new identity headers (and the same body, so a message keeps its `client_id`).
/// * [timeout] bounds each request until its response headers; a streamed body
///   ([postNdjson]) also fails when no bytes arrive for [streamIdleTimeout].
class Agent44Http {
  Agent44Http({
    required Uri baseUri,
    required this.publicKey,
    required this.identityHeaders,
    this.platform,
    http.Client? client,
    this.maxRetries = 2,
    this.timeout = const Duration(seconds: 30),
    this.streamIdleTimeout = const Duration(seconds: 30),
    Duration Function(int attempt)? backoff,
  }) : _base = baseUri.toString().replaceAll(RegExp(r'/+$'), ''),
       _client = client ?? http.Client(),
       _backoff = backoff ?? _defaultBackoff;

  final String _base;
  final String publicKey;
  final Map<String, String> Function() identityHeaders;
  final http.Client _client;
  final int maxRetries;
  final Duration timeout;

  /// The longest a streamed body may go without a chunk before it fails with a
  /// network-error [Agent44Exception].
  final Duration streamIdleTimeout;
  final Duration Function(int attempt) _backoff;

  /// Asked when agent44 answers 401 `identity_token_expired`: true once the identity
  /// holds a fresh sign-in token, so the request can go again. The client shares one
  /// refresh between requests refused at the same time.
  Future<bool> Function()? onTokenExpired;

  final Map<String, _Cached> _etags = {};
  static const _maxCached = 100;

  static Duration _defaultBackoff(int attempt) => Duration(milliseconds: 400 * (1 << attempt));

  Uri uri(String path, [Map<String, String?>? query]) {
    final params = <String, String>{};
    query?.forEach((key, value) {
      if (value != null && value.isNotEmpty) params[key] = value;
    });
    final url = Uri.parse('$_base$path');
    return params.isEmpty ? url : url.replace(queryParameters: params);
  }

  /// The device's OS, `ios`, `android` or `web`, sent as `X-A44-Platform` (the key's app
  /// may be a Flutter app on several); null leaves the header out.
  final String? platform;

  /// The headers for a request: [identity] replaces the current identity headers.
  ///
  /// Every request names the SDK, its version and the device's OS (`X-A44-SDK`,
  /// `X-A44-SDK-Version`, `X-A44-Platform`, the same three in every agent44 SDK), which the
  /// server keeps for the app's "SDK versions in use" and the contact's `sdk` attributes.
  Map<String, String> headers({bool json = false, Map<String, String>? identity}) => {
    'Authorization': 'Bearer $publicKey',
    'Accept': 'application/json',
    // Browsers keep their own User-Agent, and Firefox would send ours as a header the
    // API's CORS doesn't allow: on the web, X-A44-SDK names the SDK alone.
    if (!isWebPlatform) 'User-Agent': 'agent44-flutter/$sdkVersion',
    'X-A44-SDK': 'flutter',
    'X-A44-SDK-Version': sdkVersion,
    'X-A44-Platform': ?platform,
    if (json) 'Content-Type': 'application/json',
    ...identity ?? identityHeaders(),
  };

  /// GET a JSON object. With [cache], a 304 returns the last body for this URL.
  Future<Json> getJson(String path, {Map<String, String?>? query, bool cache = true}) async =>
      (await getJsonWithHeaders(path, query: query, cache: cache)).body;

  /// [getJson], with the response's headers (lowercase names), from the 304 when the
  /// remembered body is returned.
  Future<({Json body, Map<String, String> headers})> getJsonWithHeaders(
    String path, {
    Map<String, String?>? query,
    bool cache = true,
  }) async {
    final url = uri(path, query);
    final key = url.toString();
    final remembered = cache ? _etags[key] : null;
    final response = await _refreshingToken(
      () => _withRetries(() {
        final h = headers();
        if (remembered != null) h['If-None-Match'] = remembered.etag;
        return _client.get(url, headers: h).timeout(timeout);
      }),
    );
    if (response.statusCode == 304 && remembered != null) return (body: remembered.body, headers: response.headers);
    final body = _decode(response);
    final etag = response.headers['etag'];
    if (cache && etag != null) {
      if (_etags.length >= _maxCached) _etags.remove(_etags.keys.first);
      _etags[key] = _Cached(etag, body);
    }
    return (body: body, headers: response.headers);
  }

  /// POST JSON. Returns the decoded body, or null for 204. [identity] replaces the
  /// identity headers for this request (a sign-in that isn't kept yet).
  ///
  /// Throws [ArgumentError] (through the future) when [body] can't be encoded as JSON.
  Future<Json?> postJson(String path, {Object? body, Map<String, String?>? query, Map<String, String>? identity}) async {
    // Encoded before sending, so a value that can't be is never taken for a network error.
    final encoded = body == null ? null : _encode(body);
    final response = await _refreshingToken(
      () => _send(
        () => _client
            .post(
              uri(path, query),
              headers: headers(json: true, identity: identity),
              body: encoded,
            )
            .timeout(timeout),
      ),
      // A sign-in not kept yet carries its own token: nothing stored to refresh.
      refresh: identity == null,
    );
    if (response.statusCode == 204 || response.bodyBytes.isEmpty) {
      _check(response);
      return null;
    }
    return _decode(response);
  }

  /// DELETE, with [body] as JSON when given (identifiers like a push token go in the
  /// body, not the path, so they stay out of CDN and access logs). Never retried.
  ///
  /// Throws [ArgumentError] (through the future) when [body] can't be encoded as JSON.
  Future<void> delete(String path, {Object? body}) async {
    // Encoded before sending, as in postJson.
    final encoded = body == null ? null : _encode(body);
    final response = await _refreshingToken(
      () => _send(
        () => _client
            .delete(
              uri(path),
              headers: headers(json: encoded != null),
              body: encoded,
            )
            .timeout(timeout),
      ),
    );
    _check(response);
  }

  /// multipart/form-data upload with one file field.
  Future<Json> upload(
    String path, {
    required String field,
    required Uint8List bytes,
    required String filename,
    required String contentType,
  }) async {
    // Built on each try: a request can only be sent once, and a refreshed token changes the headers.
    http.MultipartRequest request() => http.MultipartRequest('POST', uri(path))
      ..headers.addAll(headers())
      ..files.add(http.MultipartFile.fromBytes(field, bytes, filename: filename, contentType: _mediaType(contentType)));
    final response = await _refreshingToken(
      () => _send(() async => http.Response.fromStream(await _client.send(request()).timeout(timeout))),
    );
    return _decode(response);
  }

  /// POST JSON and read the answer as newline-delimited JSON, one object per line.
  ///
  /// Every error is an [Agent44Exception]: a network error when the request fails,
  /// the connection drops mid-body, or the server stops sending for
  /// [streamIdleTimeout] (so a stalled answer ends instead of spinning forever).
  /// Lines that aren't JSON objects, and bytes that aren't UTF-8, are skipped or
  /// replaced rather than ending the stream.
  /// A [body] that can't be encoded as JSON is an [ArgumentError] on the stream.
  Stream<Json> postNdjson(String path, {Object? body, Map<String, String?>? query}) async* {
    final encoded = _encode(body ?? const {});
    Future<http.StreamedResponse> send() async {
      final request = http.Request('POST', uri(path, query))
        ..headers.addAll(headers(json: true))
        ..headers['Accept'] = 'application/x-ndjson'
        ..body = encoded;
      try {
        return await _client.send(request).timeout(timeout);
      } catch (e) {
        throw Agent44Exception('Couldn\'t reach agent44', cause: e);
      }
    }

    var response = await send();
    if (response.statusCode == 401) {
      // An error body is small: read it to see whether a fresh token would do.
      final refused = await http.Response.fromStream(response);
      if (_tokenExpired(refused) && await _freshToken()) {
        response = await send();
      } else {
        _check(refused);
      }
    }
    final chunks = response.stream
        .timeout(
          streamIdleTimeout,
          onTimeout: (sink) {
            sink.addError(Agent44Exception('Couldn\'t reach agent44', cause: TimeoutException('No data from agent44', streamIdleTimeout)));
            sink.close();
          },
        )
        // A connection reset mid-body arrives as the client's own error (ClientException,
        // SocketException…): callers only ever see Agent44Exception.
        .transform(
          StreamTransformer<List<int>, List<int>>.fromHandlers(
            handleError: (error, stackTrace, sink) =>
                sink.addError(error is Agent44Exception ? error : Agent44Exception('Couldn\'t reach agent44', cause: error), stackTrace),
          ),
        );
    if (response.statusCode >= 400) {
      _check(http.Response.bytes(await http.ByteStream(chunks).toBytes(), response.statusCode, headers: response.headers));
    }
    final lines = chunks.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter());
    await for (final line in lines) {
      if (line.trim().isEmpty) continue;
      try {
        final decoded = jsonDecode(line);
        if (decoded is Map) yield decoded.cast<String, dynamic>();
      } on FormatException {
        continue;
      }
    }
  }

  /// GET JSON from a public URL outside agent44 (Apple's app lookup): none of the SDK's
  /// headers, so the key and identity stay with agent44; no cache, no retries.
  Future<Object?> getPublicJson(Uri url, {Duration timeout = const Duration(seconds: 10)}) async {
    final http.Response response;
    try {
      response = await _client.get(url, headers: {'Accept': 'application/json'}).timeout(timeout);
    } catch (e) {
      throw Agent44Exception('Couldn\'t reach ${url.host}', cause: e);
    }
    if (response.statusCode >= 400) throw Agent44Exception('Request failed (${response.statusCode})', statusCode: response.statusCode);
    return _decodeAny(response);
  }

  void close() => _client.close();

  // ---------------------------------------------------------------------------------

  Future<http.Response> _withRetries(Future<http.Response> Function() run) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final response = await run();
        final retryable = response.statusCode == 429 || response.statusCode >= 500;
        if (!retryable || attempt >= maxRetries) return response;
        await Future<void>.delayed(_retryAfter(response) ?? _backoff(attempt));
      } on Agent44Exception {
        rethrow;
      } catch (e) {
        if (attempt >= maxRetries) throw Agent44Exception('Couldn\'t reach agent44', cause: e);
        await Future<void>.delayed(_backoff(attempt));
      }
    }
  }

  Future<http.Response> _send(Future<http.Response> Function() run) async {
    try {
      return await run();
    } catch (e) {
      throw Agent44Exception('Couldn\'t reach agent44', cause: e);
    }
  }

  /// Runs [run], and once more after [onTokenExpired] found a fresh token when the
  /// answer is 401 `identity_token_expired`. [run] must build its headers on each call.
  Future<http.Response> _refreshingToken(Future<http.Response> Function() run, {bool refresh = true}) async {
    final response = await run();
    if (!refresh || !_tokenExpired(response)) return response;
    return await _freshToken() ? run() : response;
  }

  Future<bool> _freshToken() async {
    final ask = onTokenExpired;
    if (ask == null) return false;
    try {
      return await ask();
    } catch (_) {
      return false;
    }
  }

  static bool _tokenExpired(http.Response response) {
    if (response.statusCode != 401) return false;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
      return decoded is Map && decoded['code'] == 'identity_token_expired';
    } on FormatException {
      return false;
    }
  }

  static Duration? _retryAfter(http.Response response) {
    final seconds = int.tryParse(response.headers['retry-after'] ?? '');
    return seconds == null ? null : Duration(seconds: seconds.clamp(1, 30));
  }

  static void _check(http.Response response) {
    if (response.statusCode < 400) return;
    String message = 'Request failed (${response.statusCode})';
    String? code;
    Json? body;
    // Not `response.body`: it throws FormatException for bytes that don't match the charset.
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        body = decoded.cast<String, dynamic>();
        if (decoded['error'] is String) message = decoded['error'] as String;
        if (decoded['code'] is String) code = decoded['code'] as String;
      }
    } on FormatException {
      if (text.trim().isNotEmpty && text.length < 300) message = text.trim();
    }
    throw Agent44Exception(message, statusCode: response.statusCode, code: code, body: body);
  }

  /// A successful response's JSON object; anything else (HTML, a JSON array, bytes that
  /// aren't UTF-8) is `Agent44Exception('Unexpected response')`, never a network error.
  static Json _decode(http.Response response) {
    _check(response);
    if (response.bodyBytes.isEmpty) return <String, dynamic>{};
    final decoded = _decodeAny(response);
    if (decoded is Map) return decoded.cast<String, dynamic>();
    throw Agent44Exception('Unexpected response', statusCode: response.statusCode);
  }

  static Object? _decodeAny(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw Agent44Exception('Unexpected response', statusCode: response.statusCode);
    }
  }

  /// [body] as JSON, or an [ArgumentError] naming the value that can't be encoded.
  static String _encode(Object body) {
    try {
      return jsonEncode(body);
    } on JsonUnsupportedObjectError catch (e) {
      throw ArgumentError.value(
        e.unsupportedObject,
        'body',
        'can\'t be encoded as JSON (use strings, numbers, booleans, null, lists and maps; send a DateTime as toIso8601String())',
      );
    }
  }

  static MediaType _mediaType(String contentType) {
    final parts = contentType.split('/');
    return MediaType(parts.first, parts.length > 1 ? parts[1] : 'octet-stream');
  }
}

class _Cached {
  _Cached(this.etag, this.body);
  final String etag;
  final Json body;
}
