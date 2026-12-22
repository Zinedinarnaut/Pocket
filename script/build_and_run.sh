#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
mode="${1:-run}"
app="$PWD/dist/Pocket.app"
id="com.zinedinarnaut.Pocket"
case "$mode" in
    run|--debug|--logs|--telemetry|--verify|--self-test) ;;
    --dmg)
        command -v dmgbuild >/dev/null || { echo "Install dmgbuild to package Pocket." >&2; exit 1; }
        ;;
    *) echo "Usage: $0 [--debug|--logs|--telemetry|--verify|--self-test|--dmg]" >&2; exit 2 ;;
esac

# Only stop instances of this project, never unrelated apps named Pocket.
if [[ "$mode" = --self-test ]]; then
    id="$id.SelfCheck"
elif [[ "$mode" != --dmg ]]; then
    pkill -f "^$app/Contents/MacOS/Pocket( |$)" >/dev/null 2>&1 || true
fi
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
sdk_version="$(xcrun --sdk macosx --show-sdk-version)"
sdk_build="$(xcrun --sdk macosx --show-sdk-build-version)"
config=release
if [[ "$mode" = --debug ]]; then config=debug; fi
swift build -c "$config"
bin="$(swift build -c "$config" --show-bin-path)"
build="$(mktemp -d "$PWD/.build/bundle.XXXXXX")"
trap 'rm -rf "$build"' EXIT
contents="$build/Pocket.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" dist
cp "$bin/Pocket" "$contents/MacOS/"
cp -R Resources/. "$contents/Resources/"
# Keep the Metal code and launch requirement in step with Package.swift.
minimum="$(xcrun vtool -show-build "$contents/MacOS/Pocket" | awk '$1 == "minos" {print $2; exit}')"
[[ -n "$minimum" ]] || { echo "Could not read the deployment target" >&2; exit 1; }
echo "Packing Pocket for macOS $minimum with SDK $sdk_version ($sdk_build)"
xcrun -sdk macosx metal -mmacosx-version-min="$minimum" -c Shaders/Pocket.metal -o "$build/Pocket.air"
xcrun -sdk macosx metallib "$build/Pocket.air" -o "$contents/Resources/default.metallib"
cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>Pocket</string>
<key>CFBundleDisplayName</key><string>Pocket</string>
<key>CFBundleExecutable</key><string>Pocket</string>
<key>CFBundleIconFile</key><string>Pocket.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>6</string>
<key>CFBundleShortVersionString</key><string>1.5</string>
<key>LSMinimumSystemVersion</key><string>$minimum</string>
<key>DTPlatformName</key><string>macosx</string>
<key>DTSDKName</key><string>macosx$sdk_version</string>
<key>DTSDKBuild</key><string>$sdk_build</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - "$build/Pocket.app"
if [[ "$mode" = --dmg ]]; then
    codesign --verify --strict "$build/Pocket.app"
    version="$(plutil -extract CFBundleShortVersionString raw "$contents/Info.plist")"
    arch="$(lipo -archs "$contents/MacOS/Pocket")"
    filename="Pocket-$version-$arch.dmg"
    dmgbuild -s script/dmg/settings.py -D app="$build/Pocket.app" Pocket "$build/$filename"
    hdiutil verify -quiet "$build/$filename"
    mv "$build/$filename" "dist/$filename"
    (cd dist && shasum -a 256 "$filename" | tee "$filename.sha256")
    exit 0
fi
if [[ "$mode" != --self-test ]]; then
    rm -rf "$app"
    mv "$build/Pocket.app" "$app"
fi
case "$mode" in
    --debug) lldb -- "$app/Contents/MacOS/Pocket" ;;
    --self-test)
        proof="$(mktemp -d "$PWD/.build/check.XXXXXX")"
        echo "Checking bundled app in $proof"
        /usr/bin/open -g -n -W "$build/Pocket.app" --args --self-test "$proof"
        if [[ -f "$proof/failed.txt" ]]; then cat "$proof/failed.txt"; exit 1; fi
        cat "$proof/render.txt" "$proof/passed.txt"
        ;;
    *)
        /usr/bin/open -n "$app"
        case "$mode" in
            --verify) sleep 2; pgrep -f "^$app/Contents/MacOS/Pocket( |$)"; codesign --verify --strict "$app" ;;
            --logs) /usr/bin/log stream --info --predicate 'process == "Pocket"' ;;
            --telemetry) /usr/bin/log stream --info --predicate "subsystem == \"$id\"" ;;
        esac
        ;;
esac
