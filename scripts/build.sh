#!/bin/bash
set -euo pipefail
xcodebuild -version
swift scripts/icon.swift
python3 scripts/prepare.py
cd Engine
xcodebuild archive -archivePath "$PWD/archive" -scheme LiveContainer -project LiveContainer.xcodeproj -sdk iphoneos -arch arm64 -configuration Release -quiet
mv archive.xcarchive/Products/Applications Payload
app=Payload/LiveContainer.app
mv "$app/Frameworks/SideStoreSupport.framework" "$RUNNER_TEMP/"
cp ../sources.json "$app/"
cp ../LICENSE "$app/Vault-LICENSE.txt"
test -f "$app/Frameworks/LiveContainerSwiftUI.framework/LiveContainerSwiftUI"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$app/Info.plist")" = Vault
zip -qr ../Vault-6.0.ipa Payload
unzip -tq ../Vault-6.0.ipa
