/// U2 / N-01: the member's photo is managed from the picture on the Profile
/// card.
///
/// The passport avatar is the control: its tap opens the photo sheet, which
/// offers only the actions that apply to the photo's state. The real session,
/// repository, client and screen run over a fake server, so what is asserted is
/// what would reach Django and what the member would see. The sheet's subtitle
/// is only the help text: every picture the app uploads is already a JPEG of at
/// most 1024 px, so the format rule never applies to a member.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/profile/profile_photo_section.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/photo_cache.dart';
import 'support/photo_rig.dart';

/// A 360 dp wide phone, the narrowest Android the app targets.
const _phone360 = DeviceProfile(name: '360x740', size: Size(360, 740));

Finder _option(String label) => find.descendant(
  of: photoSheet,
  matching: find.widgetWithText(ListTile, label),
);

/// The sheet's options, in the order the member reads them.
List<String> _optionLabels(WidgetTester tester) {
  final tiles = tester.widgetList<ListTile>(
    find.descendant(of: photoSheet, matching: find.byType(ListTile)),
  );
  return [for (final tile in tiles) (tile.title! as Text).data!];
}

Finder _subtitle(String text) =>
    find.descendant(of: photoSheet, matching: find.text(text));

Finder get _cameraBadge => find.descendant(
  of: find.byType(ProfilePhotoAvatar),
  matching: find.byIcon(Icons.photo_camera_rounded),
);

Finder get _notices => find.descendant(
  of: find.byType(ProfilePhotoNotices),
  matching: find.byType(InfoNotice),
);

void main() {
  setUp(() {
    imageCache.clear();
    // Avatars with a photo draw through the image cache.
    installPhotoCache(PhotoCacheBehavior.serve);
  });

  testWidgets('no photo: the sheet offers camera and library, with its help', (
    tester,
  ) async {
    final rig = PhotoRig(FakeBackend());
    await rig.pump(tester);
    final l = rig.l(tester);

    await openPhotoSheet(tester);
    expect(_subtitle(l.profilePhotoHelpEmpty), findsOneWidget);
    expect(_optionLabels(tester), [l.profilePhotoTake, l.profilePhotoChoose]);
    expect(_option(l.profilePhotoView), findsNothing);
    expect(_option(l.profilePhotoRemove), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('active photo: view and remove join the two ways to change it', (
    tester,
  ) async {
    final rig = PhotoRig(FakeBackend(), photo: photoActive());
    await rig.pump(tester);
    await settlePhotos(tester);
    final l = rig.l(tester);

    await openPhotoSheet(tester);
    expect(_subtitle(l.profilePhotoHelpActive), findsOneWidget);
    expect(_optionLabels(tester), [
      l.profilePhotoTake,
      l.profilePhotoChoose,
      l.profilePhotoView,
      l.profilePhotoRemove,
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('View photo shows the picture, and Close returns unchanged', (
    tester,
  ) async {
    final backend = FakeBackend();
    final rig = PhotoRig(backend, photo: photoActive());
    await rig.pump(tester);
    await settlePhotos(tester);
    final l = rig.l(tester);

    await choosePhotoAction(tester, l.profilePhotoView);
    await untilReached(tester, () => find.byType(Dialog).evaluate().isNotEmpty);
    final big = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(AppAvatar),
    );
    expect(big, findsOneWidget);
    expect(
      tester.widget<AppAvatar>(big).size,
      greaterThan(64),
      reason: 'larger than the passport avatar it was opened from',
    );

    await untilReached(
      tester,
      () => find.text(l.a11yCloseSheet).hitTestable().evaluate().isNotEmpty,
    );
    await tester.tap(find.text(l.a11yCloseSheet));
    await untilReached(tester, () => find.byType(Dialog).evaluate().isEmpty);

    expect(find.byType(Dialog), findsNothing);
    expect(backend.to('PUT', photoPut), isEmpty);
    expect(backend.to('DELETE', photoPut), isEmpty);
  });

  testWidgets('a photo Wassla removed: the notice is shown, the sheet offers a '
      'replacement only', (tester) async {
    final rig = PhotoRig(FakeBackend(), photo: photoRemoved());
    await rig.pump(tester);
    final l = rig.l(tester);

    expect(_notices, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ProfilePhotoNotices),
        matching: find.text(l.profilePhotoWassla),
      ),
      findsOneWidget,
    );

    await openPhotoSheet(tester);
    expect(_optionLabels(tester), [l.profilePhotoTake, l.profilePhotoChoose]);
    expect(_option(l.profilePhotoView), findsNothing);
    expect(_option(l.profilePhotoRemove), findsNothing);
  });

  testWidgets('while the upload is in flight the avatar is off and has no '
      'badge', (tester) async {
    final semantics = tester.ensureSemantics();
    final gate = Completer<FakeResponse>();
    final backend = FakeBackend()..handle('PUT', photoPut, (_) => gate.future);
    final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
    await rig.pump(tester);
    final l = rig.l(tester);

    await choosePhotoAction(tester, l.profilePhotoChoose);
    await untilReached(tester, () => backend.to('PUT', photoPut).isNotEmpty);

    expect(
      tester.getSemantics(find.byType(ProfilePhotoAvatar)).label,
      l.profilePhotoUploading,
    );
    expect(photoAvatarEnabled(tester), isFalse);
    expect(_cameraBadge, findsNothing);

    await tester.tap(find.byType(ProfilePhotoAvatar), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(photoSheet, findsNothing, reason: 'a busy avatar opens nothing');

    gate.complete(FakeResponse(200, photoActive()));
    await untilReached(tester, () => rig.account.photo?.photo != null);
    await untilReached(tester, () => photoAvatarEnabled(tester));

    expect(_cameraBadge, findsOneWidget);
    expect(photoAvatarEnabled(tester), isTrue);
    semantics.dispose();
  });

  testWidgets('a too-large refusal is dismissed and leaves no notice', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on('PUT', photoPut, FakeResponse.raw(413, '<html>413</html>'));
    final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
    await rig.pump(tester);
    final l = rig.l(tester);

    await choosePhotoAction(tester, l.profilePhotoChoose);
    await untilReached(tester, () => _notices.evaluate().isNotEmpty);

    expect(find.text(l.profilePhotoTooLarge), findsOneWidget);
    expect(find.text(l.profilePhotoDismiss), findsOneWidget);
    expect(find.text(l.actionRetry), findsNothing, reason: 'it cannot work');

    await tester.tap(find.text(l.profilePhotoDismiss));
    await untilReached(tester, () => _notices.evaluate().isEmpty);

    expect(_notices, findsNothing);
  });

  testWidgets('Arabic at 360 px: the card avatar opens the sheet with no '
      'overflow', (tester) async {
    final rig = PhotoRig(FakeBackend());
    await rig.pumpRealApp(
      tester,
      locale: const Locale('ar'),
      device: _phone360,
    );
    final l = rig.l(tester);

    // The avatar is only ever built inside the passport card, the first card
    // at the top of Profile.
    final avatar = find.byType(ProfilePhotoAvatar);
    expect(avatar, findsOneWidget);
    expect(_cameraBadge, findsOneWidget);
    expect(
      tester.getTopLeft(avatar).dy,
      lessThan(_phone360.size.height / 2),
      reason: 'the passport card sits at the top',
    );

    // Nothing of the sheet is on the page before its avatar is pressed.
    expect(find.text(l.profilePhotoTake), findsNothing);

    await openPhotoSheet(tester);
    for (final label in [l.profilePhotoTake, l.profilePhotoChoose]) {
      final option = await revealPhotoOption(tester, label);
      expect(
        option.hitTestable(),
        findsWidgets,
        reason: '"$label" is pressable inside the screen',
      );
    }
    expect(tester.takeException(), isNull);
  });
}
