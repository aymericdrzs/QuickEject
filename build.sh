#!/bin/zsh
# Compile QuickEject.app (binaire universel Apple Silicon + Intel, optimisé taille) dans ./build
# Nécessite les outils en ligne de commande Xcode :  xcode-select --install
set -e
cd "${0:A:h}"
APP=build/QuickEject.app
rm -rf build && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp AppIcon.icns $APP/Contents/Resources/
clang -Os -fobjc-arc -flto -mmacosx-version-min=14.0 -arch arm64 -arch x86_64 -Wall -dead_strip \
  -framework AppKit -framework DiskArbitration -framework IOKit -framework ServiceManagement \
  main.m -o $APP/Contents/MacOS/QuickEject
strip -x $APP/Contents/MacOS/QuickEject
cat > $APP/Contents/Info.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.quickeject</string>
  <key>CFBundleName</key><string>QuickEject</string>
  <key>CFBundleExecutable</key><string>QuickEject</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
codesign --force -s - $APP
echo "Compilé : $APP ($(du -sh $APP | cut -f1))"
