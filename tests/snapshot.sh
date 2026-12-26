#!/bin/bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sed -e '/import CryptoKit/d' -e 's/let key = SHA256.*/let key = "test"/' -e 's/fm.urls(for:.libraryDirectory,in:.userDomainMask)\[0\]/root/' VaultKit/Snapshots.swift > "$tmp/Snapshots.swift"
swiftc "$tmp/Snapshots.swift" tests/snapshot/main.swift VaultKit/Catalog.swift -o "$tmp/check"
"$tmp/check"
