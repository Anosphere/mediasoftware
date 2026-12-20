#!/bin/sh
# Makes LiveKit's API key on media1: a name and a secret, in the file
# /etc/livekit/keys.yaml, which the user livekit alone can read. The
# masterpod has the same two values in its settings file: with the secret
# it signs its requests to LiveKit and every access token, and LiveKit
# takes nothing that is not signed with it. Whoever has the secret can join
# any call, see who is in each call and end a call. Run as root:
#
#   sh scripts/make-key.sh        at the set-up, once
#   sh scripts/make-key.sh new    a new key in the place of the old one
#
# It prints the key's name and never the secret. When the file is there
# and the word new is not given, it changes nothing. After new, LiveKit
# takes the new key at its next restart, and the masterpod's three servers
# need the new values before any call can start again.
set -eu
umask 077

FILE=/etc/livekit/keys.yaml

[ "$(id -u)" = 0 ] || { echo "STOP: this script must run as root."; exit 1; }
id livekit > /dev/null 2>&1 || { echo "STOP: there is no user livekit yet: scripts/install-system-files.sh makes it."; exit 1; }
[ -d "$(dirname "$FILE")" ] || { echo "STOP: there is no folder $(dirname "$FILE") yet: scripts/install-system-files.sh makes it."; exit 1; }

if [ -s "$FILE" ] && [ "${1:-}" != new ]; then
  echo "The key is there already: its name is $(cut -d: -f1 "$FILE"). Nothing was changed."
  exit 0
fi

# The name: API and 12 letters and digits. The secret: 64 letters and digits.
NAME="API$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')"
SECRET="$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')"
if [ "${#NAME}" != 15 ] || [ "${#SECRET}" != 64 ]; then
  echo "STOP: the key could not be made. Nothing was changed."
  exit 1
fi

printf '%s: %s\n' "$NAME" "$SECRET" > "$FILE.new"
chown livekit:livekit "$FILE.new"
chmod 600 "$FILE.new"
mv "$FILE.new" "$FILE"
unset SECRET
echo "The key is made. Its name is $NAME. Its secret is in $FILE and was not shown."
