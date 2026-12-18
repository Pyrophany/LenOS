import 'package:LenOS/nfc_model.dart';
import 'package:LenOS/scan_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('shown only where scans are started by hand', (tester) async {
    final nfc = NfcModel();
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: nfc,
      child: const MaterialApp(home: Scaffold(body: ScanButton())),
    ));
    expect(find.byType(IconButton), findsNothing);

    // Android: devices are read whenever they are near.
    nfc.setReaderActive(true);
    await tester.pump();
    expect(find.byType(IconButton), findsNothing);

    var scans = 0;
    nfc
      ..setReaderActive(false)
      ..setReaderActive(true, startScan: () => scans++);
    await tester.pump();
    await tester.tap(find.byTooltip('Scan a device'));
    expect(scans, 1);
  });
}
