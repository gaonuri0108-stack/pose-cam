#!/bin/bash
# 쓰는 법: build.sh ios(아이폰용 PoseCam.ipa) | sim(시뮬레이터용) | mac(맥에서 시험)
set -euo pipefail
cd "$(dirname "$0")"; K=${1:-ios}; O=build/$K; rm -rf "$O"; A=$O/PoseCam.app; mkdir -p "$A"
F="-swift-version 5 -parse-as-library -O -wmo -module-name PoseCam"
case $K in
ios) xcrun -sdk iphoneos swiftc $F -target arm64-apple-ios15.0 src/*.swift -o "$A/PoseCam";;
sim) xcrun -sdk iphonesimulator swiftc $F -target arm64-apple-ios15.0-simulator src/*.swift -o "$A/PoseCam";;
mac) S=/Library/Developer/CommandLineTools/SDKs/MacOSX26.4.sdk; I=$S/System/iOSSupport; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
     swiftc $F -sdk $S -target arm64-apple-ios15.0-macabi -Fsystem $I/System/Library/Frameworks -I $I/usr/lib/swift -L $I/usr/lib/swift -L $I/usr/lib src/*.swift -o "$A/Contents/MacOS/PoseCam";;
esac
R=$A; P=$A/Info.plist; [ $K = mac ] && { R=$A/Contents/Resources; P=$A/Contents/Info.plist; }
cp res/*.png "$R/"; cp res/Info.plist "$P"
[ $K = sim ] && plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' "$P"
[ $K = mac ] && { plutil -replace CFBundleSupportedPlatforms -json '["MacOSX"]' "$P"; plutil -replace UIDeviceFamily -json '[2]' "$P"; plutil -remove LSRequiresIPhoneOS "$P"; plutil -remove UIRequiredDeviceCapabilities "$P"; plutil -replace LSMinimumSystemVersion -string 14.0 "$P"; plutil -replace UISupportedInterfaceOrientations -json '["UIInterfaceOrientationPortrait","UIInterfaceOrientationLandscapeLeft"]' "$P"; }
[ $K = ios ] && { V=$(xcrun -sdk iphoneos --show-sdk-version); plutil -insert DTPlatformName -string iphoneos "$P"; plutil -insert DTPlatformVersion -string "$V" "$P"; plutil -insert DTSDKName -string "iphoneos$V" "$P"; plutil -convert binary1 "$P"; }
codesign -s - --force "$A"
if [ $K = ios ]; then (cd "$O" && mkdir Payload && mv PoseCam.app Payload/ && zip -qry PoseCam.ipa Payload); ls -la "$O/PoseCam.ipa"; fi
echo "done $K"
