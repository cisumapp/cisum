import glob, json, os, time
from beat_this.inference import File2Beats
import numpy as np
f2b = File2Beats(checkpoint_path="final0.ckpt", device="cpu", dbn=False)
out = {}
for p in sorted(glob.glob("wav/*.wav")):
    t = time.time()
    beats, down = f2b(p)
    n = os.path.basename(p)[:-4]
    ibi = np.diff(beats)
    bpm = 60 / np.median(ibi) if len(ibi) else 0
    out[n] = {"beats": [float(x) for x in beats], "downbeats": [float(x) for x in down], "bpm": float(bpm), "sec": time.time() - t}
    print(n, round(bpm, 1), len(beats), round(time.time() - t, 1), flush=True)
json.dump(out, open("ref.json", "w"))
