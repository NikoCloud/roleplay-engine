/// One part of a character's sheet, such as how they look.
///
/// Like a trait, it's described here once, for the importer, the screen and
/// the brief.
class SheetSection {
  const SheetSection(this.id, this.title, this.question);

  final String id;
  final String title;
  final String question;
}

/// What the importer sorts a card into. Clothes, places and feelings aren't
/// here, because those change during a story and are kept as facts.
const sheetSections = [
  SheetSection(
    'about',
    'Who they are',
    'Who is {{char}}? Their age, work, skills, habits and role. Leave out '
        'looks, clothes, history and how they talk.',
  ),
  SheetSection(
    'looks',
    'Looks',
    'What does {{char}} look like? Body, face, hair, eyes and lasting marks. '
        'Leave out clothes and anything they carry.',
  ),
  SheetSection(
    'past',
    'Before the story',
    'What happened to {{char}} before the story starts?',
  ),
  SheetSection(
    'people',
    'People',
    'Who are the people around {{char}}, and what are they to {{char}}? Name '
        'each one. Leave out {{user}}, because that changes with the story.',
  ),
  SheetSection(
    'wants',
    'Likes, wants and limits',
    'What does {{char}} like, dislike, want, fear or refuse?',
  ),
  SheetSection(
    'voice',
    'How they talk',
    'How does {{char}} talk? Tone, rhythm, favorite words, accent. For the '
        'quote, use a line {{char}} says when there is one.',
  ),
  SheetSection(
    'world',
    'The story and its world',
    'What is the story about, what is special about its world, and what '
        'rules should it follow? Leave out what only describes {{char}}, and '
        'how one opening scene goes.',
  ),
];

/// One thing known about a character, in a short sentence.
class CardRecord {
  const CardRecord(this.text, {this.quote = '', this.own = false});

  final String text;

  /// The card's own words behind it. Empty when they weren't on the card.
  final String quote;

  /// Whether the user wrote it.
  final bool own;

  /// Only these reach the model. The rest may be made up.
  bool get counts => own || quote.isNotEmpty;

  Map<String, Object?> toJson() => {'text': text, 'quote': quote, 'own': own};

  static CardRecord fromJson(Map<String, Object?> json) => CardRecord(
    json['text'] as String? ?? '',
    quote: json['quote'] as String? ?? '',
    own: json['own'] == true,
  );
}
