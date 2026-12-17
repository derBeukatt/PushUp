import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/workout/domain/spoken_number_parser.dart';
import 'package:pushup_tracker/features/workout/domain/voice_language.dart';

int? _parse(VoiceLanguage language, String transcript) {
  return SpokenNumberParser(language).parseLastNumber(transcript);
}

void _expectLanguageSamples(
  VoiceLanguage language,
  Map<String, int> samples,
) {
  for (final entry in samples.entries) {
    expect(
      _parse(language, entry.key),
      entry.value,
      reason: '${language.englishLabel}: "${entry.key}"',
    );
  }
}

void main() {
  group('digits', () {
    test('parses plain ASCII numbers', () {
      expect(_parse(VoiceLanguage.english, '23'), 23);
      expect(_parse(VoiceLanguage.english, ' 12 '), 12);
      expect(_parse(VoiceLanguage.english, 'I did 12 reps'), 12);
      expect(_parse(VoiceLanguage.english, '0'), 0);
      expect(_parse(VoiceLanguage.english, '007'), 7);
    });

    test('parses Unicode decimal digits', () {
      expect(_parse(VoiceLanguage.english, '٢٣'), 23); // Arabic-Indic
      expect(_parse(VoiceLanguage.english, '۲۳'), 23); // Eastern Arabic
      expect(_parse(VoiceLanguage.english, '२३'), 23); // Devanagari
      expect(_parse(VoiceLanguage.english, '２３'), 23); // Fullwidth
    });

    test('unsupported languages still parse digits', () {
      final parser = SpokenNumberParser(null);
      expect(parser.parseLastNumber('I did 23 reps'), 23);
      expect(parser.parseLastNumber('twenty three'), isNull);
      expect(parser.parseLastNumber('hello'), isNull);
    });
  });

  group('English', () {
    test('parses 0–100 samples', () {
      _expectLanguageSamples(VoiceLanguage.english, {
        'zero': 0,
        'one': 1,
        'seven': 7,
        'ten': 10,
        'eleven': 11,
        'thirteen': 13,
        'nineteen': 19,
        'twenty': 20,
        'twenty one': 21,
        'twenty three': 23,
        'thirty': 30,
        'forty two': 42,
        'fifty': 50,
        'sixty': 60,
        'seventy': 70,
        'seventy one': 71,
        'eighty': 80,
        'ninety': 90,
        'ninety nine': 99,
        'one hundred': 100,
      });
    });

    test('parses hundreds', () {
      expect(_parse(VoiceLanguage.english, 'one hundred and five'), 105);
      expect(_parse(VoiceLanguage.english, 'one hundred ten'), 110);
      expect(_parse(VoiceLanguage.english, 'one hundred twenty three'), 123);
      expect(_parse(VoiceLanguage.english, 'two hundred'), 200);
      expect(_parse(VoiceLanguage.english, 'nine hundred ninety nine'), 999);
    });

    test('parses thousands', () {
      expect(_parse(VoiceLanguage.english, 'one thousand'), 1000);
      expect(_parse(VoiceLanguage.english, 'two thousand five hundred'), 2500);
      expect(
        _parse(VoiceLanguage.english, 'one thousand two hundred thirty four'),
        1234,
      );
    });

    test('parses recognizer aliases', () {
      expect(_parse(VoiceLanguage.english, 'to'), 2);
      expect(_parse(VoiceLanguage.english, 'for'), 4);
      expect(_parse(VoiceLanguage.english, 'won'), 1);
      expect(_parse(VoiceLanguage.english, 'tree'), 3);
    });
  });

  group('German', () {
    test('parses 0–100 samples', () {
      _expectLanguageSamples(VoiceLanguage.german, {
        'null': 0,
        'eins': 1,
        'sieben': 7,
        'zehn': 10,
        'elf': 11,
        'dreizehn': 13,
        'sechzehn': 16,
        'neunzehn': 19,
        'zwanzig': 20,
        'einundzwanzig': 21,
        'dreiundzwanzig': 23,
        'dreissig': 30,
        'zweiundvierzig': 42,
        'fünfzig': 50,
        'sechzig': 60,
        'siebzig': 70,
        'einundsiebzig': 71,
        'achtzig': 80,
        'neunzig': 90,
        'neunundneunzig': 99,
        'einhundert': 100,
      });
    });

    test('parses split and compound forms', () {
      expect(_parse(VoiceLanguage.german, 'fünf und zwanzig'), 25);
      expect(_parse(VoiceLanguage.german, 'einhunderteins'), 101);
      expect(_parse(VoiceLanguage.german, 'einhundertfünf'), 105);
      expect(
        _parse(VoiceLanguage.german, 'einhundertdreiundzwanzig'),
        123,
      );
      expect(_parse(VoiceLanguage.german, 'zweitausend'), 2000);
    });
  });

  group('Spanish', () {
    test('parses 0–100 samples', () {
      _expectLanguageSamples(VoiceLanguage.spanish, {
        'cero': 0,
        'uno': 1,
        'siete': 7,
        'diez': 10,
        'once': 11,
        'trece': 13,
        'dieciséis': 16,
        'diecinueve': 19,
        'veinte': 20,
        'veintiuno': 21,
        'veintitrés': 23,
        'treinta': 30,
        'cuarenta y dos': 42,
        'cincuenta': 50,
        'sesenta': 60,
        'setenta': 70,
        'setenta y uno': 71,
        'ochenta': 80,
        'noventa': 90,
        'noventa y nueve': 99,
        'cien': 100,
      });
    });

    test('parses hundreds', () {
      expect(_parse(VoiceLanguage.spanish, 'ciento cinco'), 105);
      expect(_parse(VoiceLanguage.spanish, 'ciento veintitrés'), 123);
      expect(_parse(VoiceLanguage.spanish, 'doscientos'), 200);
      expect(_parse(VoiceLanguage.spanish, 'doscientos cinco'), 205);
      expect(_parse(VoiceLanguage.spanish, 'novecientos noventa y nueve'), 999);
    });
  });

  group('French', () {
    test('parses 0–100 samples', () {
      _expectLanguageSamples(VoiceLanguage.french, {
        'zéro': 0,
        'un': 1,
        'sept': 7,
        'dix': 10,
        'onze': 11,
        'treize': 13,
        'seize': 16,
        'dix-sept': 17,
        'dix-neuf': 19,
        'vingt': 20,
        'vingt et un': 21,
        'vingt-trois': 23,
        'trente': 30,
        'quarante-deux': 42,
        'cinquante': 50,
        'soixante': 60,
        'soixante-dix': 70,
        'soixante et onze': 71,
        'soixante-douze': 72,
        'quatre-vingts': 80,
        'quatre-vingt-un': 81,
        'quatre-vingt-dix': 90,
        'quatre-vingt-onze': 91,
        'quatre-vingt-dix-neuf': 99,
        'cent': 100,
      });
    });

    test('parses seventies and hundreds', () {
      expect(_parse(VoiceLanguage.french, 'soixante-dix-neuf'), 79);
      expect(_parse(VoiceLanguage.french, 'cent cinq'), 105);
      expect(_parse(VoiceLanguage.french, 'cent vingt-trois'), 123);
      expect(_parse(VoiceLanguage.french, 'deux cents'), 200);
      expect(_parse(VoiceLanguage.french, 'deux cent cinq'), 205);
    });
  });

  group('Italian', () {
    test('parses 0–100 samples', () {
      _expectLanguageSamples(VoiceLanguage.italian, {
        'zero': 0,
        'uno': 1,
        'sette': 7,
        'dieci': 10,
        'undici': 11,
        'tredici': 13,
        'sedici': 16,
        'diciannove': 19,
        'venti': 20,
        'ventuno': 21,
        'ventitré': 23,
        'ventotto': 28,
        'trenta': 30,
        'quarantadue': 42,
        'cinquanta': 50,
        'sessanta': 60,
        'settanta': 70,
        'settantuno': 71,
        'ottanta': 80,
        'novanta': 90,
        'novantanove': 99,
        'cento': 100,
      });
    });

    test('parses hundreds', () {
      expect(_parse(VoiceLanguage.italian, 'centocinque'), 105);
      expect(_parse(VoiceLanguage.italian, 'centoventitré'), 123);
      expect(_parse(VoiceLanguage.italian, 'duecento'), 200);
      expect(_parse(VoiceLanguage.italian, 'duecentocinque'), 205);
      expect(_parse(VoiceLanguage.italian, 'novecentonovantanove'), 999);
    });
  });

  group('Portuguese', () {
    test('parses 0–100 samples', () {
      _expectLanguageSamples(VoiceLanguage.portuguese, {
        'zero': 0,
        'um': 1,
        'sete': 7,
        'dez': 10,
        'onze': 11,
        'treze': 13,
        'dezesseis': 16,
        'dezenove': 19,
        'vinte': 20,
        'vinte e um': 21,
        'vinte e três': 23,
        'trinta': 30,
        'quarenta e dois': 42,
        'cinquenta': 50,
        'sessenta': 60,
        'setenta': 70,
        'setenta e um': 71,
        'oitenta': 80,
        'noventa': 90,
        'noventa e nove': 99,
        'cem': 100,
      });
    });

    test('parses hundreds', () {
      expect(_parse(VoiceLanguage.portuguese, 'cento e cinco'), 105);
      expect(_parse(VoiceLanguage.portuguese, 'cento e vinte e três'), 123);
      expect(_parse(VoiceLanguage.portuguese, 'duzentos'), 200);
      expect(_parse(VoiceLanguage.portuguese, 'duzentos e cinco'), 205);
      expect(_parse(VoiceLanguage.portuguese, 'novecentos e noventa e nove'), 999);
    });
  });

  group('Dutch', () {
    test('parses 0–100 samples', () {
      _expectLanguageSamples(VoiceLanguage.dutch, {
        'nul': 0,
        'een': 1,
        'zeven': 7,
        'tien': 10,
        'elf': 11,
        'dertien': 13,
        'zestien': 16,
        'negentien': 19,
        'twintig': 20,
        'eenentwintig': 21,
        'drieëntwintig': 23,
        'dertig': 30,
        'tweeënveertig': 42,
        'vijftig': 50,
        'zestig': 60,
        'zeventig': 70,
        'eenenzeventig': 71,
        'tachtig': 80,
        'negentig': 90,
        'negenennegentig': 99,
        'honderd': 100,
      });
    });

    test('parses hundreds', () {
      expect(_parse(VoiceLanguage.dutch, 'honderd vijf'), 105);
      expect(_parse(VoiceLanguage.dutch, 'honderddrieëntwintig'), 123);
      expect(_parse(VoiceLanguage.dutch, 'tweehonderd'), 200);
      expect(_parse(VoiceLanguage.dutch, 'tweehonderd vijf'), 205);
      expect(_parse(VoiceLanguage.dutch, 'negenhonderdnegenennegentig'), 999);
    });
  });

  group('noise and multiple numbers', () {
    test('returns null when no number is present', () {
      expect(_parse(VoiceLanguage.english, ''), isNull);
      expect(_parse(VoiceLanguage.english, 'hello there'), isNull);
      expect(_parse(VoiceLanguage.english, '...'), isNull);
    });

    test('does not merge adjacent units', () {
      final parser = SpokenNumberParser(VoiceLanguage.english);
      expect(parser.parseAll('one two three'), [1, 2, 3]);
      expect(parser.parseLastNumber('one two three'), 3);
    });

    test('returns the last number in a sentence', () {
      final parser = SpokenNumberParser(VoiceLanguage.english);
      expect(
        parser.parseAll('I did twenty, then twenty one'),
        [20, 21],
      );
      expect(
        parser.parseLastNumber('I did twenty, then twenty one'),
        21,
      );
    });

    test('handles a mix of words and digits', () {
      expect(_parse(VoiceLanguage.english, 'twenty 3'), 23);
      expect(_parse(VoiceLanguage.english, 'I did 20 then twenty one'), 21);
    });
  });

  test('parseLastMatch reports whether the match came from digits', () {
    final parser = SpokenNumberParser(VoiceLanguage.english);
    expect(parser.parseLastMatch('23')?.fromDigits, isTrue);
    expect(parser.parseLastMatch('I did 12 reps')?.fromDigits, isTrue);
    expect(parser.parseLastMatch('twenty three')?.fromDigits, isFalse);
    final words = parser.parseLastMatch('one two three');
    expect(words?.value, 3);
    expect(words?.fromDigits, isFalse);
    expect(parser.parseLastMatch('hello'), isNull);
  });

  test('resolveVoiceLanguage maps the device language', () {
    expect(
      resolveVoiceLanguage(VoiceLanguage.automatic, 'de'),
      VoiceLanguage.german,
    );
    expect(
      resolveVoiceLanguage(VoiceLanguage.automatic, 'pt'),
      VoiceLanguage.portuguese,
    );
    expect(resolveVoiceLanguage(VoiceLanguage.automatic, 'ja'), isNull);
    expect(
      resolveVoiceLanguage(VoiceLanguage.spanish, 'de'),
      VoiceLanguage.spanish,
    );
  });

  test('resolveVoiceLocaleId prefers installed ids then language prefix', () {
    expect(
      resolveVoiceLocaleId(VoiceLanguage.english, ['en_GB', 'en_US']),
      'en_US',
    );
    expect(
      resolveVoiceLocaleId(VoiceLanguage.english, ['en_IE', 'fr_FR']),
      'en_IE',
    );
    expect(resolveVoiceLocaleId(VoiceLanguage.english, ['fr_FR']), isNull);
    expect(
      resolveVoiceLocaleId(VoiceLanguage.automatic, ['en_US']),
      isNull,
    );
  });
}
