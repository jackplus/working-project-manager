#!/bin/zsh
# Archive working PM and upload it to TestFlight.
#
#   scripts/upload-testflight.sh            # iOS and macOS
#   scripts/upload-testflight.sh iOS        # one platform
#
# Credentials are read from ~/.appstoreconnect/working-pm.env (never from the repo):
#   ASC_KEY_ID=...        App Store Connect API key ID
#   ASC_ISSUER_ID=...     Issuer ID
# and the key file ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8
set -euo pipefail

ROOT=${0:A:h:h}
cd "$ROOT"

ENV_FILE="$HOME/.appstoreconnect/working-pm.env"
[[ -f $ENV_FILE ]] || { echo "Missing $ENV_FILE" >&2; exit 1; }
source "$ENV_FILE"
KEY_PATH="$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8"
[[ -f $KEY_PATH ]] || { echo "Missing $KEY_PATH" >&2; exit 1; }
AUTH=(-allowProvisioningUpdates
      -authenticationKeyPath "$KEY_PATH"
      -authenticationKeyID "$ASC_KEY_ID"
      -authenticationKeyIssuerID "$ASC_ISSUER_ID")

# Monotonic build number shared by the app and its widget extension, e.g. 2612050931.
BUILD=${BUILD_NUMBER:-$(date +%y%m%d%H%M)}
PLATFORMS=("$@")
(( ${#PLATFORMS} )) || PLATFORMS=(iOS macOS)

xcodegen generate --quiet

for platform in $PLATFORMS; do
  archive="build/archives/WorkingPM-$platform-$BUILD.xcarchive"
  echo "==> Archiving $platform (build $BUILD)"
  log="build/logs/archive-$platform-$BUILD.log"
  mkdir -p build/logs
  if ! xcodebuild archive \
      -project WorkingPM.xcodeproj -scheme WorkingPM -configuration Release \
      -destination "generic/platform=$platform" \
      -archivePath "$archive" \
      CURRENT_PROJECT_VERSION="$BUILD" \
      "${AUTH[@]}" > "$log" 2>&1; then
    grep -E "error:|BUILD FAILED" "$log" | tail -20 >&2
    echo "Archive failed for $platform; full log: $log" >&2
    exit 1
  fi

  echo "==> Uploading $platform"
  log="build/logs/upload-$platform-$BUILD.log"
  if ! xcodebuild -exportArchive \
      -archivePath "$archive" \
      -exportOptionsPlist scripts/ExportOptions.plist \
      -exportPath "build/export/$platform-$BUILD" \
      "${AUTH[@]}" > "$log" 2>&1; then
    grep -iE "error|failed" "$log" | tail -20 >&2
    echo "Upload failed for $platform; full log: $log" >&2
    exit 1
  fi
  grep -E "Upload succeeded|EXPORT SUCCEEDED|Uploaded" "$log" | tail -2
done
echo "==> Done. Builds appear in App Store Connect → TestFlight after processing (usually 5–15 min)."
