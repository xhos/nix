# a pressed tyre track, across then along: <snow.dds> <track.dds>
import struct
import sys

import numpy as np
from PIL import Image

W, H = 128, 256
rng = np.random.default_rng(4)
snow = np.asarray(Image.open(sys.argv[1]).convert("RGB").crop((0, 0, W, H)), float)
x = np.linspace(-0.62, 0.62, W)[None]
y = np.arange(H)[:, None] / H
pressed = np.clip((0.46 - np.abs(x)) / 0.08, 0, 1)
chevrons = ((y * 8 + np.abs(x) * 2.2) % 1 < 0.42) & (np.abs(x) > 0.05) & (np.abs(np.abs(x) - 0.24) > 0.025)
grain = rng.normal(0, 1, (H // 4, W // 4)).repeat(4, 0).repeat(4, 1) * 0.02 + rng.normal(0, 1, (H, W)) * 0.02
shade = 1 - pressed * (0.24 + 0.13 * chevrons + grain)
colour = snow * shade[..., None] * (1 - pressed[..., None] * np.array([0, 0.005, 0.03]))
rgba = np.dstack([colour.clip(0, 255), np.full((H, W), 255.0)])

levels, image = [], rgba
while True:
    levels.append(image.round().astype("u1")[..., [2, 1, 0, 3]].tobytes())
    h, w = image.shape[:2]
    if h == w == 1:
        break
    if h > 1:
        image = image.reshape(h // 2, 2, w, 4).mean(1)
    if w > 1:
        image = image.reshape(image.shape[0], w // 2, 2, 4).mean(2)
pixels = struct.pack("<8I", 32, 0x41, 0, 32, 0xFF0000, 0xFF00, 0xFF, 0xFF000000)
header = struct.pack("<7I44x", 124, 0x2100F, H, W, W * 4, 0, len(levels)) + pixels + struct.pack("<5I", 0x401008, 0, 0, 0, 0)
open(sys.argv[2], "wb").write(b"DDS " + header + b"".join(levels))
