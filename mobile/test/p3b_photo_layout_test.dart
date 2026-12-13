/// P3B second pass: every state the photo section can be in, on every phone
/// shape and in every language, and the same states inside the real Profile
/// screen under the bottom navigation.
///
/// Each state is driven the way a member reaches it (a real pick against a fake
/// server), then four things are asserted: the message the member should read
/// is on screen, the avatar button and every notice action they should be able
/// to take is reachable (inside the viewport, not covered by anything), the
/// photo sheet opens with every option that applies reachable, and nothing
/// overflowed.
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show FontLoader, PlatformException, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/core/media/photo_prepare.dart' show PhotoPrepareFailed;
import 'package:shiptrip/design/components/navigation.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/profile/profile_photo_section.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/photo_cache.dart';
import 'support/photo_rig.dart';

const _put = photoPut;

const _phone360 = DeviceProfile(name: '360x740', size: Size(360, 740));

const _devices = [
  _phone360,
  DeviceProfile.smallAndroid,
  DeviceProfile.landscape,
  DeviceProfile.largeText,
];

const _locales = [Locale('en'), Locale('fr'), Locale('ar')];

String _titleLabel(L l) => l.profilePhotoTitle;

/// One state of the section: how to reach it, what is said, what can be done.
class _Scenario {
  const _Scenario(
    this.name, {
    required this.make,
    this.messages = const [],
    this.sheetMessages = const [],
    this.actions = const [],
    this.sheetOptions = const [],
    this.drive = _noDrive,
    this.busy = false,
    this.avatarLabel = _titleLabel,
  });

  final String name;

  /// A rig whose fake server, picker and preparer lead to this state.
  final PhotoRig Function() make;

  /// Brings the screen to the state, from what [make] pumped.
  final Future<void> Function(WidgetTester tester, PhotoRig rig) drive;

  /// Text that must be on the page (found as a substring of a line).
  final List<String Function(L l)> messages;

  /// Text that must be in the photo sheet, checked with the sheet open.
  final List<String Function(L l)> sheetMessages;

  /// Labels of the notice actions a member can press on the page.
  final List<String Function(L l)> actions;

  /// Options of the photo sheet that apply here, reachable with it open.
  final List<String Function(L l)> sheetOptions;

  /// True while a photo operation runs: the avatar cannot be pressed, and its
  /// label says so.
  final bool busy;

  /// What the avatar's semantics button says the member can do.
  final String Function(L l) avatarLabel;

  static Future<void> _noDrive(WidgetTester tester, PhotoRig rig) async {}
}

Future<void> _choose(WidgetTester tester, PhotoRig rig) async {
  await choosePhotoAction(tester, rig.l(tester).profilePhotoChoose);
}

/// Picks, then waits for a notice (a refusal or a failure) to appear.
Future<void> _chooseUntilNotice(WidgetTester tester, PhotoRig rig) async {
  await _choose(tester, rig);
  await untilReached(
    tester,
    () => find.byType(InfoNotice).evaluate().isNotEmpty,
  );
}

PhotoRig _rigFailing(FakeResponse response, {Map<String, dynamic>? photo}) {
  final backend = FakeBackend()..on('PUT', _put, response);
  return PhotoRig(backend, picker: pickerReturning(sourceFile()), photo: photo);
}

/// The options every photo sheet offers, whatever the photo's state.
final _takeOrChoose = <String Function(L l)>[
  (l) => l.profilePhotoTake,
  (l) => l.profilePhotoChoose,
];

List<_Scenario> _scenarios() => [
  _Scenario(
    'empty',
    make: () => PhotoRig(FakeBackend()),
    sheetMessages: [(l) => l.profilePhotoHelpEmpty],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'active',
    make: () => PhotoRig(FakeBackend(), photo: photoActive()),
    sheetMessages: [(l) => l.profilePhotoHelpActive],
    sheetOptions: [
      ..._takeOrChoose,
      (l) => l.profilePhotoView,
      (l) => l.profilePhotoRemove,
    ],
  ),
  _Scenario(
    'active, address not signed',
    make: () => PhotoRig(FakeBackend(), photo: photoActiveUnsigned()),
    sheetMessages: [(l) => l.profilePhotoHelpActive],
    // Nothing to show, so no View; the photo is still the member's to remove.
    sheetOptions: [..._takeOrChoose, (l) => l.profilePhotoRemove],
  ),
  _Scenario(
    'removed by Wassla, with a reason',
    make: () => PhotoRig(FakeBackend(), photo: photoRemoved()),
    messages: [
      (l) => l.profilePhotoWassla,
      (l) => l.profilePhotoWasslaBody,
      (l) => 'Not a photo of you.',
    ],
    actions: [(l) => l.profilePhotoDismiss],
    sheetMessages: [(l) => l.profilePhotoHelpEmpty],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'removed by Wassla, no reason',
    make: () => PhotoRig(FakeBackend(), photo: photoRemoved(reason: null)),
    messages: [(l) => l.profilePhotoWassla, (l) => l.profilePhotoWasslaBody],
    actions: [(l) => l.profilePhotoDismiss],
    sheetMessages: [(l) => l.profilePhotoHelpEmpty],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'uploading',
    make: () {
      final gate = Completer<FakeResponse>();
      final backend = FakeBackend()..handle('PUT', _put, (_) => gate.future);
      return PhotoRig(backend, picker: pickerReturning(sourceFile()));
    },
    drive: (tester, rig) async {
      await _choose(tester, rig);
      await untilReached(tester, () => rig.backend.to('PUT', _put).isNotEmpty);
    },
    busy: true,
    avatarLabel: (l) => l.profilePhotoUploading,
  ),
  _Scenario(
    'too large (413, no JSON)',
    make: () => _rigFailing(FakeResponse.raw(413, '<html>413</html>')),
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoTooLarge],
    // A refusal that cannot be retried is dismissed.
    actions: [(l) => l.profilePhotoDismiss],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'unsupported type (415)',
    make: () => _rigFailing(
      const FakeResponse(415, {'code': 'profile_photo_media_type_unsupported'}),
    ),
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoTypeNotAllowed],
    actions: [(l) => l.profilePhotoDismiss],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'account inactive (403)',
    make: () => _rigFailing(
      const FakeResponse(403, {'code': 'account_inactive', 'detail': 'No.'}),
    ),
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoAccountInactive],
    actions: [(l) => l.profilePhotoDismiss],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'storage unavailable (503)',
    make: () => _rigFailing(
      const FakeResponse(503, {'code': 'profile_photo_storage_unavailable'}),
    ),
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoStorageUnavailable],
    actions: [(l) => l.actionRetry, (l) => l.profilePhotoDiscard],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'offline',
    make: () {
      final backend = FakeBackend()
        ..handle(
          'PUT',
          _put,
          (_) => throw DioException.connectionError(
            requestOptions: RequestOptions(path: _put),
            reason: 'offline',
          ),
        );
      return PhotoRig(backend, picker: pickerReturning(sourceFile()));
    },
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoOffline],
    actions: [(l) => l.actionRetry, (l) => l.profilePhotoDiscard],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'general error (500)',
    make: () => _rigFailing(const FakeResponse(500, {'detail': 'boom'})),
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoFailed],
    actions: [(l) => l.actionRetry, (l) => l.profilePhotoDiscard],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'session expired mid-upload (401)',
    make: () {
      final backend = FakeBackend()
        ..on('PUT', _put, const FakeResponse(401, {'detail': 'Expired.'}))
        ..on(
          'POST',
          '/api/auth/refresh',
          const FakeResponse(200, {'access': 'fresh'}),
        );
      return PhotoRig(backend, picker: pickerReturning(sourceFile()));
    },
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoFailed],
    actions: [(l) => l.actionRetry, (l) => l.profilePhotoDiscard],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'the picked file is gone',
    make: () => PhotoRig(
      FakeBackend(),
      picker: pickerReturning(sourceFile()),
      preparer: (path) async => throw FileSystemException('gone', path),
    ),
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoUnreadable],
    actions: [(l) => l.profilePhotoDismiss],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'the camera or library refused',
    make: () => PhotoRig(
      FakeBackend(),
      picker: (_) async => throw PlatformException(code: 'denied'),
    ),
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoPickFailed],
    actions: [(l) => l.profilePhotoDismiss],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'a pick that an earlier pick may have answered',
    make: () => PhotoRig(
      FakeBackend(),
      pendingPicks: FakePendingPickStore(marker: 'identityDocument:abc'),
      picker: (_) async => XFile(sourceFile()),
    ),
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoUncertain],
    actions: [(l) => l.profilePhotoDismiss],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'a photo the phone could not get ready',
    make: () => PhotoRig(
      FakeBackend(),
      picker: (_) async => XFile(sourceFile()),
      preparer: (_) async => throw const PhotoPrepareFailed(),
    ),
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoPrepareFailed],
    actions: [(l) => l.profilePhotoDismiss],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'the pick could not be given an owner',
    make: () => PhotoRig(
      FakeBackend(),
      pendingPicks: FakePendingPickStore(exchangeThrows: true),
    ),
    drive: _chooseUntilNotice,
    messages: [(l) => l.photoPickBlocked],
    actions: [(l) => l.profilePhotoDismiss],
    sheetOptions: _takeOrChoose,
  ),
  _Scenario(
    'a failed replacement of an active photo',
    make: () => _rigFailing(
      const FakeResponse(503, {'code': 'profile_photo_storage_unavailable'}),
      photo: photoActive(),
    ),
    drive: _chooseUntilNotice,
    messages: [(l) => l.profilePhotoStorageUnavailable],
    actions: [(l) => l.actionRetry, (l) => l.profilePhotoDiscard],
    sheetMessages: [(l) => l.profilePhotoHelpActive],
    sheetOptions: [
      ..._takeOrChoose,
      (l) => l.profilePhotoView,
      (l) => l.profilePhotoRemove,
    ],
  ),
];

/// A press target the member can actually reach: it is scrolled into view and
/// nothing covers it.
Future<void> _expectReachable(
  WidgetTester tester,
  Finder target,
  String what,
) async {
  expect(target, findsWidgets, reason: '$what is on screen');
  await tester.ensureVisible(target.first);
  await tester.pump();
  expect(
    target.hitTestable(),
    findsWidgets,
    reason: '$what can be pressed (inside the screen, not covered)',
  );
}

Finder _noticeAction(String label) => find.descendant(
  of: find.byType(ProfilePhotoNotices),
  matching: find.text(label),
);

/// An option of the open sheet, built (scrolling the sheet if it must be) and
/// pressable.
Future<void> _expectSheetOption(
  WidgetTester tester,
  String label,
  String reason,
) async {
  final target = await revealPhotoOption(tester, label);
  expect(
    target,
    findsWidgets,
    reason: '"$label" in the sheet is on screen: $reason',
  );
  expect(
    target.hitTestable(),
    findsWidgets,
    reason: '"$label" in the sheet can be pressed (not covered): $reason',
  );
}

void main() {
  setUpAll(() async {
    // The app's own bundled fonts. Without them the test font's square glyphs
    // make 1.6x text several times wider than any phone draws it, and a
    // reachability check would fail on a layout no member ever sees.
    for (final (family, file) in [
      ('Fraunces', 'assets/fonts/Fraunces-Variable.ttf'),
      ('DMSans', 'assets/fonts/DMSans-Variable.ttf'),
      ('NotoSansArabic', 'assets/fonts/NotoSansArabic-Variable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(file))).load();
    }
  });
  setUp(() {
    imageCache.clear();
    // Avatars with a photo draw through the image cache.
    installPhotoCache(PhotoCacheBehavior.serve);
  });

  group('every state, on every phone shape, in every language', () {
    for (final device in _devices) {
      for (final locale in _locales) {
        testWidgets('${device.name} / ${locale.languageCode}', (tester) async {
          final semantics = tester.ensureSemantics();
          for (final scenario in _scenarios()) {
            final rig = scenario.make();
            await rig.pump(tester, locale: locale, device: device);
            final l = rig.l(tester);
            final reason =
                '${scenario.name}, ${device.name}, ${locale.languageCode}';
            try {
              await scenario.drive(tester, rig);

              for (final message in scenario.messages) {
                final text = message(l);
                expect(
                  find.textContaining(text, findRichText: true),
                  findsWidgets,
                  reason: 'says "$text": $reason',
                );
              }
              for (final action in scenario.actions) {
                await _expectReachable(
                  tester,
                  _noticeAction(action(l)),
                  '"${action(l)}" ($reason)',
                );
              }
              // The avatar is the control, and it names the state it is in.
              expect(
                tester.getSemantics(find.byType(ProfilePhotoAvatar)).label,
                scenario.avatarLabel(l),
                reason: 'the avatar says what it does: $reason',
              );
              if (scenario.busy) {
                expect(
                  photoAvatarEnabled(tester),
                  isFalse,
                  reason: 'the avatar is busy: $reason',
                );
              } else {
                await _expectReachable(
                  tester,
                  find.byType(ProfilePhotoAvatar),
                  'the avatar ($reason)',
                );
                // The sheet opens and offers exactly the actions that apply.
                await openPhotoSheet(tester);
                for (final message in scenario.sheetMessages) {
                  final text = message(l);
                  expect(
                    find.textContaining(text, findRichText: true),
                    findsWidgets,
                    reason: 'the sheet says "$text": $reason',
                  );
                }
                for (final option in scenario.sheetOptions) {
                  await _expectSheetOption(tester, option(l), reason);
                }
              }
              expect(tester.takeException(), isNull, reason: reason);
            } on TestFailure catch (error) {
              fail('${scenario.name}: ${error.message}');
            }
          }
          semantics.dispose();
        });
      }
    }
  });

  group(
    'inside the real app, on the Profile tab under the bottom navigation',
    () {
      // The states a member lives in most, and the two that add the most height.
      final shellScenarios = {
        'empty',
        'active',
        'removed by Wassla, with a reason',
        'storage unavailable (503)',
        'a failed replacement of an active photo',
      };

      Future<PhotoRig> pumpProfile(
        WidgetTester tester,
        _Scenario scenario, {
        required DeviceProfile device,
        required Locale locale,
      }) async {
        final rig = scenario.make();
        await rig.pumpRealApp(tester, locale: locale, device: device);
        return rig;
      }

      for (final device in [
        DeviceProfile.android,
        DeviceProfile.androidGesture,
        DeviceProfile.iphone,
        DeviceProfile.smallAndroid,
        DeviceProfile.landscape,
      ]) {
        for (final locale in const [Locale('en'), Locale('ar')]) {
          testWidgets('${device.name} / ${locale.languageCode}', (
            tester,
          ) async {
            for (final scenario in _scenarios().where(
              (s) => shellScenarios.contains(s.name),
            )) {
              final rig = await pumpProfile(
                tester,
                scenario,
                device: device,
                locale: locale,
              );
              final l = rig.l(tester);
              expect(
                find.text(l.navProfile),
                findsWidgets,
                reason: 'the real tab bar, in the app\'s language',
              );
              final reason =
                  '${scenario.name}, ${device.name}, ${locale.languageCode}';
              // The passport card is at the top of the list: bring it into
              // being first.
              await tester.scrollUntilVisible(
                find.byType(ProfilePhotoAvatar),
                300,
                scrollable: find.byType(Scrollable).first,
              );
              try {
                await scenario.drive(tester, rig);

                // Scrolled to the very end, the last line sits above the bar.
                final list = find.byType(Scrollable).first;
                await tester.fling(list, const Offset(0, -4000), 3000);
                await tester.pumpAndSettle();
                final bar = tester.getTopLeft(find.byType(AppNavigationBar)).dy;
                expect(
                  tester.getRect(find.text(l.profileDeleteAccount)).bottom,
                  lessThanOrEqualTo(bar + 0.5),
                  reason:
                      'the end of the list is above the navigation: $reason',
                );

                // Back up at the card, the avatar and every notice action are
                // reachable, and none sits under the bar.
                await tester.scrollUntilVisible(
                  find.byType(ProfilePhotoAvatar),
                  -300,
                  scrollable: list,
                );
                await _expectReachable(
                  tester,
                  find.byType(ProfilePhotoAvatar),
                  'the avatar ($reason)',
                );
                expect(
                  tester.getRect(find.byType(ProfilePhotoAvatar).first).bottom,
                  lessThanOrEqualTo(bar + 0.5),
                  reason: 'the avatar is above the navigation: $reason',
                );
                for (final action in scenario.actions) {
                  await _expectReachable(
                    tester,
                    _noticeAction(action(l)),
                    '"${action(l)}" ($reason)',
                  );
                  final rect = tester.getRect(_noticeAction(action(l)).first);
                  expect(
                    rect.bottom,
                    lessThanOrEqualTo(bar + 0.5),
                    reason: '"${action(l)}" is above the navigation: $reason',
                  );
                }
                // The sheet lies over the bar, so its options only have to be
                // inside it, not above the navigation.
                await openPhotoSheet(tester);
                for (final option in scenario.sheetOptions) {
                  await _expectSheetOption(tester, option(l), reason);
                }
                expect(tester.takeException(), isNull, reason: reason);
              } on TestFailure catch (error) {
                fail('${scenario.name}: ${error.message}');
              }
            }
            // The screen's polling timers run out once it is gone.
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(seconds: 10));
          });
        }
      }
    },
  );
}
