/// The phone's own keys: the interface language, the appearance choice, the
/// currency prices show in with the last exchange rates, a random installation
/// ID, a pending push token, the count of notification permission requests, the
/// number of the newest push registration and the last app version offered.
/// They belong to the phone rather than to a sign-in, so they survive a
/// sign-out.
///
/// The sign-in itself (its tokens and the account snapshot) is not here: it is
/// one record with one writer, `SessionCore`.
///
/// **Never stored, at any layer:** a pickup code, a delivery code, a guest
/// payment token, recipient contact details, or a payment provider secret.
///
/// The previous build kept handover-code plaintext in this keystore, keyed by
/// match, for both pickup *and* delivery. That store is deleted, and
/// [purgeLegacyArtifacts] removes what it left behind on devices that already
/// have it.
library;

import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class TokenStore {
  TokenStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
            iOptions: IOSOptions(
              // Not `afterFirstUnlock`: nothing here needs to be readable
              // while the device is locked, and `thisDeviceOnly` keeps the
              // session out of an iCloud keychain backup.
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;
  Future<void> _phoneWriteTail = Future<void>.value();

  static const _kLocale = 'app.locale';
  static const _kThemeMode = 'app.theme_mode';
  static const _kCurrency = 'app.currency';
  static const _kLocalPrices = 'app.local_prices';
  static const _kInstallationId = 'push.installation_id';
  static const _kPendingPushToken = 'push.pending_token';
  static const _kPushPermissionRequests = 'push.permission_requests';
  static const _kPushBindingSequence = 'push.binding_sequence';
  static const _kOfferedUpdate = 'app.offered_update';

  /// Keys written by the retired build. Removed on every start.
  static const _legacyKeys = <String>['handover.codes', 'app.role'];

  /// Explicit language choice. Absent means "follow the device".
  Future<String?> readLocale() => _storage.read(key: _kLocale);
  Future<void> writeLocale(String? tag) => tag == null
      ? _storage.delete(key: _kLocale)
      : _storage.write(key: _kLocale, value: tag);

  /// Chosen appearance: 'light', 'dark' or 'system'. Absent means the
  /// default, light. Kept across a sign-out, like the language.
  Future<String?> readThemeMode() => _storage.read(key: _kThemeMode);

  /// Queued with the phone's other writes, so of two quick choices the last
  /// one made is the one left stored.
  Future<void> writeThemeMode(String mode) =>
      _serializePhoneWrite(() => _storage.write(key: _kThemeMode, value: mode));

  /// The currency prices are shown in. Absent means it was never guessed nor
  /// chosen. Kept across a sign-out, like the language.
  Future<String?> readCurrency() => _storage.read(key: _kCurrency);
  Future<void> writeCurrency(String currency) => _serializePhoneWrite(
    () => _storage.write(key: _kCurrency, value: currency),
  );

  /// The last exchange rates the server served, as JSON, so the first screen
  /// already shows local prices.
  Future<String?> readLocalPrices() => _storage.read(key: _kLocalPrices);
  Future<void> writeLocalPrices(String json) => _serializePhoneWrite(
    () => _storage.write(key: _kLocalPrices, value: json),
  );

  /// Random per-installation UUID. It is deliberately retained across logout
  /// and is not a hardware, advertising, or vendor identifier.
  ///
  /// Created once: the read-then-write runs in the phone's write queue, so a
  /// startup registration and a token-refresh registration that both find the
  /// key empty share one UUID instead of each minting their own.
  Future<String> readOrCreateInstallationId() => _serializePhoneWrite(() async {
    final existing = await _storage.read(key: _kInstallationId);
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = randomUuid();
    await _storage.write(key: _kInstallationId, value: generated);
    return generated;
  });

  /// How many times this installation has asked the operating system for
  /// notification permission, from the app's first-open prompt or from Profile.
  ///
  /// Android 13+ reports a permission it was never asked for as a plain denial,
  /// so the system status alone cannot say whether the first-open prompt was
  /// spent; this count is the installation history that settles it. Like the
  /// installation ID it belongs to the phone, not the account: it survives
  /// logout, so the next person to sign in is never asked again.
  Future<int> readPushPermissionRequests() async =>
      int.tryParse(await _storage.read(key: _kPushPermissionRequests) ?? '') ??
      0;

  /// Counts one more request, to be written *before* the system is asked: a
  /// prompt interrupted by the app being killed still counts as spent.
  ///
  /// [afterDenial]: the system already holds a denial. An installation that
  /// counted nothing was asked by an app from before the count, so that
  /// earlier request is counted first and stays counted; taking this request
  /// back ([releasePushPermissionRequest]) leaves it.
  Future<int> recordPushPermissionRequest({bool afterDenial = false}) =>
      _serializePhoneWrite(() async {
        final current = await readPushPermissionRequests();
        final next = afterDenial && current < 1 ? 2 : current + 1;
        await _storage.write(key: _kPushPermissionRequests, value: '$next');
        return next;
      });

  /// Takes back a count whose system dialog never opened: the app left the
  /// screen between the count and the request, or the request itself failed.
  Future<int> releasePushPermissionRequest() =>
      _addToCounter(_kPushPermissionRequests, -1);

  /// The next number for a push registration or a sign-out of this
  /// installation. The server applies them in this order and refuses a request
  /// numbered below one it has already applied, so a registration that was
  /// slow on the network can never rebind the phone to an account that has
  /// since signed out or been replaced. Like the installation ID it belongs to
  /// the phone and only grows; it holds no account information.
  Future<int> nextPushBindingSequence() =>
      _addToCounter(_kPushBindingSequence, 1);

  /// Moves the counter up to at least [sequence], the newest number the server
  /// reported, so a phone whose counter was lost numbers its next request
  /// above everything the server has seen. Never lowers it.
  Future<void> raisePushBindingSequence(int sequence) => _serializePhoneWrite(
    () async {
      final current =
          int.tryParse(await _storage.read(key: _kPushBindingSequence) ?? '') ??
          0;
      if (sequence > current) {
        await _storage.write(key: _kPushBindingSequence, value: '$sequence');
      }
    },
  );

  Future<int> _addToCounter(String key, int delta) =>
      _serializePhoneWrite(() async {
        final current = int.tryParse(await _storage.read(key: key) ?? '') ?? 0;
        final next = current + delta < 0 ? 0 : current + delta;
        await _storage.write(key: key, value: '$next');
        return next;
      });

  /// The phone's own keys read, change and write, so two at once would lose one
  /// (a counter) or disagree (the installation ID).
  Future<T> _serializePhoneWrite<T>(Future<T> Function() operation) {
    final result = _phoneWriteTail.then((_) => operation());
    _phoneWriteTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  // The same queue survives a change of member container. A draft being
  // written when a sign-in ends cannot arrive after the deletion behind it.
  Future<String?> readRequestDraft(int accountId) => _serializePhoneWrite(
    () => _storage.read(key: 'request_draft.$accountId'),
  );

  Future<void> writeRequestDraft(int accountId, String? value) =>
      _serializePhoneWrite(
        () => value == null
            ? _storage.delete(key: 'request_draft.$accountId')
            : _storage.write(key: 'request_draft.$accountId', value: value),
      );

  /// Whether [accountId] may be shown a setup suggestion now: true when none
  /// was shown for this account yet, or the last one was at least fourteen
  /// days before [now]. Records only that moment; never a city, profile or
  /// identity detail. Any keystore failure answers no.
  Future<bool> claimSetupPrompt(int accountId, DateTime now) =>
      _serializePhoneWrite(() async {
        try {
          final key = 'setup_prompt.$accountId';
          final raw = await _storage.read(key: key);
          final last = raw == null ? null : DateTime.tryParse(raw);
          if (raw != null && last == null) return false;
          if (last != null && now.difference(last) < const Duration(days: 14)) {
            return false;
          }
          await _storage.write(key: key, value: now.toUtc().toIso8601String());
          return true;
        } catch (_) {
          return false;
        }
      });

  /// Whether to offer the app version numbered [build] now: true once for each
  /// new version. Any keystore failure answers no.
  Future<bool> claimUpdateOffer(int build) => _serializePhoneWrite(() async {
    try {
      if (await _storage.read(key: _kOfferedUpdate) == '$build') return false;
      await _storage.write(key: _kOfferedUpdate, value: '$build');
      return true;
    } catch (_) {
      return false;
    }
  });

  Future<String?> readPendingPushToken() =>
      _storage.read(key: _kPendingPushToken);

  Future<void> writePendingPushToken(String? token) => token == null
      ? _storage.delete(key: _kPendingPushToken)
      : _storage.write(key: _kPendingPushToken, value: token);

  /// Deletes secrets written by the retired client. Cheap, idempotent, and
  /// run at every launch so an upgrade cannot leave a handover code behind.
  Future<void> purgeLegacyArtifacts() async {
    for (final key in _legacyKeys) {
      try {
        await _storage.delete(key: key);
      } catch (_) {
        // A keystore that refuses a delete for an absent key must not stop
        // the app from starting.
      }
    }
  }
}

/// A random version 4 UUID for an operation or installation on this phone.
String randomUuid() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}
