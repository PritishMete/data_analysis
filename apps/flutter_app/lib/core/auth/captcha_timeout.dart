class CaptchaTimeout extends StateError {
  CaptchaTimeout([String? providerCode])
      : super(providerCode != null && RegExp(r'^[0-9]{6}$').hasMatch(providerCode)
            ? 'CAPTCHA timed out. Cloudflare code: $providerCode.'
            : 'CAPTCHA timed out. Please try again.');
}
