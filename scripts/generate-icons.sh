#!/usr/bin/env bash
set -euo pipefail
ROOT="\$(cd "\$(dirname "$0")/.." && pwd)"
ASSETS="$ROOT/assets"
ICON="$ASSETS/icon.png"
if [ ! -f "$ICON" ]; then
  echo "ERROR: source icon not found at $ICON"
  exit 1
fi

echo "Generating splash screens via @expo/configure-splash-screen"
npx --yes @expo/configure-splash-screen generate --platform android
npx --yes @expo/configure-splash-screen generate --platform ios

echo "Create adaptive icon 1024x1024"
convert "$ICON" -resize 1024x1024 "$ASSETS/adaptive-icon.png"

# --- iOS AppIcon generation ---
IOS_APPICON_DIR="$ROOT/ios/MarketSphere/Images.xcassets/AppIcon.appiconset"
mkdir -p "$IOS_APPICON_DIR"

echo "Generating iOS app icons into $IOS_APPICON_DIR"
# list of (size, scale) pairs (size is in points)
items=(
  "20 1" "20 2" "20 3"
  "29 1" "29 2" "29 3"
  "40 1" "40 2" "40 3"
  "60 2" "60 3"
  "76 1" "76 2"
  "83.5 2"
  "1024 1"
)

for item in "\${items[@]}"; do
  SIZE="\$(echo $item | awk '{print $1}')"
  SCALE="\$(echo $item | awk '{print $2}')"
  # compute pixel size (round)
  PIXELS="\$(python3 - <<PY
size=float(\$SIZE)
scale=int(\$SCALE)
px=round(size*scale)
print(px)
PY
)"
  SAFE_SIZE="\$(echo "$SIZE" | sed 's/\./p/g')"
  FNAME="Icon-\${SAFE_SIZE}@\${SCALE}x.png"
  echo "  -> \$FNAME (\$PIXELS x \$PIXELS)"
  convert "$ICON" -resize "\${PIXELS}x\${PIXELS}" "$IOS_APPICON_DIR/\$FNAME"
done

# build Contents.json for Xcode
python3 - <<'PY' > "$IOS_APPICON_DIR/Contents.json"
import json
items=[
  ("iphone","20","1"),("iphone","20","2"),("iphone","20","3"),
  ("iphone","29","1"),("iphone","29","2"),("iphone","29","3"),
  ("iphone","40","1"),("iphone","40","2"),("iphone","40","3"),
  ("iphone","60","2"),("iphone","60","3"),
  ("ipad","76","1"),("ipad","76","2"),("ipad","83.5","2"),
  ("ios-marketing","1024","1"),
]
images=[]
for idiom,size,scale in items:
    filename=f"Icon-\{size.replace('.','p')}@{scale}x.png"
    images.append({
        "idiom": idiom if idiom!="ios-marketing" else None,
        "size": f"{size}x{size}",
        "scale": f"{scale}x",
        "filename": filename
    })
# remove None idiom for ios-marketing entry and set correct key
# adjust last entry for ios-marketing
images[-1] = {"idiom":"ios-marketing","size":"1024x1024","scale":"1x","filename":"Icon-1024@1x.png"}
out={"images":images,"info":{"version":1,"author":"xcode"}}
print(json.dumps(out,indent=2))
PY

# --- Android mipmap generation ---
ANDROID_RES_DIR="$ROOT/android/app/src/main/res"
mkdir -p "$ANDROID_RES_DIR"

declare -A densities
densities=( [mipmap-mdpi]=48 [mipmap-hdpi]=72 [mipmap-xhdpi]=96 [mipmap-xxhdpi]=144 [mipmap-xxxhdpi]=192 )

echo "Generating Android mipmap icons"
for dir in "\${!densities[@]}"; do
  size="\${densities[\$dir]}"
  outdir="$ANDROID_RES_DIR/\$dir"
  mkdir -p "$outdir"
  echo "  -> \$outdir/ic_launcher.png (\$size x \$size)"
  convert "$ICON" -resize "\${size}x\${size}" "$outdir/ic_launcher.png"
  # create foreground/background placeholders for adaptive icon
  echo "  -> \$outdir/ic_launcher_foreground.png and ic_launcher_background.png"
  convert "$ICON" -resize "\${size}x\${size}" "$outdir/ic_launcher_foreground.png"
  # for background: use a solid color generated from center pixel
  BG_COLOR="\$(convert "$ICON" -scale 1x1\! -format "%[pixel:u]" info:-)"
  convert -size \${size}x\${size} xc:"\$BG_COLOR" "$outdir/ic_launcher_background.png"
done

# create adaptive icon xml for API 26+
mkdir -p "$ANDROID_RES_DIR/mipmap-anydpi-v26"
cat > "$ANDROID_RES_DIR/mipmap-anydpi-v26/ic_launcher.xml" <<XML
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
  <background android:drawable="@mipmap/ic_launcher_background" />
  <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
XML

# Also create legacy icon in mipmap-anydpi (png) using largest size
mkdir -p "$ANDROID_RES_DIR/mipmap-anydpi"
convert "$ICON" -resize 192x192 "$ANDROID_RES_DIR/mipmap-anydpi/ic_launcher.png"

# Optionally commit the generated files if running in CI with write access
if [ -n "\${GITHUB_ACTIONS:-}" ]; then
  echo "Running inside GitHub Actions; committing generated icons back to the repo"
  git config user.name "github-actions[bot]"
  git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
  git add "$ASSETS/adaptive-icon.png" "$IOS_APPICON_DIR" "$ANDROID_RES_DIR"
  git commit -m "chore(icons): generate iOS and Android app icons and adaptive icons" || echo "No changes to commit"
  git push origin HEAD
fi

echo "Done"
