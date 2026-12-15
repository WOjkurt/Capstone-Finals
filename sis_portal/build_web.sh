#!/bin/sh
# Builds the portal for the server: ./build_web.sh, then deploy build/web.
# Use this and not "flutter build web" alone.
set -e
cd "$(dirname "$0")"

flutter build web --release --pwa-strategy=none

# A stale cache can leave a plugin out: the portal then runs, but every Print button fails when it is
# pressed, and no test notices. "flutter clean" and building again settles it.
for plugin in PrintingPlugin FirebaseAuthWeb SharedPreferencesPlugin; do
  grep -qr "$plugin.registerWith" .dart_tool/flutter_build/*/web_plugin_registrant.dart \
    || { echo "$plugin is missing from this build. Run: flutter clean, then this again."; exit 1; }
done

# Each build gets its own address for its main file, so a browser cannot put a main file it kept
# from the last build together with the new parts. The parts need no stamp: a wrong one is noticed
# and fetched again.
stamp=$(shasum build/web/main.dart.js | cut -c1-12)
perl -pi -e "s/flutter_bootstrap\.js\"/flutter_bootstrap.js?build=$stamp\"/" build/web/index.html
perl -pi -e "s/\"mainJsPath\":\"main\.dart\.js\"/\"mainJsPath\":\"main.dart.js?build=$stamp\"/" build/web/flutter_bootstrap.js

# Both must have taken, or the portal goes out without the protection.
grep -q "flutter_bootstrap.js?build=$stamp" build/web/index.html
grep -q "main.dart.js?build=$stamp" build/web/flutter_bootstrap.js

# Removes the old Registrar site's cached copy from browsers that have one.
cp redirect/flutter_service_worker.js build/web/

echo "Built build/web ($stamp)"
