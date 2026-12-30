#!/usr/bin/env bash
set -euo pipefail

APP_NAME="MP4Merger"
BUNDLE_ID="com.local.mp4merger"
VERSION="1.0.0"
BUILD_DIR=".build/arm64-apple-macosx/release"
DIST_DIR="dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"

CREATE_DMG=false
INSTALL_APP=false

for arg in "$@"; do
  case "$arg" in
    --dmg) CREATE_DMG=true ;;
    --install) INSTALL_APP=true ;;
    -h|--help)
      echo "Usage: ./build_app.sh [--dmg] [--install]"
      echo "  --dmg      Buat file installer dist/${APP_NAME}.dmg"
      echo "  --install  Salin ${APP_NAME}.app langsung ke /Applications"
      exit 0
      ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: Script ini harus dijalankan di macOS (Apple Silicon M1/M2/M3/M4)."
  exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
  echo "Error: Swift toolchain tidak ditemukan."
  echo "Jalankan terlebih dahulu: xcode-select --install"
  exit 1
fi

echo "==> Mengompilasi ${APP_NAME} (Native Apple Silicon arm64)..."
swift build -c release --arch arm64

BIN_PATH="${BUILD_DIR}/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
  BIN_PATH="$(swift build -c release --arch arm64 --show-bin-path)/${APP_NAME}"
fi

echo "==> Membuat bundle ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>id</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>MP4 Merger</string>
    <key>CFBundleDisplayName</key>
    <string>MP4 Merger</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.video</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>MPEG-4 Video</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.mpeg-4</string>
                <string>com.apple.quicktime-movie</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

echo "==> Menandatangani aplikasi (ad-hoc codesign)..."
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "==> Verifikasi arsitektur binary:"
file "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

if [[ "${CREATE_DMG}" == true ]]; then
  DMG_PATH="${DIST_DIR}/${APP_NAME}-AppleSilicon.dmg"
  echo "==> Membuat DMG installer: ${DMG_PATH}..."
  rm -f "${DMG_PATH}"
  hdiutil create -volname "MP4 Merger" -srcfolder "${APP_BUNDLE}" -ov -format UDZO "${DMG_PATH}"
fi

if [[ "${INSTALL_APP}" == true ]]; then
  echo "==> Memasang ke /Applications/${APP_NAME}.app..."
  rm -rf "/Applications/${APP_NAME}.app"
  cp -R "${APP_BUNDLE}" "/Applications/${APP_NAME}.app"
  echo "Selesai! Buka MP4 Merger dari Launchpad atau /Applications."
else
  echo ""
  echo "Selesai! Aplikasi berhasil dibuat di:"
  echo "  ${APP_BUNDLE}"
  echo "Jalankan dengan:"
  echo "  open \"${APP_BUNDLE}\""
fi
