import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/forms.dart';

import 'support/harness.dart';

void main() {
  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('the label sits inside the box, above what is typed '
        '(${locale.languageCode})', (tester) async {
      final controller = TextEditingController(text: '12345');
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: AppTextField(
              label: 'Key',
              labelInside: true,
              controller: controller,
              isRequired: true,
              starred: false,
              errorText: 'Two digits',
            ),
          ),
        ),
        locale: locale,
      );
      await tester.pumpAndSettle();

      final label = tester.getRect(find.text('Key'));
      final typed = tester.getRect(find.text('12345'));
      final error = tester.getRect(find.text('Two digits'));
      final box = tester.getRect(find.byType(TextFormField));
      expect(label.top, greaterThan(box.top));
      expect(label.bottom, lessThanOrEqualTo(typed.top + 4));
      expect(error.top, greaterThan(typed.bottom));

      // Focus keeps the label where it is.
      await tester.tap(find.byType(TextFormField));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Key')).top, label.top);
    });
  }
}
