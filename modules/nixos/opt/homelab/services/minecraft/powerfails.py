# gregtech doesn't log powerfails, but autosave writes them to World1/gtnhteams/*.json
import base64
import gzip
import json
import os
import struct
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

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
            coord, count, machine = struct.unpack_from(">q24xii", data, pos)
            pos += 40
            yield (dim, signed(coord >> 38, 26), signed(coord, 12), signed(coord >> 12, 26)), count, machine


def send(text):
    body = urllib.parse.urlencode({"chat_id": os.environ["TELEGRAM_CHAT_ID"], "text": text})
    url = f"https://api.telegram.org/bot{os.environ['TELEGRAM_BOT_TOKEN']}/sendMessage"
    urllib.request.urlopen(url, body.encode(), timeout=15).close()


names = json.loads(Path(sys.argv[2]).read_text())
seen = None
while True:
    try:
        current, lines = {}, []
        for path in Path(sys.argv[1]).glob("*.json"):
            for key, count, machine in powerfails(path):
                current[key] = count
                if seen is not None and count > seen.get(key, 0):
                    dim, x, y, z = key
                    name = names.get(str(machine), f"machine {machine}")
                    lines.append(f"{name} at {x} {y} {z}, {DIMENSIONS.get(dim, f'dimension {dim}')}")
        if lines:
            send("powerfail:\n" + "\n".join(lines))
        seen = current
    except (OSError, EOFError, ValueError) as e:  # caught mid-save or telegram is down, next round retries
        print(type(e).__name__, flush=True)
    time.sleep(10)
