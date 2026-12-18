import 'dart:async';

import 'package:LenOS/ios_nfc_session.dart';
import 'package:LenOS/nfc_model.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/nfc_manager_ios.dart';

class _FakeManager implements NfcManager {
  NfcAvailability availability = NfcAvailability.enabled;
  int starts = 0;
  bool active = false;
  final stops = <String?>[];
  late bool invalidateAfterFirstRead;
  late void Function(NfcTag) discover;
  late void Function(NfcReaderSessionErrorIos) _onError;

  @override
  Future<NfcAvailability> checkAvailability() async => availability;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startSession({
    required Set<NfcPollingOption> pollingOptions,
    required void Function(NfcTag tag) onDiscovered,
    String? alertMessageIos,
    bool invalidateAfterFirstReadIos = true,
    void Function(NfcReaderSessionErrorIos)? onSessionErrorIos,
    bool noPlatformSoundsAndroid = false,
  }) async {
    expect(active, isFalse, reason: 'only one session at a time');
    active = true;
    starts++;
    invalidateAfterFirstRead = invalidateAfterFirstReadIos;
    discover = onDiscovered;
    _onError = onSessionErrorIos!;
  }

  @override
  Future<void> stopSession(
      {String? alertMessageIos, String? errorMessageIos}) async {
    expect(active, isTrue);
    active = false;
    stops.add(errorMessageIos);
  }

  void end(NfcReaderErrorCodeIos code) {
    active = false;
    _onError(NfcReaderSessionErrorIos(code: code, message: 'ended'));
  }
}

const _tag = NfcTag(data: 'tag');
const _cancelled =
    NfcReaderErrorCodeIos.readerSessionInvalidationErrorUserCanceled;
const _timeout =
    NfcReaderErrorCodeIos.readerSessionInvalidationErrorSessionTimeout;
const _systemBusy =
    NfcReaderErrorCodeIos.readerSessionInvalidationErrorSystemIsBusy;

void main() {
  late _FakeManager manager;
  late NfcModel nfc;
  late IosNfcSession session;
  late Future<String?> Function(NfcTag) handle;
  late int repolls;

  setUp(() {
    manager = _FakeManager();
    nfc = NfcModel();
    repolls = 0;
    handle = (_) async {
      nfc.takePendingWrite()?.complete('AA');
      return null;
    };
    session = IosNfcSession(nfc, (tag) => handle(tag),
        manager: manager, restartPolling: () async => repolls++);
  });

  /// Runs [body] with NFC started, on a fake clock.
  void run(void Function(FakeAsync async) body) => fakeAsync((async) {
        session.start();
        async.flushMicrotasks();
        body(async);
        session.stop();
        async.flushMicrotasks();
        expect(async.pendingTimers, isEmpty);
      });

  Future<String> write() => nfc.writeToNextTag(build: (files) => files);

  test('no sheet opens until something needs it', () {
    run((async) {
      expect(nfc.readerActive, isTrue);
      expect(nfc.startScan, isNotNull);
      expect(manager.starts, 0);
    });
    expect(nfc.readerActive, isFalse);
    expect(nfc.startScan, isNull);
  });

  test('an iPhone without NFC offers no scan and refuses writes', () {
    manager.availability = NfcAvailability.unsupported;
    run((async) {
      expect(nfc.startScan, isNull);
      expect(write(), throwsA(isA<NfcWriteException>()));
    });
  });

  test('a scan reads one device, then closes', () {
    run((async) {
      var handled = 0;
      handle = (_) async {
        handled++;
        return null;
      };
      nfc.startScan!();
      async.flushMicrotasks();
      // False would disconnect the device as soon as it is found.
      expect(manager.invalidateAfterFirstRead, isTrue);
      manager.discover(_tag);
      async.flushMicrotasks();
      expect(handled, 1);
      expect(manager.stops, [null]);
      expect(manager.starts, 1);
    });
  });

  test('a failed read is reported in the sheet', () {
    run((async) {
      handle = (_) async => 'Could not read';
      nfc.startScan!();
      async.flushMicrotasks();
      manager.discover(_tag);
      async.flushMicrotasks();
      expect(manager.stops, ['Could not read']);
    });
  });

  test('a queued write opens the sheet and completes', () {
    run((async) {
      String? uid;
      write().then((u) => uid = u);
      async.flushMicrotasks();
      expect(manager.starts, 1);
      manager.discover(_tag);
      async.flushMicrotasks();
      expect(uid, 'AA');
      expect(manager.active, isFalse);
      expect(manager.starts, 1);
    });
  });

  test('cancelling in the app closes the sheet', () {
    run((async) {
      expect(write(), throwsA(isA<NfcWriteCancelled>()));
      async.flushMicrotasks();
      nfc.cancelWrite();
      async.flushMicrotasks();
      expect(manager.active, isFalse);
    });
  });

  test('cancelling the sheet cancels the write; the next one works', () {
    run((async) {
      expect(write(), throwsA(isA<NfcWriteCancelled>()));
      async.flushMicrotasks();
      manager.end(_cancelled);
      async.flushMicrotasks();
      expect(nfc.isWaitingToWrite, isFalse);
      write();
      async.flushMicrotasks();
      expect(manager.starts, 2);
      manager.discover(_tag);
      async.flushMicrotasks();
    });
  });

  test('a timeout fails the write', () {
    run((async) {
      expect(write(), throwsA(isA<NfcWriteException>()));
      async.flushMicrotasks();
      manager.end(_timeout);
      async.flushMicrotasks();
      expect(manager.starts, 1);
    });
  });

  test('a write right after another waits for the old sheet to close', () {
    run((async) {
      write();
      async.flushMicrotasks();
      manager.end(_systemBusy);
      expect(nfc.isWaitingToWrite, isTrue);
      async.elapse(const Duration(seconds: 1));
      expect(manager.starts, 2);
      manager.discover(_tag);
      async.flushMicrotasks();
    });
  });

  test('gives up if iOS stays busy', () {
    run((async) {
      expect(write(), throwsA(isA<NfcWriteException>()));
      async.flushMicrotasks();
      for (var i = 0; i < 6; i++) {
        manager.end(_systemBusy);
        async.elapse(const Duration(seconds: 1));
      }
      expect(manager.starts, 6);
      expect(nfc.isWaitingToWrite, isFalse);
    });
  });

  test('a write queued while a device is handled gets its own sheet', () {
    run((async) {
      final gate = Completer<String?>();
      handle = (_) => gate.future;
      nfc.startScan!();
      async.flushMicrotasks();
      manager.discover(_tag);
      expect(write(), throwsA(isA<NfcWriteCancelled>()));
      async.flushMicrotasks();
      expect(manager.starts, 1);
      gate.complete(null);
      async.flushMicrotasks();
      expect(manager.starts, 2);
      nfc.cancelWrite();
    });
  });

  test('looks again while searching, never while handling a device', () {
    run((async) {
      final gate = Completer<String?>();
      handle = (_) => gate.future;
      nfc.startScan!();
      async.flushMicrotasks();
      async.elapse(IosNfcSession.repollInterval * 2);
      expect(repolls, 2);
      manager.discover(_tag);
      async.elapse(IosNfcSession.repollInterval * 3);
      expect(repolls, 2);
      gate.complete(null);
      async.flushMicrotasks();
    });
  });

  test('iOS ending the session mid-read does not break the next scan', () {
    run((async) {
      final gate = Completer<String?>();
      handle = (_) => gate.future;
      nfc.startScan!();
      async.flushMicrotasks();
      manager.discover(_tag);
      manager.end(_timeout);
      gate.complete('failed');
      async.flushMicrotasks();
      expect(manager.stops, isEmpty);
      nfc.startScan!();
      async.flushMicrotasks();
      expect(manager.starts, 2);
    });
  });

  test('leaving the app fails the waiting write', () {
    run((async) {
      expect(write(), throwsA(isA<NfcWriteException>()));
      async.flushMicrotasks();
    });
  });
}
