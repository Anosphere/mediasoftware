# mediasoftware

The media server of the wallet's video calls and of the live streams of
the sites: the files that put LiveKit on a server of its own, `media1`,
and the lines that set that server up.

A video call is one session of video chat in a chat of the wallet: from
the moment a member of the chat starts it until the last person has left
it. LiveKit is the open-source program that passes picture and sound on
between the people in a call. Each phone or computer sends its picture
and sound to LiveKit, and LiveKit passes them on to the other people in
the call as they arrive, without changing them. It writes neither of
them to a disk. Nothing in this repository is a program of ours that
runs all the time: it holds LiveKit's settings, the settings of the web
server in front of it, and six scripts.

A live stream is one session in which the owner of a site sends the
picture of their camera and the sound of their microphone to members who
only watch, from the moment the owner starts it until it ends. To LiveKit
a live stream is what a call is, a room: one person in it sends, and
everybody else only receives. LiveKit writes nothing of a live stream to
a disk either.

Who talks to it:

- **A wallet,** during a call. The masterpod decides who may join a call
  and hands that person's wallet an access token, a short signed text
  that names the call by the call's id and the person by their anoPod's
  id. The wallet connects to this server with it, and picture and sound
  travel between the person's phone or computer and this server. They
  pass neither the wallet's servers nor the masterpod. A call of two
  people goes through this server too, so the two devices never learn
  each other's IP address. In a live stream the streamer's token names
  the streamer by the id of the site's anoPod, and a viewer's token names
  the viewer by a made-up id that the masterpod made for that member in
  that one live stream.
- **The masterpod,** which creates each call here when it starts and asks
  which calls are still there: when a member joins one, and every 15
  seconds while a call is running. It creates each live stream here in
  the same way, asks every 15 seconds whether the live stream is still
  there and whether its streamer is in it, and has LiveKit close it when
  it ends. LiveKit never sends a request to the masterpod.

What LiveKit can see, and what it cannot. It sees a call's id, the
anoPod ids of the people in it, the IP address of each phone or
computer, who has the microphone or the camera on, who is speaking, and
the bytes that it passes on. It never learns which chat a call belongs
to. And it cannot see or hear a call: each wallet encrypts every piece
of picture and sound before it sends it, with a key that it derives from
the chat's own key, which only the wallets of the chat's members have.

Of a live stream it sees the live stream's id, the id of the site's
anoPod, a made-up id for each viewer and the IP address of each device,
and it never learns which anoPods watch. The live stream of a personal
site is encrypted as a call is, with a key that the wallets derive from a
secret of that site, so LiveKit cannot see or hear it. The live stream of
a business's site is not encrypted in that way, because every member may
watch it: LiveKit has its picture and sound as they are while it passes
them on.

Why it stands alone. It is the one machine of ours on which a program
takes packets from members' phones over UDP, the internet's way of
sending single packets with no connection, by which live picture and
sound travel. So it is on no private network of ours, and it holds no
key and no password for any other machine. What it holds can all be
made again: LiveKit's settings, its key, its certificate, and a log of
seven days.

Its one secret is LiveKit's API key: a name and a secret, in the file
`/etc/livekit/keys.yaml` on the machine. The masterpod has the same two
values in its settings file. With the secret the masterpod signs its
requests to LiveKit and every access token, and LiveKit takes nothing
that is not signed with it. Whoever has the secret can join any call,
see who is in each call and end a call. They still see and hear nothing
of a call, unless they were once a member of that chat. With the secret
they can also watch any business's live stream, which every member can,
send a picture of their own into one under the site's id, and end any
live stream. Of a personal site's live stream they see and hear nothing,
unless they hold that site's secret.

## What is in it

```
deploy/
  livekit.yaml          LiveKit's settings, with two marks for the machine's own addresses; no secret
  livekit.service       how the system starts LiveKit and keeps it running
  journald-media.conf   how long the system's log is kept: seven days
  nginx/
    nginx.conf                         the web server's whole settings: port 443 for the two names, port 80 for the certificate's check
    nginx-before-the-certificate.conf  the same machine before it has its certificate: port 80 alone
  install/
    setup.conf          what Hetzner's installer puts on the machine's two disks
scripts/
  prepare-install.sh       on Hetzner's rescue system: makes the installer's two files ready
  install-system-files.sh  puts the files of deploy/ in place and starts or reloads what reads them
  install-livekit.sh       fetches LiveKit's program at the version it names and holds it against its SHA-256
  make-key.sh              makes LiveKit's API key on the machine; shows its name, never its secret
  calls.py                 the operator's look at the calls and the live streams, the end of one, and what the machine carries
  load-test.sh             the load test, run on a rented server: simulated people in three calls and in three rooms of one sender with viewers
```

What a file is for, and why each of its lines is there, is in the
comment at its top.

## The settings

`deploy/livekit.yaml` is LiveKit's whole settings file. What it sets:

| Setting | Value | What it does |
| --- | --- | --- |
| `port`, `bind_addresses` | 7880 on 127.0.0.1 | Where LiveKit takes the wallets' connections and the masterpod's requests: on this machine alone, behind the web server. |
| `rtc.port_range_start`, `rtc.port_range_end` | 50000 to 60000 | The UDP ports for picture and sound. |
| `rtc.tcp_port` | 7881 | Picture and sound over TCP, for a network that lets no UDP out. |
| `rtc.use_external_ip`, `rtc.node_ip` | off; the machine's own IPv4 and IPv6 address | The two addresses that LiveKit hands the phones. The install script fills them in from the machine's network card, so LiveKit asks no outside server for them. |
| `turn.udp_port` | 3478 | The relay over UDP. It takes a phone's picture and sound and hands them to LiveKit when the phone cannot reach LiveKit directly. Here a phone also learns its own public address, so no phone asks any other server for it. |
| `turn.domain`, `turn.tls_port`, `turn.external_tls` | `media-relay.anocloud.com`, 5349 | The relay over port 443, for a network that lets out nothing but ordinary HTTPS. The web server ends the encryption under the relay's own name and hands the connection on to port 5349. |
| `room.auto_create` | off | LiveKit never makes a call or a live stream by itself: the masterpod creates each one. An access token for one that has ended opens nothing. |
| `logging.level` | `warn` | Only refusals and faults are written. At the level `info` LiveKit writes a line for each person who joins a call, with the IP address of their phone beside the call's id and the anoPod's id. |

LiveKit closes a call 20 seconds after the last person has left it, and
an empty call that nobody joins after the 60 seconds that the masterpod
names when it creates the call. How many people a call takes is the
masterpod's setting `CALL_MAX_PEOPLE`, which it hands LiveKit with each
call. For a live stream the masterpod names 300 seconds for both waits
when it creates it, so that LiveKit keeps a live stream for the two
minutes in which the masterpod waits for a streamer who dropped out. How
many people a live stream takes at LiveKit is the masterpod's setting
`LIVE_MAX_VIEWERS` and 50 more.

## The media server

`media1` is a server at Hetzner, a whole machine and not a cloud server:
a Ryzen 5 3600 with 6 cores, each of which runs two threads, 64 GB of
memory and two NVMe disks of 512 GB, which mirror each other. Its
connection carries 1 gigabit a second. It runs Ubuntu, LiveKit, and
nginx as the web server in front of LiveKit, and nothing else. On the
server:

- This repository is cloned at `/opt/media/mediasoftware`, as root. No
  program runs from it: the install script copies what the machine needs.
- LiveKit's program is `/usr/local/bin/livekit-server`, version 1.14.1,
  fetched from LiveKit's page on GitHub and held against its SHA-256. It
  runs as the user `livekit`, who cannot log in, by the unit
  `deploy/livekit.service`.
- LiveKit's settings are `/etc/livekit/livekit.yaml`, written from
  `deploy/livekit.yaml`. Its key is `/etc/livekit/keys.yaml`, which is in
  no repository. Both can be read by the user `livekit` and by root.
- nginx's settings are `deploy/nginx/nginx.conf`, as the machine's whole
  `/etc/nginx/nginx.conf`. Port 443 takes two names.
  `media.anocloud.com` is the name that the wallets connect to and that
  the masterpod sends its requests to: the encryption ends at nginx, and
  the request goes on to LiveKit on 127.0.0.1:7880.
  `media-relay.anocloud.com` is the relay's name: the encryption ends at
  nginx too, and the connection goes on to the relay on 127.0.0.1:5349.
  Any other name gets no certificate and no answer. Port 80 answers the
  certificate's check and nothing else.
- nginx keeps no record of connections. It has no access log, because
  the address of a wallet's connection holds its access token. Its error
  log takes the gravest faults alone (the level `crit`): at its usual
  level nginx writes a line for every request that LiveKit did not take,
  with the request's whole address. The line of a grave fault can still
  hold the address of a request that was open at that moment.
- One certificate holds both names. It comes from Let's Encrypt over
  port 80, with acme.sh on the server itself, so no deSEC token is on
  the server. A daily job renews it and reloads nginx.
- LiveKit's lines go into the system's log, the journal, which is kept
  for seven days at the most, and into no other file: on this machine
  the journal hands nothing on to the older log file `/var/log/syslog`.
- The firewall lets in, from anywhere: 22 for the operator's login, 80
  for the certificate's check, 443 for the wallets, the masterpod and
  the relay over TLS, 7881 for picture and sound over TCP, UDP 3478 for
  the relay, and UDP 50000 to 60000 for picture and sound. Port 5349 is
  LiveKit's own and stays closed from outside.
- No program checks whether LiveKit runs. When it does not, a member who
  taps "Start call" or "Join call" reads that video calls are not
  available right now, and the masterpod writes a line into its log each
  time LiveKit gives it no answer.

The set-up is fourteen steps, from the server in Hetzner's rescue system
to a look from outside. The operator runs every line and reads what it
prints before the next one. Nothing runs against `media1` from a chat.
Each step says where its line goes: **on the computer** is a terminal
that is logged in to nothing, on the computer that holds the SSH key for
the Hetzner servers; **in the rescue system** and **on media1** are an
SSH session as root. No line holds a dollar sign. Many lines print more
than is named here, the lines of apt, of git and of other tools: what is
named is what has to be among them.

Words between `<` and `>` stand for what the operator puts in their
place: `<the server's IPv4 address>`, as Hetzner's email names it,
`<your email>` in step 12, and further down `<the rented server's
address>` and `<the call's id>`. If the key `~/.ssh/estate-bootstrap`
has a passphrase, `ssh` asks for it at each login.

Before the first line, two things must be there:

- This repository is on GitHub `main` of
  `https://github.com/Anosphere/mediasoftware.git`.
- In Hetzner's Robot pages: the server is in the rescue system, switched
  on with the computer's key picked on the tab Rescue (Linux, 64 bit),
  and restarted from the tab Reset. A rescue system that was switched on
  with a password instead is switched on once more with the key. This
  line, on the computer, prints the key's fingerprint, which step 3
  shows again:

```text
ssh-keygen -l -f ~/.ssh/estate-bootstrap
```

The four records at deSEC are made after step 6, which shows the two
addresses of the new system: an A record and an AAAA record for `media`,
and an A record and an AAAA record for `media-relay`, in `anocloud.com`.
They must answer before step 12, because Let's Encrypt looks both names
up.

Step 1. **On the computer.** Log in to the rescue system. The first half
of the line forgets an older key that the computer may remember for this
address, and prints that it found none or that it changed its file. Then
`ssh` shows a fingerprint and asks `yes/no`: type `yes`. Then a page of
text about the machine, and a prompt that reads `root@rescue`.

```text
ssh-keygen -R <the server's IPv4 address>; ssh -o ServerAliveInterval=20 -i ~/.ssh/estate-bootstrap root@<the server's IPv4 address>
```

Step 2. **In the rescue system.** Look at the machine before anything is
written. This line only looks. Prints `rescue`; a line with the server's
IPv4 address, and a line with an IPv6 address if the rescue system has
set one; under `NAME SIZE MODEL TYPE` two disks, `nvme0n1` and
`nvme1n1`, of the same size; `starts by EFI` or `NOT EFI`, which are
both right; the Ubuntu images; `12`; and the memory, about 62 in its
second place. **Any other IPv4 address: this is the wrong machine. Close
the window.**

```text
hostname; ip -4 -br addr show scope global; ip -6 -br addr show scope global; lsblk -d -o NAME,SIZE,MODEL,TYPE; test -d /sys/firmware/efi && echo "starts by EFI" || echo "NOT EFI"; ls -1 /root/images/ | grep -i -E 'ubuntu-(2604|2404)'; nproc; free -g | sed -n 2p
```

Step 3. **In the rescue system.** The installer's two files. The line
fetches a script of this repository and runs it. It writes nothing to a
disk. Prints `What the installer will be told:` and under it `HOSTNAME
media1`, the two disks, `SWRAIDLEVEL 1`, the parts, the Ubuntu image and
`SSHKEYS_URL /tmp/authorized_keys`; then `The key that may log in as
root after the install:` with a fingerprint, which must be the one that
the line before step 1 printed on the computer; then whether the machine
starts by EFI; then `READY. Nothing was written to a disk.` A line that
begins with `STOP` says what is missing. The installer's file is then
not there, and step 4 would install nothing.

```text
curl -fsSL -o /tmp/prepare-install.sh https://raw.githubusercontent.com/Anosphere/mediasoftware/main/scripts/prepare-install.sh && sh /tmp/prepare-install.sh
```

Step 4. **In the rescue system.** THE INSTALL. IT ERASES BOTH DISKS. It
asks nothing and prints nothing for several minutes. Then `THE INSTALLER
ENDED WELL`, a number that is not `0` (the installer said `INSTALLATION
COMPLETE`), and no line from the search for `error` and `failed`. Then
the machine restarts, and the session ends by itself.

```text
/root/.oldroot/nfs/install/installimage -a -c /tmp/setup.conf > /root/install-output.txt 2>&1 && echo "THE INSTALLER ENDED WELL" && grep -c "INSTALLATION COMPLETE" /root/install-output.txt && ! grep -i -E 'error|failed' /root/install-output.txt && reboot
```

When the prompt comes back with nothing printed, the installer ended
with an error. When a line with `error` or `failed` is printed, the
installer wrote one. Either way the machine does not restart: the
installer's own notes are in `/root/install-output.txt` and
`/root/debug.txt`.

Step 5. **On the computer,** two minutes later. The first login to the
new system. The address now answers with the new system's own key, so
the rescue system's key is forgotten first. A fingerprint and `yes/no`
once more, then Ubuntu's greeting and a prompt that reads `root@media1`.

```text
ssh-keygen -R <the server's IPv4 address>; ssh -o ServerAliveInterval=20 -i ~/.ssh/estate-bootstrap root@<the server's IPv4 address>
```

Step 6. **On media1.** Look first. Prints `media1`; a line that begins
`PRETTY_NAME=`, with Ubuntu's name and version; three or four lines that
each end in `[UU]`: both disks are in every mirror; and the server's
IPv4 address and its IPv6 address, each on a line of its own. These two
are the addresses for the four records at deSEC.

```text
hostname; grep PRETTY_NAME /etc/os-release; grep -E '\[[U_]+\]' /proc/mdstat; ip -4 -br addr show scope global; ip -6 -br addr show scope global
```

Step 7. **On media1.** The updates, the few tools that the next steps
use, and a restart. The session ends by itself.

```text
apt-get update && NEEDRESTART_MODE=a DEBIAN_FRONTEND=noninteractive apt-get -o Dpkg::Options::=--force-confold full-upgrade -y && NEEDRESTART_MODE=a DEBIAN_FRONTEND=noninteractive apt-get install -y curl git ufw cron python3 && apt-get autoremove -y && reboot
```

Wait a minute and log in again, **on the computer,** with this line. It
is the login to `media1` from here on, and it no longer asks `yes/no`.

```text
ssh -o ServerAliveInterval=20 -i ~/.ssh/estate-bootstrap root@<the server's IPv4 address>
```

Step 8. **On media1.** SSH by key only. Prints three lines:
`permitrootlogin without-password`, which is the older word of `sshd`
for `prohibit-password`, `passwordauthentication no` and
`kbdinteractiveauthentication no`. Keep this session open and prove the
key from a second terminal on the computer, with the login line of step
7, before closing it.

```text
printf '%s\n' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' 'PermitRootLogin prohibit-password' > /etc/ssh/sshd_config.d/10-key-only.conf && sshd -t && systemctl reload ssh && sshd -T | grep -E '^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin) '
```

Step 9. **On media1.** The firewall. `ufw` prints a line or two for each
rule that it takes. Its last lines are `Status: active` and a table of
twelve rules: six ports, each for IPv4 and for IPv6.

```text
ufw default deny incoming && ufw default allow outgoing && ufw allow 22/tcp && ufw allow 80/tcp && ufw allow 443/tcp && ufw allow 7881/tcp && ufw allow 3478/udp && ufw allow 50000:60000/udp && ufw --force enable && ufw status numbered
```

Step 10. **On media1.** nginx, this repository, and the install script's
first pass. After apt's lines: nginx's version;
`--with-stream_ssl_preread_module`, which says that this nginx can read
the name that a connection asks for; git's lines of the clone; the
commit on `main`; `Installed: livekit-server version 1.14.1`; a line
that begins `Installed: LiveKit's settings with the addresses` and names
the server's two addresses and `port 80 alone`; and `LiveKit is not
started: it has no key yet.` A line that stops right after nginx's
version means that this nginx cannot read that name: nothing further
ran. The line can be pasted a second time.

```text
NEEDRESTART_MODE=a DEBIAN_FRONTEND=noninteractive apt-get install -y nginx libnginx-mod-stream && nginx -v && nginx -V 2>&1 | grep -o -e --with-stream_ssl_preread_module && { test -d /opt/media/mediasoftware/.git || git clone https://github.com/Anosphere/mediasoftware.git /opt/media/mediasoftware; } && cd /opt/media/mediasoftware && git log --oneline -1 && sh scripts/install-system-files.sh
```

Step 11. **On media1.** LiveKit's key, and the install script's second
pass. Prints `The key is made. Its name is` with a name that begins with
`API`; the secret is not shown. Then `LiveKit 1.14.1 is installed
already.`, the line that begins `Installed:`, and `LiveKit was started:
active. Asked on this machine, it answers: OK`.

```text
cd /opt/media/mediasoftware && sh scripts/make-key.sh && sh scripts/install-system-files.sh
```

Step 12. The certificate, with acme.sh as on `monitor1`, over port 80.
First **on the computer,** the four records at deSEC: this line prints
four lines, the server's IPv4 address, its IPv6 address, and the same
two again.

```text
dig +short A media.anocloud.com @ns1.desec.io; dig +short AAAA media.anocloud.com @ns1.desec.io; dig +short A media-relay.anocloud.com @ns1.desec.io; dig +short AAAA media-relay.anocloud.com @ns1.desec.io
```

Then **on media1,** with your email in its place. The line prints many
lines of git's and of acme.sh's own. Among them is `Cert success.`, and
near the end `Reload success`. The line stops at the first part that
fails, and it can be pasted a second time.

```text
{ test -d /root/acme.sh-src || git clone --depth 1 --branch 3.1.6 https://github.com/acmesh-official/acme.sh.git /root/acme.sh-src; } && cd /root/acme.sh-src && ./acme.sh --install -m <your email> && /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt && /root/.acme.sh/acme.sh --issue --server letsencrypt -d media.anocloud.com -d media-relay.anocloud.com -w /var/www/acme && /root/.acme.sh/acme.sh --install-cert -d media.anocloud.com --ecc --key-file /etc/media/tls/key.pem --fullchain-file /etc/media/tls/fullchain.pem --reloadcmd "chmod 600 /etc/media/tls/key.pem && systemctl reload nginx"
```

acme.sh puts a daily job into root's crontab. It renews the certificate
and reloads nginx by itself.

Step 13. **On media1.** The install script's third pass: nginx's whole
settings. The script says `LiveKit 1.14.1 is installed already.`, the
line that begins `Installed:` with `nginx (the whole file)` in it, and
`LiveKit is running, with its newest program, settings, unit and key.`
Then, asked on the server itself: `OK`; `LiveKit has no call and no live stream.`; `active
active`; and `System clock synchronized: yes`. LiveKit takes an access
token for about a minute past its time, so a machine whose clock is off
by more refuses every member.

```text
cd /opt/media/mediasoftware && sh scripts/install-system-files.sh && sleep 2 && curl -s --resolve media.anocloud.com:443:127.0.0.1 https://media.anocloud.com/; echo; python3 scripts/calls.py list; systemctl is-active livekit nginx | xargs; timedatectl | grep -i synchronized
```

Step 14. **On the computer.** A look from outside. Prints `the wallets'
name: 200`; `the relay's name:` and a line that holds `Verification: OK`
or `Verify return code: 0 (ok)`; `port 80: 404`; `port 7881: open`; and
`the relay over UDP: an answer of` with a number of bytes. A last line
that ends in `timed out` means that UDP port 3478 gave no answer.

```text
curl -s -o /dev/null -w "the wallets' name: %{http_code}\n" https://media.anocloud.com/; echo "the relay's name:"; openssl s_client -connect media-relay.anocloud.com:443 -servername media-relay.anocloud.com < /dev/null 2> /dev/null | grep -E 'Verification: OK|Verify return code'; curl -s -o /dev/null -w "port 80: %{http_code}\n" http://media.anocloud.com/; nc -z -w 5 media.anocloud.com 7881 > /dev/null 2>&1 && echo "port 7881: open" || echo "port 7881: NOT open"; python3 -c "import socket,os; s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.settimeout(5); s.sendto(bytes.fromhex('000100002112a442')+os.urandom(12),('media-relay.anocloud.com',3478)); print('the relay over UDP: an answer of', len(s.recv(200)), 'bytes')"
```

From here on LiveKit runs, and nothing asks it yet. The masterpod asks
it once its three settings `LIVEKIT_URL`, `LIVEKIT_API_KEY` and
`LIVEKIT_API_SECRET` are in its settings file: the address is
`wss://media.anocloud.com`, and the key's two values are those of
`/etc/livekit/keys.yaml`.

## The load test

How much the machine carries is measured once, right after the set-up and
before the masterpod has LiveKit's key, so that no member can be in a
call. LiveKit's own tool, `lk`, connects simulated people to `media1` from
a server that is rented for the test: three calls of 20 people, and three
rooms of one sender with 75 viewers, which stand for lives. Nothing of the
test is a wallet. A simulated person in a call is two of the tool's, one
that sends a picture and sound and one that takes in the others'.

Before the first line, a cloud server at Hetzner that is made for the
test and deleted after it: Ubuntu, 8 vCPUs of the kind that Hetzner calls
Dedicated Resources, with an IPv4 address and the computer's SSH key
ticked, at another of Hetzner's sites than `media1`, so that the test
crosses Hetzner's network between two sites.

The test needs three windows on the computer: one logged in to nothing;
one logged in to `media1`, with the login line of step 7; and one logged
in to the rented server, with this line, which asks `yes/no` once:

```text
ssh -o ServerAliveInterval=20 -i ~/.ssh/estate-bootstrap root@<the rented server's address>
```

Line 1, in the window that is logged in to nothing, after the login to
the rented server. It copies LiveKit's key from `media1` to the rented
server and shows nothing of it. It prints nothing. It logs in to both
servers at the same moment: if the key has a passphrase, `ssh-add
~/.ssh/estate-bootstrap` beforehand keeps the two from asking for it at
once.

```text
ssh -i ~/.ssh/estate-bootstrap root@<the server's IPv4 address> "cat /etc/livekit/keys.yaml" | ssh -i ~/.ssh/estate-bootstrap root@<the rented server's address> "umask 077; cat > /root/media-key.yaml"
```

Line 2, on the rented server. It fetches the test's script and runs it
for five minutes. It prints that six rooms are made, and at its end one
row for each room and `THE TEST HAS ENDED. Its rooms are deleted.` With
`5m 50` at its end in the place of `5m`, the three calls have 50 people.
Ctrl-C stops the test early: it ends the simulated people, deletes the
rooms and says so.

```text
curl -fsSL -o /root/load-test.sh https://raw.githubusercontent.com/Anosphere/mediasoftware/main/scripts/load-test.sh && sh /root/load-test.sh 5m
```

Line 3, on `media1`, a minute after line 2 was started. For two minutes
it prints a line every five seconds: the megabits a second out of the
machine and into it, how much of its processor is in use, and the calls,
live streams and people that LiveKit counts. The test's rooms carry no
mark of a live stream, so all six count as calls: with calls of 20 the
line reads 6 calls, 0 live streams and 348 people while the test runs, 40
for each call and 76 for each of the three other rooms. With calls of 50
it reads 6, 0 and 528.

```text
python3 /opt/media/mediasoftware/scripts/calls.py load 24
```

What the two say. In a room's row, `Tracks` is how many of the pictures
and sounds that the room's people asked for reached them. `Bitrate` is
the megabits a second that reached them, in all and for each of them.
`Total Pkt. Loss` is what was lost on the way. On `media1`, `out` is the
number that counts: the machine's connection carries 1,000 megabits a
second. The tool was tried with four senders in a room at the most, so
how many of 20 or of 50 senders' pictures it has a simulated person take
in at a time is not known: `out` says it. When packets are lost while
`out` and the processor are far from full, the rented server was the
limit and not `media1`: then the test is run from two rented servers at
the same time, with `5m 20 75 calls` at the end of line 2 on the one and
`5m 20 75 lives` on the other.

Line 4, on `media1`, right after the test. The rented server has seen
LiveKit's key, so `media1` gets a new one, and LiveKit is restarted with
it. Prints `The key is made. Its name is` with a new name, and `active`.
Then the rented server is deleted in Hetzner's console.

```text
cd /opt/media/mediasoftware && sh scripts/make-key.sh new && systemctl restart livekit && sleep 3 && systemctl is-active livekit
```

## Later, on the server

These lines go into an SSH session as root on `media1`, which the login
line of step 7 opens.

What the machine carries at this moment. For a minute it prints a line
every five seconds: the megabits a second out of the machine and into it,
how much of its processor is in use, and the calls, live streams and
people that LiveKit counts. The connection carries 1,000 megabits a
second.

```text
python3 /opt/media/mediasoftware/scripts/calls.py load
```

The calls and the live streams that LiveKit has, the oldest first: for
each what it is, its id, when it started, and how many people are in it,
the streamer of a live stream among them. LiveKit does not know which
chat a call belongs to.

```text
python3 /opt/media/mediasoftware/scripts/calls.py list
```

Ending a call or a live stream for everybody in it, by the id that the
list shows. For a call, each person's wallet says "The call has ended",
and within about 20 seconds the chat stops showing the call. Any member
of the chat can start a new one. For a live stream, the live picture
stops on every viewer's screen, the streamer's wallet says that the live
stream has ended, and within about 15 seconds the masterpod has written
its end. The site can go live again.

```text
python3 /opt/media/mediasoftware/scripts/calls.py end <the id>
```

Updating. The line pulls and runs the install script. The script never
restarts a running LiveKit. Its last line says whether LiveKit's
program, its settings, its unit or its key are newer than the LiveKit
that runs, and it says so at every run until LiveKit was started again.

```text
cd /opt/media/mediasoftware && git pull --ff-only && sh scripts/install-system-files.sh
```

Restarting LiveKit. **It ends every call and every live stream that is
running:** each person in a call reads "The call was lost", a streamer
reads "The live stream was lost.", and each viewer's post says that the
live stream cannot be shown and then, once the masterpod has written its
end, that it has ended. So look at the list first. Asked to end, LiveKit
first waits for the people in its rooms to leave, and the system ends it
after ten seconds all the same. Prints `active`. A restart of the whole
machine, for example after Ubuntu's own updates, ends every call and
every live stream in the same way.

```text
systemctl restart livekit && sleep 3 && systemctl is-active livekit
```

LiveKit's log of today. With the level `warn` it holds refusals and
faults, each with the id of a call or of a live stream and, for some, an
anoPod's id or a viewer's made-up id. An empty
answer means that there were none. A day on which LiveKit was started
can have a line of LiveKit's about the machine itself, for example about
the system's buffer for UDP packets: such a line is brought to whoever
looks after this repository.

```text
journalctl -u livekit --since today --no-pager -o cat | tail -n 50
```

A new key, when the old one may have been seen. Before the masterpod has
LiveKit's key, which is so at the load test, it is the one line of the
load test's end. Afterwards it is a change of four machines, to be
planned as one: the masterpod's three servers each need the new two
values in the place of the old ones in their settings files, and a
restart. The line below writes the new key's file and changes nothing
that runs: LiveKit goes on taking the old key until it is started again,
by the line "Restarting LiveKit" or by itself after a fault or a restart
of the machine. From that start on no call and no live stream can begin
until the three masterpods have the new values.

```text
cd /opt/media/mediasoftware && sh scripts/make-key.sh new
```

Nothing on `media1` is backed up. When the machine is lost, the set-up
above makes it again on another one: the four records at deSEC get the
new addresses, and the masterpod's three servers get the new key.
