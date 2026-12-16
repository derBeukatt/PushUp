import 'voice_language.dart';

/// Spoken-number words for one language.
///
/// All keys are lowercase and deaccented ("folded") because the parser
/// normalizes transcripts before matching. A key may map to any number, which
/// lets irregular forms (for example Spanish `veintitrés` or French
/// `quatre-vingts`) live alongside the regular composition rules.
class VoiceNumberLexicon {
  const VoiceNumberLexicon({
    required this.units,
    required this.tens,
    required this.hundreds,
    required this.hundredMarkers,
    required this.thousandMarkers,
    required this.connectors,
    this.aliases = const {},
  });

  /// Numbers 0–19 plus any irregular forms in that range.
  final Map<String, int> units;

  /// Multiples of ten (20, 30, … 90).
  final Map<String, int> tens;

  /// Irregular hundreds such as Spanish `doscientos` or `quinientos`.
  final Map<String, int> hundreds;

  /// Words meaning "hundred", used for composition such as `one hundred`.
  final Set<String> hundredMarkers;

  /// Words meaning "thousand".
  final Set<String> thousandMarkers;

  /// Connector words such as `and`, `und`, `y`, `et` or `e`.
  final Set<String> connectors;

  /// Extra recognizer homophones and alternate spellings.
  final Map<String, int> aliases;

  /// Returns the lexicon for [language], or `null` for digits-only parsing.
  static VoiceNumberLexicon? forLanguage(VoiceLanguage? language) {
    return switch (language) {
      null || VoiceLanguage.automatic => null,
      VoiceLanguage.english => english,
      VoiceLanguage.german => german,
      VoiceLanguage.spanish => spanish,
      VoiceLanguage.french => french,
      VoiceLanguage.italian => italian,
      VoiceLanguage.portuguese => portuguese,
      VoiceLanguage.dutch => dutch,
    };
  }

  /// Direct lookup in all word maps, without composition.
  int? directValue(String token) {
    return units[token] ?? tens[token] ?? hundreds[token] ?? aliases[token];
  }

  static const english = VoiceNumberLexicon(
    units: {
      'zero': 0,
      'one': 1,
      'two': 2,
      'three': 3,
      'four': 4,
      'five': 5,
      'six': 6,
      'seven': 7,
      'eight': 8,
      'nine': 9,
      'ten': 10,
      'eleven': 11,
      'twelve': 12,
      'thirteen': 13,
      'fourteen': 14,
      'fifteen': 15,
      'sixteen': 16,
      'seventeen': 17,
      'eighteen': 18,
      'nineteen': 19,
    },
    tens: {
      'twenty': 20,
      'thirty': 30,
      'forty': 40,
      'fifty': 50,
      'sixty': 60,
      'seventy': 70,
      'eighty': 80,
      'ninety': 90,
    },
    hundreds: {},
    hundredMarkers: {'hundred'},
    thousandMarkers: {'thousand'},
    connectors: {'and'},
    aliases: {
      'to': 2,
      'too': 2,
      'for': 4,
      'fore': 4,
      'won': 1,
      'tree': 3,
      'ate': 8,
      'fourty': 40,
    },
  );

  static const german = VoiceNumberLexicon(
    units: {
      'null': 0,
      'eins': 1,
      'ein': 1,
      'zwei': 2,
      'zwo': 2,
      'drei': 3,
      'vier': 4,
      'funf': 5,
      'sechs': 6,
      'sieben': 7,
      'acht': 8,
      'neun': 9,
      'zehn': 10,
      'elf': 11,
      'zwolf': 12,
      'dreizehn': 13,
      'vierzehn': 14,
      'funfzehn': 15,
      'sechzehn': 16,
      'siebzehn': 17,
      'achtzehn': 18,
      'neunzehn': 19,
    },
    tens: {
      'zwanzig': 20,
      'dreissig': 30,
      'vierzig': 40,
      'funfzig': 50,
      'sechzig': 60,
      'siebzig': 70,
      'achtzig': 80,
      'neunzig': 90,
    },
    hundreds: {},
    hundredMarkers: {'hundert'},
    thousandMarkers: {'tausend'},
    connectors: {'und'},
    aliases: {'dreizig': 30},
  );

  static const spanish = VoiceNumberLexicon(
    units: {
      'cero': 0,
      'uno': 1,
      'un': 1,
      'una': 1,
      'dos': 2,
      'tres': 3,
      'cuatro': 4,
      'cinco': 5,
      'seis': 6,
      'siete': 7,
      'ocho': 8,
      'nueve': 9,
      'diez': 10,
      'once': 11,
      'doce': 12,
      'trece': 13,
      'catorce': 14,
      'quince': 15,
      'dieciseis': 16,
      'diecisiete': 17,
      'dieciocho': 18,
      'diecinueve': 19,
      'veinte': 20,
      'veintiuno': 21,
      'veintiun': 21,
      'veintiuna': 21,
      'veintidos': 22,
      'veintitres': 23,
      'veinticuatro': 24,
      'veinticinco': 25,
      'veintiseis': 26,
      'veintisiete': 27,
      'veintiocho': 28,
      'veintinueve': 29,
    },
    tens: {
      'treinta': 30,
      'cuarenta': 40,
      'cincuenta': 50,
      'sesenta': 60,
      'setenta': 70,
      'ochenta': 80,
      'noventa': 90,
    },
    hundreds: {
      'doscientos': 200,
      'trescientos': 300,
      'cuatrocientos': 400,
      'quinientos': 500,
      'seiscientos': 600,
      'setecientos': 700,
      'ochocientos': 800,
      'novecientos': 900,
    },
    hundredMarkers: {'ciento', 'cien'},
    thousandMarkers: {'mil'},
    connectors: {'y'},
  );

  static const french = VoiceNumberLexicon(
    units: {
      'zero': 0,
      'un': 1,
      'une': 1,
      'deux': 2,
      'trois': 3,
      'quatre': 4,
      'cinq': 5,
      'six': 6,
      'sept': 7,
      'huit': 8,
      'neuf': 9,
      'dix': 10,
      'onze': 11,
      'douze': 12,
      'treize': 13,
      'quatorze': 14,
      'quinze': 15,
      'seize': 16,
      'dixsept': 17,
      'dixhuit': 18,
      'dixneuf': 19,
    },
    tens: {
      'vingt': 20,
      'trente': 30,
      'quarante': 40,
      'cinquante': 50,
      'soixante': 60,
    },
    hundreds: {},
    hundredMarkers: {'cent', 'cents'},
    thousandMarkers: {'mille', 'milles'},
    connectors: {'et'},
    aliases: {
      'quatrevingt': 80,
      'quatrevingts': 80,
      'quatrevingtdix': 90,
      'quatrevingtdixneuf': 99,
      'septante': 70,
      'huitante': 80,
      'nonante': 90,
    },
  );

  static const italian = VoiceNumberLexicon(
    units: {
      'zero': 0,
      'uno': 1,
      'un': 1,
      'una': 1,
      'due': 2,
      'tre': 3,
      'quattro': 4,
      'cinque': 5,
      'sei': 6,
      'sette': 7,
      'otto': 8,
      'nove': 9,
      'dieci': 10,
      'undici': 11,
      'dodici': 12,
      'tredici': 13,
      'quattordici': 14,
      'quindici': 15,
      'sedici': 16,
      'diciassette': 17,
      'diciotto': 18,
      'diciannove': 19,
    },
    tens: {
      'venti': 20,
      'trenta': 30,
      'quaranta': 40,
      'cinquanta': 50,
      'sessanta': 60,
      'settanta': 70,
      'ottanta': 80,
      'novanta': 90,
    },
    hundreds: {},
    hundredMarkers: {'cento', 'cent'},
    thousandMarkers: {'mille', 'mila'},
    connectors: {},
    aliases: {
      // Elided tens used before a vowel: ventuno, ventotto, trentuno, …
      'vent': 20,
      'trent': 30,
      'quarant': 40,
      'cinquant': 50,
      'sessant': 60,
      'settant': 70,
      'ottant': 80,
      'novant': 90,
    },
  );

  static const portuguese = VoiceNumberLexicon(
    units: {
      'zero': 0,
      'um': 1,
      'uma': 1,
      'dois': 2,
      'duas': 2,
      'tres': 3,
      'quatro': 4,
      'cinco': 5,
      'seis': 6,
      'sete': 7,
      'oito': 8,
      'nove': 9,
      'dez': 10,
      'onze': 11,
      'doze': 12,
      'treze': 13,
      'catorze': 14,
      'quatorze': 14,
      'quinze': 15,
      'dezesseis': 16,
      'dezasseis': 16,
      'dezessete': 17,
      'dezassete': 17,
      'dezoito': 18,
      'dezenove': 19,
    },
    tens: {
      'vinte': 20,
      'trinta': 30,
      'quarenta': 40,
      'cinquenta': 50,
      'sessenta': 60,
      'setenta': 70,
      'oitenta': 80,
      'noventa': 90,
    },
    hundreds: {
      'duzentos': 200,
      'trezentos': 300,
      'quatrocentos': 400,
      'quinhentos': 500,
      'seiscentos': 600,
      'setecentos': 700,
      'oitocentos': 800,
      'novecentos': 900,
    },
    hundredMarkers: {'cento', 'cem'},
    thousandMarkers: {'mil'},
    connectors: {'e'},
  );

  static const dutch = VoiceNumberLexicon(
    units: {
      'nul': 0,
      'een': 1,
      'twee': 2,
      'drie': 3,
      'vier': 4,
      'vijf': 5,
      'zes': 6,
      'zeven': 7,
      'acht': 8,
      'negen': 9,
      'tien': 10,
      'elf': 11,
      'twaalf': 12,
      'dertien': 13,
      'veertien': 14,
      'vijftien': 15,
      'zestien': 16,
      'zeventien': 17,
      'achttien': 18,
      'negentien': 19,
    },
    tens: {
      'twintig': 20,
      'dertig': 30,
      'veertig': 40,
      'vijftig': 50,
      'zestig': 60,
      'zeventig': 70,
      'tachtig': 80,
      'negentig': 90,
    },
    hundreds: {},
    hundredMarkers: {'honderd'},
    thousandMarkers: {'duizend'},
    connectors: {'en'},
  );
}
