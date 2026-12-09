import torch, coremltools as ct, numpy as np, beat_this.inference as i

import beat_this.model.beat_tracker as bt
from einops import rearrange
def _sum_forward(self, x):
    bd = self.beat_downbeat_lin(x)
    beat, down = bd[..., 0], bd[..., 1]
    return {"beat": beat + down, "downbeat": down}
bt.SumHead.forward = _sum_forward

import rotary_embedding_torch.rotary_embedding_torch as rr
def _rot_forward(self, t, seq_len=None, offset=0):
    f = t.to(self.freqs.dtype).unsqueeze(-1) * self.freqs
    return f.repeat_interleave(2, dim=-1)
orig_forward = rr.RotaryEmbedding.forward
m = i.load_model("final0.ckpt", "cpu").eval()
class W(torch.nn.Module):
    def __init__(s, m): super().__init__(); s.m = m
    def forward(s, x):
        o = s.m(x); return o["beat"], o["downbeat"]
w = W(m).eval()
xx=torch.randn(1,1500,128)
with torch.no_grad(): ob=w(xx)
rr.RotaryEmbedding.forward=_rot_forward
with torch.no_grad(): pb=w(xx)
print('patched vs original max diff', (ob[0]-pb[0]).abs().max().item(), (ob[1]-pb[1]).abs().max().item())
x = torch.randn(1, 1500, 128)
tr = torch.jit.trace(w, x, strict=False, check_trace=False)
ml = ct.convert(tr, inputs=[ct.TensorType(name="spect", shape=(1, 1500, 128))],
    outputs=[ct.TensorType(name="beat"), ct.TensorType(name="downbeat")],
    convert_to="mlprogram", compute_precision=ct.precision.FLOAT16,
    minimum_deployment_target=ct.target.iOS17)
ml.save("BeatThis.mlpackage")
with torch.no_grad(): rb, rd = w(x)
p = ml.predict({"spect": x.numpy()})
print(list(p.keys()))
