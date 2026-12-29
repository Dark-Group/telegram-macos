"""Rebuilds an ONNX graph in PyTorch and saves it as a Core ML model.

convert.py SOURCE.onnx TARGET.mlpackage SIDE MEAN SPREAD

The Core ML model takes RGB pixels from 0 to 255, shape 1 x SIDE x SIDE x 3, and scales them itself:
(value - MEAN) / SPREAD. The graph walker comes from another project of Dark Group (MIT).
"""
import sys

import coremltools as ct
import numpy as np
import onnx
import torch
import torch.nn.functional as F
from onnx import numpy_helper


class Network(torch.nn.Module):
    def __init__(self, source, mean, spread):
        super().__init__()
        graph = onnx.load(source).graph
        self.mean, self.spread = mean, spread
        self.slots = {}
        for i, weight in enumerate(graph.initializer):
            self.register_buffer(f"w{i}", torch.from_numpy(numpy_helper.to_array(weight).copy()))
            self.slots[weight.name] = f"w{i}"
        self.first = next(i.name for i in graph.input if i.name not in self.slots)
        self.last = graph.output[0].name
        self.nodes = [
            (n.op_type, list(n.input), n.output[0], {a.name: onnx.helper.get_attribute_value(a) for a in n.attribute})
            for n in graph.node
        ]

    def forward(self, pixels):
        values = {self.first: (pixels.permute(0, 3, 1, 2) - self.mean) / self.spread}

        def read(name):
            return values[name] if name in values else getattr(self, self.slots[name])

        for op, inputs, output, a in self.nodes:
            if op in ("Shape", "Gather", "Unsqueeze", "Concat"):
                continue
            if op in ("Reshape", "Flatten"):
                values[output] = read(inputs[0]).flatten(1)
                continue
            x, *rest = [read(n) for n in inputs]
            match op:
                case "Conv":
                    y = F.conv2d(x, *rest, stride=a["strides"], padding=a["pads"][:2],
                                 dilation=a["dilations"], groups=a["group"])
                case "BatchNormalization":
                    scale, bias, mean, variance = rest
                    y = F.batch_norm(x, mean, variance, scale, bias, False, 0.0, a["epsilon"])
                case "PRelu":
                    y = F.prelu(x, rest[0].flatten())
                case "Add":
                    y = x + rest[0]
                case "Mul":
                    y = x * rest[0]
                case "Relu":
                    y = torch.relu(x)
                case "Sigmoid":
                    y = torch.sigmoid(x)
                case "GlobalAveragePool":
                    y = x.mean((2, 3), keepdim=True)
                case "MatMul":
                    y = x @ rest[0]
                case "Gemm":
                    y = F.linear(x, *rest)
                case other:
                    raise SystemExit(f"unknown operation {other}")
            values[output] = y
        return values[self.last]


if __name__ == "__main__":
    source, target = sys.argv[1:3]
    side, mean, spread = int(sys.argv[3]), float(sys.argv[4]), float(sys.argv[5])
    example = torch.rand(1, side, side, 3) * 255
    traced = torch.jit.trace(Network(source, mean, spread).eval(), example)
    model = ct.convert(
        traced,
        inputs=[ct.TensorType(name="pixels", shape=example.shape, dtype=np.float32)],
        outputs=[ct.TensorType(name="result", dtype=np.float32)],
        minimum_deployment_target=ct.target.macOS13,
    )
    model.save(target)
