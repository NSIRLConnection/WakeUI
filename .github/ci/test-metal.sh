#!/bin/bash
# Run without arguments on a Metal-equipped Mac before releasing.
set -euo pipefail
cd "$(dirname "$0")/../.."

device=$(xcrun swift -e 'import Metal; print(MTLCreateSystemDefaultDevice()?.name ?? "")')
if [[ -n "$device" ]]; then
    echo "Running the rendering tests on $device"
else
    if [[ "${1:-}" != --allow-offline ]]; then
        echo "WakeUI rendering tests require a Metal device." >&2
        exit 1
    fi
    echo "::warning::No Metal device. Checking shader compilation only. Run .github/ci/test-metal.sh on hardware before release."
    # SwiftPM copies the shader source as a resource, so a successful Swift
    # build alone says nothing about the shader's syntax or target support.
    if ! xcrun --sdk macosx metal -v >/dev/null 2>&1; then
        xcodebuild -downloadComponent MetalToolchain
    fi
    shader=Sources/WakeUI/Shaders/Wake.metal
    xcrun --sdk macosx metal -target air64-apple-macos14.0 \
        -c "$shader" -o "$RUNNER_TEMP/Wake-macOS.air"
    xcrun --sdk macosx metal -target air64-apple-ios17.0 \
        -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" \
        -c "$shader" -o "$RUNNER_TEMP/Wake-iOS.air"
fi

swift test -c release
