#!/bin/bash
set -euo pipefail
export GIT_TERMINAL_PROMPT=0
git init -q StoreSource
cd StoreSource
git remote add origin https://github.com/LiveContainer/SideStore.git
git fetch --depth 1 origin 6c257acf15ef95a47759aaf4ff73819d5305d03a
git checkout --detach FETCH_HEAD
git submodule update --init --recursive
git submodule status
python3 ../scripts/store-identity.py
command -v ldid || brew install ldid
curl -fsSL --retry 3 https://github.com/LiveContainer/dylibify/releases/download/1.0/dylibify -o dylibify
echo '6d23f6a2fc4d8442f87caa1161aebe6ecaafd0e8c41ce205da007efb04fc82c7  dylibify' | shasum -a 256 -c -
chmod +x dylibify
export MARKETING_VERSION='0.7.0-20261206.542+6c257acf'
python3 scripts/ci/workflow.py set-marketing-version "$MARKETING_VERSION"
make -B build > "$RUNNER_TEMP/store-build.log" 2>&1 || {
    grep -i 'error:' "$RUNNER_TEMP/store-build.log" | tail -25 || true
    tail -25 "$RUNNER_TEMP/store-build.log"
    exit 1
}
make fakesign-apps
./dylibify SideStore.xcarchive/Products/Applications/SideStore.app/SideStore "$RUNNER_TEMP/Store66"
ldid -S"" "$RUNNER_TEMP/Store66"
