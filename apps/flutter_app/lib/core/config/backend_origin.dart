const String insightFlowDefaultBackendOrigin =
    'https://data-analysis-oajs.onrender.com';

const bool insightFlowStagingBuild = bool.fromEnvironment('INSIGHTFLOW_STAGING_BUILD');

const String _configuredBackendOrigin = String.fromEnvironment(
  'INSIGHTFLOW_BACKEND_URL',
);

String get insightFlowBackendOrigin => normalizeInsightFlowBackendOrigin(
      _configuredBackendOrigin,
      stagingBuild: insightFlowStagingBuild,
    );

String normalizeInsightFlowBackendOrigin(
  String configured, {
  bool stagingBuild = false,
}) {
  final raw = configured.trim();
  if (raw.isEmpty) {
    if (stagingBuild) throw StateError('Staging backend origin is required.');
    return insightFlowDefaultBackendOrigin;
  }
  final parsed = Uri.tryParse(raw);
  if (parsed == null ||
      (parsed.scheme != 'https' && parsed.scheme != 'http') ||
      parsed.host.isEmpty ||
      parsed.userInfo.isNotEmpty ||
      parsed.path.replaceAll('/', '').isNotEmpty ||
      parsed.query.isNotEmpty ||
      parsed.fragment.isNotEmpty) {
    if (stagingBuild) throw StateError('Invalid staging backend origin.');
    return insightFlowDefaultBackendOrigin;
  }
  final host = parsed.host.toLowerCase().replaceFirst(RegExp(r'\.
      (parsed.scheme != 'https' ||
          const {
            'data-analysis-oajs.onrender.com',
            'insightflow-3e8.pages.dev',
            'insightflowdashboard.pages.dev',
            'insightflow-api.jaiphotoshoot.workers.dev',
            'zfdgwnipdyrpbardqoql.supabase.co',
            'localhost',
            '::1',
          }.contains(host) ||
          host.startsWith('127.'))) {
    throw StateError('Staging requires an isolated HTTPS backend origin.');
  }
  return Uri(
    scheme: parsed.scheme,
    host: parsed.host,
    port: parsed.hasPort ? parsed.port : null,
  ).toString().replaceFirst(RegExp(r'/$'), '');
}
), '');
  if (stagingBuild &&
      (parsed.scheme != 'https' ||
          parsed.host.toLowerCase() == 'data-analysis-oajs.onrender.com' ||
          parsed.host.toLowerCase() == 'insightflow-3e8.pages.dev' ||
          parsed.host.toLowerCase() == 'localhost' ||
          parsed.host == '127.0.0.1')) {
    throw StateError('Staging requires an isolated HTTPS backend origin.');
  }
  return Uri(
    scheme: parsed.scheme,
    host: parsed.host,
    port: parsed.hasPort ? parsed.port : null,
  ).toString().replaceFirst(RegExp(r'/$'), '');
}
