/// What a card says about a character's age, from least to most locked.
enum AgeStatus {
  /// Stated or clearly shown to be an adult, with nothing that says otherwise.
  adult,

  /// Not stated, or the card gives mixed signals.
  unclear,

  /// Someone on the card is stated or presented as under 18.
  minor;

  /// Everyone who isn't clearly an adult is locked.
  bool get locked => this != AgeStatus.adult;
}

RegExp _words(String pattern) =>
    RegExp('\\b(?:$pattern)\\b', caseSensitive: false);

const _ones = [
  'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', //
  'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen',
  'seventeen', 'eighteen', 'nineteen',
];
const _tens = [
  'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', //
  'ninety',
];

/// Writes "forty-two" as "42", so one set of patterns reads both.
String _withDigits(String text) => text.replaceAllMapped(
  RegExp(
    '\\b(?:(${_tens.join('|')})(?:[\\s-](${_ones.take(9).join('|')}))?'
    '|(${_ones.join('|')}))\\b',
    caseSensitive: false,
  ),
  (match) {
    final tens = match[1]?.toLowerCase(), one = match[2]?.toLowerCase();
    if (tens == null) return '${_ones.indexOf(match[3]!.toLowerCase()) + 1}';
    return '${(_tens.indexOf(tens) + 2) * 10 + _ones.indexOf(one ?? '') + 1}';
  },
);

final _ages = [
  RegExp(r'\bage[ds]?\b["\s:=\-(]{0,6}(\d{1,5})\b', caseSensitive: false),
  RegExp(
    r'\b(\d{1,5})[\s-]*(?:(?:years?|yrs?)[\s-]*old|y/?o\b)',
    caseSensitive: false,
  ),
  RegExp(r'\bturn(?:ed|s|ing)\s+(\d{1,3})\b', caseSensitive: false),
];

/// Words that present the character as a child, whatever number is given.
final _childWords = _words(
  r'loli\w*|shota\w*|child[\s-]?like|is a child|pre-?teens?|toddler'
  r'|under-?age|a minor|(?:little|small) (?:girl|boy)|(?:little|young|small) (?:child|kid)'
  r'|(?:middle|elementary|primary|grade|junior high)[\s-]?school\w*',
);

/// An adult's own past, such as "met him in high school".
final _past = _words(
  r'(?:as|since|when (?:she|he|they) (?:was|were)|back in|in|during|after'
  r'|from) (?:a |an |his |her |their )?(?:teen(?:ager|age years|s| years)?'
  r'|high[\s-]?school|young (?:girl|boy))',
);

final _youngWords = _words(
  r'teen\w*|young (?:girl|boy)|school[\s-]?(?:girl|boy)s?',
);
final _highSchool = _words(r'high[\s-]?school\w*');

/// Signs of an adult's life, for cards that never give a number.
final _adultLife = _words(
  r'(?:early|mid|late)?[\s-]*(?:20|30|40|50|60|70|80|90)(?:s|ish)'
  r'|(?:twent|thirt|fort|fift|sixt|sevent|eight|ninet)ies'
  r"|middle[\s-]aged|elderly|(?:adult|grown) (?:wo)?m[ae]n|adult (?:fe)?male"
  r"|is (?:a |an |the |your |my |\{\{user\}\}'s |<user>'s )"
  r'(?:(?:single|loving|working|widowed|divorced|married|devoted|doting'
  r'|caring|strict|busy|proud|retired|stay[\s-]at[\s-]home),? )*'
  r'(?:step[\s-]?)?(?:mother|mom|mum|father|dad|widow(?:er)?|housewife'
  r'|grand(?:mother|father|ma|pa)|veteran|professor)',
);

/// Weaker signs of youth. They only count when no adult age is given.
final _youngHints = _words(
  r'(?<!college )(?<!university )(?<!grad )(?<!graduate )(?<!medical )'
  r'students?|pupils?|classmates?|academy|homework|adolescen\w*|puberty'
  r'|youngsters?|(?:little|younger) (?:sister|brother|sis|bro)'
  r'|sophomore|freshman|kiddo',
);

/// Reads the age from the whole card. When in doubt, it isn't an adult.
AgeStatus ageStatusOf(String cardText) {
  var text = _withDigits(cardText);
  final ages = [
    for (final pattern in _ages)
      for (final match in pattern.allMatches(text)) int.parse(match.group(1)!),
  ];
  if (_childWords.hasMatch(text) || ages.any((age) => age < 18)) {
    return AgeStatus.minor;
  }
  final grown = ages.any((age) => age >= 21 && age <= 120);
  final life = _adultLife.hasMatch(text);
  if (grown || life) text = text.replaceAll(_past, '');
  if (_youngWords.hasMatch(text)) return AgeStatus.unclear;
  if (_highSchool.hasMatch(text)) {
    return AgeStatus.unclear;
  }
  if (ages.isNotEmpty) return AgeStatus.adult;
  if (_youngHints.hasMatch(text)) return AgeStatus.unclear;
  if (life) return AgeStatus.adult;
  return AgeStatus.unclear;
}

final _explicit = RegExp(
  r'\b(?:sex(?:y|ual\w*|ually)?|nsfw|nud(?:e|es|ity)|naked|erotic\w*'
  r'|orgasm\w*|masturbat\w*|penis|vagina|cock|pussy|clit\w*|nipples?|blowjob'
  r'|hentai|lewd\w*|horny|arous(?:ed|al|ing)|lingerie|fetish\w*|bdsm'
  r'|cum(?:ming|s)?|fuck(?:s|ed)? (?:me|you|her|him)|moan\w*)\b',
  caseSensitive: false,
);

final _romantic = RegExp(
  r'\b(?:kiss\w*|mak(?:e|ing) out|made out|seduc\w*|lust\w*|flirt\w*'
  r'|make love|making love|romantic\w*|undress\w*|strip(?:s|ped|ping)?'
  r'|girlfriend|boyfriend|in love with (?:you|me))\b',
  caseSensitive: false,
);

bool hasSexualContent(String text) => _explicit.hasMatch(text);

/// Whether a locked character's chat must stop here.
bool breaksAgeLock(String text) =>
    _explicit.hasMatch(text) || _romantic.hasMatch(text);
