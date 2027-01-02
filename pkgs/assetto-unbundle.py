# unpacks a self-contained .NET single-file program: <program> <out dir>
import struct
import sys
import zlib
from pathlib import Path

MARK = bytes.fromhex("8b1202b96a612038727b930214d7a03213f5b9e6efae3318ee3b2dce24b36aae")

data, out = Path(sys.argv[1]).read_bytes(), Path(sys.argv[2])
pos = struct.unpack_from("<q", data, data.index(MARK) - 8)[0]


def take(form):
    global pos
    values = struct.unpack_from(form, data, pos)
    pos += struct.calcsize(form)
    return values


def text():
    global pos
    size = shift = 0
    while True:
        (byte,) = take("<B")
        size |= (byte & 127) << shift
        shift += 7
        if byte < 128:
            break
    pos += size
    return data[pos - size : pos].decode()


_, _, count = take("<IIi")
text()
pos += 40
for _ in range(count):
    offset, size, packed, _ = take("<qqqB")
    body = data[offset : offset + (packed or size)]
    target = out / text()
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(zlib.decompress(body, -15) if packed else body)
