import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/nfc_manager_ios.dart';

import 'nfc_model.dart';

/// Runs NFC on iPhones, where an app cannot listen for devices all the time
/// as on Android: each scan is a session the app opens, shown by iOS in its
/// own sheet, which ends after one device, on Cancel, or after a minute.
///
/// A session opens when a write is queued in [nfc], or when the user starts
/// a scan ([NfcModel.startScan]), and closes once a device was handled.
class IosNfcSession {
  IosNfcSession(
    this.nfc,
    this.handleTag, {
    NfcManager? manager,
    Future<void> Function()? restartPolling,
  })  : _manager = manager ?? NfcManager.instance,
        _restartPolling =
            restartPolling ?? NfcManagerIos.instance.tagSessionRestartPolling;

  final NfcModel nfc;

  /// Reads or writes a discovered device. Returns a short message for the
  /// iOS sheet if that failed, else null.
  final Future<String?> Function(NfcTag tag) handleTag;

  final NfcManager _manager;
  final Future<void> Function() _restartPolling;

  static const _prompt = 'Hold your device near the top of the iPhone.';

  /// How often to look again while no device was found. The plugin gives up
  /// without telling the app when connecting to a device fails.
  static const repollInterval = Duration(seconds: 4);

  /// iOS refuses a new session while the last one's sheet is still closing.
  static const _busyRetryDelay = Duration(seconds: 1);
  static const _maxBusyRetries = 5;

  bool _enabled = false;
  bool _open = false;
  bool _handling = false;
  bool _scanWanted = false;
  int _busyRetries = 0;
  Timer? _repoll;
  Timer? _retry;

  bool get _wanted => _enabled && (_scanWanted || nfc.isWaitingToWrite);

  /// Makes NFC available to the app, without opening a session yet.
  Future<void> start() async {
    if (_enabled) return;
    _enabled = true;
    var available = false;
    try {
      available =
          await _manager.checkAvailability() == NfcAvailability.enabled;
    } catch (e) {
      debugPrint('Could not check for NFC: $e');
    }
    if (!_enabled) return;
    if (!available) {
      _enabled = false;
      return;
    }
    nfc.removeListener(_update);
    nfc.addListener(_update);
    nfc.setReaderActive(true, startScan: scan);
  }

  /// Ends any session and fails the write waiting for it.
  Future<void> stop() async {
    if (!_enabled) return;
    _enabled = false;
    _scanWanted = false;
    nfc.removeListener(_update);
    _retry?.cancel();
    _retry = null;
    // Deferred: this also runs from dispose(), where notifying listeners is
    // not allowed. Skipped if NFC was started again meanwhile.
    Future.microtask(() {
      if (!_enabled) nfc.setReaderActive(false);
    });
    await _close();
  }

  /// Opens a session to read the next device.
  void scan() {
    _scanWanted = true;
    _update();
  }

  /// Opens or closes the session to match what is waiting for a device.
  void _update() {
    if (_handling || _retry != null) return;
    if (_wanted && !_open) {
      unawaited(_begin());
    } else if (!_wanted && _open) {
      unawaited(_close());
    }
  }

  Future<void> _begin() async {
    _open = true;
    try {
      await _manager.startSession(
        pollingOptions: {NfcPollingOption.iso14443},
        alertMessageIos: _prompt,
        // The plugin does not close the session itself. With false it would
        // restart polling at once, which disconnects the device before its
        // files can be read.
        invalidateAfterFirstReadIos: true,
        onDiscovered: _onDiscovered,
        onSessionErrorIos: _onEnded,
      );
    } catch (e) {
      _open = false;
      _giveUp(NfcWriteException('Could not start NFC: $e'));
      return;
    }
    if (!_open) return;
    _repoll?.cancel();
    _repoll = Timer.periodic(repollInterval, (_) {
      if (!_handling) unawaited(_restartPolling().catchError((Object _) {}));
    });
  }

  Future<void> _close({String? done, String? error}) async {
    _repoll?.cancel();
    if (!_open) return;
    _open = false;
    try {
      await _manager.stopSession(alertMessageIos: done, errorMessageIos: error);
    } catch (e) {
      debugPrint('Failed to stop NFC session: $e');
    }
  }

  Future<void> _onDiscovered(NfcTag tag) async {
    if (_handling || !_open) return;
    _handling = true;
    _scanWanted = false;
    _busyRetries = 0;
    _repoll?.cancel();
    String? error;
    try {
      error = await handleTag(tag);
    } catch (e) {
      debugPrint('Failed to handle the device: $e');
      error = 'Something went wrong. Try again.';
    }
    await _close(done: 'Done', error: error);
    _handling = false;
    // Something may have been queued meanwhile.
    _update();
  }

  /// iOS ended the session: the user cancelled it, it timed out, etc.
  void _onEnded(NfcReaderSessionErrorIos error) {
    _open = false;
    _repoll?.cancel();
    // The device's read or write fails on its own and reports why.
    if (_handling) return;
    switch (error.code) {
      case NfcReaderErrorCodeIos.readerSessionInvalidationErrorSystemIsBusy
          when _wanted && _busyRetries < _maxBusyRetries:
        _busyRetries++;
        _retry = Timer(_busyRetryDelay, () {
          _retry = null;
          _update();
        });
      case NfcReaderErrorCodeIos.readerSessionInvalidationErrorUserCanceled:
        _giveUp(NfcWriteCancelled());
      case NfcReaderErrorCodeIos.readerSessionInvalidationErrorSessionTimeout:
        _giveUp(NfcWriteException('No device was found in time.'));
      default:
        _giveUp(NfcWriteException('NFC stopped: ${error.message}'));
    }
  }

  void _giveUp(Object error) {
    _scanWanted = false;
    _busyRetries = 0;
    debugPrint('NFC session ended: $error');
    nfc.failPending(error);
  }
}
