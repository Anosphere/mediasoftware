#!/usr/bin/env python3
"""The operator's look at the calls and the live streams on media1, the end
of one, and what the machine carries.

Run as root on media1:

    python3 scripts/calls.py list       the calls and the live streams that LiveKit has, the oldest first
    python3 scripts/calls.py end <id>   ends that call or that live stream for everybody in it
    python3 scripts/calls.py load       for a minute, every five seconds: what the machine carries

LiveKit's word for a call is "a room", and a live stream of a site is a
room too. A room's name there is the id of the call or of the live stream,
the 64 letters and digits that the masterpod made for it. The masterpod
gives the room of a live stream the mark "live", and a call's room has no
mark: that is how this list tells the two apart. LiveKit never learns
which chat a call belongs to, so this list cannot say it either. Of a live
stream LiveKit knows the site: the streamer is in the room under the id of
the site's anoPod, which this list does not print.

`end` puts everybody out of the room. For a call, each person's wallet
says "The call has ended"; within about 20 seconds the masterpod finds the
call gone, and the chat stops showing it. Any member of the chat can start
a new call. For a live stream, the live picture stops on every viewer's
screen and the streamer's wallet says that the live stream has ended;
within about 15 seconds the masterpod finds it gone and writes its end,
and the site can go live again.

`load` prints a line every five seconds, twelve times, or as many times as
the number behind it says: the megabits a second that leave the machine
and that reach it, how much of its processor is in use, and how many
calls, live streams and people LiveKit counts. The machine's connection
carries 1,000 megabits a second, and it is the first limit that calls and
live streams reach. It reads the system's own counters in /proc.

It reads the API key and its secret from /etc/livekit/keys.yaml, signs one
request with them, as the masterpod does, and sends it to LiveKit on this
machine. The secret is never printed and stands in no command line.
"""
import base64
import hashlib
import hmac
import json
import sys
import time
import urllib.error
import urllib.request

KEYS = '/etc/livekit/keys.yaml'
LIVEKIT = 'http://127.0.0.1:7880'
PROC = '/proc'
EVERY = 5
# The mark that the masterpod gives the room of a live stream (its metadata). A call's room has none.
LIVE_MARK = 'live'


def stop(words):
    print(f'STOP: {words}')
    sys.exit(1)


def key():
    """The key's name and its secret, from the first line of the key file."""
    try:
        with open(KEYS, encoding='utf-8') as file:
            line = file.readline().strip()
    except OSError as err:
        stop(f'the key file {KEYS} cannot be read ({err.strerror}). Run this as root.')
    name, colon, secret = line.partition(':')
    if not colon or not name.strip() or not secret.strip():
        stop(f'the first line of {KEYS} is not a name, a colon and a secret.')
    return name.strip(), secret.strip()


def token(grant):
    """A token for one request, valid for a minute, as LiveKit's room service takes it."""
    name, secret = key()

    def part(value):
        return base64.urlsafe_b64encode(json.dumps(value, separators=(',', ':')).encode()).rstrip(b'=')

    now = int(time.time())
    head = part({'alg': 'HS256', 'typ': 'JWT'}) + b'.' + part({'iss': name, 'nbf': now, 'exp': now + 60, 'video': grant})
    signature = base64.urlsafe_b64encode(hmac.new(secret.encode(), head, hashlib.sha256).digest()).rstrip(b'=')
    return (head + b'.' + signature).decode()


def ask(method, body, grant, quiet=False):
    """One request to LiveKit's room service: the answer's status and its body. When LiveKit gives no answer, the program stops and says so; with `quiet` the status is None."""
    request = urllib.request.Request(
        f'{LIVEKIT}/twirp/livekit.RoomService/{method}',
        data=json.dumps(body).encode(),
        headers={'Content-Type': 'application/json', 'Authorization': f'Bearer {token(grant)}'},
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as answer:
            return answer.status, json.loads(answer.read().decode() or '{}')
    except urllib.error.HTTPError as err:
        try:
            return err.code, json.loads(err.read().decode() or '{}')
        except ValueError:
            return err.code, {}
    except (urllib.error.URLError, OSError) as err:
        if quiet:
            return None, {}
        stop(f'LiveKit gave no answer at {LIVEKIT} ({getattr(err, "reason", err)}). Is it running? systemctl is-active livekit')


def is_live(room):
    """True for the room of a live stream: the masterpod gave it the mark."""
    return room.get('metadata', '') == LIVE_MARK


def counted(rooms):
    """How many calls and how many live streams are among these rooms, in words."""
    lives = sum(1 for room in rooms if is_live(room))
    calls = len(rooms) - lives
    return f'{calls} {"call" if calls == 1 else "calls"} and {lives} {"live stream" if lives == 1 else "live streams"}'


def list_calls():
    status, body = ask('ListRooms', {}, {'roomList': True})
    if status != 200:
        stop(f'LiveKit answered {status}: {body.get("msg", "")}')
    rooms = sorted(body.get('rooms', []), key=lambda room: int(room.get('creation_time', 0)))
    if not rooms:
        print('LiveKit has no call and no live stream.')
        return
    print(f'{counted(rooms)}, the oldest first. Each line: what it is, its id, when it started (UTC), how many people are in it. The streamer of a live stream is one of its people.')
    for room in rooms:
        started = time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime(int(room.get('creation_time', 0))))
        print(f'{"live stream" if is_live(room) else "call       "}  {room.get("name", "")}  {started}  {int(room.get("num_participants", 0))}')
    people = sum(int(room.get('num_participants', 0)) for room in rooms)
    print(f'{people} {"person" if people == 1 else "people"} in all.')


def end_call(room_id):
    if len(room_id) != 64 or any(c not in '0123456789abcdef' for c in room_id):
        stop('the id of a call or of a live stream is 64 letters and digits, as the list shows it.')
    # Which of the two it is, for the words below: asked before it is ended.
    status, body = ask('ListRooms', {'names': [room_id]}, {'roomList': True})
    if status != 200:
        stop(f'LiveKit answered {status}: {body.get("msg", "")}')
    found = body.get('rooms', [])
    if not found:
        print('LiveKit has no call and no live stream with that id. Nothing was changed.')
        return
    what = 'live stream' if is_live(found[0]) else 'call'
    status, body = ask('DeleteRoom', {'room': room_id}, {'roomCreate': True})
    if status == 200:
        print(f'The {what} is ended.')
    elif status == 404:
        print(f'The {what} ended by itself meanwhile. Nothing was changed.')
    else:
        stop(f'LiveKit answered {status}: {body.get("msg", "")}')


def counters():
    """The system's counters: the bytes sent and received on every network card but the machine's own loop, and the time that its processor threads have spent in all and at rest."""
    sent = received = 0
    with open(f'{PROC}/net/dev', encoding='utf-8') as file:
        for line in file:
            name, colon, rest = line.partition(':')
            if not colon or name.strip() == 'lo':
                continue
            numbers = rest.split()
            received += int(numbers[0])
            sent += int(numbers[8])
    threads = 0
    whole = rest = 0
    with open(f'{PROC}/stat', encoding='utf-8') as file:
        for line in file:
            words = line.split()
            if words[0] == 'cpu':
                # user, nice, system, idle, iowait, irq, softirq, steal: the two that follow are counted in the first two.
                numbers = [int(word) for word in words[1:9]]
                whole = sum(numbers)
                rest = numbers[3] + numbers[4]
            elif words[0].startswith('cpu'):
                threads += 1
    return sent, received, whole, rest, threads


def load(reads):
    before = counters()
    print(f'Every {EVERY} seconds, {reads} times. Megabits a second out of this machine and into it, how much of its {before[4]} processor threads is in use, and the calls, live streams and people that LiveKit counts.')
    for _ in range(reads):
        time.sleep(EVERY)
        now = counters()
        megabits = [(now[i] - before[i]) * 8 / EVERY / 1_000_000 for i in (0, 1)]
        in_use = 100 * (1 - (now[3] - before[3]) / max(1, now[2] - before[2]))
        status, body = ask('ListRooms', {}, {'roomList': True}, quiet=True)
        rooms = body.get('rooms', []) if status == 200 else None
        lives = None if rooms is None else sum(1 for room in rooms if is_live(room))
        seen = 'LiveKit gave no answer' if rooms is None else f'calls {len(rooms) - lives}  live streams {lives}  people {sum(int(room.get("num_participants", 0)) for room in rooms)}'
        print(f'{time.strftime("%H:%M:%S", time.gmtime())} UTC  out {megabits[0]:6.1f}  in {megabits[1]:6.1f}  processor {in_use:3.0f} %  {seen}', flush=True)
        before = now


def main():
    words = sys.argv[1:]
    if words == ['list']:
        list_calls()
    elif len(words) == 2 and words[0] == 'end':
        end_call(words[1])
    elif words == ['load']:
        load(12)
    elif len(words) == 2 and words[0] == 'load' and words[1].isdigit() and 1 <= int(words[1]) <= 720:
        load(int(words[1]))
    else:
        print('usage: python3 scripts/calls.py list | end <the id of a call or of a live stream> | load [<how many times, 1 to 720>]')
        sys.exit(1)


main()
