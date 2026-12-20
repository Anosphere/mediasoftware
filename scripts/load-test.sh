#!/bin/sh
# The load test of the media server. It is run on a server that is rented
# for the test and never on media1 itself: LiveKit's own tool, lk, connects
# simulated people to media1 over the internet, as phones do, and says what
# reached them.
#
#   sh load-test.sh <how long> [<people in a call> [<viewers> [calls|lives]]]
#
#   sh load-test.sh 5m       three calls of 20 people and three rooms of one
#                            sender with 75 viewers, for five minutes
#   sh load-test.sh 5m 50    the same with three calls of 50 people
#   sh load-test.sh 5m 20 75 calls    the three calls alone, and with the
#                            word lives the three other rooms alone: for a
#                            test from two rented servers at the same time
#
# A simulated person in a call is two of the tool's: one that sends a
# picture and sound, and one that takes in the others', nine pictures at a
# time. A room of one sender and many viewers stands for a live, which the
# media server is to carry beside the calls one day. The tool sends its own
# pictures, at 1,280 by 720, which is more than a wallet sends.
#
# Before it runs, the media server's key lies in /root/media-key.yaml on
# this server, for root alone (README, "The load test"). The script fetches
# lk at the version named below and holds it against its SHA-256, makes the
# rooms at LiveKit, runs their tests at the same moment, prints what
# reached each test's people, and deletes the rooms. It prints no secret.
# Ctrl-C stops it early: the simulated people are ended and the rooms
# deleted.
#
# The media server gets a new key right after the test, so the key that
# this server saw opens nothing afterwards.
set -eu

LK_VERSION=3.0.2
LK_SHA256=dd942cea1be7a9bd7731cb571da8b0b803100885428b1828c172181d4183f76f
LK=/usr/local/bin/lk
KEY=/root/media-key.yaml
URL=https://media.anocloud.com
OUT=/root/load-test

LONG="${1:-}"
PEOPLE="${2:-20}"
VIEWERS="${3:-75}"
WHICH="${4:-all}"

stop() { echo "STOP: $1"; exit 1; }
number() { case "$1" in ''|*[!0-9]*) return 1 ;; *) [ "$1" -ge 1 ] && [ "$1" -le 500 ] ;; esac; }

case "$LONG" in
  [1-9]s|[1-9][0-9]s|[1-9]m|[1-9][0-9]m) ;;
  *) stop "say how long the test runs, as seconds or minutes: sh load-test.sh 5m" ;;
esac
number "$PEOPLE" || stop "the people in a call are a number from 1 to 500."
number "$VIEWERS" || stop "the viewers are a number from 1 to 500."
case "$WHICH" in
  all) rooms="call-1 call-2 call-3 live-1 live-2 live-3" ;;
  calls) rooms="call-1 call-2 call-3" ;;
  lives) rooms="live-1 live-2 live-3" ;;
  *) stop "the fourth word is calls or lives, or it is left out." ;;
esac
[ "$(id -u)" = 0 ] || stop "this script must run as root."
[ -s "$KEY" ] || stop "the media server's key is not in $KEY (README, \"The load test\")."

line="$(head -n 1 "$KEY")"
case "$line" in
  ?*": "?*) ;;
  *) stop "the first line of $KEY is not a name, a colon, a blank and a secret." ;;
esac
LIVEKIT_API_KEY="${line%%:*}"
LIVEKIT_API_SECRET="${line#*: }"
LIVEKIT_URL="$URL"
LIVEKIT_LEGACY_AUTH=1
LK_NO_SKILLS_PROMPT=1
export LIVEKIT_API_KEY LIVEKIT_API_SECRET LIVEKIT_URL LIVEKIT_LEGACY_AUTH LK_NO_SKILLS_PROMPT
unset line

# LiveKit's tool, at the version that was tried.
if [ ! -x "$LK" ] || [ "$("$LK" --version 2>/dev/null)" != "lk version ${LK_VERSION}" ]; then
  file="lk_${LK_VERSION}_linux_amd64.tar.gz"
  tmp=/tmp/lk-install
  mkdir -p "$tmp"
  chmod 700 "$tmp"
  curl -fsSL -o "$tmp/$file" "https://github.com/livekit/livekit-cli/releases/download/v${LK_VERSION}/$file" || stop "LiveKit's tool could not be fetched from GitHub."
  if ! echo "$LK_SHA256  $tmp/$file" | sha256sum -c - > /dev/null 2>&1; then
    stop "the fetched file is not the one that was tried: its SHA-256 is $(sha256sum "$tmp/$file" | cut -d' ' -f1). Nothing was run."
  fi
  tar -xzf "$tmp/$file" -C "$tmp" lk
  install -m 755 -o root -g root "$tmp/lk" "$LK"
  echo "Installed: $("$LK" --version)"
fi

mkdir -p "$OUT"
pids=""
# The tool's processes run in the background, where a shell keeps Ctrl-C
# from them: they are ended here, before their rooms are deleted.
tidy() {
  for pid in $pids; do kill "$pid" 2> /dev/null || true; done
  for room in $rooms; do "$LK" room delete "loadtest-$room" > /dev/null 2>&1 || true; done
}
trap tidy EXIT
# Ctrl-C, or the end of the session. The shell runs the line above only for
# a script that ends by itself, so a signal is turned into such an end.
trap 'echo; echo "STOPPED before its end. The simulated people are ended and the rooms are deleted."; exit 130' INT TERM HUP

# LiveKit makes no room by itself, so each is made first. A room that is
# there from a run before is taken away first.
tidy
for room in $rooms; do
  "$LK" room create --empty-timeout 300 "loadtest-$room" > "$OUT/$room.txt" 2>&1 || stop "LiveKit did not make a room at $URL: $(tail -n 1 "$OUT/$room.txt")"
done
case "$WHICH" in
  all) echo "Six rooms are made at $URL: three calls of $PEOPLE people, and three rooms of one sender with $VIEWERS viewers." ;;
  calls) echo "Three rooms are made at $URL: three calls of $PEOPLE people." ;;
  lives) echo "Three rooms are made at $URL: three rooms of one sender with $VIEWERS viewers." ;;
esac
echo "The simulated people join now, five a second in each room. Once all are in, the test runs for $LONG."
echo "While it runs, look at the media server, in a window that is logged in to media1:"
echo "    python3 /opt/media/mediasoftware/scripts/calls.py load"

for room in $rooms; do
  case "$room" in
    call-*) "$LK" perf load-test --room "loadtest-$room" --video-publishers "$PEOPLE" --audio-publishers "$PEOPLE" --subscribers "$PEOPLE" --layout 3x3 --duration "$LONG" > "$OUT/$room.txt" 2>&1 & pids="$pids $!" ;;
    live-*) "$LK" perf load-test --room "loadtest-$room" --video-publishers 1 --audio-publishers 1 --subscribers "$VIEWERS" --duration "$LONG" > "$OUT/$room.txt" 2>&1 & pids="$pids $!" ;;
  esac
done
wait

echo
echo "What reached the people who take in picture and sound, for each room: how many of the pictures and sounds that"
echo "they asked for arrived (Tracks), the megabits a second that reached them, in all and for each of them (Bitrate),"
echo "the packets that were lost on the way, and how many of them had an error."
echo "          | Tester | Tracks | Bitrate | Total Pkt. Loss | Error |"
bad=0
for room in $rooms; do
  total="$(grep 'Total' "$OUT/$room.txt" | tail -n 1)"
  if [ -n "$total" ]; then
    echo "$room:   $total"
  else
    bad=$((bad + 1))
    echo "$room:   NO RESULT. The tool's last line: $(tail -n 1 "$OUT/$room.txt")"
  fi
done
echo
echo "Everything that the tool printed is in $OUT, a file for each room."
[ "$bad" = 0 ] || stop "$bad of the tests gave no result."
echo "THE TEST HAS ENDED. Its rooms are deleted."
