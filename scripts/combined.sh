#!/bin/bash
set -euo pipefail
app=Payload/LiveContainer.app
mv "$RUNNER_TEMP/SideStoreSupport.framework" "$app/Frameworks/"
mkdir tmp
curl -fsSL --retry 3 https://github.com/LiveContainer/dylibify/releases/download/1.0/dylibify -o dylibify
echo '6d23f6a2fc4d8442f87caa1161aebe6ecaafd0e8c41ce205da007efb04fc82c7  dylibify' | shasum -a 256 -c -
chmod +x dylibify
command -v ldid || brew install ldid
curl -fsSL --retry 3 https://github.com/LiveContainer/SideStore/releases/download/nightly/SideStore.ipa -o tmp/SideStore.ipa
echo 'f69c34af4075e6356852d0d2385bd7ad64c5e24c822f8dbdd1359e4325ca41f8  tmp/SideStore.ipa' | shasum -a 256 -c -
# Use the pinned upstream packaging steps and keep the Vault widget extension.
sed -n '/^# put sidestore related keys/,/^# AltWidgetExtension/p' .github/build_github.sh | sed -e '/^wget /d' -e 's/com.kdt.livecontainer/de.panam.vaultlc/g' > tmp/combine.sh
bash -e tmp/combine.sh
# Leave the public sidestore URL with the original installation.
/usr/libexec/PlistBuddy -c "Delete :CFBundleURLTypes:1" "$app/Info.plist"
/usr/libexec/PlistBuddy -c "Add :VaultSSHash string f69c34af4075e6356852d0d2385bd7ad64c5e24c822f8dbdd1359e4325ca41f8" "$app/Info.plist"
mv "$app/Frameworks/SideStoreApp.framework/PlugIns/AltWidgetExtension.appex" tmp/
grep -q 'RefreshAllAppsIntent' "$app/Metadata.appintents/extract.actionsdata"
zip -qr ../Vault-6.4-SideStore-Widget.ipa Payload
