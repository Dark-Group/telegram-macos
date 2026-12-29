#!/bin/sh
# Builds the Core ML models of the face check.
# Recognition: InsightFace w600k_r50, already on this Mac. Its weights are licensed for non-commercial
# research only: never commit them, publish them or put them into an app that is given to other people.
# Liveness: two models of Silent-Face-Anti-Spoofing (Apache-2.0), 3.7 MB, downloaded once.
# Phones and screens around the face: D-FINE small (Apache-2.0), 42 MB, downloaded once.
#
# Everything is written outside the repository. The app loads the models from TARGET at run time
# and works without them; the face check is then not available.
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)/face-model"
WORK="$HOME/Library/Caches/MessengerFaceModel"
TARGET="$HOME/Library/Application Support/org.darkgroup.messenger/FaceModels"
FACE="$HOME/.insightface/models/buffalo_l/w600k_r50.onnx"
SCREEN="https://huggingface.co/ustc-community/dfine-small-obj2coco/resolve/2b548d12a7623d674bb2aa2bf24022ce090b7736"
LIVE="https://raw.githubusercontent.com/minivision-ai/Silent-Face-Anti-Spoofing/b6d5f04ad78778917853b25c778acef6d5626d15"

check() {
    echo "$2  $1" | shasum -a 256 -c - >/dev/null || { echo "wrong or missing file: $1" >&2; exit 1; }
}
check "$FACE" 4c06341c33c2ca1f86781dab0e829f88ad5b64be9fba56e56bc9ebdefc619e43

fetch() {
    [ -f "$WORK/$1" ] || curl -sL --fail -o "$WORK/$1" "$2/$(basename "$1")"
    check "$WORK/$1" "$3"
}
mkdir -p "$WORK/live" "$WORK/screen" "$WORK/models" "$TARGET"
fetch live/2.7_80x80_MiniFASNetV2.pth "$LIVE/resources/anti_spoof_models" a5eb02e1843f19b5386b953cc4c9f011c3f985d0ee2bb9819eea9a142099bec0
fetch live/4_0_0_80x80_MiniFASNetV1SE.pth "$LIVE/resources/anti_spoof_models" 84ee1d37d96894d5e82de5a57df044ef80a58be2b218b5ed7cdfd875ec2f5990
fetch live/MiniFASNet.py "$LIVE/src/model_lib" e498c4ec5e1ddfaba62b941a126c19d65aa564999f3309661fe43ee8bf38acd7
fetch screen/config.json "$SCREEN" a8e3c1ecda6040f54c27834b3f79c0d05181c77a70555262228924cec2aee59e
fetch screen/model.safetensors "$SCREEN" 8ff4a8332cf9507209fa443058d00752ebfede3f8cb497b91d4238369e3a57f7

if [ ! -x "$WORK/venv/bin/python" ]; then
    echo "Installing the conversion tools into $WORK/venv (about 160 MB to download, 600 MB on disk)"
    python3.12 -m venv "$WORK/venv"
fi
"$WORK/venv/bin/python" -c "import coremltools, onnx, torch, transformers" 2>/dev/null || {
    if command -v uv >/dev/null; then
        uv pip install --python "$WORK/venv/bin/python" -r "$HERE/requirements.txt"
    else
        "$WORK/venv/bin/python" -m ensurepip
        "$WORK/venv/bin/python" -m pip install -r "$HERE/requirements.txt"
    fi
}

"$WORK/venv/bin/python" -W ignore "$HERE/convert.py" "$FACE" "$WORK/models/r50.mlpackage" 112 127.5 127.5
"$WORK/venv/bin/python" -W ignore "$HERE/convert_live.py" "$WORK/live" "$WORK/models"
"$WORK/venv/bin/python" -W ignore "$HERE/convert_screen.py" "$WORK/screen" "$WORK/models"
for name in r50 live screen; do
    rm -rf "$TARGET/$name.mlmodelc"
    xcrun coremlcompiler compile "$WORK/models/$name.mlpackage" "$TARGET" >/dev/null
done
chmod -R go-rwx "$TARGET"
du -sh "$TARGET"/*
