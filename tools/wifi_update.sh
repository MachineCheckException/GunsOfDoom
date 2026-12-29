#!/bin/sh
# Update existing LAN test installs only. Never enable debugging, pair an
# unknown phone, remove app data or fall back to a different device.
set -eu
cd "$(dirname "$0")/.."
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-"$HOME/Library/Android/sdk"}}
if [ ! -d "$sdk" ]; then sdk="$HOME/Android/Sdk"; fi
adb=${ADB:-"$sdk/platform-tools/adb"}
apk=build/DuskRelay-android-arm64.apk
package=org.duskrelay.roam
mode=${1:---list}
case "$mode" in
    --list|--all) ;;
    *) echo "Usage: ./tools/wifi_update.sh [--list|--all]" >&2; exit 2 ;;
esac
if [ "$mode" = --all ]; then
    badging=$("$sdk/build-tools/36.1.0/aapt" dump badging "$apk" | head -1)
    case "$badging" in
        "package: name='$package' "*) ;;
        *) echo "Build the Dusk Relay APK with ./tools/android.sh first." >&2; exit 1 ;;
    esac
    code=$(printf '%s\n' "$badging" | sed -n "s/.*versionCode='\([0-9]*\)'.*/\1/p")
    [ -n "$code" ] || exit 1
    if command -v shasum >/dev/null 2>&1; then
        expected=$(shasum -a 256 "$apk" | awk '{print $1}')
    else
        expected=$(sha256sum "$apk" | awk '{print $1}')
    fi
    [ "${#expected}" = 64 ] || exit 1
fi

installed() {
    "$adb" -s "$1" shell dumpsys package "$package" |
        awk '/versionCode=/ {sub(/^.*versionCode=/, ""); split($0, part, " "); print part[1]; exit}'
}

same_apk() {
    # A new local build can reuse a version code. Check the installed
    # file itself before deciding whether to interrupt a running game.
    path=$("$adb" -s "$1" shell pm path --user current "$package" |
        tr -d '\r' | sed -n 's/^package:\(.*\/base.apk\)$/\1/p' | head -1)
    case "$path" in
        *[!A-Za-z0-9_~./+=-]*) return 1 ;;
        /data/app/*/base.apk) ;;
        *) return 1 ;;
    esac
    actual=$("$adb" -s "$1" shell sha256sum "$path" | awk 'NR == 1 {print $1}')
    [ "$actual" = "$expected" ]
}

# mDNS and an explicit "adb connect IP:port" can refer to the same phone.
devices=$("$adb" devices | awk '$2 == "device" && ($1 ~ /^[0-9.]+:[0-9]+$/ ||
    $1 ~ /\._adb-tls-connect\._tcp\.?$/) {print $1}')
seen=" "
result=0
for target in $devices; do
    if ! serial=$("$adb" -s "$target" shell getprop ro.serialno); then
        result=1
        continue
    fi
    case "$serial" in ""|unknown) continue ;; esac
    case "$seen" in *" $serial "*) continue ;; esac
    current=$(installed "$target")
    if [ -z "$current" ]; then continue; fi
    seen="$seen$serial "
    model=$("$adb" -s "$target" shell getprop ro.product.model)
    printf '%s  %s  build %s\n' "$target" "$model" "$current"
    if [ "$mode" = --list ]; then continue; fi
    if [ "$current" = "$code" ]; then
        actual=
        if same_apk "$target"; then
            printf 'PASS %s  APK already current\n' "$model"
            continue
        fi
        if [ "${#actual}" != 64 ]; then
            printf 'FAIL %s  unable to verify installed APK\n' "$model" >&2
            result=1
            continue
        fi
    fi
    if "$adb" -s "$target" install --no-incremental --user current -r "$apk" &&
            [ "$(installed "$target")" = "$code" ] && same_apk "$target"; then
        printf 'PASS %s  build %s\n' "$model" "$code"
    else
        printf 'FAIL %s\n' "$model" >&2
        result=1
    fi
done
if [ "$seen" = " " ]; then
    echo "No connected Wi-Fi phones with Dusk Relay installed." >&2
    exit 1
fi
exit "$result"
