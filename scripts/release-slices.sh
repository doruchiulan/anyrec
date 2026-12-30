#!/usr/bin/env bash
set -euo pipefail

fingerprint() {
    { git rev-parse HEAD; xcodebuild -version; cat "${1:-Package.resolved}"; } | shasum -a 256 | cut -d' ' -f1
}

stage() {
    local arch=$1 bin=$2 product
    [[ "$arch" == arm64 || "$arch" == x86_64 ]]
    for product in anyrec AnyRecBar; do
        if [[ "$(lipo -archs "$bin/$product")" != "$arch" ]]; then
            echo "Expected a single $arch slice for $product." >&2
            exit 1
        fi
    done
    fingerprint > fingerprint.txt
    tar -cf "$arch.tar" fingerprint.txt Package.resolved -C "$bin" anyrec AnyRecBar
    if [[ "$arch" == arm64 ]]; then
        tar -rf "$arch.tar" .build/artifacts/sparkle .build/artifacts/anyrec/whisper/whisper.xcframework/macos-arm64_x86_64
    fi
}

assemble() {
    local expected=$1 arch product dir
    for arch in arm64 x86_64; do
        dir=".build/slices/$arch"
        mkdir -p "$dir"
        tar -xf "$arch.tar" -C "$dir"
        if [[ "$(<"$dir/fingerprint.txt")" != "$expected" || "$(fingerprint "$dir/Package.resolved")" != "$expected" ]]; then
            echo "The $arch build and tests must share a commit, Xcode version and dependency lock." >&2
            exit 1
        fi
    done
    mkdir -p .build/universal
    for product in anyrec AnyRecBar; do
        lipo -create ".build/slices/arm64/$product" ".build/slices/x86_64/$product" -output ".build/universal/$product"
        for arch in arm64 x86_64; do
            lipo ".build/universal/$product" -verify_arch "$arch"
        done
    done
    mv .build/slices/arm64/.build/artifacts .build/
}

case "$1" in
    fingerprint) fingerprint ;;
    stage) stage "$2" "$3" ;;
    assemble) assemble "${2:?missing test fingerprint}" ;;
    *) exit 1 ;;
esac
