import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake_alarm_sync/screens/code_camera.dart';

/// Stands in for the camera: a test decides what each frame shows.
class FakeCodeCamera {
  static const MethodChannel _permissions = MethodChannel(
    'flutter.baseflow.com/permissions/methods',
  );

  MockStreamHandlerEventSink? _sink;

  /// Whether the camera is on.
  bool running = false;

  /// Whether the phone lets the app use the camera.
  bool allowed = true;

  /// Whether the phone has a camera that opens.
  bool works = true;

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// Puts this camera in the phone's place until the test ends.
  void install() {
    _messenger
      ..setMockMethodCallHandler(_permissions, (call) async {
        final asked = (call.arguments as List<Object?>).cast<int>();
        return <int, int>{for (final p in asked) p: allowed ? 1 : 0};
      })
      ..setMockMethodCallHandler(SystemChannels.platform_views, _onView);
    addTearDown(() {
      _messenger
        ..setMockMethodCallHandler(_permissions, null)
        ..setMockMethodCallHandler(SystemChannels.platform_views, null);
    });
  }

  Future<Object?> _onView(MethodCall call) async {
    // A change of window size resizes the view; the engine answers the size.
    if (call.method == 'resize') {
      final size = call.arguments as Map<Object?, Object?>;
      return <Object?, Object?>{
        'width': size['width'],
        'height': size['height'],
      };
    }
    if (call.method != 'create') return null;
    final view = call.arguments as Map<Object?, Object?>;
    _messenger.setMockStreamHandler(
      EventChannel('${CodeCamera.viewType}/${view['id']}'),
      MockStreamHandler.inline(
        onListen: (_, sink) {
          if (!works) return sink.error(code: 'no_camera');
          running = true;
          _sink = sink;
        },
        onCancel: (_) {
          running = false;
          _sink = null;
        },
      ),
    );
    return 0;
  }

  /// Shows one camera frame holding [raw] codes.
  Future<void> show(WidgetTester tester, List<String> raw) async {
    _sink?.success(raw);
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
  }
}
