const int kMaxNameLength = 80;

/// Returns an error message, or null when [value] is an acceptable name.
String? validateName(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) return 'Enter a name';
  if (trimmed.length > kMaxNameLength) {
    return 'Use $kMaxNameLength characters or fewer';
  }
  return null;
}

String normalizeNameKey(String v) =>
    v.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

String? validateUniqueName(String? value, Set<String> takenKeys) {
  final base = validateName(value);
  if (base != null) return base;
  return takenKeys.contains(normalizeNameKey(value!))
      ? 'That name already exists here'
      : null;
}

/// "Name" -> "Name (2)", "Name (3)", ...
String uniqueName(String base, Set<String> takenKeys) {
  if (!takenKeys.contains(normalizeNameKey(base))) return base;
  for (var n = 2; ; n++) {
    final suffix = ' ($n)';
    final room = kMaxNameLength - suffix.length;
    final stem = base.length > room
        ? base.substring(0, room).trimRight()
        : base;
    final c = '$stem$suffix';
    if (!takenKeys.contains(normalizeNameKey(c))) return c;
  }
}

final class DuplicateNameException implements Exception {
  const DuplicateNameException(this.name);
  final String name;
  String get message => '"$name" already exists in this location.';
  @override
  String toString() => message;
}
