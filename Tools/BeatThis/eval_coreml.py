import glob, json, os, time, numpy as np, torch, soundfile as sf, soxr, coremltools as ct
from beat_this.preprocessing import LogMelSpect
from beat_this.inference import split_piece, aggregate_prediction
from beat_this.model.postprocessor import Postprocessor
ml = ct.models.MLModel("BeatThis.mlpackage", compute_units=ct.ComputeUnit.ALL)
spect = LogMelSpect(); post = Postprocessor("minimal", 50)
ref = json.load(open("ref.json"))
def fmeasure(a, b, tol=0.07):
    a, b = np.array(a), np.array(b)
    if len(a) == 0 or len(b) == 0: return 0.0
    tp = sum(np.min(abs(b - x)) <= tol for x in a)
    p, r = tp / len(b), tp / len(a); return 0 if p + r == 0 else 2 * p * r / (p + r)
rows = []
for p in sorted(glob.glob("wav/*.wav")):
    n = os.path.basename(p)[:-4]
    sig, sr = sf.read(p, dtype="float32")
    if sig.ndim == 2: sig = sig.mean(1)
    sig = soxr.resample(sig, in_rate=sr, out_rate=22050)
    S = spect(torch.tensor(sig, dtype=torch.float32))
    chunks, starts = split_piece(S, 1500, border_size=6, avoid_short_end=True)
    t = time.time(); preds = []
    for c in chunks:
        r = ml.predict({"spect": c.unsqueeze(0).numpy()})
        beat = r["beat"][0] if False else None
        preds.append({"beat": torch.tensor(r["beat"][0]), "downbeat": torch.tensor(r["downbeat"][0])})
    secs = time.time() - t
    b, d = aggregate_prediction(preds, starts, S.shape[0], 1500, 6, "keep_first", "cpu")
    beats, down = post(b, d)
    rb = ref[n]["beats"]
    f = fmeasure(rb, beats)
    ibi = np.diff(beats); med = np.median(ibi); k = ibi[abs(ibi - med) < .15 * med]
    rows.append((n, f, 60 / k.mean(), ref[n]["bpm"], len(beats), len(rb), secs))
    print(f"{n:18s} F1 vs torch {f:5.3f}  bpm {60/k.mean():6.1f}  beats {len(beats)}/{len(rb)}  coreml {secs:5.1f}s", flush=True)
print("mean F1", np.mean([r[1] for r in rows]), " mean secs", np.mean([r[6] for r in rows]))
