/// The alarm tone: silent outside the browser.
library;

export 'beeper_stub.dart' if (dart.library.js_interop) 'beeper_web.dart';
