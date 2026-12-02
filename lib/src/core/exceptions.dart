/// An error from the agent44 API, or from talking to it.
///
/// [message] is the server's own sentence (`{"error": "…"}`), safe to show to
/// the user (for example "You're sending messages too fast. Wait a moment.").
///
/// Calls that need an answer from agent44 throw it, through their future, for every
/// network and HTTP error: [isNetworkError] when no answer came (offline, a timeout),
/// [statusCode] otherwise, including a reply that isn't agent44's JSON (a captive
/// portal's page), which is "Unexpected response" with its status. Best-effort calls (`trackEvent`, `logout`,
/// `setPushToken`, `engagement.track`…) never do: the README's "Error handling"
/// lists each call.
class Agent44Exception implements Exception {
  const Agent44Exception(this.message, {this.statusCode, this.cause, this.code, this.body});

  /// The HTTP status, or null when the request never got an answer.
  final int? statusCode;
  final String message;

  /// The underlying error for network failures.
  final Object? cause;

  /// The server's machine-readable reason (`{"code": "identity_token_expired"}`), when it
  /// gave one.
  final String? code;

  /// The error response's whole JSON object, when it was one (a 409 from a confirm card
  /// carries the card as it now stands under `message`).
  final Map<String, dynamic>? body;

  /// The signed-in user's sign-in token has expired (401 `identity_token_expired`).
  bool get isTokenExpired => statusCode == 401 && code == 'identity_token_expired';

  /// The server rate-limited the request (429).
  bool get isRateLimited => statusCode == 429;

  /// The resource doesn't exist for this user (404).
  bool get isNotFound => statusCode == 404;

  /// The request never reached the server or timed out.
  bool get isNetworkError => statusCode == null;

  /// agent44 refused the app's public SDK key (401): a key that was mistyped, deleted, or
  /// belongs to another environment.
  bool get isInvalidKey => statusCode == 401 && message.contains('public SDK key');

  @override
  String toString() => statusCode == null ? 'Agent44Exception: $message' : 'Agent44Exception($statusCode): $message';
}

/// Thrown when the SDK is used while it's off: before `Agent44.configure` has
/// finished, or after it failed. `Agent44.client` throws it in every build; the other
/// `Agent44` calls throw it in debug builds only, and are logged and skipped in release
/// and profile builds.
class Agent44NotConfiguredError extends StateError {
  Agent44NotConfiguredError() : super('Call Agent44.configure() before using the agent44 SDK.');
}
