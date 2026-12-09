#!/usr/bin/env bash
set -euo pipefail

bundle=apps/mobile/build/app/outputs/bundle/release/app-release.aab
jarsigner -verify -strict -keystore "$ANDROID_KEYSTORE_PATH" -storepass:env ANDROID_KEYSTORE_PASSWORD "$bundle" "$ANDROID_KEY_ALIAS"

tool="$RUNNER_TEMP/bundletool.jar"
curl --fail --location --silent --show-error --retry 3 \
  https://github.com/google/bundletool/releases/download/1.18.3/bundletool-all-1.18.3.jar -o "$tool"
echo "a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29  $tool" | sha256sum -c -
java -jar "$tool" validate --bundle="$bundle"
java -jar "$tool" dump manifest --bundle="$bundle" > "$RUNNER_TEMP/play-manifest.xml"
python3 - "$RUNNER_TEMP/play-manifest.xml" <<'PY'
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

manifest = ET.parse(sys.argv[1]).getroot()
android = '{http://schemas.android.com/apk/res/android}'
version = next(line.split()[1] for line in Path('apps/mobile/pubspec.yaml').read_text().splitlines() if line.startswith('version:'))
name, code = version.split('+')
assert manifest.get('package') == 'com.hofang42.ourney'
assert manifest.get(android + 'versionName') == name
assert manifest.get(android + 'versionCode') == code
permissions = {item.get(android + 'name') for item in manifest.findall('uses-permission')}
assert 'android.permission.CAMERA' in permissions
assert 'android.permission.RECORD_AUDIO' not in permissions
print(f'Verified Ourney {name}, build {code}, camera permission and no microphone permission.')
PY
