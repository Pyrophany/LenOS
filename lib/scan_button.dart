import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'nfc_model.dart';

/// Starts a scan for a device. Only shown where scans have to be started by
/// hand (iPhones); elsewhere devices are read whenever they are held near.
class ScanButton extends StatelessWidget {
  const ScanButton({super.key});

  @override
  Widget build(BuildContext context) {
    final scan = context.select<NfcModel, VoidCallback?>((n) => n.startScan);
    if (scan == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Scan a device',
      icon: const Icon(Icons.nfc),
      onPressed: scan,
    );
  }
}
