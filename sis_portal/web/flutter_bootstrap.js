{{flutter_js}}
{{flutter_build_config}}

// No service worker: it kept serving the previous build after an update, and the parts of the portal
// that are loaded on demand only fit the build they came from.
_flutter.loader.load();
