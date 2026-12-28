final _word = RegExp(r'\S+');

int countWords(String text) => _word.allMatches(text).length;

int readingMinutes(int words, {int limit = 99}) =>
    ((words + 199) ~/ 200).clamp(1, limit);

String readingTime(int words, {int limit = 99}) =>
    '${readingMinutes(words, limit: limit)} min read';
