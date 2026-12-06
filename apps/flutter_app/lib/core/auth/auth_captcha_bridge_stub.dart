/// Preloading is optional; native clients still fail closed for CAPTCHA.
Future<void> preloadAuthCaptcha() async {}

/// A non-web client must implement its own supported provider widget before
/// enabling CAPTCHA. Do not silently bypass an enabled challenge.
Future<String> requestAuthCaptcha(String siteKey, String action) async {
  throw UnsupportedError('CAPTCHA requires a supported browser.');
}
