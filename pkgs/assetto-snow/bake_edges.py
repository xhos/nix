# road edges from the traffic lanes: <folder with .ai lanes> <edges.txt>
# a line is one piece of edge: joins-previous joins-next, then x y z nx nz limit per sample (cm, normal * 1000)
import sys
from pathlib import Path

import numpy as np
from scipy.spatial import cKDTree

from lanes import STEP, read

PIECE = 32
REACH = 12.0  # how far from the lane's centre a wall may be

lanes = [read(p) for p in sorted(Path(sys.argv[1]).glob("*.ai"))]
position = np.concatenate(lanes)
lane = np.concatenate([np.full(len(p), i) for i, p in enumerate(lanes)])
heading = np.concatenate([np.gradient(p, axis=0) for p in lanes])[:, [0, 2]]
heading /= np.linalg.norm(heading, axis=1)[:, None] + 1e-9
near = cKDTree(position).query_ball_point(position, REACH + 2)

out, samples = [], 0
start = 0
for points in lanes:
    span = range(start, start + len(points))
    start += len(points)
    for side in (-1, 1):
        run = []

        def flush():
            global samples
            samples += len(run)
            for i in range(0, len(run) - 1, PIECE):
                piece = run[i : i + PIECE + 1]
                if len(piece) > 1:
                    ends = f"{int(i > 0)} {int(i + PIECE + 1 < len(run))}"
                    out.append(ends + " " + " ".join(" ".join(map(str, s)) for s in piece))
            run.clear()

        for i in span:
            normal = np.array([-heading[i, 1], heading[i, 0]]) * side
            others = np.array([j for j in near[i] if lane[j] != lane[i]], int)
            limit = REACH
            covered = False
            if len(others):
                offset = position[others] - position[i]
                flat = offset[:, [0, 2]]
                level = (np.abs(offset[:, 1]) < 2) & (np.abs(flat @ heading[i]) < STEP / 2 + 0.1)
                beside = flat @ normal
                same = heading[others] @ heading[i] > 0.5
                twin = level & same & (np.abs(beside) < 0.5) & (lane[others] < lane[i])
                covered = bool((level & same & (beside >= 0.5) & (beside < 4.6)).any() or twin.any())
                further = beside[level & (beside >= 0.5)]
                if len(further):
                    limit = min(limit, further.min() - 0.8)
            if covered or limit < 1.5:
                flush()
                continue
            x, y, z = (position[i] * 100).round().astype(int)
            run.append((x, y, z, *(normal * 1000).round().astype(int), round(limit * 100)))
        flush()

Path(sys.argv[2]).write_text("\n".join(out) + "\n")
print(len(position), "lane points,", samples, "edge samples,", len(out), "pieces,", Path(sys.argv[2]).stat().st_size >> 10, "KiB")
