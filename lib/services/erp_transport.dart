import 'package:cloud_functions/cloud_functions.dart';

/// Keeps the existing Firebase callable SDK and error handling. The optional
/// build-time URL switches only ERP requests, not Auth, Firestore or Hive.
class ErpTransport {
  ErpTransport._();

  static const renderUrl = String.fromEnvironment('ERP_RENDER_URL');
  static const emulator = bool.fromEnvironment('ERP_EMULATOR');

  static HttpsCallable callable(String name, {HttpsCallableOptions? options}) {
    final functions = FirebaseFunctions.instanceFor(region: 'asia-south1');
    if (emulator || renderUrl.isEmpty) {
      return functions.httpsCallable(name, options: options);
    }
    final uri = Uri.tryParse(renderUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        !RegExp(r'^[a-z0-9-]+\.onrender\.com$').hasMatch(uri.host) ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.hasPort && uri.port != 443) ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        !RegExp(r'^edu[A-Za-z0-9]+$').hasMatch(name)) {
      throw StateError('Invalid ERP Render configuration.');
    }
    // Render Free can take about a minute to wake. Keep a longer timeout
    // also for versioned backups. Do not automatically retry mutations.
    final requested = options?.timeout ?? const Duration(seconds: 60);
    final timeout = requested < const Duration(seconds: 150)
        ? const Duration(seconds: 150)
        : requested;
    return functions.httpsCallableFromUrl(
      '${uri.origin}/api/$name',
      options: HttpsCallableOptions(timeout: timeout),
    );
  }
}
