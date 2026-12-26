#!/bin/bash
set -euo pipefail
xcodebuild -version
cd Engine
xcodebuild archive -archivePath "$PWD/archive" -scheme LiveContainer -project LiveContainer.xcodeproj -sdk iphoneos -arch arm64 -configuration Release -quiet
mv archive.xcarchive/Products/Applications Payload
mv Payload/LiveContainer.app/Frameworks/SideStoreSupport.framework "$RUNNER_TEMP/"
zip -qr ../Vault-Engine-Test.ipa Payload
