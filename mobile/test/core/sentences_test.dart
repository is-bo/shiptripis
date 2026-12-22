import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/format/sentences.dart';
import 'package:shiptrip/features/common/formatters.dart';

void main() {
  setUpAll(initializeDateFormatting);

  test('French joins its small words with a city or a missing name', () {
    expect(placeSentence('Karim est à Le Havre'), 'Karim est au Havre');
    expect(placeSentence('Karim est à Les Ulis'), 'Karim est aux Ulis');
    expect(placeSentence('Aéroports de Alger'), 'Aéroports d’Alger');
    expect(placeSentence('Vous êtes à Lyon'), 'Vous êtes à Lyon');
    expect(
      personSentence('Montrez ceci à le voyageur'),
      'Montrez ceci au voyageur',
    );
  });

  test('a family name that starts with Le is not a city', () {
    expect(personSentence('Remis à Le Goff'), 'Remis à Le Goff');
    expect(personSentence('Luis de Oliveira'), 'Luis de Oliveira');
  });

  test('a missing name starts a sentence with a capital', () {
    expect(
      personSentence('le voyageur doit encore répondre'),
      'Le voyageur doit encore répondre',
    );
  });

  test('a sentence that ends with a short month has one dot', () {
    expect(datedSentence('Remboursé le 31 déc..'), 'Remboursé le 31 déc.');
    expect(datedSentence('Remboursé le 3 mai.'), 'Remboursé le 3 mai.');
  });

  test('French writes the first of a month as 1er', () {
    const fr = Locale('fr');
    expect(LocaleFormats.dayMonth(fr, DateTime(2027, 1, 1)), '1er janv.');
    expect(LocaleFormats.dayMonth(fr, DateTime(2027, 1, 11)), '11 janv.');
    expect(LocaleFormats.fullDate(fr, DateTime(2027, 5, 1)), '1er mai 2027');
    expect(
      LocaleFormats.dayMonth(const Locale('en'), DateTime(2027, 1, 1)),
      'Jan 1',
    );
  });

  test('an Arabic route keeps its direction around Latin names', () {
    expect(routeWords(const Locale('fr'), 'Jijel', 'Paris'), 'Jijel → Paris');
    expect(
      routeWords(const Locale('ar'), 'Jijel', 'Paris'),
      'Jijel\u200F ← Paris\u200F',
    );
  });
}
