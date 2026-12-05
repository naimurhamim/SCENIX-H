import 'dart:io';

class _ScenixHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (_, _, _) => true;
  }
}

void configureNativeHttpOverrides() {
  HttpOverrides.global = _ScenixHttpOverrides();
}
