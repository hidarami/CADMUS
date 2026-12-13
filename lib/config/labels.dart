// ─────────────────────────────────────────────────────────────────────────────
// LABELS
// The words the app uses for its own ideas, in one place. Change a word here
// and it changes everywhere it is used through this file.
//
//   piece       one thing you wrote: a poem, a diary day, an essay, a chapter
//   collection  an optional group of pieces (a book, a notebook, a series)
//   Shelf       where your collections live
//   Read        the optional community tab (appears once you publish or
//               choose to read others)
//   Replies     pieces written in answer to someone else's piece
// ─────────────────────────────────────────────────────────────────────────────

class Labels {
  Labels._();

  // Tabs
  static const String tabWrite = 'Write';
  static const String tabShelf = 'Shelf';
  static const String tabRead = 'Read';
  static const String tabYou = 'You';
  static const String actionNew = 'New';

  // Things
  static const String piece = 'piece';
  static const String pieces = 'pieces';
  static const String collection = 'Collection';
  static const String collections = 'Collections';
  static const String replies = 'Replies';
  static const String appreciate = 'Appreciate';

  // Read panel
  static const String segmentForYou = 'For you';
  static const String segmentRecent = 'Recent';
  static const String segmentSaved = 'Saved';
  static const String continueReading = 'Continue reading';
  static const String addBio = 'Add a bio';
  static const String allTopics = 'All topics';
  static const String actionPublish = 'Publish';
  static const String actionReport = 'Report';
  static const String actionBlock = 'Block';
  static const String actionUnblock = 'Unblock';
  static const String actionRead = 'Read';
  static const String featuredMostAppreciated =
      'Featured · most appreciated lately';
  static const String featuredNew = 'Featured · newly shared';
  static const String nothingSharedYet = 'Nothing shared yet.';

  /// The topic categories a piece can be published under. One list so the
  /// Read panel chips and the publish sheet can never disagree.
  static const List<String> readCategories = [
    'All',
    'Faith',
    'Identity',
    'Philosophy',
    'Dreams',
    'Society',
    'Personal',
    'Reflections',
    'Gratitude',
    'Grief & Loss',
    'Love',
    'Growth',
    'Mental Health',
    'Creativity',
    'Nature',
    'Travel',
    'Family',
    'Spirituality',
    'Work & Career',
    'Poetry',
    'Nostalgia',
    'Humor',
    'Justice',
    'Art',
  ];

  // One line that says what Cadmus is for.
  static const String tagline = 'write anything.';

  static String pieceCount(int n) => '$n ${n == 1 ? piece : pieces}';
}
