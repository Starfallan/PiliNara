// Adapted from pakku.js (https://github.com/xmcp/pakku.js)
// Uses a copied dictionary derived from
// pakkujs/similarity/repo-cpp/src/pinyin_dict.txt.

import 'dart:collection';
import 'dart:io' show File;
import 'dart:typed_data';

class DanmakuPinyinEncoder {
  // The dictionary is parsed eagerly into a flat BMP CJK lookup table
  // (0x4E00..0x9FFF) without RegExp so both startup and hot-loop encoding stay
  // fast and allocation-free.
  DanmakuPinyinEncoder.withDictionaryContent(String content) {
    _load(content);
  }

  DanmakuPinyinEncoder.empty();

  factory DanmakuPinyinEncoder.fromFileSystem() {
    return DanmakuPinyinEncoder.withDictionaryContent(
      File(_assetPath).readAsStringSync(),
    );
  }

  static const String _assetPath = 'assets/danmaku_merge/pinyin_dict.txt';
  static const int _tokenBase = 0xE000;
  static const int _cjkStart = 0x4E00;
  static const int _cjkEnd = 0x9FFF;
  static const int _cjkSpan = _cjkEnd - _cjkStart + 1;

  static String get assetPath => _assetPath;

  // Packed entry per CJK code point: (secondary << 8) | primary. 0 means unmapped.
  final Uint16List _cjkTable = Uint16List(_cjkSpan);
  // Fallback for any code point outside [_cjkStart, _cjkEnd].
  HashMap<int, int>? _extraDict;

  int lookupPacked(int rune) {
    final offset = rune - _cjkStart;
    if (offset >= 0 && offset < _cjkSpan) {
      return _cjkTable[offset];
    }
    return _extraDict?[rune] ?? 0;
  }

  /// Appends pinyin tokens for [rune] into [out] starting at [writeIndex],
  /// returning the new write index.
  int writeRuneTokens(int rune, List<int> out, int writeIndex) {
    final packed = lookupPacked(rune);
    if (packed != 0) {
      out[writeIndex++] = _tokenBase + (packed & 0xFF);
      final secondary = packed >> 8;
      if (secondary != 0) {
        out[writeIndex++] = _tokenBase + secondary;
      }
      return writeIndex;
    }
    if (rune >= 0x41 && rune <= 0x5A) {
      out[writeIndex++] = rune + 32;
    } else {
      out[writeIndex++] = rune;
    }
    return writeIndex;
  }

  List<int> encode(String text) {
    if (text.isEmpty) {
      return const <int>[];
    }
    final tokens = <int>[];
    for (final rune in text.runes) {
      final packed = lookupPacked(rune);
      if (packed != 0) {
        tokens.add(_tokenBase + (packed & 0xFF));
        final secondary = packed >> 8;
        if (secondary != 0) {
          tokens.add(_tokenBase + secondary);
        }
      } else if (rune >= 0x41 && rune <= 0x5A) {
        tokens.add(rune + 32);
      } else {
        tokens.add(rune);
      }
    }
    return tokens;
  }

  void _load(String content) {
    // Hand-rolled scanner for `{0xXXXX, {P, S}},` lines — avoids 6,763 RegExp
    // matches, substring allocations, and per-entry List allocations.
    final len = content.length;
    var i = 0;
    while (i < len) {
      // Find opening '{' of line entry.
      while (i < len && content.codeUnitAt(i) != 0x7B) {
        i++;
      }
      if (i + 3 >= len) {
        break;
      }
      // Expect "0x" or "0X".
      if (content.codeUnitAt(i + 1) != 0x30 ||
          (content.codeUnitAt(i + 2) != 0x78 &&
              content.codeUnitAt(i + 2) != 0x58)) {
        // Advance to next line.
        while (i < len && content.codeUnitAt(i) != 0x0A) {
          i++;
        }
        continue;
      }
      i += 3;

      var codePoint = 0;
      var hexDigits = 0;
      while (i < len) {
        final d = _hexValue(content.codeUnitAt(i));
        if (d < 0) {
          break;
        }
        codePoint = (codePoint << 4) | d;
        hexDigits++;
        i++;
      }
      if (hexDigits == 0) {
        while (i < len && content.codeUnitAt(i) != 0x0A) {
          i++;
        }
        continue;
      }

      // Advance to inner '{' before primary.
      while (i < len && content.codeUnitAt(i) != 0x7B && content.codeUnitAt(i) != 0x0A) {
        i++;
      }
      if (i >= len || content.codeUnitAt(i) != 0x7B) {
        continue;
      }
      i++; // skip '{'

      // Parse primary decimal.
      while (i < len && content.codeUnitAt(i) == 0x20) {
        i++;
      }
      var primary = 0;
      var pDigits = 0;
      while (i < len) {
        final c = content.codeUnitAt(i) - 0x30;
        if (c < 0 || c > 9) {
          break;
        }
        primary = primary * 10 + c;
        pDigits++;
        i++;
      }

      // Skip ',' and spaces before secondary.
      while (i < len &&
          (content.codeUnitAt(i) == 0x2C || content.codeUnitAt(i) == 0x20)) {
        i++;
      }
      var secondary = 0;
      var sDigits = 0;
      while (i < len) {
        final c = content.codeUnitAt(i) - 0x30;
        if (c < 0 || c > 9) {
          break;
        }
        secondary = secondary * 10 + c;
        sDigits++;
        i++;
      }

      if (pDigits > 0 && sDigits > 0 && primary > 0) {
        final packed = (secondary << 8) | primary;
        final offset = codePoint - _cjkStart;
        if (offset >= 0 && offset < _cjkSpan) {
          _cjkTable[offset] = packed;
        } else {
          (_extraDict ??= HashMap<int, int>())[codePoint] = packed;
        }
      }

      // Advance to end of line.
      while (i < len && content.codeUnitAt(i) != 0x0A) {
        i++;
      }
    }
  }

  static int _hexValue(int c) {
    if (c >= 0x30 && c <= 0x39) return c - 0x30;
    if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
    if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
    return -1;
  }
}
