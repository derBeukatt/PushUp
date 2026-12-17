import 'voice_language.dart';
import 'voice_number_lexicons.dart';

/// One number recognized from a transcript.
class SpokenNumberMatch {
  const SpokenNumberMatch({required this.value, required this.fromDigits});

  /// The numeric value.
  final int value;

  /// Whether the match started with a digit token (for example `23`) rather
  /// than a number word (for example `twenty`).
  final bool fromDigits;

  @override
  String toString() =>
      'SpokenNumberMatch(value: $value, fromDigits: $fromDigits)';
}

/// Parses the last spoken number from a speech-recognition transcript.
///
/// The parser is pure, synchronous, and free of Flutter/platform imports. It
/// understands ASCII and Unicode digits in every locale and number words for
/// the languages in [VoiceLanguage]. For an unsupported language
/// ([language] is `null`) it parses digits only.
///
/// Counting semantics use the *last* number in the transcript because
/// recognizers emit cumulative partial results ("twenty", then "twenty three").
class SpokenNumberParser {
  SpokenNumberParser(this.language)
    : _lexicon = VoiceNumberLexicon.forLanguage(language) {
    final hundredMarkers =
        _lexicon?.hundredMarkers.toList() ?? <String>[];
    final thousandMarkers =
        _lexicon?.thousandMarkers.toList() ?? <String>[];
    final connectors = _lexicon?.connectors.toList() ?? <String>[];
    hundredMarkers.sort((a, b) => b.length.compareTo(a.length));
    thousandMarkers.sort((a, b) => b.length.compareTo(a.length));
    connectors.sort((a, b) => b.length.compareTo(a.length));
    _hundredMarkers = hundredMarkers;
    _thousandMarkers = thousandMarkers;
    _connectors = connectors;
  }

  /// The resolved language, or `null` for digits-only parsing.
  final VoiceLanguage? language;

  final VoiceNumberLexicon? _lexicon;
  late final List<String> _hundredMarkers;
  late final List<String> _thousandMarkers;
  late final List<String> _connectors;

  /// Returns the last number in [transcript], or `null` when none is found.
  int? parseLastNumber(String transcript) => parseLastMatch(transcript)?.value;

  /// Returns the last number match in [transcript], including whether it was
  /// produced by a digit token, or `null` when no number is found.
  SpokenNumberMatch? parseLastMatch(String transcript) {
    final matches = parseAllMatches(transcript);
    return matches.isEmpty ? null : matches.last;
  }

  /// Returns every number in [transcript], in spoken order.
  ///
  /// "one two three" yields `[1, 2, 3]` rather than `123` because separate
  /// numbers are not combined into a single value.
  List<int> parseAll(String transcript) => [
    for (final match in parseAllMatches(transcript)) match.value,
  ];

  /// Returns every number match in [transcript], in spoken order.
  List<SpokenNumberMatch> parseAllMatches(String transcript) {
    final tokens = _normalize(transcript);
    final matches = <SpokenNumberMatch>[];
    var index = 0;
    while (index < tokens.length) {
      final match = _parseNumberAt(tokens, index);
      if (match != null) {
        matches.add(
          SpokenNumberMatch(
            value: match.value,
            fromDigits: int.tryParse(tokens[index]) != null,
          ),
        );
        index = match.end;
      } else {
        index++;
      }
    }
    return matches;
  }

  _NumberMatch? _parseNumberAt(
    List<String> tokens,
    int start, {
    int maxValue = 100000,
  }) {
    if (start >= tokens.length) return null;
    final token = tokens[start];

    // Without a supported lexicon only digits are recognized.
    if (_lexicon == null) {
      final digits = int.tryParse(token);
      if (digits == null || digits > maxValue) return null;
      return _NumberMatch(digits, start + 1);
    }

    if (language == VoiceLanguage.french) {
      final french = _parseFrenchSpecial(tokens, start, maxValue);
      if (french != null) return french;
    }

    final leading = _parseLeadingValue(tokens, start);
    if (leading == null || leading.value > maxValue) return null;

    var value = leading.value;
    var end = leading.end;

    // Prefix + thousand marker, optionally followed by a remainder < 1000.
    if (end < tokens.length && _thousandMarkers.contains(tokens[end])) {
      value *= 1000;
      end++;
      final remainderStart = _skipConnector(tokens, end);
      final remainder = _parseNumberAt(
        tokens,
        remainderStart,
        maxValue: 999,
      );
      if (remainder != null &&
          remainder.value < 1000 &&
          value + remainder.value <= maxValue) {
        value += remainder.value;
        end = remainder.end;
      }
      return value <= maxValue ? _NumberMatch(value, end) : null;
    }

    // Prefix + hundred marker, optionally followed by a remainder < 100.
    if (end < tokens.length && _hundredMarkers.contains(tokens[end])) {
      value *= 100;
      end++;
      final remainderStart = _skipConnector(tokens, end);
      final remainder = _parseNumberAt(tokens, remainderStart, maxValue: 99);
      if (remainder != null &&
          remainder.value < 100 &&
          value + remainder.value <= maxValue) {
        value += remainder.value;
        end = remainder.end;
      }
      return value <= maxValue ? _NumberMatch(value, end) : null;
    }

    // A single token may already contain a full thousand or hundred
    // (e.g. German `einhundert`, Italian `duecento`, Spanish `doscientos`).
    if (value > 0 && value % 1000 == 0) {
      final remainderStart = _skipConnector(tokens, end);
      final remainder = _parseNumberAt(
        tokens,
        remainderStart,
        maxValue: 999,
      );
      if (remainder != null &&
          remainder.value < 1000 &&
          value + remainder.value <= maxValue) {
        value += remainder.value;
        end = remainder.end;
      }
    } else if (value >= 100 && value % 100 == 0) {
      final remainderStart = _skipConnector(tokens, end);
      final remainder = _parseNumberAt(tokens, remainderStart, maxValue: 99);
      if (remainder != null &&
          remainder.value < 100 &&
          value + remainder.value <= maxValue) {
        value += remainder.value;
        end = remainder.end;
      }
    }

    return value <= maxValue ? _NumberMatch(value, end) : null;
  }

  /// Consumes a single number word (or a tens + unit phrase) without crossing
  /// a hundred/thousand marker.
  _NumberMatch? _parseLeadingValue(List<String> tokens, int start) {
    final value = _singleValue(tokens[start]);
    if (value == null) return null;

    var end = start + 1;

    if (_isTens(value)) {
      if (end < tokens.length) {
        final directUnit = _singleUnit(tokens[end]);
        if (directUnit != null && _tensUnitAllowed(directUnit)) {
          return _withFrenchTenTail(tokens, value, directUnit, end + 1);
        }
        if (_connectors.contains(tokens[end]) && end + 1 < tokens.length) {
          final connectorUnit = _singleUnit(tokens[end + 1]);
          if (connectorUnit != null && _tensUnitAllowed(connectorUnit)) {
            return _withFrenchTenTail(
              tokens,
              value,
              connectorUnit,
              end + 2,
            );
          }
        }
      }
    } else if (value >= 1 && value <= 9) {
      // German/Dutch split form: "fünf und zwanzig" → 25.
      if (end + 1 < tokens.length && _connectors.contains(tokens[end])) {
        final tens = _singleValue(tokens[end + 1]);
        if (tens != null && _isTens(tens)) {
          return _NumberMatch(value + tens, end + 2);
        }
      }
    }

    return _NumberMatch(value, end);
  }

  /// French `soixante dix neuf` is 60 + 10 + 9. Without the tail, 60 + 10 is
  /// the valid 70.
  _NumberMatch _withFrenchTenTail(
    List<String> tokens,
    int tens,
    int unit,
    int end,
  ) {
    if (language == VoiceLanguage.french &&
        unit == 10 &&
        end < tokens.length) {
      final tail = _singleUnit(tokens[end]);
      if (tail != null && tail >= 1 && tail <= 9) {
        return _NumberMatch(tens + unit + tail, end + 1);
      }
    }
    return _NumberMatch(tens + unit, end);
  }

  _NumberMatch? _parseFrenchSpecial(
    List<String> tokens,
    int start,
    int maxValue,
  ) {
    final token = tokens[start];

    // quatre-vingt(s) = 80, plus an optional dix and/or unit:
    // quatre-vingt-dix-neuf = 99, quatre-vingt-onze = 91.
    if (token == 'quatre' &&
        start + 1 < tokens.length &&
        (tokens[start + 1] == 'vingt' || tokens[start + 1] == 'vingts')) {
      var value = 80;
      var end = start + 2;
      if (end < tokens.length && tokens[end] == 'dix') {
        value += 10;
        end++;
        final unit = end < tokens.length ? _singleUnit(tokens[end]) : null;
        if (unit != null && unit >= 1 && unit <= 9) {
          value += unit;
          end++;
        }
      } else {
        var next = end;
        if (next < tokens.length && _connectors.contains(tokens[next])) {
          next++;
        }
        final unit = next < tokens.length ? _singleUnit(tokens[next]) : null;
        if (unit != null && unit >= 1 && unit <= 19) {
          value += unit;
          end = next + 1;
        }
      }
      return value <= maxValue ? _NumberMatch(value, end) : null;
    }

    // dix-sept / dix-huit / dix-neuf, which hyphen normalization splits into
    // two tokens.
    if (token == 'dix' && start + 1 < tokens.length) {
      final unit = _singleUnit(tokens[start + 1]);
      if (unit != null && unit >= 1 && unit <= 9) {
        return _NumberMatch(10 + unit, start + 2);
      }
    }

    return null;
  }

  bool _tensUnitAllowed(int unit) {
    if (unit < 1) return false;
    return language == VoiceLanguage.french ? unit <= 19 : unit <= 9;
  }

  int _skipConnector(List<String> tokens, int index) {
    if (index < tokens.length && _connectors.contains(tokens[index])) {
      return index + 1;
    }
    return index;
  }

  int? _singleUnit(String token) {
    final value = _singleValue(token);
    if (value == null || value < 1 || value > 19) return null;
    return value;
  }

  static bool _isTens(int value) =>
      value >= 20 && value <= 90 && value % 10 == 0;

  int? _singleValue(String token, [int depth = 0]) {
    if (token.isEmpty || depth > 12) return null;

    final digits = int.tryParse(token);
    if (digits != null) return digits;

    final lexicon = _lexicon;
    if (lexicon == null) return null;

    final direct = lexicon.directValue(token);
    if (direct != null) return direct;

    if (_hundredMarkers.contains(token)) return 100;
    if (_thousandMarkers.contains(token)) return 1000;

    // Thousand before hundred so `duecentomila` parses as 200 * 1000.
    for (final marker in _thousandMarkers) {
      final index = token.indexOf(marker);
      if (index < 0) continue;
      final prefix = token.substring(0, index);
      final suffix = token.substring(index + marker.length);
      final prefixValue = prefix.isEmpty
          ? 1
          : _singleValue(prefix, depth + 1);
      if (prefixValue == null) continue;
      final suffixValue = suffix.isEmpty
          ? 0
          : _singleValue(suffix, depth + 1);
      if (suffix.isNotEmpty && suffixValue == null) continue;
      return prefixValue * 1000 + (suffixValue ?? 0);
    }

    for (final marker in _hundredMarkers) {
      final index = token.indexOf(marker);
      if (index < 0) continue;
      final prefix = token.substring(0, index);
      final suffix = token.substring(index + marker.length);
      final prefixValue = prefix.isEmpty
          ? 1
          : _singleValue(prefix, depth + 1);
      if (prefixValue == null) continue;
      final suffixValue = suffix.isEmpty
          ? 0
          : _singleValue(suffix, depth + 1);
      if (suffix.isNotEmpty && suffixValue == null) continue;
      return prefixValue * 100 + (suffixValue ?? 0);
    }

    // German/Dutch/Portuguese compounds can contain a connector without
    // spaces: einundzwanzig, drieëntwintig, vinteedois.
    for (final connector in _connectors) {
      var index = token.indexOf(connector);
      while (index > 0 && index + connector.length < token.length) {
        final left = _singleValue(
          token.substring(0, index),
          depth + 1,
        );
        final right = _singleValue(
          token.substring(index + connector.length),
          depth + 1,
        );
        if (left != null && right != null) {
          final combined = _combine(left, right);
          if (combined != null) return combined;
        }
        index = token.indexOf(connector, index + 1);
      }
    }

    // Italian tens + unit, and hyphen-less compounds in other languages.
    for (var index = 1; index < token.length; index++) {
      final left = _singleValue(token.substring(0, index), depth + 1);
      if (left == null) continue;
      final right = _singleValue(token.substring(index), depth + 1);
      if (right == null) continue;
      final combined = _combine(left, right);
      if (combined != null) return combined;
    }

    return null;
  }

  static int? _combine(int left, int right) {
    if (_isTens(left) && right >= 1 && right <= 19) return left + right;
    if (left >= 1 && left <= 9 && _isTens(right)) return left + right;
    if (left >= 100 && left % 100 == 0 && right > 0 && right < 100) {
      return left + right;
    }
    if (left >= 1000 && left % 1000 == 0 && right > 0 && right < 1000) {
      return left + right;
    }
    return null;
  }

  static List<String> _normalize(String transcript) {
    if (transcript.isEmpty) return const [];
    var text = transcript.toLowerCase();

    // Convert non-ASCII decimal digits to ASCII so every locale can count.
    final digits = StringBuffer();
    for (final rune in text.runes) {
      final digit = _asciiDigit(rune);
      if (digit != null) {
        digits.write(digit);
      } else {
        digits.writeCharCode(rune);
      }
    }
    text = digits.toString();

    // Hyphens, apostrophes and punctuation separate words.
    text = text.replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ');
    text = _fold(text);

    return text
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList();
  }

  static int? _asciiDigit(int rune) {
    if (rune >= 0x30 && rune <= 0x39) return rune - 0x30;
    const zeroCodePoints = [
      0x0660, // Arabic-Indic
      0x06F0, // Eastern Arabic
      0x0966, // Devanagari
      0x09E6, // Bengali
      0x0A66, // Gurmukhi
      0x0AE6, // Gujarati
      0x0B66, // Oriya
      0x0BE6, // Tamil
      0x0C66, // Telugu
      0x0CE6, // Kannada
      0x0D66, // Malayalam
      0x0E50, // Thai
      0x0ED0, // Lao
      0x0F20, // Tibetan
      0x1040, // Myanmar
      0x17E0, // Khmer
      0x1810, // Mongolian
      0xFF10, // Fullwidth
    ];
    for (final zero in zeroCodePoints) {
      if (rune >= zero && rune <= zero + 9) return rune - zero;
    }
    return null;
  }

  static String _fold(String text) {
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(_foldMap[char] ?? char);
    }
    return buffer.toString();
  }

  static const Map<String, String> _foldMap = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a',
    'ā': 'a', 'ă': 'a', 'ą': 'a',
    'ç': 'c', 'ć': 'c', 'č': 'c',
    'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ė': 'e',
    'ę': 'e', 'ě': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', 'į': 'i',
    'ñ': 'n', 'ń': 'n', 'ň': 'n',
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o',
    'ō': 'o', 'ő': 'o',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', 'ů': 'u',
    'ű': 'u',
    'ý': 'y', 'ÿ': 'y',
    'ß': 'ss', 'œ': 'oe', 'æ': 'ae', 'þ': 'th', 'ð': 'd',
  };
}

class _NumberMatch {
  const _NumberMatch(this.value, this.end);

  final int value;
  final int end;
}
