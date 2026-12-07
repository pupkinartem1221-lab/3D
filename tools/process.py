import numpy as np, json, base64, os
from scipy import ndimage as ndi
from PIL import Image
d=np.load('raw.npz');V=d['V'].copy();T=d['T'];F=d['F'];FM=d['FM'];names=list(d['names'])
FLOOR=-2.4575; V[:,1]-=FLOOR
CELL0=0.05; x00,z00=V[:,0].min(),V[:,2].min()
# main room rect in raw-grid cells x 18..165, z 76..170
cx=x00+(18+165)/2*CELL0; cz=z00+(76+170)/2*CELL0
V[:,0]-=cx; V[:,2]-=cz
print('room center shift',cx,cz)
# crop box (world, after centering) -- main room + margin
xmin=x00-cx+14*CELL0; xmax=x00-cx+170*CELL0; zmin=z00-cz+70*CELL0; zmax=z00-cz+176*CELL0
print('crop',xmin,xmax,zmin,zmax)
t=V[F]; c=t.mean(1)
keep=(c[:,0]>xmin)&(c[:,0]<xmax)&(c[:,2]>zmin)&(c[:,2]<zmax)&(t[:,:,1].max(1)<3.0)&(t[:,:,1].min(1)>-0.25)
# remove small disconnected islands
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
Fk=F[keep]
_,weld=np.unique(np.round(V/0.002).astype(np.int64),axis=0,return_inverse=True); weld=weld.ravel()
Fk=weld[Fk]
e=np.r_[Fk[:,[0,1]],Fk[:,[1,2]],Fk[:,[2,0]]]
g=coo_matrix((np.ones(len(e)),(e[:,0],e[:,1])),shape=(len(V),len(V)))
nc,lab=connected_components(g,directed=False)
fl=lab[Fk[:,0]]; cnt=np.bincount(fl)
good=cnt[fl]>=300
print('faces kept',keep.sum(),'after islands',good.sum(),'of',len(F))
kidx=np.where(keep)[0][good]
F2=F[kidx];FM2=FM[kidx];c2=c[kidx]
UPPER=2.30
upper=c2[:,1]>UPPER
os.makedirs('out',exist_ok=True)
# textures -> 2048 jpg
mtl=open('/home/user/3D/model/07.12.2026.mtl').read().split('newmtl ')[1:]
texmap={}
for blk in mtl:
    nm=blk.split()[0]; tex=[l.split()[1] for l in blk.splitlines() if l.startswith('map_Kd')][0]
    texmap[nm]=tex
with open('out/room.mtl','w') as f:
    for i,nm in enumerate(names):
        im=Image.open('/home/user/3D/model/'+texmap[nm]).convert('RGB')
        im=im.resize((im.width//2,im.height//2),Image.LANCZOS)
        fn=f'room_tex{i+1}.jpg'; im.save('out/'+fn,quality=86,optimize=True,progressive=False)
        f.write(f'newmtl {nm}\nKd 1 1 1\nmap_Kd {fn}\n\n')
used=np.unique(F2); remap=-np.ones(len(V),int); remap[used]=np.arange(len(used))
with open('out/room.obj','w') as f:
    f.write('mtllib room.mtl\n')
    f.write(''.join(f'v {x:.4f} {y:.4f} {z:.4f}\n' for x,y,z in V[used]))
    f.write(''.join(f'vt {u:.5f} {v:.5f}\n' for u,v in T[used]))
    for part,pm in (('main',~upper),('upper',upper)):
        for i,nm in enumerate(names):
            s=pm&(FM2==i)
            if not s.any(): continue
            f.write(f'o {part}_{i+1}\nusemtl {nm}\n')
            ff=remap[F2[s]]+1
            f.write(''.join(f'f {a}/{a} {b}/{b} {c}/{c}\n' for a,b,c in ff))
print('upper faces',upper.sum(),'main',(~upper).sum())
np.savez('clean.npz',V=V,F2=F2)

# ---------- navigation grid -------------
t=V[F2];a=np.linalg.norm(np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0]),axis=1)/2
rng=np.random.default_rng(1)
n=np.maximum(1,rng.poisson(a/(0.015**2))).astype(int); fi=np.repeat(np.arange(len(F2)),n)
r1=rng.random(len(fi));r2=rng.random(len(fi));s=np.sqrt(r1)
P=t[fi,0]*(1-s)[:,None]+t[fi,1]*(s*(1-r2))[:,None]+t[fi,2]*(s*r2)[:,None]
CELL=0.05
gx0=np.floor(xmin/CELL)*CELL; gz0=np.floor(zmin/CELL)*CELL
W=int(np.ceil((xmax-gx0)/CELL))+1; H=int(np.ceil((zmax-gz0)/CELL))+1
ix=np.clip(((P[:,0]-gx0)/CELL).astype(int),0,W-1); iz=np.clip(((P[:,2]-gz0)/CELL).astype(int),0,H-1); y=P[:,1]
def count(lo,hi):
    m=np.zeros((H,W),int);q=(y>=lo)&(y<hi);np.add.at(m,(iz[q],ix[q]),1);return m
floor=count(-0.15,0.10)>0
obst=count(0.20,1.55)>=3
obst=ndi.binary_opening(obst,iterations=1)|(count(0.20,1.55)>=12)
lab_,nl=ndi.label(obst); sz=ndi.sum(obst,lab_,range(1,nl+1)); obst=np.isin(lab_,np.where(sz>=6)[0]+1)
room=ndi.binary_fill_holes(ndi.binary_closing(floor|obst,iterations=4))
room=ndi.binary_erosion(room,iterations=1)
# block tail/hallway: rows below main wall line
zwall=z00-cz+78*CELL0
rows=np.arange(H)*CELL+gz0
room[rows<zwall,:]=False
yy,xx=np.mgrid[-5:6,-5:6]; disk=(xx**2+yy**2)<=4.0**2
walk=room&~ndi.binary_dilation(obst,structure=disk)
walk=ndi.binary_erosion(walk|~room,structure=disk[2:-2,2:-2]) & walk if False else walk
# room boundary also needs radius margin
walk&=ndi.binary_erosion(room,structure=disk)
lab_,nl=ndi.label(walk); sz=ndi.sum(walk,lab_,range(1,nl+1)); walk=lab_==(np.argmax(sz)+1)
camblock=ndi.binary_dilation(count(0.9,2.4)>=4,iterations=1)|~room
dist=ndi.distance_transform_edt(walk)
sz_,sx_=np.unravel_index(np.argmax(dist),dist.shape)
spawn=[gx0+(sx_+.5)*CELL, gz0+(sz_+.5)*CELL]
print('walk cells',walk.sum(),'area m2',walk.sum()*CELL*CELL,'spawn',spawn)
bandA=ndi.binary_dilation(count(0.15,0.9)>=4,iterations=1)
bandB=ndi.binary_dilation(count(0.9,1.6)>=4,iterations=1)
bandC=ndi.binary_dilation(count(1.6,2.5)>=4,iterations=1)
bits=(walk*1|bandB*2|room*4|bandA*8|bandC*16).astype(np.uint8)
json.dump({'x0':gx0,'z0':gz0,'cell':CELL,'w':W,'h':H,'spawn':spawn,'ceiling':2.78,
           'data':base64.b64encode(bits.tobytes()).decode()},open('out/nav.json','w'))
img=np.zeros((H,W,3),np.uint8); img[room]=[60,60,60]; img[obst&room]=[200,60,60]; img[walk]=[90,190,90]
img[sz_,sx_]=[255,255,0]
Image.fromarray(img[::-1]).resize((W*4,H*4),Image.NEAREST).save('/tmp/prev/nav.png')
