import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
// ignore: implementation_imports
import 'package:mobile_scanner/src/mobile_scanner_platform_interface.dart';
// ignore: implementation_imports
import 'package:mobile_scanner/src/mobile_scanner_view_attributes.dart';
import 'package:ps_mobileapp_main/api/http_client.dart';
import 'package:ps_mobileapp_main/screens/mutation_screen.dart';

const _mismatch = 'Barang tidak sesuai rak RAK 035: ukuran rak XL, barang XXL';

/// Kamera tiruan; deteksi dikirim lewat callback widget.
class _FakeCamera extends MobileScannerPlatform {
  @override
  Stream<BarcodeCapture?> get barcodesStream => const Stream.empty();
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();
  @override
  Stream<DeviceOrientation> get deviceOrientationChangedStream => const Stream.empty();
  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async => const MobileScannerViewAttributes(
        cameraDirection: CameraFacing.back,
        currentTorchMode: TorchState.unavailable,
        size: Size(640, 480),
      );
  @override
  Widget buildCameraView() => const SizedBox();
  @override
  Future<void> stop() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> dispose() async {}
}

/// Server tiruan: barcode berakhiran "|9" ditolak, lainnya diterima.
class _FakeApi implements HttpClientAdapter {
  final validated = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    ResponseBody json(Object body, [int status = 200]) => ResponseBody.fromString(
          jsonEncode(body),
          status,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
        );

    if (options.path.endsWith('/rack/options')) {
      return json({
        'success': true,
        'data': [
          {'id': 'r35', 'code': 'RAK035', 'name': 'RAK 035', 'warehouse_id': 'w'}
        ],
      });
    }
    final data = Map<String, dynamic>.from(options.data as Map);
    validated.add(data);
    if ((data['barcode'] as String).endsWith('|9')) return json({'message': _mismatch}, 422);
    final named = {'name': 'X'};
    return json({
      'data': {'model': named, 'color': named, 'size': named}
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _FakeApi api;

  setUpAll(() => dotenv.loadFromString(envString: 'API_URL=http://test/api'));

  setUp(() {
    api = _FakeApi();
    MobileScannerPlatform.instance = _FakeCamera();
    ApiClient.dio.httpClientAdapter = api;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['xyz.luan/audioplayers', 'xyz.luan/audioplayers.global']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
  });

  Future<void> scan(WidgetTester tester, String code) async {
    tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
        BarcodeCapture(barcodes: [Barcode(rawValue: code)]));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openScreenOnRack(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MutationScreen()));
    await tester.pump(const Duration(milliseconds: 500));
    await scan(tester, 'RAK035');
    await tester.pump(const Duration(seconds: 3));
  }

  testWidgets('a mismatched item opens one popup that only OK closes', (tester) async {
    await openScreenOnRack(tester);

    await scan(tester, 'C|1|M|W|XXL|P|9');

    expect(find.text('Gagal'), findsOneWidget);
    expect(find.text(_mismatch), findsOneWidget);
    expect(api.validated.single['rack_id'], 'r35');

    // The camera keeps detecting while the popup is open.
    await scan(tester, 'C|1|M|W|XXL|P|9');
    await scan(tester, 'C|1|M|W|XL|P|1');
    expect(find.text('Gagal'), findsOneWidget);
    expect(api.validated, hasLength(1));

    // It stays past any toast duration and ignores taps outside it.
    await tester.tapAt(const Offset(5, 5));
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Gagal'), findsOneWidget);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    expect(find.text('Gagal'), findsNothing);
    expect(find.text('Total: 0 item'), findsOneWidget);

    // Still pointing at the same QR right after OK: no second popup.
    await scan(tester, 'C|1|M|W|XXL|P|9');
    expect(find.text('Gagal'), findsNothing);
    expect(api.validated, hasLength(1));

    // The next item is accepted as usual.
    await scan(tester, 'C|1|M|W|XL|P|1');
    expect(find.text('Total: 1 item'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });
}
