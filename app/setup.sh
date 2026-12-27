#!/bin/sh
# Gets what the build needs and never fetches by itself: the speech library, in the exact version the app uses. Once is enough.
# The tests don't need the models. The app that bundle.sh makes downloads them itself, or finds the ones an installed Soloflight already has.
set -e
cd "$(dirname "$0")"
out="${BUILD_DIR:-$HOME/.cache/soloflight/build/app}"
speech="${FLUIDAUDIO:-$HOME/.cache/soloflight/src/fluidaudio-0.18.8}"

for name in llama ggml; do
    if ! pkg-config --exists "$name" 2> /dev/null; then echo "Please run this first: brew install llama.cpp libomp pkgconf"; exit 1; fi
done
if [ ! -f "$speech/Package.swift" ]; then
    # Version 0.18.8, by its exact commit. It only gets its final name once all of it is there.
    mkdir -p "$speech.part"
    curl -fsSL -o "$speech.tar.gz" https://codeload.github.com/FluidInference/FluidAudio/tar.gz/7e73ea3099706a21cf06e478c4440d1e9cdd0830
    tar xzf "$speech.tar.gz" --strip-components 1 -C "$speech.part"
    rm "$speech.tar.gz"
    mv "$speech.part" "$speech"
fi
# Swift insists on having a ready-made part of the library too, although the app leaves it out. After this, nothing here needs the internet any more.
swift package --scratch-path "$out" resolve
echo "Ready. ./build.sh builds the app, and ./build.sh test runs the tests."
