// Small, forgiving readers for API JSON: a missing or wrongly typed field becomes
// null (or the given fallback) instead of a cast error, so a server that adds or
// changes a field never crashes an app.

typedef Json = Map<String, dynamic>;

String? str(Object? value) => value is String ? value : null;
String strOr(Object? value, String fallback) => value is String ? value : fallback;
int? integer(Object? value) => value is int ? value : (value is num ? value.toInt() : null);
bool boolean(Object? value, [bool fallback = false]) => value is bool ? value : fallback;
Json? obj(Object? value) => value is Map ? value.cast<String, dynamic>() : null;

List<T> list<T>(Object? value, T? Function(Json) read) {
  if (value is! List) return const [];
  final out = <T>[];
  for (final item in value) {
    final json = obj(item);
    if (json == null) continue;
    final parsed = read(json);
    if (parsed != null) out.add(parsed);
  }
  return out;
}

List<String> strings(Object? value) => value is List ? value.whereType<String>().toList() : const [];

DateTime? date(Object? value) => value is String ? DateTime.tryParse(value) : null;
