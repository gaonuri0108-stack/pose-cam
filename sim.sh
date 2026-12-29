#!/bin/bash
# 시뮬레이터(아이폰 17, 6S와 화면이 같은 SE)에서 앱을 띄워 화면을 찍는다. 공개 저장소에서 돌므로 사람 사진 대신 그린 그림을 쓴다
set -uo pipefail
cd "$(dirname "$0")"; mkdir -p shots; ./build.sh sim; A=build/sim/PoseCam.app; python3 -m pip install --quiet --break-system-packages pillow 2>/dev/null || true; python3 demo_scene.py "$A" "$PWD/scene.jpg"; codesign -s - --force "$A"
RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys;r=[x for x in json.load(sys.stdin)['runtimes'] if x['isAvailable'] and x['platform']=='iOS'];print(sorted(r,key=lambda x:[int(v) for v in x['version'].split('.')])[-1]['identifier'])"); echo "$RT"
shoot(){ n=$1; u=$2; shift 2; xcrun simctl terminate $u com.posecam.app 2>/dev/null; env SIMCTL_CHILD_MOCK="$PWD/scene.jpg" "$@" xcrun simctl launch $u com.posecam.app; sleep ${W:-7}; xcrun simctl io $u screenshot shots/$n.png; }
for d in ${1:-iPhone-17 iPhone-SE-3rd-generation}; do
  u=$(xcrun simctl create t-$d com.apple.CoreSimulator.SimDeviceType.$d $RT) || continue
  xcrun simctl boot $u; xcrun simctl bootstatus $u -b >/dev/null; xcrun simctl install $u $A; xcrun simctl privacy $u grant photos-add com.posecam.app
  W=20 shoot $d-ref $u SIMCTL_CHILD_SCENE=ref SIMCTL_CHILD_STILL=1; shoot $d-look $u SIMCTL_CHILD_SCENE=look SIMCTL_CHILD_STILL=1; shoot $d-start $u SIMCTL_CHILD_SCENE=ref; W=10 shoot $d-batch $u SIMCTL_CHILD_SCENE=batch; shoot $d-tall $u SIMCTL_CHILD_SCENE=look SIMCTL_CHILD_RATIO=16:9 SIMCTL_CHILD_STILL=1; shoot $d-wide $u SIMCTL_CHILD_WIDE=1 SIMCTL_CHILD_RATIO=4:3 SIMCTL_CHILD_FRONT=1; shoot $d-lib $u SIMCTL_CHILD_SCENE=lib; sleep 12; xcrun simctl io $u screenshot shots/$d-lib2.png; W=12 shoot $d-edit $u SIMCTL_CHILD_SCENE=edit
  xcrun simctl spawn $u log show --last 3m --predicate 'process == "PoseCam" AND messageType >= error' --style compact 2>/dev/null | tail -40 > shots/$d.log; xcrun simctl shutdown $u
done
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep PoseCam && cp ~/Library/Logs/DiagnosticReports/PoseCam* shots/; ls -la shots
