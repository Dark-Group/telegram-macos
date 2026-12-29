"""Fits the last layer of the liveness model to this camera, from recordings that FaceLab turned into numbers.

train_live.py OUT.json NUMBERS.jsonl ...   files whose name starts with "me" show the live user, all others show fakes

OUT.json belongs next to the models. It is made from pictures of one person: never commit it.
"""
import base64
import json
import pathlib
import sys

import numpy as np
import torch

STRENGTH = 0.001


def read(path):
    rows = [json.loads(line) for line in open(path)]
    rows = [r for r in rows if r.get("features") and r["sample"]["faces"] == 1 and r["sample"]["brightness"] > 35]
    return np.stack([np.frombuffer(base64.b64decode(r["features"]), "<f4") for r in rows])


def fit(groups):
    x = np.concatenate([g for _, g in groups])
    live = np.concatenate([np.full(len(g), is_live) for is_live, g in groups])
    weight = np.concatenate([np.full(len(g), 1 / len(g) / sum(k == is_live for k, _ in groups)) for is_live, g in groups])
    mean, spread = x.mean(0), x.std(0) + 1e-3
    a, y, w = (torch.tensor(v, dtype=torch.float64) for v in ((x - mean) / spread, live.astype(float), weight / weight.sum()))
    slope, start = torch.zeros(a.shape[1], dtype=torch.float64, requires_grad=True), torch.zeros(1, dtype=torch.float64, requires_grad=True)
    optimizer = torch.optim.LBFGS([slope, start], max_iter=300, line_search_fn="strong_wolfe")

    def step():
        optimizer.zero_grad()
        error = torch.nn.functional.binary_cross_entropy_with_logits(a @ slope + start, y, reduction="none")
        loss = (error * w).sum() + STRENGTH * (slope ** 2).sum()
        loss.backward()
        return loss

    optimizer.step(step)
    weights = slope.detach().numpy() / spread
    return weights, start.item() - float(weights @ mean)


if __name__ == "__main__":
    files = [pathlib.Path(p) for p in sys.argv[2:]]
    weights, bias = fit([(f.name.startswith("me"), read(f)) for f in files])
    json.dump({"weights": [round(float(v), 6) for v in weights], "bias": round(bias, 6)}, open(sys.argv[1], "w"))
    print(f"{len(files)} recordings, {len(weights)} weights")
