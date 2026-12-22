/// Small repairs to a translated sentence once its values are in it.
///
/// French joins "à" and "de" with a following "le" or "les", and "de" with a
/// city that starts with a vowel, which a template with a gap in it cannot
/// do: "à Le Havre" is "au Havre", "à le voyageur" is "au voyageur" and
/// "de Alger" is "d’Alger". No other language here has these words, so the
/// functions leave English and Arabic as they are.
library;

final _joinWord = RegExp(r'(^|[\s\u00a0])([àÀ]|de) (les?) ');
final _joinPlace = RegExp(r'(^|[\s\u00a0])([àÀ]|de) ([Ll]es?) ');
final _vowelPlace = RegExp(r'(^|[\s\u00a0])de (?=[AEIOUÀÂÉÈÊËÎÏÔÛ])');

String _join(String text, RegExp pattern) =>
    text.replaceAllMapped(pattern, (match) {
      final many = match[3]!.length == 3;
      final word = switch (match[2]!) {
        'de' => many ? 'des' : 'du',
        'À' => many ? 'Aux' : 'Au',
        _ => many ? 'aux' : 'au',
      };
      return '${match[1]}$word ';
    });

/// A sentence that names a person, or says "the traveler" when the name is
/// not known, also at its start. A family name such as "Le Goff" is left
/// alone.
String personSentence(String text) {
  final joined = _join(text, _joinWord);
  return joined.isEmpty
      ? joined
      : joined[0].toUpperCase() + joined.substring(1);
}

/// A sentence that names a city, which may be Le Havre, Les Ulis or Alger.
String placeSentence(String text) => _join(
  text.replaceAllMapped(_vowelPlace, (match) => '${match[1]}d’'),
  _joinPlace,
);

/// A sentence that ends with a date: "31 déc." already has its dot.
String datedSentence(String text) =>
    text.endsWith('..') ? text.substring(0, text.length - 1) : text;
