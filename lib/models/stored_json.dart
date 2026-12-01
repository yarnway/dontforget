import 'dart:convert';

Object? decodeStoredJson(String text) {
  try {
    return _decodeStoredJson(text);
  } on FormatException {
    // Never include persisted private content in migration diagnostics.
    throw const FormatException('Invalid stored JSON');
  }
}

/// Limits nesting before decoding and rejects duplicate keys rather than
/// silently letting the JSON decoder overwrite a previous value.
Object? _decodeStoredJson(String text) {
  final length = text.length;
  final containers = <Set<String>?>[];
  for (var index = 0; index < length; index++) {
    final character = text.codeUnitAt(index);
    if (character == 34) {
      final start = index++;
      var hasEscape = false;
      while (index < length) {
        final code = text.codeUnitAt(index);
        if (code == 34) break;
        if (code == 92) {
          hasEscape = true;
          index++;
        }
        index++;
      }
      if (index >= length) {
        throw const FormatException('Invalid stored JSON');
      }
      var next = index + 1;
      while (next < length) {
        final ws = text.codeUnitAt(next);
        if (ws != 32 && ws != 13 && ws != 10 && ws != 9) break;
        next++;
      }
      if (next < length && text.codeUnitAt(next) == 58) {
        if (containers.isEmpty || containers.last == null) {
          throw const FormatException('Invalid stored JSON');
        }
        final key = hasEscape
            ? jsonDecode(text.substring(start, index + 1)) as String
            : text.substring(start + 1, index);
        if (!containers.last!.add(key)) {
          throw const FormatException('Invalid stored JSON');
        }
      }
    } else if (character == 123 || character == 91) {
      containers.add(character == 123 ? <String>{} : null);
      if (containers.length > 64) {
        throw const FormatException('Invalid stored JSON');
      }
    } else if (character == 125 || character == 93) {
      if (containers.isEmpty) {
        throw const FormatException('Invalid stored JSON');
      }
      containers.removeLast();
    }
  }
  return jsonDecode(text);
}
