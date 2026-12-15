#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

icon_svg="tool/app_icon.svg"
foreground_svg="tool/app_icon_foreground.svg"
ios_dir="ios/Runner/Assets.xcassets/AppIcon.appiconset"
android_dir="android/app/src/main/res"

render_icon() {
  local size="$1"
  local output="$2"
  rsvg-convert -w "$size" -h "$size" "$icon_svg" -o "$output"
}

render_foreground() {
  local size="$1"
  local output="$2"
  rsvg-convert -w "$size" -h "$size" "$foreground_svg" -o "$output"
}

# iOS app icons (filenames match AppIcon.appiconset/Contents.json).
render_icon 20 "$ios_dir/Icon-App-20x20@1x.png"
render_icon 40 "$ios_dir/Icon-App-20x20@2x.png"
render_icon 60 "$ios_dir/Icon-App-20x20@3x.png"
render_icon 29 "$ios_dir/Icon-App-29x29@1x.png"
render_icon 58 "$ios_dir/Icon-App-29x29@2x.png"
render_icon 87 "$ios_dir/Icon-App-29x29@3x.png"
render_icon 40 "$ios_dir/Icon-App-40x40@1x.png"
render_icon 80 "$ios_dir/Icon-App-40x40@2x.png"
render_icon 120 "$ios_dir/Icon-App-40x40@3x.png"
render_icon 120 "$ios_dir/Icon-App-60x60@2x.png"
render_icon 180 "$ios_dir/Icon-App-60x60@3x.png"
render_icon 76 "$ios_dir/Icon-App-76x76@1x.png"
render_icon 152 "$ios_dir/Icon-App-76x76@2x.png"
render_icon 167 "$ios_dir/Icon-App-83.5x83.5@2x.png"
render_icon 1024 "$ios_dir/Icon-App-1024x1024@1x.png"

# Android legacy launcher icons.
render_icon 48 "$android_dir/mipmap-mdpi/ic_launcher.png"
render_icon 72 "$android_dir/mipmap-hdpi/ic_launcher.png"
render_icon 96 "$android_dir/mipmap-xhdpi/ic_launcher.png"
render_icon 144 "$android_dir/mipmap-xxhdpi/ic_launcher.png"
render_icon 192 "$android_dir/mipmap-xxxhdpi/ic_launcher.png"

# Android adaptive-icon foregrounds (108dp canvas, content kept in safe zone).
render_foreground 108 "$android_dir/mipmap-mdpi/ic_launcher_foreground.png"
render_foreground 162 "$android_dir/mipmap-hdpi/ic_launcher_foreground.png"
render_foreground 216 "$android_dir/mipmap-xhdpi/ic_launcher_foreground.png"
render_foreground 324 "$android_dir/mipmap-xxhdpi/ic_launcher_foreground.png"
render_foreground 432 "$android_dir/mipmap-xxxhdpi/ic_launcher_foreground.png"

echo "App icons generated."
