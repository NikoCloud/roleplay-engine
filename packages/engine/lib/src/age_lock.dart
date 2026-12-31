/// What a card says about a character's age.
enum AgeStatus {
  /// Clearly stated to be an adult, with nothing that says otherwise.
  adult,

  /// Not stated, or the card gives mixed signals.
  unclear,

  /// Someone on the card is stated or presented as under 18.
  minor;

  /// Everyone who isn't clearly an adult is locked.
  bool get locked => this != AgeStatus.adult;
}

final _ages = [
  RegExp(r'\bage[ds]?\b["\s:=\-(]{0,6}(\d{1,5})\b', caseSensitive: false),
  RegExp(
    r'\b(\d{1,5})[\s-]*(?:years?[\s-]*old|y/?o\b|yrs?\b)',
    caseSensitive: false,
  ),
  RegExp(r'\bturn(?:ed|s|ing)\s+(\d{1,3})\b', caseSensitive: false),
];

/// Words that present the character as a child, whatever number is given.
final _childWords = RegExp(
  r'\b(?:loli\w*|shota\w*|child[\s-]?like|is a child|pre-?teens?|toddler'
  r'|under-?age|a minor|(?:little|small) (?:girl|boy)|(?:little|young|small) (?:child|kid)'
  r'|(?:middle|elementary|primary|grade|junior high)[\s-]?school\w*)\b',
  caseSensitive: false,
);

/// Words that could just as well be about an adult's past, so they only lock.
final _unclearWords = RegExp(
  r'\b(?:teen\w*|young (?:girl|boy)|high[\s-]?school\w*|school[\s-]?(?:girl|boy)s?)\b',
  caseSensitive: false,
);

/// Reads the age from the whole card. When in doubt, it isn't an adult.
AgeStatus ageStatusOf(String cardText) {
  final ages = [
    for (final pattern in _ages)
      for (final match in pattern.allMatches(cardText))
        int.parse(match.group(1)!),
  ];
  if (_childWords.hasMatch(cardText) || ages.any((age) => age < 18)) {
    return AgeStatus.minor;
  }
  if (ages.isEmpty || _unclearWords.hasMatch(cardText)) {
    return AgeStatus.unclear;
  }
  return AgeStatus.adult;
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
