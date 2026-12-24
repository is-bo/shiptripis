/// The code field: a tap may bring the keyboard back, never move the caret.
library;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/codes.dart';

import '../support/harness.dart';

void main() {
  Future<TextEditingController> open(
    WidgetTester tester, {
    bool allowLetters = true,
    int length = 8,
  }) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await pumpApp(
      tester,
      Scaffold(
        body: CodeEntryField(
          controller: controller,
          label: 'Code',
          length: length,
          allowLetters: allowLetters,
        ),
      ),
    );
    return controller;
  }

  /// What a keyboard does: it writes, or deletes, at the field's caret.
  Future<void> key(WidgetTester tester, String typed) async {
    final now = tester
        .state<EditableTextState>(find.byType(EditableText))
        .textEditingValue;
    final at = now.selection.baseOffset;
    tester.testTextInput.updateEditingValue(
      typed.isEmpty
          ? TextEditingValue(
              text: now.text.replaceRange(at - 1, at, ''),
              selection: TextSelection.collapsed(offset: at - 1),
            )
          : TextEditingValue(
              text: now.text.replaceRange(at, at, typed),
              selection: TextSelection.collapsed(offset: at + typed.length),
            ),
    );
    await tester.pump();
  }

  for (final letters in [true, false]) {
    testWidgets('a tap on any tile goes on at the next empty one, '
        '${letters ? 'handover' : 'email'} code', (tester) async {
      final controller = await open(
        tester,
        allowLetters: letters,
        length: letters ? 8 : 6,
      );
      await tester.enterText(find.byType(TextField), '123');
      final box = tester.getRect(find.byType(TextField));
      for (final spot in [
        box.centerLeft + const Offset(4, 0),
        box.topLeft + const Offset(4, 4),
        box.center,
        box.bottomRight - const Offset(4, 4),
      ]) {
        tester.testTextInput.hide();
        await tester.tapAt(spot);
        await tester.pump(kDoubleTapTimeout);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(controller.selection, const TextSelection.collapsed(offset: 3));
      }
      await key(tester, '4');
      expect(controller.text, '1234');
      await tester.tapAt(box.topLeft + const Offset(4, 4));
      await tester.pump(kDoubleTapTimeout);
      await key(tester, '');
      expect(controller.text, '123');
    });
  }

  testWidgets('a double tap or a long press selects nothing', (tester) async {
    final controller = await open(tester);
    await tester.enterText(find.byType(TextField), 'ABCD');
    final centre = tester.getCenter(find.byType(TextField));
    await tester.tapAt(centre);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(centre);
    await tester.pump(kDoubleTapTimeout);
    expect(controller.selection, const TextSelection.collapsed(offset: 4));
    await tester.longPressAt(centre);
    await tester.pump(kDoubleTapTimeout);
    expect(controller.selection, const TextSelection.collapsed(offset: 4));
  });

  testWidgets('a pasted code fills the tiles, over a wrong one too', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => switch (call.method) {
        'Clipboard.getData' => {'text': 'k7md-2qxa'},
        'Clipboard.hasStrings' => {'value': true},
        _ => null,
      },
    );
    final controller = await open(tester);
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    for (final typed in ['', 'AB', 'WRONGC0D']) {
      await tester.enterText(find.byType(TextField), typed);
      await field.pasteText(SelectionChangedCause.toolbar);
      await tester.pump();
      expect(controller.text, 'K7MD2QXA', reason: 'over "$typed"');
    }
  });

  testWidgets('one more letter in a full code changes nothing', (tester) async {
    final controller = await open(tester);
    await tester.enterText(find.byType(TextField), 'K7MD2QXA');
    await key(tester, 'Z');
    expect(controller.text, 'K7MD2QXA');
  });
}
