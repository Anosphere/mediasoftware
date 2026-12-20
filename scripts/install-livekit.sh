#!/bin/sh
# Puts LiveKit's program on media1: fetches the release that is named below
# from LiveKit's page on GitHub, holds the file against its SHA-256, and
# installs the one program in it as /usr/local/bin/livekit-server. Run as
# root; scripts/install-system-files.sh runs it.
#
#   sh scripts/install-livekit.sh
#
# When the program of that version is there already, it does nothing. A
# newer LiveKit is a commit that changes the two lines VERSION and SHA256
# together: the SHA-256 stands beside the file on the release's page. The
# fetched file stays in /tmp/livekit-install, which the system empties by
# itself.
set -eu

VERSION=1.14.1
SHA256=29343c0fec9fd0ef87e68fd339eb7aae4b8c9c22217db7b5695bb0290f91eb54
PROGRAM=/usr/local/bin/livekit-server
TMP=/tmp/livekit-install

FILE="livekit_${VERSION}_linux_amd64.tar.gz"
URL="https://github.com/livekit/livekit/releases/download/v${VERSION}/${FILE}"

[ "$(id -u)" = 0 ] || { echo "STOP: this script must run as root."; exit 1; }

if [ -x "$PROGRAM" ] && [ "$("$PROGRAM" --version 2>/dev/null)" = "livekit-server version ${VERSION}" ]; then
  echo "LiveKit ${VERSION} is installed already."
  exit 0
fi

mkdir -p "$TMP"
chmod 700 "$TMP"
curl -fsSL -o "$TMP/$FILE" "$URL" || { echo "STOP: the file could not be fetched: $URL"; exit 1; }
if ! echo "$SHA256  $TMP/$FILE" | sha256sum -c - > /dev/null 2>&1; then
  echo "STOP: the fetched file is not the one that was tried: its SHA-256 is $(sha256sum "$TMP/$FILE" | cut -d' ' -f1). Nothing was installed."
  exit 1
fi
tar -xzf "$TMP/$FILE" -C "$TMP"
[ -f "$TMP/livekit-server" ] || { echo "STOP: the fetched file holds no livekit-server. Nothing was installed."; exit 1; }
install -m 755 -o root -g root "$TMP/livekit-server" "$PROGRAM"
echo "Installed: $("$PROGRAM" --version)"
