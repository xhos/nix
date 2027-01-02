import numpy as np

STEP = 4


def read(path):
    data = path.read_bytes()
    version, count = np.frombuffer(data, "<i4", 2)
    points = np.frombuffer(data, "<f4", count * 5, 8 if version == -1 else 16).reshape(count, 5)[:, :3].astype(float)
    along = np.r_[0, np.cumsum(np.linalg.norm(np.diff(points, axis=0), axis=1))]
    at = np.linspace(0, along[-1], max(3, round(along[-1] / STEP) + 1))
    return np.stack([np.interp(at, along, points[:, i]) for i in range(3)], 1)
