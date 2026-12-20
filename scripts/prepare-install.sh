#!/bin/sh
# Makes the two files that Hetzner's installer needs for media1, in /tmp of
# Hetzner's rescue system. It writes nothing to a disk of the machine: the
# install itself is a line of its own (README, "The media server").
#
#   sh /tmp/prepare-install.sh
#
# It is fetched and run on the rescue system, before the install. What it
# does: it fetches deploy/install/setup.conf of this repository from
# GitHub; puts in the name of the newest Ubuntu image that the rescue
# system carries, 26.04 when it is there and 24.04 when not; takes the
# line of /boot/efi out on a machine that does not start by EFI; and makes
# /tmp/authorized_keys from the key that the rescue system was switched on
# with, which is the key that may log in as root after the install. Then
# it shows what the installer will be told. The installer's settings file
# gets its name, /tmp/setup.conf, only at the end: after a STOP it is not
# there, and the line of the install finds nothing to install from.
set -eu

CONF=/tmp/setup.conf
KEYS=/tmp/authorized_keys
SOURCE=https://raw.githubusercontent.com/Anosphere/mediasoftware/main/deploy/install/setup.conf

stop() { echo "STOP: $1 Nothing is installed, and no disk was touched."; exit 1; }

[ "$(hostname)" = rescue ] || stop "this is not Hetzner's rescue system: the machine calls itself $(hostname)."
[ -e /dev/nvme0n1 ] && [ -e /dev/nvme1n1 ] || stop "the machine has not the two disks /dev/nvme0n1 and /dev/nvme1n1."

rm -f "$CONF" "$CONF.part" "$KEYS"
curl -fsSL -o "$CONF.part" "$SOURCE" || stop "the settings file could not be fetched from GitHub."

image=""
for want in 2604 2404; do
  image="$(ls -1 /root/images/ | grep -E "^Ubuntu-${want}-[a-z]+-amd64-base\.tar\.[a-z0-9]+\$" | head -n 1)"
  [ -n "$image" ] && break
done
[ -n "$image" ] && [ -s "/root/images/$image" ] || stop "the rescue system carries no Ubuntu 26.04 or 24.04 image under the usual name: ls /root/images/ shows what there is."
sed -i "s|@IMAGE_FILE@|$image|" "$CONF.part"

if [ ! -d /sys/firmware/efi ]; then
  sed -i '/^PART \/boot\/efi /d' "$CONF.part"
fi

[ -s /root/.ssh/authorized_keys ] || stop "the rescue system was switched on with no key: switch it on again in Hetzner's Robot with the key picked."
grep -E '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-[a-z0-9-]+) ' /root/.ssh/authorized_keys > "$KEYS" || stop "the rescue system's key file holds no key."
chmod 600 "$KEYS"

if grep -q '@' "$CONF.part"; then stop "a mark of the settings file was not filled in."; fi
mv "$CONF.part" "$CONF"

echo "What the installer will be told:"
grep -E '^(HOSTNAME|DRIVE1|DRIVE2|SWRAIDLEVEL|PART|IMAGE|SSHKEYS_URL) ' "$CONF"
echo "The key that may log in as root after the install:"
ssh-keygen -l -f "$KEYS"
if [ -d /sys/firmware/efi ]; then echo "The machine starts by EFI."; else echo "The machine does not start by EFI: the line of /boot/efi is taken out."; fi
echo "READY. Nothing was written to a disk."
