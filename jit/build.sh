#!/bin/bash
# StikJIT, the library our helper turns JIT on with, into build/StikJIT.xcframework. Its authors build it for phones only, so the
# simulator gets the same code marked as its own: there it cannot turn anything on, but it loads and says what is missing.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.0.1; work=$PWD/build/jit; raw=https://raw.githubusercontent.com
rm -rf "$work" build/StikJIT.xcframework; mkdir -p "$work/sim" build/natives/licenses
curl -fsSL --retry 3 -o "$work/s.zip" "https://github.com/StikDebug/StikJIT/releases/download/$version/StikJIT.xcframework.zip"
echo "c376687326a785f5ed1da8caca08adc709b56919019dd751bca059b92b175d95  $work/s.zip" | shasum -a 256 -c -
unzip -q "$work/s.zip" -d "$work"
phone=$work/StikJIT.xcframework/ios-arm64/StikJIT.framework; sim=$work/sim/StikJIT.framework
cp -R "$phone" "$sim"
xcrun vtool -set-build-version iossim 17.4 27.2 -replace -output "$sim/StikJIT" "$sim/StikJIT"
module=$sim/Modules/StikJIT.swiftmodule
for kind in swiftinterface private.swiftinterface; do
  sed 's/-target arm64-apple-ios17.4 /-target arm64-apple-ios17.4-simulator /' "$module/arm64-apple-ios.$kind" > "$module/arm64-apple-ios-simulator.$kind"
done
rm "$module"/arm64-apple-ios.*
plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' "$sim/Info.plist"
codesign -f -s - "$sim"
xcodebuild -create-xcframework -framework "$phone" -framework "$sim" -output build/StikJIT.xcframework
{
  echo "StikJIT $version, unchanged, Mozilla Public License 2.0. Its source code: https://github.com/StikDebug/StikJIT/tree/$version"; echo
  curl -fsSL "$raw/StikDebug/StikJIT/$version/LICENSE"
} > build/natives/licenses/StikJIT.txt
curl -fsSL "$raw/jkcoxson/idevice/master/LICENSE.txt" > build/natives/licenses/idevice.txt
