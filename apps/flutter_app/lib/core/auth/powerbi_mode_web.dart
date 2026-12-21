import 'dart:js_interop';
import 'package:web/web.dart' as web;
import '../config/backend_origin.dart';

// JS checks frame identity. Dart equality on a cross-origin WindowProxy
// can trigger a forbidden read of the Dart dispatch record.
@JS('window.__insightFlowReport')
external JSBoolean? get _report;
@JS('window.__insightFlowTopLevel')
external JSBoolean? get _topLevel;

@JS('window.__powerBiPending')
external JSString? get _pending;
@JS('window.__excelConnection')
external JSBoolean? get _excelConnection;
@JS('window.__finishReportLogin')
external void _finishLogin(JSString request);
void finishReportLogin(String request) => _finishLogin(request.toJS);
@JS('window.__powerBiStartGoogle')
external JSBoolean? get _startGoogle;
@JS('window.__freshReportLogin')
external JSBoolean? get _freshLogin;
@JS('window.__retryReportLogin')
external JSBoolean _retryLogin(JSString request);

final freshReportLogin = powerBiPending != null && _freshLogin?.toDart == true;
bool retryReportLogin(String request) =>
    powerBiPending == request && !freshReportLogin && _retryLogin(request.toJS).toDart;

final String? powerBiPending = powerBiConnect ? _pending?.toDart : null;
final powerBiStartGoogle = powerBiConnect && _startGoogle?.toDart == true;
void openPowerBiBrowser(String request) {
  if (!powerBiReport) throw StateError('Report required');
  web.window.parent!.postMessage('insightflow:login:$request'.toJS, '*'.toJS);
}

@JS('Office.context.ui.openBrowserWindow')
external void _openExcelBrowser(JSString url);

void openSystemBrowser(String request) {
  final url = '$_site/?excel=connect#report=$request';
  try {
    _openExcelBrowser(url.toJS);
  } catch (_) {
    // Older Office hosts may lack OpenBrowserWindowApi.
    web.window.open(url, '_blank', 'noopener');
  }
}

const _site = 'https://insightflow-3e8.pages.dev';
final powerBiReport =
    !insightFlowStagingBuild &&
    web.window.origin == 'null' &&
    _report?.toDart == true &&
    {
      '$_site/powerbi',
      '$_site/powerbi.html',
    }.contains(web.window.location.href);
final powerBiConnect =
    !insightFlowStagingBuild &&
    web.window.origin == _site &&
    _topLevel?.toDart == true &&
    Uri.base.path == '/' &&
    (Uri.base.queryParameters['powerbi'] == 'connect' ||
        Uri.base.queryParameters['excel'] == 'connect' ||
        _pending != null);

final excelConnection = powerBiConnect &&
    (Uri.base.queryParameters['excel'] == 'connect' ||
        _excelConnection?.toDart == true);

@JS('window.__askPowerBi')
external JSPromise<JSString> _askPowerBi(JSString query);

Future<String> askPowerBi(String query) async {
  if (!powerBiReport) throw StateError('Report required');
  return (await _askPowerBi(query.toJS).toDart).toDart;
}
