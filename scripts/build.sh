#!/bin/bash
set -euo pipefail
xcodebuild -version
swiftc VaultKit/Catalog.swift tests/main.swift -o "$RUNNER_TEMP/checks"
"$RUNNER_TEMP/checks"
bash tests/snapshot.sh
swift scripts/icon.swift
python3 scripts/prepare.py
cd Engine
xcodebuild archive -archivePath "$PWD/archive" -scheme LiveContainer -project LiveContainer.xcodeproj -sdk iphoneos -arch arm64 -configuration Release -quiet
mv archive.xcarchive/Products/Applications Payload
app=Payload/LiveContainer.app
/usr/libexec/PlistBuddy -c "Add :VaultLCCommit string $(git rev-parse HEAD)" "$app/Info.plist"
mv "$app/Frameworks/SideStoreSupport.framework" "$RUNNER_TEMP/"
cp ../sources.json "$app/"
cp ../LICENSE "$app/Vault-LICENSE.txt"
test -f "$app/Frameworks/LiveContainerSwiftUI.framework/LiveContainerSwiftUI"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$app/Info.plist")" = Vault
zip -qr ../Vault-7.0.ipa Payload
unzip -tq ../Vault-7.0.ipa
cd ..
if ! command -v xcodegen > /dev/null; then brew install xcodegen; fi
xcodegen generate --spec widget.yml
xcodebuild -project VaultQuick.xcodeproj -scheme VaultWidget -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath WidgetBuild CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build -quiet
cp -R WidgetBuild/Build/Products/Release-iphoneos/VaultWidget.appex Engine/Payload/LiveContainer.app/PlugIns/
cd Engine
zip -qr ../Vault-7.0-Widget.ipa Payload
unzip -tq ../Vault-7.0-Widget.ipa

cd ..
unzip -tq Vault-7.0.ipa
unzip -tq Vault-7.0-Widget.ipa
