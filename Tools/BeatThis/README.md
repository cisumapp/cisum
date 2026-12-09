# Beat This! to Core ML (spike, 9 Dec 2026)

Converts the upstream Beat This! checkpoint (`final0.ckpt`, MIT code; download from the project's cloud link in its README) to `BeatThis.mlpackage`: fp16, input `spect` (1, 1500, 128) log-mel, outputs beat and downbeat logits per 20 ms frame. The model file is git-ignored.

Environment (Python 3.11): `torch==2.7.0 torchaudio==2.7.0 "numpy<2.3" coremltools soundfile soxr librosa` and `pip install https://github.com/CPJKU/beat_this/archive/main.zip`. Torch newer than 2.7 breaks coremltools 9.

- `convert.py`: trace and convert. Patches two things the converter cannot trace: the rotary embedding's ellipsis `einsum`, and the sum head's autocast check. The patched PyTorch output is checked against the original before converting.
- `reference.py`: run the PyTorch model over `wav/*.wav` into `ref.json`.
- `eval_coreml.py`: the whole pipeline with the Core ML model (mel, 1500-frame chunks with 6-frame borders, peak picking) scored against `ref.json`.

Pipeline the Swift port must reproduce: mono, 22050 Hz, mel n_fft 1024, hop 441, 128 bins, 30 to 11000 Hz, slaney scale, power 1, window-normalised, `log1p(1000 x)`; chunks of 1500 frames overlapping by 12; peaks are the maxima within 7 frames with logit above 0.
