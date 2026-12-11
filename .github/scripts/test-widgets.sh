#!/usr/bin/env bash
set -euo pipefail

: "${ANDROID_HOME:?Missing Android SDK}"
: "${ANDROID_BUILD_TOOLS_VERSION:=36.0.0}"
app=build/app/outputs/apk/debug/app-debug.apk
test_apk=build/app/outputs/apk/androidTest/debug/app-debug-androidTest.apk
pkg=com.magpie.mobilemonitor.testing
aapt="$ANDROID_HOME/build-tools/$ANDROID_BUILD_TOOLS_VERSION/aapt"
app_manifest="$("$aapt" dump badging "$app")"
test_manifest="$("$aapt" dump badging "$test_apk")"
[[ "$app_manifest" == "package: name='$pkg' "* ]]
[[ "$test_manifest" == "package: name='$pkg.test' "* ]]

adb wait-for-device
adb install -r "$app"
adb install -r "$test_apk"
trap 'adb shell appwidget revokebind --package "$pkg" >/dev/null 2>&1 || true' EXIT
adb shell appwidget grantbind --package "$pkg"
log="$(mktemp "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/magpie-instrumentation.XXXXXX")"
classes=(WidgetStoreInstrumentedTest WidgetBindingInstrumentedTest WidgetEditorLayoutInstrumentedTest WidgetRenderingInstrumentedTest WidgetWorkerInstrumentedTest)
printf -v suite 'com.magpie.mobilemonitor.%s,' "${classes[@]}"
adb shell am instrument -w -e class "${suite%,}" "$pkg.test/android.test.InstrumentationTestRunner" 2>&1 | tee "$log"
if grep -Eq 'FAILURES!!!|INSTRUMENTATION_FAILED|INSTRUMENTATION_STATUS: shortMsg=' "$log"; then
  exit 1
fi
grep -Eq '^OK \([1-9][0-9]* tests?\)' "$log"
