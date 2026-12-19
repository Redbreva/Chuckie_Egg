#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
BUILD_DIR="${CHUCKIE_BUILD_DIR:-$HOME/Developer/Builds/ChuckieEgg}"
mkdir -p "$BUILD_DIR"
swift test --scratch-path "$BUILD_DIR/.build"
