# gregtech doesn't log powerfails, but autosave writes them to World1/gtnhteams/*.json
import base64
import gzip
import json
import os
import socket
import struct
import sys
import time
import urllib.parse
import urllib.request
import zlib
from pathlib import Path

AWAY = 300
DIMENSIONS = {0: "Overworld", -1: "Nether", 1: "End"}


def signed(value, bits):
    value &= (1 << bits) - 1
    return value - (1 << bits) if value >> (bits - 1) else value


# layout is PowerfailData.asBytes in GT5-Unofficial
def powerfails(path):
    blob = json.loads(path.read_text())["TeamData"]["gt.powerfails"]["blob"]
    if not blob:
        return
    data = gzip.decompress(base64.b64decode(blob))
    dims, pos = struct.unpack_from(">i", data)[0], 4
    for _ in range(dims):
        dim, entries = struct.unpack_from(">ii", data, pos)
        pos += 8
        for _ in range(entries):
            coord, last, count, machine = struct.unpack_from(">qq16xii", data, pos)
            pos += 40
            yield (dim, signed(coord >> 38, 26), signed(coord, 12), signed(coord >> 12, 26)), count, machine, last / 1000


# legacy server list ping, None if the server is down
def online():
    try:
        with socket.create_connection(("127.0.0.1", 25565), timeout=5) as sock:
            sock.sendall(b"\xfe\x01")
            reply = sock.makefile("rb").read()
        return int(reply[3:].decode("utf-16-be").split("\0")[4])
    except (OSError, ValueError, IndexError):
        return None


def nbt(data):
    pos = 0

    def take(fmt):
        nonlocal pos
        value = struct.unpack_from(">" + fmt, data, pos)[0]
        pos += struct.calcsize(">" + fmt)
        return value

    def raw(size):
        nonlocal pos
        pos += size
        return data[pos - size:pos]

    def value(tag):
        if 1 <= tag <= 6:
            return take(" bhiqfd"[tag])
        if tag in (7, 11, 12):
            return raw(take("i") * {7: 1, 11: 4, 12: 8}[tag])
        if tag == 8:
            return raw(take("H")).decode("utf-8", "replace")
        if tag == 9:
            kind, size = take("b"), take("i")
            return [value(kind) for _ in range(size)]
        out = {}
        while kind := take("b"):
            name = raw(take("H")).decode("utf-8", "replace")
            out[name] = value(kind)
        return out

    take("b")
    raw(take("H"))
    return value(10)


def read_nbt(path):
    return nbt(gzip.decompress(path.read_bytes()))


# when anyone last moved or looked around, from the player files each autosave writes
class Activity:
    def __init__(self, folder):
        self.folder = folder
        self.files = {}
        self.moved = 0

    def update(self):
        for path in self.folder.glob("*.dat"):
            stamp = path.stat().st_mtime
            old = self.files.get(path)
            if old and old[0] == stamp:
                continue
            data = read_nbt(path)
            pose = data["Pos"], data["Rotation"]
            if old and old[1] != pose:
                self.moved = max(self.moved, stamp)
            self.files[path] = stamp, pose

    def away(self):
        return not online() or time.time() - self.moved > AWAY


def send(text):
    body = urllib.parse.urlencode({"chat_id": os.environ["TELEGRAM_CHAT_ID"], "text": text})
    url = f"https://api.telegram.org/bot{os.environ['TELEGRAM_BOT_TOKEN']}/sendMessage"
    urllib.request.urlopen(url, body.encode(), timeout=15).close()


def main():
    names = json.loads(Path(sys.argv[2]).read_text())
    seen = None
    activity = Activity(Path(sys.argv[1]).parent / "playerdata")
    while True:
        try:
            activity.update()
            current, lines = {}, []
            for path in Path(sys.argv[1]).glob("*.json"):
                for key, count, machine, _ in powerfails(path):
                    current[key] = count
                    if seen is not None and count > seen.get(key, 0):
                        dim, x, y, z = key
                        name = names.get(str(machine), f"machine {machine}")
                        lines.append(f"{name} at {x} {y} {z}, {DIMENSIONS.get(dim, f'dimension {dim}')}")
            if lines and activity.away():
                send("powerfail:\n" + "\n".join(lines))
            seen = current
        except (OSError, EOFError, ValueError, KeyError, struct.error, zlib.error) as e:  # caught mid-save or telegram is down, next round retries
            print(type(e).__name__, flush=True)
        time.sleep(10)


if __name__ == "__main__":
    main()
