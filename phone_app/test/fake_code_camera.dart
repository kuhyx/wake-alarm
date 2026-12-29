import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Stands in for the camera: a test decides what each frame shows.
class FakeCodeCamera extends MobileScannerPlatform {
  final StreamController<BarcodeCapture?> _frames =
      StreamController<BarcodeCapture?>.broadcast();

  /// Whether the camera is on.
  bool running = false;

  /// What [start] throws, for a camera that is missing or not allowed.
  MobileScannerException? failure;

  /// Puts this camera in the plugin's place until the test ends.
  void install() {
    final real = MobileScannerPlatform.instance;
    MobileScannerPlatform.instance = this;
    addTearDown(() => MobileScannerPlatform.instance = real);
  }

  /// Shows one camera frame holding [raw] codes.
  Future<void> show(WidgetTester tester, List<String> raw) async {
    _frames.add(
      BarcodeCapture(
        barcodes: <Barcode>[for (final r in raw) Barcode(rawValue: r)],
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
  }

  @override
  Stream<BarcodeCapture?> get barcodesStream => _frames.stream;

  @override
  Stream<TorchState> get torchStateStream => const Stream<TorchState>.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream<double>.empty();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    if (failure case final problem?) throw problem;
    running = true;
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(640, 480),
    );
  }

  @override
  Widget buildCameraView() => const SizedBox.expand();

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> stop() async => running = false;

  @override
  Future<void> pause() async => running = false;

  @override
  Future<void> dispose() async => running = false;
}
