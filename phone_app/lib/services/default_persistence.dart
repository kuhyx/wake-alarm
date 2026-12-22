/// Where a CRDT log is kept: a file on a device, browser storage on the web.
library;

export 'default_persistence_io.dart'
    if (dart.library.js_interop) 'default_persistence_web.dart';
