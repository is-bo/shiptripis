import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/place.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

void main() {
  test('every catalogue country is named in the reader\'s language', () {
    const codes = [
      'DZ', 'FR', 'ES', 'DE', //
      'GB', 'PT', 'TR', 'AE', 'CN', 'QA', 'SA', 'CA', 'US', 'MA', 'TN',
    ];
    for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
      final l = lookupL(locale);
      for (final code in codes) {
        final name = countryDisplayName(l, code, fallback: 'fallback');
        expect(name, isNot('fallback'), reason: '$code in $locale');
        expect(name, isNotEmpty, reason: '$code in $locale');
      }
    }
    expect(
      countryDisplayName(lookupL(const Locale('fr')), 'GB'),
      'Royaume-Uni',
    );
    expect(countryDisplayName(lookupL(const Locale('ar')), 'MA'), 'المغرب');
    expect(countryDisplayName(lookupL(const Locale('en')), 'ZZ'), 'ZZ');
  });
}
