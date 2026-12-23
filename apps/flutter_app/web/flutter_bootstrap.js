{{flutter_js}}
{{flutter_build_config}}

const hostElement = document.getElementById('insightflow-app');
_flutter.loader.load({
  config: hostElement ? {hostElement} : {},
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}},
  },
});
