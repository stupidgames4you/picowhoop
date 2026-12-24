#!/usr/bin/env bash
# Builds PicoWhoop.ipa on a Mac with Flutter and Xcode. No Apple account needed:
# the ad-hoc signature only records which entitlements the app asks for, and the
# installer (SideStore, or a paid-team signer) replaces it.
set -euo pipefail
cd "$(dirname "$0")/.."
BUNDLE_ID=${BUNDLE_ID:-com.picowhoop.app}
[[ "$BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || { echo "Invalid bundle ID"; exit 1; }
APP_GROUP="group.$BUNDLE_ID"
export FLUTTER_SWIFT_PACKAGE_MANAGER=false
{
  echo "APP_BUNDLE_IDENTIFIER = $BUNDLE_ID"
  echo "APP_WIDGET_BUNDLE_IDENTIFIER = $BUNDLE_ID.OpenStrapWidget"
  echo "APP_GROUP_IDENTIFIER = $APP_GROUP"
  echo "APPLE_DEVELOPMENT_TEAM ="
} > ios/Config/Signing.xcconfig

flutter pub get
rm -f ios/Podfile.lock # the committed one predates the current pubspec.lock
flutter build ios --release --no-codesign

APP=build/ios/iphoneos/Runner.app
WIDGET="$APP/PlugIns/OpenStrapWidgetExtension.appex"
TMP=$(mktemp -d)
test -d "$WIDGET"
rm -rf "$APP/Watch" # re-signing breaks the watch app's companion identifier
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")" = "$BUNDLE_ID"
for p in "$APP" "$WIDGET"; do
  test "$(/usr/libexec/PlistBuddy -c 'Print :OpenStrapAppGroupIdentifier' "$p/Info.plist")" = "$APP_GROUP"
done
sed "s/\$(APP_GROUP_IDENTIFIER)/$APP_GROUP/" ios/Runner/Runner.entitlements > "$TMP/app.plist"
sed "s/\$(APP_GROUP_IDENTIFIER)/$APP_GROUP/" ios/OpenStrapWidgetExtension.entitlements > "$TMP/widget.plist"
plutil -lint "$TMP/app.plist" "$TMP/widget.plist"
codesign --force --deep --sign - "$APP"
codesign --force --sign - --entitlements "$TMP/widget.plist" "$WIDGET"
codesign --force --sign - --entitlements "$TMP/app.plist" "$APP"
codesign --verify --deep --strict "$APP"
mkdir "$TMP/Payload"
cp -R "$APP" "$TMP/Payload/"
(cd "$TMP" && zip -qry PicoWhoop.ipa Payload)
mv "$TMP/PicoWhoop.ipa" PicoWhoop.ipa
