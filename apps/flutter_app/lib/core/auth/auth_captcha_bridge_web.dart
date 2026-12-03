import 'dart:js_interop';

@JS('window.InsightFlowAuthCaptcha.request')
external JSPromise<JSString> _request(JSString siteKey, JSString action);

Future<String> requestAuthCaptcha(String siteKey, String action) async {
  final result = await _request(siteKey.toJS, action.toJS).toDart;
  return result.toDart;
}
