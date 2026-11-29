import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/painting.dart';

/// LRU cache of decoded base64 image bytes so screens do not re-decode
/// the same Firestore photo strings on every rebuild.
class Base64ImageCache {
  Base64ImageCache._();

  static const int maxEntries = 80;
  static final LinkedHashMap<String, Uint8List> _entries = LinkedHashMap();

  static String? cleaned(String? raw) {
    if (raw == null) return null;
    var value = raw.trim();
    if (value.isEmpty) return null;
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return null;
    }
    if (value.contains(',')) {
      value = value.split(',').last.trim();
    }
    return value.isEmpty ? null : value;
  }

  static bool isNetworkUrl(String? raw) {
    final value = raw?.trim() ?? '';
    return value.startsWith('http://') || value.startsWith('https://');
  }

  static Uint8List? decode(String? raw) {
    final key = cleaned(raw);
    if (key == null) return null;

    final cached = _entries.remove(key);
    if (cached != null) {
      _entries[key] = cached;
      return cached;
    }

    try {
      final bytes = base64Decode(key);
      if (_entries.length >= maxEntries) {
        _entries.remove(_entries.keys.first);
      }
      _entries[key] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static MemoryImage? provider(String? raw) {
    final bytes = decode(raw);
    if (bytes == null) return null;
    return MemoryImage(bytes);
  }
}
