"""Proves that the Core ML models answer like the ONNX originals on the same face crops.

verify.py PHOTOS INSIGHTFACE MODELS OUT.npz [PART PARTS]

PHOTOS has one folder per person. Faces are found and aligned like InsightFace does it (det_10g, five points).
OUT keeps the points and the vectors, so another way of alignment can be compared with this one.
"""
import pathlib
import sys

import coremltools as ct
import cv2
import numpy as np
import onnxruntime as ort

TEMPLATE = np.array([[38.2946, 51.6963], [73.5318, 51.5014], [56.0252, 71.7366], [41.5493, 92.3655], [70.7299, 92.2041]])
SIDE = 320


def session(path):
    options = ort.SessionOptions()
    options.intra_op_num_threads = 2
    options.log_severity_level = 3
    return ort.InferenceSession(str(path), options, providers=["CPUExecutionProvider"])


def ask(net, x):
    return net.run(None, {net.get_inputs()[0].name: x})


def find(detector, image):
    scale = SIDE / max(image.shape[:2])
    small = cv2.resize(image, None, fx=scale, fy=scale)
    canvas = np.zeros((SIDE, SIDE, 3), np.uint8)
    canvas[: small.shape[0], : small.shape[1]] = small
    outputs = ask(detector, cv2.dnn.blobFromImage(canvas, 1 / 128, (SIDE, SIDE), (127.5,) * 3, swapRB=True))
    middle, best = np.array([image.shape[1], image.shape[0]]) / 2, None
    for level, stride in enumerate((8, 16, 32)):
        scores, boxes, points = (outputs[level + 3 * k] for k in range(3))
        cells = np.stack(np.mgrid[: SIDE // stride, : SIDE // stride][::-1], -1).reshape(-1, 2) * stride
        centers = np.repeat(cells, 2, 0)
        for i in np.flatnonzero(scores.ravel() > 0.5):
            box = centers[i] + (boxes[i, 2:] - boxes[i, :2]) * stride / 2
            away = np.linalg.norm(box / scale - middle)
            key = (round(away / 25), -scores.ravel()[i])
            if best is None or key < best[0]:
                best = key, (centers[i] + points[i].reshape(5, 2) * stride) / scale
    return best and best[1]


def align(image, points):
    p, q = points - points.mean(0), TEMPLATE - TEMPLATE.mean(0)
    a, b = (p * q).sum(), (p[:, 0] * q[:, 1] - p[:, 1] * q[:, 0]).sum()
    turn = np.array([[a, -b], [b, a]]) / (p ** 2).sum()
    return cv2.warpAffine(image, np.c_[turn, TEMPLATE.mean(0) - turn @ points.mean(0)], (112, 112))[:, :, ::-1]


def cosines(a, b):
    return (a * b).sum(1) / np.linalg.norm(a, axis=1) / np.linalg.norm(b, axis=1)


photos, originals, models, out = map(pathlib.Path, sys.argv[1:5])
part, parts = map(int, sys.argv[5:7]) if len(sys.argv) > 5 else (0, 1)
people = [p for p in sorted(photos.iterdir()) if p.is_dir()][part::parts]
files = [f for p in people for f in sorted(p.glob("*.jpg"))[:2]]
detector = session(originals / "buffalo_l/det_10g.onnx")
names, points, faces = [], [], []
for file in files:
    image = cv2.imread(str(file))
    found = find(detector, image)
    if found is not None:
        names.append(file.name)
        points.append(found)
        faces.append(align(image, found))
faces = np.stack(faces).astype(np.float32)
saved = {"names": names, "points": points}
print(f"{len(names)} faces in {len(files)} photos")
for key, path in (("r50", "buffalo_l/w600k_r50.onnx"), ("mbf", "buffalo_sc/w600k_mbf.onnx")):
    if not (models / f"{key}.mlpackage").exists():
        continue
    original = session(originals / path)
    want = np.concatenate([ask(original, ((x[None] - 127.5) / 127.5).transpose(0, 3, 1, 2))[0] for x in faces])
    saved[key] = want
    for unit in ("CPU_ONLY", "ALL"):
        model = ct.models.MLModel(str(models / f"{key}.mlpackage"), compute_units=ct.ComputeUnit[unit])
        cos = cosines(want, np.concatenate([model.predict({"pixels": x[None]})["result"] for x in faces]))
        print(f"{key} {unit}: worst cosine {cos.min():.5f}, median {np.median(cos):.5f}")
np.savez(out, **saved)
