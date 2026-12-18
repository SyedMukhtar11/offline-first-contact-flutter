#!/usr/bin/env bash
# One-time setup: generates the Android/iOS platform folders (not tracked in
# git), grants the Android network permissions and installs dependencies.
#
#   ./tool/bootstrap.sh
set -euo pipefail
cd "$(dirname "$0")/.."

flutter create --platforms=android,ios --project-name contacts_manager --org com.example .

# `flutter create` may add a template widget test that does not apply here.
rm -f test/widget_test.dart

MANIFEST=android/app/src/main/AndroidManifest.xml
if ! grep -q 'android.permission.INTERNET' "$MANIFEST"; then
  # Release builds need INTERNET in the main manifest (debug has it already).
  sed -i.bak 's#<application#<uses-permission android:name="android.permission.INTERNET"/>\n    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>\n    <application#' "$MANIFEST"
  rm -f "$MANIFEST.bak"
fi

flutter pub get
echo "Done. Run: flutter run   |   flutter test"
