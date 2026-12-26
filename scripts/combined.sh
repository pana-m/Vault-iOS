#!/bin/bash
set -euo pipefail
app=Payload/LiveContainer.app
mv "$RUNNER_TEMP/SideStoreSupport.framework" "$app/Frameworks/"
source_ipa="$RUNNER_TEMP/LiveContainer+SideStore.ipa"
curl --fail --location --retry 3 --proto '=https' --proto-redir '=https' \
  'https://github.com/LiveContainer/LiveContainer/releases/download/nightly/LiveContainer%2BSideStore.ipa' -o "$source_ipa"
python3 ../scripts/combo.py "$source_ipa" "$app" ../Vault-6.5-SideStore-Widget.ipa
