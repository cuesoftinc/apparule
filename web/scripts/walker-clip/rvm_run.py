import sys, torch, cv2, numpy as np, os
src, out = sys.argv[1], sys.argv[2]
ratio = float(sys.argv[3]) if len(sys.argv) > 3 else 0.5
os.makedirs(out, exist_ok=True)
model = torch.jit.load("rvm.torchscript", map_location="cpu").eval()
cap = cv2.VideoCapture(src)
frames = []
while True:
    ok, f = cap.read()
    if not ok: break
    frames.append(cv2.cvtColor(f, cv2.COLOR_BGR2RGB))
print("frames", len(frames), frames[0].shape, flush=True)
def t(f): return torch.from_numpy(f).permute(2,0,1).float().div(255)[None]
rec = [None]*4
with torch.no_grad():
    # warm the recurrent state on the first frame, then run through
    for _ in range(6):
        _, _, *rec = model(t(frames[0]), *rec, ratio)
    for i, f in enumerate(frames):
        fgr, pha, *rec = model(t(f), *rec, ratio)
        a = (pha[0,0].numpy()*255).round().astype(np.uint8)
        cv2.imwrite(f"{out}/a{i:03d}.png", a)
        if i % 40 == 0: print(i, flush=True)
