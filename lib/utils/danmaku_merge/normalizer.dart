// Inspired by pakku.js (https://github.com/xmcp/pakku.js)
// Reference: pakkujs/core/combine_worker.ts

import 'dart:typed_data';

class DanmakuNormalizer {
  static String normalize(String input) {
    // Adapted from pakku's text normalization flow: strip [\r\n\t] + trim,
    // ending punctuation trimming, width folding, whitespace cleanup, and
    // fixed 233/666 replacements — done in a single code-unit pass with zero
    // RegExp overhead and zero allocation on already-normalized ASCII/CJK text.
    final text = _stripControlAndTrim(input);
    final textLen = text.length;
    if (textLen == 0) {
      return '';
    }

    var end = textLen;
    while (end > 0 && _isEndingChar(text.codeUnitAt(end - 1))) {
      end--;
    }
    if (end == 0) {
      end = textLen;
    }

    // Fast path: check if the prefix [0, end) needs any width folding or
    // whitespace collapsing. Most CJK danmaku take this path without allocating
    // a buffer.
    var needsTransform = false;
    for (var i = 0; i < end; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x20 || _foldWidth(c) != c) {
        needsTransform = true;
        break;
      }
    }

    final String result;
    if (!needsTransform) {
      result = end == textLen ? text : text.substring(0, end);
    } else {
      final out = Uint16List(end);
      var outLen = 0;
      var pendingSpace = false;
      var prevOut = 0;

      for (var i = 0; i < end; i++) {
        final mapped = _foldWidth(text.codeUnitAt(i));
        if (mapped == 0x20) {
          pendingSpace = true;
          continue;
        }
        if (pendingSpace) {
          if (outLen == 0 ||
              !_isCjkOrFullwidth(prevOut) ||
              !_isCjkOrFullwidth(mapped)) {
            out[outLen++] = 0x20;
          }
          pendingSpace = false;
        }
        out[outLen++] = mapped;
        prevOut = mapped;
      }
      if (pendingSpace) {
        out[outLen++] = 0x20;
      }
      result = String.fromCharCodes(out, 0, outLen);
    }

    return _foldRepeatMemes(result);
  }

  static String _stripControlAndTrim(String input) {
    final len = input.length;
    var hasControl = false;
    for (var i = 0; i < len; i++) {
      final c = input.codeUnitAt(i);
      if (c == 0x0A || c == 0x0D || c == 0x09) {
        hasControl = true;
        break;
      }
    }
    if (!hasControl) {
      return input.trim();
    }
    final out = Uint16List(len);
    var outLen = 0;
    for (var i = 0; i < len; i++) {
      final c = input.codeUnitAt(i);
      if (c != 0x0A && c != 0x0D && c != 0x09) {
        out[outLen++] = c;
      }
    }
    return String.fromCharCodes(out, 0, outLen).trim();
  }

  static bool _isEndingChar(int c) {
    switch (c) {
      case 0x20: // ' '
      case 0x21: // '!'
      case 0x2B: // '+'
      case 0x2C: // ','
      case 0x2D: // '-'
      case 0x2E: // '.'
      case 0x2F: // '/'
      case 0x3D: // '='
      case 0x3F: // '?'
      case 0x40: // '@'
      case 0x5E: // '^'
      case 0x5F: // '_'
      case 0x7E: // '~'
      case 0x2026: // '…'
      case 0x2640: // '♀'
      case 0x2642: // '♂'
      case 0x3001: // '、'
      case 0x3002: // '。'
      case 0xFF01: // '！'
      case 0xFF0C: // '，'
      case 0xFF1F: // '？'
      case 0xFF5E: // '～'
        return true;
      default:
        return false;
    }
  }

  static int _foldWidth(int c) {
    if (c >= 0xFF02 && c <= 0xFF5E) {
      if (c != 0xFF0C && c != 0xFF1A && c != 0xFF1B && c != 0xFF1F) {
        return c - 0xFEE0;
      }
      return c;
    }
    switch (c) {
      case 0x3000:
        return 0x20;
      case 0x21: // '!' -> '！'
        return 0xFF01;
      case 0x2C: // ',' -> '，'
        return 0xFF0C;
      case 0x3A: // ':' -> '：'
        return 0xFF1A;
      case 0x3B: // ';' -> '；'
        return 0xFF1B;
      case 0x3F: // '?' -> '？'
        return 0xFF1F;
      default:
        return c;
    }
  }

  static bool _isCjkOrFullwidth(int c) {
    return (c >= 0x3000 && c <= 0x9FFF) || (c >= 0xFF00 && c <= 0xFFEF);
  }

  static String _foldRepeatMemes(String text) {
    final len = text.length;
    if (len < 3) {
      return text;
    }
    final first = text.codeUnitAt(0);
    if (first == 0x32) {
      // ^23{2,}$
      for (var i = 1; i < len; i++) {
        if (text.codeUnitAt(i) != 0x33) {
          return text;
        }
      }
      return '23333';
    }
    if (first == 0x36) {
      // ^6{3,}$
      for (var i = 1; i < len; i++) {
        if (text.codeUnitAt(i) != 0x36) {
          return text;
        }
      }
      return '66666';
    }
    return text;
  }
}
