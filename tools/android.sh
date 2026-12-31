#!/bin/sh
# Local arm64 build. Use the Android development key for sideloading only.
set -eu
cd "$(dirname "$0")/.."
root=$PWD
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-"$HOME/Library/Android/sdk"}}
engine=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
if [ ! -x "$engine" ]; then
    engine="$(command -v godot || command -v godot4 || true)"
fi
fail() { printf '%s\n' "$*" >&2; exit 1; }
[ -x "$engine" ] || fail "Set GODOT to the Godot 4.8 editor executable."
version=$("$engine" --version | cut -d. -f1-3)
case "$(uname -s)" in
    Darwin)
        data="$HOME/Library/Application Support/Godot"
        studio="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
        if [ -x "$studio/bin/java" ]; then JAVA_HOME=$studio; fi
        ;;
    Linux)
        data="${XDG_DATA_HOME:-$HOME/.local/share}/godot"
        if [ ! -d "$sdk" ]; then sdk="$HOME/Android/Sdk"; fi
        ;;
    *) fail "Use macOS or Linux for this helper." ;;
esac
export JAVA_HOME=${DUSK_JAVA_HOME:-${JAVA_HOME:-}}
[ -x "$JAVA_HOME/bin/java" ] || fail "Set DUSK_JAVA_HOME to a JDK (tested with Android Studio JBR 21)."
export ANDROID_HOME="$sdk"
export PATH="$JAVA_HOME/bin:$PATH"
bt="$sdk/build-tools/36.1.0"
[ -x "$bt/apksigner" ] || fail "Install Android SDK Build Tools 36.1.0 or set ANDROID_HOME."
[ -d "$sdk/platforms/android-36" ] || fail "Install the Android SDK Platform 36."

# Keep the development editor's Java and SDK settings private to this build.
work="$root/build/engine-android"
templates="$work/editor_data/export_templates/$version"
mkdir -p "$templates"
touch build/.gdignore "$work/_sc_"
for name in android_debug.apk android_release.apk; do
    if [ -n "${GODOT_TPZ:-}" ]; then
        unzip -p "$GODOT_TPZ" "templates/$name" > "$templates/$name.tmp"
        unzip -tq "$templates/$name.tmp" >/dev/null
        mv -f "$templates/$name.tmp" "$templates/$name"
    elif [ -f "$data/export_templates/$version/$name" ]; then
        cp "$data/export_templates/$version/$name" "$templates/$name"
    elif [ ! -s "$templates/$name" ]; then
        fail "Install Godot $version export templates or set GODOT_TPZ to the downloaded .tpz file."
    fi
done

key="$HOME/.android/debug.keystore"
if [ ! -f "$key" ]; then
    key="$work/debug.keystore"
    if [ ! -f "$key" ]; then
        keytool -genkeypair -keystore "$key" -storepass android -keypass android \
            -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 \
            -dname "CN=Android Debug,O=Android,C=US"
    fi
fi
# The engine uses the optimized Android release template with a local debug signature.
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$key"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=androiddebugkey
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=android
cp "$engine" "$work/godot"
if [ "$(uname -s)" = Darwin ]; then
    codesign --force --sign - "$work/godot"
fi
settings="$work/editor_data/editor_settings-$(echo "$version" | cut -d. -f1-2).tres"
cat > "$settings" <<END
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/android_sdk_path = "$sdk"
export/android/java_sdk_path = "$JAVA_HOME"
export/android/debug_keystore = "$key"
export/android/shutdown_adb_on_exit = false
END
if [ "${1:-}" = --avd-probe ]; then
    shift
    exec "$root/tools/avd_probe/build.sh" "$work/godot" "$bt" "$@"
fi
dest=${1:-"$root/build/DuskRelay-android-arm64.apk"}
mkdir -p "$(dirname "$dest")"
stage=$(mktemp -d "$root/build/apk.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
apk="$stage/DuskRelay.apk"
log="$root/build/android-export.log"
run_godot() {
    if ! "$work/godot" --headless --path . "$@" >> "$log" 2>&1 || grep -qE 'ERROR:|SCRIPT ERROR:' "$log"; then
        tail -40 "$log" >&2
        fail "Android export failed. Full log in $log"
    fi
}
: > "$log"
run_godot --import
run_godot --export-release Android "$apk"
"$bt/apksigner" verify "$apk"
"$bt/zipalign" -c -P 16 4 "$apk"
"$bt/aapt" dump badging "$apk" > "$stage/badging"
grep -q "^package: name='org.duskrelay.roam'" "$stage/badging" || fail "Unexpected package ID."
grep -q "^native-code: 'arm64-v8a'" "$stage/badging" || fail "No arm64 library."
"$bt/aapt" dump permissions "$apk" > "$stage/permissions"
grep -q 'android.permission.INTERNET' "$stage/permissions" || fail "Missing network permission."
unzip -Z1 "$apk" > "$stage/files"
for resource in logic/touch_panel.gdc logic/runner.gdc logic/arena_link.gdc logic/net_wire.gdc \
    logic/net_frame.gdc logic/net_input.gdc logic/net_meter.gdc logic/remote_motion.gdc \
    logic/armory_panel.gdc logic/hit_zones.gdc logic/optic.gdc shaders/optic.gdshader \
    logic/ballistics.gdc logic/view_weapon.gdc logic/rival.gdc logic/operator_lod.gdc logic/tracers.gdc \
    logic/bot_match.gdc logic/arena_match.gdc logic/net_spawns.gdc logic/arena_bot.gdc logic/footsteps.gdc \
    logic/front_menu.gdc logic/lan_room.gdc logic/arena_options.gdc logic/settings_panel.gdc \
    logic/hud_editor.gdc logic/touch_layout.gdc logic/gamepad.gdc \
    logic/party_rules.gdc logic/party_wire.gdc logic/party_gate.gdc \
    logic/party_screen.gdc logic/party_lobby.gdc logic/party_board.gdc \
    logic/duel_panel.gdc logic/dust_run.gdc logic/dust_hud.gdc logic/team_spawns.gdc \
    art/dust_ii/courtyards.res art/dust_ii/collision.res; do
    grep -Fxq "assets/$resource" "$stage/files" || fail "Missing $resource"
done
for gun in pulse scatter viper pike dart rivet; do
    grep -Fxq "assets/art/arsenal/$gun.glb.import" "$stage/files" || fail "Missing $gun model"
    grep -Fxq "assets/art/ui/weapons/$gun.png.import" "$stage/files" || fail "Missing $gun shop icon"
done
for clip in pulse scatter viper pike dart rivet land step_01 step_02 step_03 step_04 step_05 step_06 step_07 step_08; do
    grep -Fxq "assets/art/effects/$clip.wav.import" "$stage/files" || fail "Missing $clip"
done
mv "$apk" "$dest"
# A detached incremental-install signature belongs to exactly one APK.
if [ -f "$apk.idsig" ]; then
    mv "$apk.idsig" "$dest.idsig"
elif [ -f "$dest.idsig" ]; then
    rm -f "$dest.idsig"
fi
echo "PASS: Android arm64 APK signed for local testing, aligned, sights, weapons, audio, bot and 30v30 LAN client and friends lobby included."
echo "$dest"
