#!/bin/bash
set -euo pipefail
xcodebuild -version
cd Engine
xcodebuild archive -archivePath "$PWD/archive" -scheme LiveContainer -project LiveContainer.xcodeproj -sdk iphoneos -arch arm64 -configuration Release -quiet
