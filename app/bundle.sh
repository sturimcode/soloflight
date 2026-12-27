#!/bin/sh
# Builds the app and puts everything it needs inside, so it runs on a Mac with nothing else installed.
# ./bundle.sh [FOLDER]    FOLDER is where the finished app goes
# It is signed with SIGN="name of a key", or with the key that key.sh has made. Without one, macOS asks for its permissions again after every build.
set -e
cd "$(dirname "$0")"
out="${BUILD_DIR:-$HOME/.cache/soloflight/build/app}"
app="${1:-$out}/Soloflight.app"
llama="$(pkg-config --variable=prefix llama)"
ggml="$(pkg-config --variable=prefix ggml)"
omp="$(brew --prefix libomp)"
speech="${FLUIDAUDIO:-$HOME/.cache/soloflight/src/fluidaudio-0.18.8}"

./build.sh build -c release --product Soloflight
./build.sh build -c release --product Fetch
./build.sh build -c release --product check

rm -rf "$app"
inside="$app/Contents/Frameworks" fetch="$app/Contents/XPCServices/Fetch.xpc/Contents"
mkdir -p "$app/Contents/MacOS" "$inside" "$app/Contents/Resources/Licenses" "$fetch/MacOS"
cp "$out/release/Soloflight" "$app/Contents/MacOS/"
cp Bundle/Info.plist "$app/Contents/"
# The program that gets the models. The app looks for it under its own name with .fetch at the end, so the name and the versions are only written down in Info.plist.
# People can see it in Activity Monitor while it works, so it says there what it is and whose.
cp "$out/release/Fetch" "$fetch/MacOS/Soloflight Downloader"
cp Bundle/Fetch.plist "$fetch/Info.plist"
plutil -replace CFBundleIdentifier -string "$(plutil -extract CFBundleIdentifier raw Bundle/Info.plist).fetch" "$fetch/Info.plist"
for key in CFBundleShortVersionString CFBundleVersion LSMinimumSystemVersion; do plutil -replace "$key" -string "$(plutil -extract "$key" raw Bundle/Info.plist)" "$fetch/Info.plist"; done
cp Bundle/Credits.md "$app/Contents/Resources/"
cp ../LICENSE "$app/Contents/Resources/Licenses/Soloflight.txt"
cp "$llama/LICENSE" "$app/Contents/Resources/Licenses/llama.cpp.txt"
cp "$ggml/LICENSE" "$app/Contents/Resources/Licenses/ggml.txt"
cp "$omp/LICENSE.TXT" "$app/Contents/Resources/Licenses/LLVM OpenMP.txt"
# Its folder ThirdPartyLicenses is about speaking and telling voices apart. Package.swift leaves both out, so nothing of that is in the app.
cp "$speech/LICENSE" "$app/Contents/Resources/Licenses/FluidAudio.txt"
cp -L "$llama/lib/libllama.1.dylib" "$ggml/lib/libggml.1.dylib" "$ggml/lib/libggml-base.1.dylib" "$omp/lib/libomp.dylib" "$ggml"/libexec/*.so "$inside/"
chmod -R u+w "$app"

"$out/release/check" icon "$out/AppIcon.iconset"
# The color of switches, buttons and the text cursor in the app's windows, unless the person has chosen their own in System Settings.
xcrun actool Bundle/Assets.xcassets --compile "$app/Contents/Resources" --platform macosx --minimum-deployment-target 26.0 --accent-color AccentColor --output-partial-info-plist "$out/assets.plist" --errors > /dev/null

iconutil -c icns -o "$app/Contents/Resources/AppIcon.icns" "$out/AppIcon.iconset"

# Everything looks for its libraries next to itself instead of in Homebrew.
for file in "$app/Contents/MacOS/Soloflight" "$fetch/MacOS"/* "$inside"/*; do
    strip -S -x "$file" 2>/dev/null
    case "$file" in *.dylib) install_name_tool -id "@rpath/$(basename "$file")" "$file" 2>/dev/null ;; esac
    otool -L "$file" | awk 'NR > 1 { print $1 }' | grep -E '^(/opt/homebrew|/usr/local|@rpath)/.*lib(llama|ggml|omp)' | while read -r lib; do
        install_name_tool -change "$lib" "@executable_path/../Frameworks/$(basename "$lib")" "$file" 2>/dev/null
    done
done
sign="${SIGN:--}" keychain="${XDG_CONFIG_HOME:-$HOME/.config}/soloflight/signing.keychain-db"
if [ -z "$SIGN" ] && [ -f "$keychain" ]; then
    # codesign only looks into keychains that are on the list, so this one is on it for as long as signing takes.
    list="$(security list-keychains -d user)"
    trap 'eval security list-keychains -d user -s $list; security lock-keychain "$keychain"' EXIT
    security unlock-keychain -p "$(cat "${keychain%.keychain-db}.password")" "$keychain"
    eval security list-keychains -d user -s $list '"$keychain"'
    sign="$(security find-identity -p codesigning "$keychain" | awk '/"/ { print $2; exit }')"
fi
# The hardened runtime keeps other programs from putting their code into this one while it runs or starts, and from using its permissions that way.
# Only the libraries in Frameworks aren't compared with who made the app, because that takes a key from Apple. See Soloflight.entitlements.
for file in "$inside"/* "${fetch%/Contents}"; do codesign --force --options runtime --sign "$sign" "$file" 2>/dev/null; done
codesign --force --options runtime --entitlements Bundle/Soloflight.entitlements --sign "$sign" "$app"

# Nothing may point outside the app or carry the name of whoever built it.
if otool -L "$app/Contents/MacOS/Soloflight" "$fetch/MacOS"/* "$inside"/* | grep -E '^\s+(/opt|/usr/local|/Users)'; then echo "a library is still loaded from outside the app"; exit 1; fi
if grep -rlaF "$HOME" "$app"; then echo "the files above contain the home folder of this Mac"; exit 1; fi
codesign --verify --deep --strict "$app"
du -sh "$app" | cut -f1
echo "$app"
