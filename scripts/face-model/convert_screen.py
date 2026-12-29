"""Saves the object detector D-FINE small (Apache-2.0) as a Core ML model that finds phones and screens.

convert_screen.py FOLDER TARGETS   FOLDER has config.json and model.safetensors of ustc-community/dfine-small-obj2coco

The Core ML model takes a picture of 640 x 640 (stretched to a square).
It answers with 300 rows: middle x, middle y, width, height (shares of the picture) and how sure it is of a phone or screen.
"""
import pathlib
import sys

import coremltools as ct
import numpy as np
import torch
from transformers import DFineForObjectDetection

SIDE = 640
SCREENS = [62, 63, 65, 67]


def freeze(owner, name, example):
    """Replaces a function that depends only on the picture size by its answer."""
    original, answers = getattr(owner, name), []

    def once(*inputs, **options):
        answers.append(original(*inputs, **options))
        return answers[-1]

    setattr(owner, name, once)
    example()
    fixed = [a if isinstance(a, tuple) else (a,) for a in answers]
    is_tuple = isinstance(answers[0], tuple)
    constants = [tuple(t.clone().detach() for t in a) for a in fixed]
    setattr(owner, name, lambda *_, **__: constants[0] if is_tuple else constants[0][0])


def linear(x, weight, bias=None, original=torch.nn.functional.linear):
    """Core ML knows only two-dimensional weights."""
    return (x @ weight.unsqueeze(1)).squeeze(-1) if weight.dim() == 1 else original(x, weight, bias)


class Screens(torch.nn.Module):
    def __init__(self, folder):
        super().__init__()
        self.network = DFineForObjectDetection.from_pretrained(folder, use_safetensors=True).eval()

    def forward(self, pixels):
        found = self.network(pixel_values=pixels, return_dict=True)
        return torch.cat([found.pred_boxes, found.logits[:, :, SCREENS].sigmoid().amax(2, keepdim=True)], 2)


if __name__ == "__main__":
    folder, targets = map(pathlib.Path, sys.argv[1:3])
    torch.nn.functional.linear = linear
    model = Screens(folder).eval()
    example = torch.rand(1, 3, SIDE, SIDE)
    with torch.no_grad():
        for owner in model.modules():
            if type(owner).__name__ == "DFineSinePositionEmbedding":
                freeze(owner, "forward", lambda: model(example))
        freeze(model.network.model, "generate_anchors", lambda: model(example))
        traced = torch.jit.trace(model, example, check_trace=False)
    ct.convert(
        traced,
        inputs=[ct.ImageType(name="picture", shape=example.shape, scale=1 / 255, color_layout=ct.colorlayout.RGB)],
        outputs=[ct.TensorType(name="result", dtype=np.float32)],
        minimum_deployment_target=ct.target.macOS13,
    ).save(str(targets / "screen.mlpackage"))
