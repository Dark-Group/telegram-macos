"""Joins the two anti-spoofing models of Silent-Face-Anti-Spoofing (Apache-2.0) into one Core ML model.

convert_live.py FOLDER TARGETS   FOLDER has the two .pth files and MiniFASNet.py of that project

The Core ML model takes two pictures, RGB pixels from 0 to 255, shape 1 x 80 x 80 x 3: "near" and "wide".
It answers with 258 numbers: for each of the two models 128 features and the share of "real".
"""
import importlib.util
import pathlib
import re
import sys

import coremltools as ct
import numpy as np
import torch

sys.dont_write_bytecode = True
MODELS = {
    "near": ("2.7_80x80_MiniFASNetV2.pth", "MiniFASNetV2"),
    "wide": ("4_0_0_80x80_MiniFASNetV1SE.pth", "MiniFASNetV1SE"),
}


class Tail(torch.nn.Module):
    def __init__(self, last):
        super().__init__()
        self.last = last

    def forward(self, features):
        return torch.cat([features, torch.softmax(self.last(features), 1)[:, 1:2]], 1)


class Live(torch.nn.Module):
    def __init__(self, near, wide):
        super().__init__()
        self.near, self.wide = near, wide

    def forward(self, near, wide):
        return torch.cat([m(x.permute(0, 3, 1, 2).flip(1)) for m, x in ((self.near, near), (self.wide, wide))], 1)


def load(folder, name):
    file, kind = MODELS[name]
    spec = importlib.util.spec_from_file_location("minifasnet", folder / "MiniFASNet.py")
    code = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(code)
    weights = torch.load(folder / file, map_location="cpu", weights_only=True)
    network = getattr(code, kind)(conv6_kernel=(5, 5))
    network.load_state_dict({re.sub(r"\.se_(fc|bn)", r".se_module.\1", k.removeprefix("module.")): v for k, v in weights.items()})
    network.prob = Tail(network.prob)
    return network.eval()


if __name__ == "__main__":
    folder, targets = map(pathlib.Path, sys.argv[1:3])
    model = Live(*(load(folder, name) for name in MODELS)).eval()
    examples = [torch.rand(1, 80, 80, 3) * 255 for _ in MODELS]
    ct.convert(
        torch.jit.trace(model, examples),
        inputs=[ct.TensorType(name=name, shape=examples[0].shape, dtype=np.float32) for name in MODELS],
        outputs=[ct.TensorType(name="result", dtype=np.float32)],
        minimum_deployment_target=ct.target.macOS13,
    ).save(str(targets / "live.mlpackage"))
    ready = ct.models.MLModel(str(targets / "live.mlpackage"), compute_units=ct.ComputeUnit.CPU_ONLY)
    worst = 0
    for seed in range(40):
        noise = torch.rand(2, 3, 6, 6, generator=torch.manual_seed(seed)) * 255
        x = torch.nn.functional.interpolate(noise, (80, 80), mode="bicubic").clamp(0, 255).permute(0, 2, 3, 1)
        with torch.no_grad():
            want = model(x[:1], x[1:]).numpy()[0]
        got = ready.predict({"near": x[:1].numpy(), "wide": x[1:].numpy()})["result"][0]
        worst = max(worst, abs(want - got)[[128, 257]].max())
    print(f"live: largest difference of the answers from the original {worst:.4f}")
