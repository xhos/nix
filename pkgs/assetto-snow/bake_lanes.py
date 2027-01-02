# strips of road, one per traffic lane, that share the road without overlapping: <folder with .ai lanes> <lanes.txt>
# a line is one piece: extra samples before and after, then x y z nx nz left right per sample (cm, normal * 1000)
# a negative side is the road's edge: look for it, no further than that
import sys
from pathlib import Path

import numpy as np
from scipy.spatial import cKDTree

from lanes import STEP, read

PIECE = 32
PAD = 3
REACH = 16.0
EDGE = 8.0
SAME_ROAD = 4.6



def longer(points):
    return np.concatenate([[2 * points[0] - points[1]], points, [2 * points[-1] - points[-2]]])


lanes = [longer(read(p)) for p in sorted(Path(sys.argv[1]).glob("*.ai"))]
position = np.concatenate(lanes)
lane = np.concatenate([np.full(len(p), i) for i, p in enumerate(lanes)])
heading = np.concatenate([np.gradient(p, axis=0) for p in lanes])[:, [0, 2]]
heading /= np.linalg.norm(heading, axis=1)[:, None] + 1e-9
near = cKDTree(position).query_ball_point(position, REACH + 2)


def sample(i):
    normal = np.array([-heading[i, 1], heading[i, 0]])
    others = np.array([j for j in near[i] if lane[j] != lane[i]], int)
    sides, twin = [-EDGE, -EDGE], False
    if len(others):
        offset = position[others] - position[i]
        flat = offset[:, [0, 2]]
        parallel = np.abs(heading[others] @ heading[i]) > 0.8
        level = parallel & (np.abs(offset[:, 1]) < 2) & (np.abs(flat @ heading[i]) < STEP / 2 + 0.1)
        beside = flat @ normal
        twin = bool((level & (np.abs(beside) < 0.5) & (lane[others] < lane[i])).any())
        for k, out in enumerate((-beside, beside)):
            out = out[level & (out >= 0.5)]
            if len(out):
                half = out.min() / 2
                sides[k] = half if out.min() < SAME_ROAD else -min(EDGE, half)
    x, y, z = (position[i] * 100).round().astype(int)
    return twin, (x, y, z, *(normal * 1000).round().astype(int), *(round(s * 100) for s in sides))


out, start = [], 0
for points in lanes:
    run = []

    def flush():
        for i in range(0, len(run) - 1, PIECE):
            first, last = max(0, i - PAD), min(len(run), i + PIECE + 1 + PAD)
            before, after = i - first, max(0, last - (i + PIECE + 1))
            out.append(f"{before} {after} " + " ".join(" ".join(map(str, s)) for s in run[first:last]))
        run.clear()

    # a strip goes one step into the lane that takes over, so there's no hole
    samples = [sample(i) for i in range(start, start + len(points))]
    for i, (twin, s) in enumerate(samples):
        around = samples[max(0, i - 1) : i + 2]
        if all(t for t, _ in around):
            flush()
        else:
            run.append(s)
    flush()
    start += len(points)

Path(sys.argv[2]).write_text("\n".join(out) + "\n")
print(len(position), "lane points,", len(out), "pieces,", Path(sys.argv[2]).stat().st_size >> 10, "KiB")
