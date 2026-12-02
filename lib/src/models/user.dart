/// The signed-in user, for [Agent44.identify].
///
/// ```dart
/// await Agent44.identify(Agent44User(
///   userId: user.id,
///   email: user.email,
///   name: user.name,
///   company: const Agent44Company(name: 'Acme', url: 'https://acme.com'),
///   signature: user.agent44Hash, // from your server, see identity verification
/// ));
/// ```
class Agent44User {
  const Agent44User({
    required this.userId,
    this.email,
    this.name,
    this.phone,
    this.avatarUrl,
    this.company,
    this.signature,
    this.token,
    this.attributes = const {},
  });

  /// Your app's own user id. Use one that can't be guessed (a database id or UUID).
  final String userId;
  final String? email;
  final String? name;

  /// In any format; shown to your team as written.
  final String? phone;

  /// An `https://` image the team sees next to the user.
  final String? avatarUrl;
  final Agent44Company? company;

  /// Identity verification: the HMAC-SHA256 of [userId] keyed with your workspace's whole
  /// identity secret (`a44_idv_…`, from Settings › Identity verification in agent44), as
  /// lowercase hex. Compute it on your server, never in the app. While the workspace's
  /// Enforce is on (new workspaces start so), requests without the right signature are
  /// refused with a 401, so nobody can read a user's conversations by guessing their id.
  /// Keep it in a `SecureIdentityStorage`: in debug builds the SDK warns once when it's
  /// stored in plain SharedPreferences.
  final String? signature;

  /// Identity verification with a sign-in provider (Firebase Auth's ID token, Supabase
  /// Auth's access token, or an OpenID Connect provider's token), for a workspace that
  /// connected one in Settings › Identity verification. Its `sub` must be [userId].
  /// Either this or [signature] proves the user. When it expires, the SDK asks
  /// `onTokenExpired` (see `Agent44.configure`) for a fresh one; pass refreshed tokens
  /// with `Agent44.updateUserToken`.
  final String? token;

  /// Custom attributes, merged into what's stored (a null value removes one).
  final Map<String, Object?> attributes;

  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final _hex = RegExp(r'^[0-9a-fA-F]{64}$');

  /// Throws [ArgumentError] for an empty id, a malformed email, avatar, company URL
  /// or signature.
  void validate() {
    if (userId.trim().isEmpty) throw ArgumentError.value(userId, 'userId', 'must not be empty');
    final mail = email?.trim();
    if (mail != null && mail.isNotEmpty && !_email.hasMatch(mail)) {
      throw ArgumentError.value(email, 'email', 'is not an email address');
    }
    if (avatarUrl != null && !isHttpUrl(avatarUrl!)) throw ArgumentError.value(avatarUrl, 'avatarUrl', 'must be an http(s) URL');
    final sig = signature?.trim();
    if (sig != null && sig.isNotEmpty && !_hex.hasMatch(sig)) {
      throw ArgumentError.value(signature, 'signature', 'must be a 64-character hex HMAC-SHA256');
    }
    company?.validate();
  }

  /// The `/v1/identify` fields for this user (without ids and attributes).
  Map<String, Object?> toProfileJson() => {
    if (_present(email)) 'email': email!.trim(),
    if (_present(name)) 'name': name!.trim(),
    if (_present(phone)) 'phone': phone!.trim(),
    if (_present(avatarUrl)) 'avatar_url': avatarUrl!.trim(),
    if (company != null) 'company': company!.toJson(),
  };
}

class Agent44Company {
  const Agent44Company({this.name, this.url, this.description, this.employment, this.geolocation});

  final String? name;

  /// The company's website.
  final String? url;
  final String? description;

  /// The user's job at the company.
  final Agent44Employment? employment;

  /// Where the company is.
  final Agent44Geolocation? geolocation;

  void validate() {
    if (url != null && !isHttpUrl(url!)) throw ArgumentError.value(url, 'company.url', 'must be an http(s) URL');
  }

  Map<String, Object?> toJson() => {
    if (_present(name)) 'name': name!.trim(),
    if (_present(url)) 'url': url!.trim(),
    if (_present(description)) 'description': description!.trim(),
    if (employment != null) 'employment': employment!.toJson(),
    if (geolocation != null) 'geolocation': geolocation!.toJson(),
  };
}

class Agent44Employment {
  const Agent44Employment({this.title, this.role});

  /// Their job title, e.g. "CTO".
  final String? title;

  /// Their role, e.g. "Engineering".
  final String? role;

  Map<String, Object?> toJson() => {if (_present(title)) 'title': title!.trim(), if (_present(role)) 'role': role!.trim()};
}

class Agent44Geolocation {
  const Agent44Geolocation({this.city, this.country});

  final String? city;

  /// An ISO 3166-1 alpha-2 code ("FR") or a name.
  final String? country;

  Map<String, Object?> toJson() => {if (_present(city)) 'city': city!.trim(), if (_present(country)) 'country': country!.trim()};
}

/// Colours for [Agent44.trackEvent], as they appear on the user's timeline.
enum Agent44EventColor { black, blue, brown, green, grey, orange, pink, purple, red, yellow }

bool _present(String? value) => value != null && value.trim().isNotEmpty;

bool isHttpUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null && (uri.isScheme('http') || uri.isScheme('https')) && uri.host.isNotEmpty;
}
