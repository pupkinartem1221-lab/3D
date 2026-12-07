import numpy as np
def load(path='/home/user/3D/model/07.12.2026.obj'):
    V=[];T=[];F=[];FM=[];m=-1;names=[]
    for l in open(path):
        if l.startswith('v '): V.append(l.split()[1:4])
        elif l.startswith('vt '): T.append(l.split()[1:3])
        elif l.startswith('usemtl'): names.append(l.split()[1]); m+=1
        elif l.startswith('f '):
            p=l.split()[1:]; F.append([int(x.split('/')[0])-1 for x in p]); FM.append(m)
    return np.array(V,float),np.array(T,float),np.array(F),np.array(FM),names
