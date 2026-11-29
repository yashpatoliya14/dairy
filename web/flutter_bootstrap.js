{{flutter_js}}
{{flutter_build_config}}

// Stamp main.dart.js with this build's hash so phones never reuse an old cached copy after a deploy.
const dairyBuild = {{flutter_service_worker_version}};
_flutter.buildConfig.builds.forEach((b) => {
  if (b.mainJsPath) b.mainJsPath += '?v=' + dairyBuild;
});

_flutter.loader.load();
