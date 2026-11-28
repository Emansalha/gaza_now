#!/bin/bash
# Installs the app on the emulator, presses "send test notification" and records what Android shows.
set -x
OUT=/tmp/out; mkdir -p $OUT
PKG=ps.gazanow.app
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS
adb shell settings put global heads_up_notifications_enabled 1
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1
sleep 40
adb exec-out screencap -p > $OUT/1_home.png
tap() {
  for i in 1 2 3 4 5 6 7 8; do
    adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1
    xy=$(python3 tools/find_text.py /tmp/ui.xml "$1")
    if [ -n "$xy" ]; then adb shell input tap $xy; return 0; fi
    adb shell input swipe 540 1700 540 700 400; sleep 2
  done
  cp /tmp/ui.xml $OUT/ui_missing.xml; return 1
}
tap "المزيد"; sleep 3
tap "إرسال إشعار تجريبي"; sleep 1
adb exec-out screencap -p > $OUT/2_heads_up.png
sleep 4
adb shell dumpsys notification --noredact > $OUT/notifications.txt
adb shell cmd statusbar expand-notifications; sleep 3
adb exec-out screencap -p > $OUT/3_shade.png
adb logcat -d | grep -i "GazaNow\|flutter\|notif" | tail -200 > $OUT/logcat.txt
true
