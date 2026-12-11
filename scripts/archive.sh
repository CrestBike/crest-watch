#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${DIST_P12:?}" "${DIST_PASSWORD:?}" "${PHONE_PROFILE:?}" "${WATCH_PROFILE:?}" "${GITHUB_RUN_NUMBER:?}"
mkdir -p "$HOME/.crest"
vault=$(mktemp -d "$HOME/.crest/watch-XXXXXX")
keychain="$vault/watch.keychain-db"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles" build/export
installed=()
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  for profile in "${installed[@]:-}"; do [[ -z "$profile" ]] || rm -f "$profile"; done
  rm -rf "$vault"
}
trap cleanup EXIT

# The manual archive job passes signing material only to this step.
printf '%s' "$DIST_P12" | base64 -D > "$vault/dist.p12"
printf '%s' "$PHONE_PROFILE" | base64 -D > "$vault/phone.mobileprovision"
printf '%s' "$WATCH_PROFILE" | base64 -D > "$vault/watch.mobileprovision"
pass=$(openssl rand -hex 32)
security create-keychain -p "$pass" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$pass" "$keychain"
security import "$vault/dist.p12" -k "$keychain" -P "$DIST_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
unset DIST_P12 DIST_PASSWORD PHONE_PROFILE WATCH_PROFILE pass

for app in phone watch; do
  security cms -D -i "$vault/$app.mobileprovision" > "$vault/$app.plist"
  uuid=$(/usr/libexec/PlistBuddy -c 'Print UUID' "$vault/$app.plist")
  file="$profiles/$uuid.mobileprovision"
  ln -s "$vault/$app.mobileprovision" "$file"
  installed+=("$file")
done

team=$(/usr/libexec/PlistBuddy -c 'Print TeamIdentifier:0' "$vault/phone.plist")
phone=$(/usr/libexec/PlistBuddy -c 'Print Name' "$vault/phone.plist")
watch=$(/usr/libexec/PlistBuddy -c 'Print Name' "$vault/watch.plist")
archive=build/Crest.xcarchive
xcodebuild -project CrestWatch.xcodeproj -scheme Crest -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$archive" CODE_SIGN_STYLE=Manual 'CODE_SIGN_IDENTITY=Apple Distribution' \
  "CREST_TEAM=$team" "CREST_PHONE_PROFILE=$phone" "CREST_WATCH_PROFILE=$watch" \
  "CURRENT_PROJECT_VERSION=$GITHUB_RUN_NUMBER" archive

python3 - "$vault/export.plist" "$team" "$phone" "$watch" <<'PY'
import plistlib, sys
path, team, phone, watch = sys.argv[1:]
with open(path, 'wb') as f:
    plistlib.dump(dict(method='app-store-connect', destination='export', teamID=team,
                       signingStyle='manual', signingCertificate='Apple Distribution',
                       manageAppVersionAndBuildNumber=False,
                       provisioningProfiles={'site.bupt.crest.watch': phone,
                                             'site.bupt.crest.watch.watchkitapp': watch}), f)
PY
xcodebuild -exportArchive -archivePath "$archive" -exportPath build/export -exportOptionsPlist "$vault/export.plist"

python3 - <<'PY'
import json, pathlib, plistlib, zipfile
root = pathlib.Path('build/export')
ipa, = root.glob('*.ipa')
with zipfile.ZipFile(ipa) as z:
    app = plistlib.loads(z.read('Payload/Crest.app/Info.plist'))
    watch = plistlib.loads(z.read('Payload/Crest.app/Watch/CrestWrist.app/Info.plist'))
    for k in ('CFBundleVersion', 'CFBundleShortVersionString'):
        assert app[k] == watch[k], k
    for p in (app, watch):
        assert p['ITSAppUsesNonExemptEncryption'] is False
    assert watch['WKCompanionAppBundleIdentifier'] == app['CFBundleIdentifier'] == 'site.bupt.crest.watch'
    assert watch['CFBundleIdentifier'] == 'site.bupt.crest.watch.watchkitapp'
    (root/'build.json').write_text(json.dumps(dict(version=app['CFBundleShortVersionString'],
        build=app['CFBundleVersion'], bundleId=app['CFBundleIdentifier'], ipa=ipa.name)))
PY
