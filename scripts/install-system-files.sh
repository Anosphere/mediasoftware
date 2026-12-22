#!/bin/sh
# Puts the files of deploy/ in place on media1 and starts or reloads what
# reads them: the user livekit, LiveKit's program, its settings file with
# the machine's own two addresses, how long the system's log is kept,
# nginx's settings, and LiveKit's unit. Run as root from the repository's
# folder, at the set-up and again after every pull:
#
#   sh scripts/install-system-files.sh
#
# Every step is safe to repeat. nginx gets its whole settings file only
# once the certificate is at /etc/media/tls; until then it gets the file
# for port 80 alone. So the script runs twice at the set-up, before and
# after the certificate (README, "The media server").
#
# It starts LiveKit when LiveKit is not running and its key is there. It
# never restarts a running LiveKit: a restart ends every call and every
# live stream that is running. Its last line says whether LiveKit's
# program, its settings, its unit or its key are newer than the LiveKit
# that runs, at every run until LiveKit was started again, and the operator
# restarts it (README, "Later, on the server").
set -eu

PROGRAM=/usr/local/bin/livekit-server
LIVEKIT_ETC=/etc/livekit
TLS=/etc/media/tls
ACME=/var/www/acme
NGINX_CONF=/etc/nginx/nginx.conf
STREAM_MODULE=/usr/lib/nginx/modules/ngx_stream_module.so
UNIT=/etc/systemd/system/livekit.service
JOURNALD=/etc/systemd/journald.conf.d/media.conf
STARTED=/run/livekit

[ "$(id -u)" = 0 ] || { echo "STOP: this script must run as root."; exit 1; }
[ -f deploy/livekit.yaml ] && [ -f deploy/nginx/nginx.conf ] || { echo "STOP: run it from the repository's folder."; exit 1; }

# True when the file at the second place is not the first file's text.
differs() { ! cmp -s "$1" "$2"; }

# 1. The user that LiveKit runs as, with no login and no home folder.
id livekit > /dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin livekit

# 2. LiveKit's program, at the version that scripts/install-livekit.sh
#    names. A program of that version is left as it is.
sh scripts/install-livekit.sh

# 3. The machine's two public addresses, as its network card has them.
#    LiveKit hands them to the phones, so each has to be the one address of
#    its kind.
v4="$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1)"
v6="$(ip -6 -o addr show scope global | grep -v -E ' (temporary|deprecated) ' | awk '{print $4}' | cut -d/ -f1)"
if [ "$(echo "$v4" | grep -c .)" != 1 ] || [ "$(echo "$v6" | grep -c .)" != 1 ]; then
  echo "STOP: this machine must have exactly one public IPv4 address and one public IPv6 address. It has:"
  echo "IPv4: $(echo $v4)"
  echo "IPv6: $(echo $v6)"
  echo "Nothing of LiveKit's settings or of nginx was changed."
  exit 1
fi

# 4. LiveKit's folder and its settings file. The folder and the file can be
#    read by the user livekit and by nobody else but root. A settings file
#    that is as it should be is left as it is, with its time.
mkdir -p "$LIVEKIT_ETC"
chown root:livekit "$LIVEKIT_ETC"
chmod 750 "$LIVEKIT_ETC"
sed -e "s|@IPV4@|$v4|" -e "s|@IPV6@|$v6|" deploy/livekit.yaml > "$LIVEKIT_ETC/livekit.yaml.new"
if grep -q '@IPV[46]@' "$LIVEKIT_ETC/livekit.yaml.new"; then
  echo "STOP: a mark of deploy/livekit.yaml was not filled in. Nothing of LiveKit's settings or of nginx was changed."
  exit 1
fi
chown root:livekit "$LIVEKIT_ETC/livekit.yaml.new"
chmod 640 "$LIVEKIT_ETC/livekit.yaml.new"
if [ ! -f "$LIVEKIT_ETC/livekit.yaml" ] || differs "$LIVEKIT_ETC/livekit.yaml.new" "$LIVEKIT_ETC/livekit.yaml"; then
  mv "$LIVEKIT_ETC/livekit.yaml.new" "$LIVEKIT_ETC/livekit.yaml"
else
  rm -f "$LIVEKIT_ETC/livekit.yaml.new"
fi

# 5. How long the system's log is kept.
mkdir -p "$(dirname "$JOURNALD")"
if [ ! -f "$JOURNALD" ] || differs deploy/journald-media.conf "$JOURNALD"; then
  install -m 644 -o root -g root deploy/journald-media.conf "$JOURNALD"
  systemctl restart systemd-journald
fi

# 6. The certificate's folder and the folder of the certificate's check.
#    The key's file is made empty and for root alone before any certificate
#    exists, so the key lands in a file that nobody else can read.
mkdir -p "$TLS" "$ACME"
chmod 755 "$TLS" "$ACME"
if [ ! -e "$TLS/key.pem" ]; then
  touch "$TLS/key.pem"
  chmod 600 "$TLS/key.pem"
fi

# 7. nginx: its whole settings file once both certificate files hold
#    something, the file for port 80 alone until then. The new file is
#    tested before it takes the old one's place.
if [ -s "$TLS/fullchain.pem" ] && [ -s "$TLS/key.pem" ]; then
  [ -f "$STREAM_MODULE" ] || { echo "STOP: nginx's stream part is not installed: apt-get install -y libnginx-mod-stream. nginx was not changed."; exit 1; }
  web=deploy/nginx/nginx.conf
  form="the whole file"
else
  web=deploy/nginx/nginx-before-the-certificate.conf
  form="port 80 alone, until the certificate is at $TLS"
fi
install -m 644 -o root -g root "$web" "$NGINX_CONF.new"
if ! nginx -t -q -c "$NGINX_CONF.new"; then
  echo "STOP: nginx does not take the new settings file, which is kept as $NGINX_CONF.new. nginx goes on with the old one."
  exit 1
fi
[ -e "$NGINX_CONF.before-media" ] || cp -p "$NGINX_CONF" "$NGINX_CONF.before-media"
mv "$NGINX_CONF.new" "$NGINX_CONF"
systemctl enable nginx > /dev/null 2>&1 || { echo "STOP: the system did not take nginx as a program to start with the machine (systemctl enable nginx)."; exit 1; }
if systemctl is-active --quiet nginx; then systemctl reload nginx; else systemctl start nginx; fi

# 8. LiveKit's unit.
if [ ! -f "$UNIT" ] || differs deploy/livekit.service "$UNIT"; then
  install -m 644 -o root -g root deploy/livekit.service "$UNIT"
  systemctl daemon-reload
fi
systemctl enable livekit > /dev/null 2>&1 || { echo "STOP: the system did not take LiveKit as a program to start with the machine (systemctl enable livekit)."; exit 1; }

# 9. LiveKit itself, and what happened.
echo "Installed: LiveKit's settings with the addresses $v4 and $v6; nginx ($form); the unit livekit.service; the system's log kept for seven days."
if [ ! -s "$LIVEKIT_ETC/keys.yaml" ]; then
  echo "LiveKit is not started: it has no key yet. Next: sh scripts/make-key.sh, then this script again."
elif systemctl is-active --quiet livekit; then
  # The system makes the folder $STARTED anew at every start of the unit
  # (RuntimeDirectory in deploy/livekit.service). A file of LiveKit's that
  # is newer than that folder was changed after the LiveKit that runs was
  # started, by this run or by an earlier one.
  if [ ! -d "$STARTED" ]; then
    echo "LiveKit is running. When it was started could not be read: the folder $STARTED is not there. So this script cannot say whether LiveKit runs with its newest files."
  else
    waiting=""
    if [ "$PROGRAM" -nt "$STARTED" ]; then waiting="its program"; fi
    if [ "$LIVEKIT_ETC/livekit.yaml" -nt "$STARTED" ]; then waiting="${waiting:+$waiting, }its settings"; fi
    if [ "$UNIT" -nt "$STARTED" ]; then waiting="${waiting:+$waiting, }its unit"; fi
    if [ "$LIVEKIT_ETC/keys.yaml" -nt "$STARTED" ]; then waiting="${waiting:+$waiting, }its key"; fi
    if [ -n "$waiting" ]; then
      echo "LiveKit is running and was NOT restarted. Newer than the LiveKit that runs: $waiting. LiveKit takes them at its next start. A restart ends every call and every live stream that is running: systemctl restart livekit"
    else
      echo "LiveKit is running, with its newest program, settings, unit and key."
    fi
  fi
else
  systemctl start livekit
  sleep 3
  echo "LiveKit was started: $(systemctl is-active livekit). Asked on this machine, it answers: $(curl -s -m 5 http://127.0.0.1:7880/ || echo nothing)"
fi
