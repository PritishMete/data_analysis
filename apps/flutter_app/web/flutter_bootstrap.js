{{flutter_js}}
{{flutter_build_config}}

const hostElement = document.getElementById('insightflow-app');
// Flutter generates buildConfig above, replacing any earlier config in HTML.
// Use the same release for the preloaded app and the executed entry point.
if (document.currentScript?.src) {
  const build = new URL(document.currentScript.src).searchParams.get('build');
  if (build) {
    for (const entry of _flutter.buildConfig.builds) {
      if (entry.mainJsPath === 'main.dart.js') {
        entry.mainJsPath += '?build=' + encodeURIComponent(build);
      }
    }
  }
}
_flutter.loader.load({
  config: hostElement ? {hostElement} : {},
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}},
  },
});
