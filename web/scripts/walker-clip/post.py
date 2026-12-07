import cv2, numpy as np, json, os, sys
H_OUT = int(sys.argv[1]) if len(sys.argv) > 1 else 720
SRC = sys.argv[2]
WORK = sys.argv[3]
os.chdir(WORK)
cap = cv2.VideoCapture(SRC)
frames = []
while True:
    ok, f = cap.read()
    if not ok: break
    frames.append(f)
# The skirt edge of the matte shreds after frame 137, so the cut-out stops there.
frames = frames[:138]
N = len(frames); H, W = frames[0].shape[:2]
print(N, W, H)
def smooth(x):
    return x*x*(3-2*x)
alphas = []
for i in range(N):
    a = cv2.imread(f'alpha/a{i:03d}.png', 0).astype(np.float32)/255
    # clear the haze, keep soft edge, pull the edge in a touch to lose the carpet halo
    raw = a
    a = np.clip((a-0.32)/(0.86-0.32), 0, 1)
    # the skirt's shadowed folds come out semi-transparent: a harder curve from the hips down
    hard = np.clip((raw-0.55)/(0.92-0.55), 0, 1)
    ramp = smooth(np.clip((np.arange(H)/H - 0.5)/0.12, 0, 1))[:, None]
    a = a*(1-ramp) + hard*ramp
    # drop detached specks of train and carpet
    n, lab, stats, _ = cv2.connectedComponentsWithStats((a>0.25).astype(np.uint8), connectivity=8)
    keep = np.zeros(n, np.uint8)
    for k in range(1, n):
        if stats[k, cv2.CC_STAT_AREA] >= 6000: keep[k] = 1
    a *= cv2.dilate(keep[lab], np.ones((5,5),np.uint8)).astype(np.float32)
    a = cv2.erode(a, np.ones((3,3),np.uint8))
    a = cv2.GaussianBlur(a, (0,0), 1.1)
    alphas.append(a)
# The red gown trails over a red carpet, so below the knees the matte frays into smears and
# holes. There it is rebuilt from its own silhouette: holes filled, thin smears opened away, the
# outline smoothed, a five-frame vote against flicker, then the same soft edge as above.
HEM_TOP, HEM_BLEND = 0.6, 0.06
def silhouette(a):
    m = (a > 0.45).astype(np.uint8)
    outside = m.copy()
    cv2.floodFill(outside, np.zeros((H + 2, W + 2), np.uint8), (0, 0), 2)
    m[outside == 0] = 1
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (9, 9)))
    m = (cv2.GaussianBlur(m.astype(np.float32), (0, 0), 4.0) > 0.5).astype(np.uint8)
    n, lab, stats, _ = cv2.connectedComponentsWithStats(m, connectivity=8)
    big = np.zeros(n, np.uint8)
    big[1:] = stats[1:, cv2.CC_STAT_AREA] >= 6000
    return big[lab].astype(np.float32)
shapes = [silhouette(a) for a in alphas]
hem_w = smooth(np.clip((np.arange(H) / H - HEM_TOP) / HEM_BLEND, 0, 1))[:, None]
xs = np.linspace(0, 1, W)
side_fade = smooth(np.clip(np.minimum(xs, 1 - xs) / 0.07, 0, 1))[None, :]
for i in range(N):
    votes = np.mean(shapes[max(0, i - 2):i + 3], axis=0)
    hem = cv2.GaussianBlur((votes > 0.5).astype(np.float32), (0, 0), 1.4)
    # the frame cuts the train at both sides: fade it out there
    alphas[i] = (alphas[i] * (1 - hem_w) + hem * hem_w) * side_fade
# union bbox
ys=[];xs_=[]
for a in alphas:
    m=a>0.05
    r=np.where(m.any(1))[0]; c=np.where(m.any(0))[0]
    ys.append((r[0],r[-1])); xs_.append((c[0],c[-1]))
y0=int(max(0,min(y[0] for y in ys)-6)); y1=H; x0=0; x1=W
print('crop', x0,x1,y0,y1)
CH=y1-y0; CW=x1-x0
scale=H_OUT/CH
OW=int(round(CW*scale/2)*2); OH=H_OUT
os.makedirs('rgba',exist_ok=True)
metrics=[]
def bleed(img, m):
    # push foreground colours outwards so edge filtering never sees the old background
    img=img.astype(np.float32); m=(m>0.5).astype(np.float32)
    out=img*m[...,None]; w=m.copy()
    for s in (2,5,12,30):
        num=cv2.GaussianBlur(out,(0,0),s); den=cv2.GaussianBlur(w,(0,0),s)
        fill=num/np.maximum(den[...,None],1e-4)
        hole=(w<0.5)
        known=(den>1e-3)&hole
        out[known]=fill[known]; w[known]=1
    return out
for i,(f,a) in enumerate(zip(frames,alphas)):
    core=(a>0.5).astype(np.float32)
    filled=bleed(f,core)
    keep=(a>0.05)[...,None]
    rgb=np.where(core[...,None]>0, f.astype(np.float32), filled)
    rgba=np.dstack([rgb, (a*255)[...,None]])
    crop=rgba[y0:y1,x0:x1]
    small=cv2.resize(crop,(OW,OH),interpolation=cv2.INTER_AREA)
    cv2.imwrite(f'rgba/f{i:03d}.png', np.clip(small,0,255).astype(np.uint8))
    m=a>0.5
    rows=np.where(m.any(1))[0]
    top=rows[0]; bot=rows[-1]
    mid=m[int(top+0.25*(bot-top)):int(top+0.55*(bot-top))]
    cols=np.where(mid.any(0))[0]
    cx=float(np.average(np.arange(W), weights=mid.sum(0)+1e-6))
    metrics.append([float(top), float(bot), cx])
json.dump({'w':W,'h':H,'crop':[int(x0),int(y0),int(x1),int(y1)],'out':[OW,OH],'fps':24,'frames':metrics}, open('metrics.json','w'))
print('done', OW, OH)
