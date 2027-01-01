#!/bin/bash
# Creates the keys that releases are signed with and saves them in the secrets of
# the repository. Needed once. Needs the GitHub CLI.
#
#   scripts/create-signing-keys.sh [owner/repository]
#
# The keys stay in ~/KorobkaSigning. Keep a copy of that folder: installed apps
# accept updates only from them.
set -euo pipefail

repo="${1:-romabmstu/korobka}"
folder="${KOROBKA_SIGNING_DIR:-$HOME/KorobkaSigning}"
cd "$(dirname "$0")/.."
umask 077
mkdir -p "$folder"
work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT

if [[ ! -s "$folder/update-key.txt" ]]; then
  ssh-keygen -q -t ed25519 -N "" -C korobka -f "$work/key"
  # An OpenSSH private key holds the 32-byte seed followed by the public key.
  perl -MMIME::Base64 -0777 -e '
    my ($private, $public) = map { open my $file, "<", $_ or die; <$file> } @ARGV;
    $public = substr decode_base64((split " ", $public)[1]), -32;
    $private =~ s/-----.*?-----//g;
    decode_base64($private) =~ /\0\0\0\x40(.{32})\Q$public\E/s or die "unexpected key format\n";
    print encode_base64($1, ""), "\n", encode_base64($public, ""), "\n";
  ' "$work/key" "$work/key.pub" > "$work/pair"
  sed -n 2p "$work/pair" > "$folder/update-key-public.txt"
  sed -n 1p "$work/pair" > "$folder/update-key.txt"
fi

if [[ ! -s "$folder/certificate.p12" ]]; then
  cat > "$work/certificate.conf" <<'CONF'
[req]
distinguished_name = name
x509_extensions = extensions
prompt = no
[name]
CN = Korobka Code Signing
[extensions]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONF
  # The system's own openssl: the Keychain cannot read files from newer ones.
  openssl=/usr/bin/openssl
  $openssl rand -hex 24 > "$folder/certificate-password.txt"
  $openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$work/certificate.conf" \
    -keyout "$work/private.pem" -out "$work/certificate.pem" 2>/dev/null
  $openssl pkcs12 -export -name "Korobka Code Signing" -inkey "$work/private.pem" -in "$work/certificate.pem" \
    -passout "file:$folder/certificate-password.txt" -out "$work/certificate.p12"
  mv "$work/certificate.p12" "$folder/certificate.p12"
fi

tr -d '\n' < "$folder/update-key.txt" | gh secret set UPDATE_KEY -R "$repo"
base64 < "$folder/certificate.p12" | tr -d '\n' | gh secret set SIGNING_P12 -R "$repo"
tr -d '\n' < "$folder/certificate-password.txt" | gh secret set SIGNING_PASSWORD -R "$repo"

PUBLIC_KEY="$(cat "$folder/update-key-public.txt")" perl -0pi -e \
  's#(<key>UpdatePublicKey</key>\s*<string>)[^<]*#$1$ENV{PUBLIC_KEY}#' App/Info.plist
