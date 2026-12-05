import 'http_overrides_stub.dart'
    if (dart.library.io) 'http_overrides_io.dart' as impl;

/// Configures native HTTP certificate handling so BDIX self-signed HTTPS
/// servers load posters and streams cleanly on Windows and Android.
void configureNativeHttpOverrides() => impl.configureNativeHttpOverrides();
