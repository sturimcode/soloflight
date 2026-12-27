#!/bin/sh
# Makes a signing key for this Mac alone. macOS remembers the permissions for the microphone and for pressing buttons by who signed the app. Without a key
# that is somebody new after every build, and both have to be switched on again. The key is worth nothing on other Macs, so an app to share needs another one.
#
# It lives in a keychain of its own, with a password of its own next to it that only you can read. bundle.sh finds it there, opens it for the few seconds it
# takes to sign, and locks it again. Your login keychain isn't touched.
#
# ./key.sh           makes the key, if there is none yet
# ./key.sh remove    deletes it again
set -e
folder="${XDG_CONFIG_HOME:-$HOME/.config}/soloflight"
keychain="$folder/signing.keychain-db" secret="$folder/signing.password" name="Soloflight on this Mac"

if [ "$1" = remove ]; then
    [ -f "$keychain" ] && security delete-keychain "$keychain"
    rm -f "$secret"
    echo "The key is gone. After the next build, macOS will ask for both permissions again."
    exit
fi
if [ -f "$keychain" ]; then echo "There is a key already: $keychain"; exit; fi

umask 077
mkdir -p "$folder"
work="$(mktemp -d)"
# Half a key is worse than none.
trap 'rm -rf "$work"; [ -f "$work.done" ] && rm "$work.done" || { security delete-keychain "$keychain" 2> /dev/null; rm -f "$secret"; }' EXIT
cat > "$work/request" << END
[req]
distinguished_name = who
x509_extensions = use
prompt = no
[who]
CN = $name
[use]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
END
/usr/bin/openssl rand -hex 32 > "$secret"
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$work/request" -keyout "$work/key" -out "$work/certificate" 2> /dev/null
/usr/bin/openssl pkcs12 -export -name "$name" -inkey "$work/key" -in "$work/certificate" -out "$work/both.p12" -passout "file:$secret"

password="$(cat "$secret")"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 300 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$work/both.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign > /dev/null
# Without this, macOS would ask for the password of the keychain at every build.
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" > /dev/null
security lock-keychain "$keychain"
touch "$work.done"
echo "The key is ready: $keychain"
