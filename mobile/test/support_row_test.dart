/// The Wassla Support row in Messages, its preview, unread count, switch-off
/// behaviour, bell row and push route.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/domain/chat.dart';
import 'package:shiptrip/domain/support.dart';
import 'package:shiptrip/design/components/feedback.dart';
import 'package:shiptrip/features/chat/chat_list_screen.dart';
import 'package:shiptrip/features/notifications/notifications_screen.dart';
import 'package:shiptrip/features/support/support_widgets.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/ux_screenshots.dart';

Map<String, dynamic> _summary({
  bool enabled = true,
  String state = 'none',
  int unread = 0,
  Map<String, dynamic>? last,
  bool waiting = false,
  String reply = 'today',
  bool isOpen = true,
  String? opensAt,
  List<Object> deals = const [],
}) => {
  'enabled': enabled,
  'state': state,
  'unread_count': unread,
  'last_message': last,
  'waiting': waiting,
  'reply': reply,
  'is_open': isOpen,
  'opens_at': opensAt,
  'deals': deals,
};

Map<String, dynamic> _last({
  String body = '',
  bool fromStaff = true,
  String kind = 'text',
  bool hasPhoto = false,
  String button = '',
  String createdAt = '2026-12-23T10:00:00Z',
}) => {
  'body': body,
  'from_staff': fromStaff,
  'kind': kind,
  'has_photo': hasPhoto,
  'button': button,
  'created_at': createdAt,
};

FakeBackend _rowBackend({
  List<Map<String, dynamic>> threads = const [],
  Map<String, dynamic>? summary,
  String? email = 'help@example.test',
}) => discoveryBackend()
  ..on('GET', '/api/support', FakeResponse(200, {'email': email}))
  ..on('GET', '/api/support/chat', FakeResponse(200, summary ?? _summary()))
  ..on('GET', '/api/chat/threads', FakeResponse(200, threads));

Future<ProviderContainer> _pumpList(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = DeviceProfile.android,
  Widget screen = const ChatListScreen(),
  bool settle = true,
}) async {
  final container = discoveryContainer(backend);
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    screen,
    container: container,
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: [marker(Routes.supportChat, '/chat/support')],
  );
  if (settle) await tester.pumpAndSettle();
  return container;
}

void _stubMail(WidgetTester tester, List<String> opened) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/url_launcher'),
    (call) async {
      if (call.method == 'launch') {
        opened.add((call.arguments as Map)['url'] as String);
      }
      return true;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      null,
    ),
  );
}

void main() {
  testWidgets('the support row is first while threads load, then empty', (
    tester,
  ) async {
    final waiting = Completer<FakeResponse>();
    addTearDown(() {
      if (!waiting.isCompleted) waiting.complete(const FakeResponse(200, []));
    });
    final backend = _rowBackend()
      ..handle('GET', '/api/chat/threads', (_) => waiting.future);
    await _pumpList(tester, backend, settle: false);
    await tester.pump();

    expect(find.text('Wassla Support'), findsOneWidget);
    expect(find.text('A question? Write to us.'), findsOneWidget);
    expect(find.byType(SkeletonCardList), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Wassla Support')).dy,
      lessThan(tester.getTopLeft(find.byType(SkeletonCardList)).dy),
    );

    waiting.complete(const FakeResponse(200, []));
    await tester.pumpAndSettle();
    expect(find.text('No conversations'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Wassla Support')).dy,
      lessThan(tester.getTopLeft(find.text('No conversations')).dy),
    );
  });

  testWidgets('the support row stays first when threads fail and still opens', (
    tester,
  ) async {
    final backend = _rowBackend()
      ..on(
        'GET',
        '/api/chat/threads',
        const FakeResponse(500, {'detail': 'server down'}),
      );
    await _pumpList(tester, backend);

    expect(find.text('Wassla Support'), findsOneWidget);
    expect(find.text('A question? Write to us.'), findsOneWidget);
    expect(find.byType(AppErrorState), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Wassla Support')).dy,
      lessThan(tester.getTopLeft(find.byType(AppErrorState)).dy),
    );

    await tester.tap(find.text('Wassla Support'));
    await tester.pumpAndSettle();
    expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
  });

  testWidgets('a failed support summary still leaves a row that opens chat', (
    tester,
  ) async {
    final backend = discoveryBackend()
      ..on('GET', '/api/support', const FakeResponse(200, {'email': null}))
      ..on(
        'GET',
        '/api/support/chat',
        const FakeResponse(500, {'detail': 'unavailable'}),
      )
      ..on('GET', '/api/chat/threads', const FakeResponse(200, []));
    await _pumpList(tester, backend);

    expect(find.text('Wassla Support'), findsOneWidget);
    expect(find.text('A question? Write to us.'), findsOneWidget);

    await tester.tap(find.text('Wassla Support'));
    await tester.pumpAndSettle();
    expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
  });

  testWidgets('the row shows the last message, its time and the unread count', (
    tester,
  ) async {
    final now = DateTime.now().toUtc();
    final backend = _rowBackend(
      summary: _summary(
        state: 'waiting_member',
        unread: 3,
        last: _last(body: 'We are on it.', createdAt: now.toIso8601String()),
      ),
    );
    final handle = tester.ensureSemantics();
    await _pumpList(tester, backend);

    expect(find.text('We are on it.'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    final time = LocaleFormats.time(
      const Locale('en'),
      DateTime.parse(now.toIso8601String()).toLocal(),
    );
    expect(find.text(time), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Wassla Support, Verified, 3, We are on it\.$'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('photo-only, solved and button previews have their own words', (
    tester,
  ) async {
    await _pumpList(
      tester,
      _rowBackend(
        summary: _summary(last: _last(hasPhoto: true, body: '')),
      ),
    );
    final l = L.of(tester.element(find.byType(ChatListScreen)));
    expect(find.text(l.chatPhotoLastMessage), findsOneWidget);
    expect(find.text(l.supportRowSubtitle), findsNothing);
    expect(find.byIcon(Icons.photo_camera_outlined), findsOneWidget);

    await _pumpList(
      tester,
      _rowBackend(
        summary: _summary(
          state: 'solved',
          last: _last(kind: 'solved', body: ''),
        ),
      ),
    );
    expect(find.text(l.supportSolved), findsOneWidget);

    await _pumpList(
      tester,
      _rowBackend(
        summary: _summary(
          last: _last(kind: 'button', button: 'open_dispute', body: ''),
        ),
      ),
    );
    expect(find.text(l.dealActionDispute), findsOneWidget);
  });

  test('unread support messages add to the Messages tab total', () {
    final thread = ChatThread.fromJson(const {
      'match_id': 7,
      'deal_id': 3,
      'counterparty_id': 99,
      'counterparty_name': 'Karim',
      'parcel': {'title': 'Small box', 'category': 'small_box'},
      'pickup_city': 'Paris',
      'delivery_city': 'Algiers',
      'route': 'Paris - Algiers',
      'status': 'accepted',
      'can_send': true,
      'unread_count': 2,
    });
    final container = ProviderContainer(
      overrides: [
        chatThreadsProvider.overrideWithValue(AsyncData([thread])),
        supportChatProvider.overrideWithValue(
          AsyncData(SupportChatSummary.fromJson(_summary(unread: 3))),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(unreadChatCountProvider), 5);
  });

  testWidgets('the row fits 360 px in Arabic and names itself to a reader', (
    tester,
  ) async {
    final backend = _rowBackend(
      summary: _summary(
        state: 'waiting_member',
        unread: 1,
        last: _last(body: 'سنرد عليك قريبًا.'),
      ),
    );
    final handle = tester.ensureSemantics();
    await _pumpList(
      tester,
      backend,
      locale: const Locale('ar'),
      device: const DeviceProfile(name: '360x760', size: Size(360, 760)),
    );

    expect(
      Directionality.of(tester.element(find.byType(ChatListScreen))),
      TextDirection.rtl,
    );
    expect(find.text('دعم Wassla'), findsOneWidget);
    expect(find.text('سنرد عليك قريبًا.'), findsOneWidget);
    expect(
      tester.getCenter(find.byType(SupportAvatar)).dx,
      greaterThan(tester.getCenter(find.text('دعم Wassla')).dx),
    );
    expect(find.bySemanticsLabel(RegExp('^دعم Wassla')), findsOneWidget);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('switch off with no conversation opens the support screen', (
    tester,
  ) async {
    final opened = <String>[];
    _stubMail(tester, opened);
    final backend = _rowBackend(
      summary: _summary(enabled: false),
      email: 'help@example.test',
    );
    await _pumpList(tester, backend);

    await tester.tap(find.text('Wassla Support'));
    await tester.pumpAndSettle();

    expect(opened, isEmpty);
    expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
  });

  testWidgets('switch off with a conversation opens the readable chat', (
    tester,
  ) async {
    final opened = <String>[];
    _stubMail(tester, opened);
    final backend = _rowBackend(
      summary: _summary(
        enabled: false,
        state: 'solved',
        last: _last(kind: 'solved', body: ''),
      ),
      email: 'help@example.test',
    );
    await _pumpList(tester, backend);

    await tester.tap(find.text('Wassla Support'));
    await tester.pumpAndSettle();

    expect(opened, isEmpty);
    expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
  });

  testWidgets('a support bell row reads its own words and opens support', (
    tester,
  ) async {
    final backend = discoveryBackend()
      ..on(
        'GET',
        '/api/notifications',
        const FakeResponse(200, {
          'count': 1,
          'next': null,
          'results': [
            {
              'id': 8,
              'channel': 'support.message.new',
              'title': 'Wassla Support answered you',
              'about': '',
              'next_step': '',
              'payload': {'message_id': 5},
              'read_at': null,
              'created_at': '2026-12-23T10:00:00Z',
            },
          ],
        }),
      )
      ..on(
        'GET',
        '/api/notifications/unread-count',
        const FakeResponse(200, {'unread': 1, 'unread_active': 1}),
      )
      ..on('POST', '/api/notifications/8/read', const FakeResponse(204))
      ..on('GET', '/api/support/chat', FakeResponse(200, _summary()))
      ..on('GET', '/api/chat/threads', const FakeResponse(200, []));
    await _pumpList(tester, backend, screen: const NotificationsScreen());

    expect(find.text('Wassla Support answered you'), findsOneWidget);
    expect(find.byType(SupportAvatar), findsOneWidget);

    await tester.tap(find.text('Wassla Support answered you'));
    await tester.pumpAndSettle();
    expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
  });

  test('push and the bell destination route support to its chat', () {
    expect(
      pushLocation({'channel': 'support.message.new', 'message_id': '12'}),
      '/chat/support',
    );
  });

  group('in the app\'s letters', () {
    loadAppFonts();

    for (final locale in L.supportedLocales) {
      testWidgets(
        'the name is never cut beside a date (${locale.languageCode})',
        (tester) async {
          await _pumpList(
            tester,
            _rowBackend(
              summary: _summary(
                state: 'solved',
                last: _last(kind: 'solved', createdAt: '2025-12-24T10:00:00Z'),
              ),
            ),
            locale: locale,
            device: const DeviceProfile(name: '360x760', size: Size(360, 760)),
          );
          final name = tester.renderObject<RenderParagraph>(
            find.text(lookupL(locale).supportTitle),
          );
          expect(name.didExceedMaxLines, isFalse);
        },
      );
    }
  });
}
