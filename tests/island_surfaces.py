# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare a height refinement against the previous district archive."""
import argparse
from collections import Counter,defaultdict
import csv
from hashlib import sha256
import math
from pathlib import Path
import struct
import sys
import zlib

import numpy as np

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
import street_pages


def pages(path):
    with street_pages.open_pages(path) as f:
        tag,n=struct.unpack("<4sI",f.read(8))
        assert tag==b"WL01"
        for _ in range(n):
            x,z,nv,ni,size,stored=struct.unpack("<ii4I",f.read(24))
            p=zlib.decompress(f.read(stored))
            assert len(p)==size==nv*40+ni*4
            xyz=np.frombuffer(p,"<f4",3*nv).reshape(-1,3)
            uv=np.frombuffer(p,"<f4",2*nv,24*nv).reshape(-1,2)
            normals=np.frombuffer(p,"<f4",3*nv,12*nv).reshape(-1,3)
            seed=np.frombuffer(p,"<f4",2*nv,32*nv).reshape(-1,2)[:,1]
            yield (x,z),xyz,uv,normals,seed,p[32*nv:]
        assert not f.read(1)


def compare(key,before,after,records):
    original=(before/(key+".blocks")).read_bytes()
    update=(after/(key+".blocks")).read_bytes()
    assert original[:40]==update[:40]
    a,b=[np.frombuffer(buf,"<f4",offset=40).reshape(-1,10) for buf in (original,update)]
    assert a.shape==b.shape
    assert np.array_equal(a[:,:4],b[:,:4]) and np.array_equal(a[:,5:],b[:,5:])
    changed=np.flatnonzero(a[:,4]!=b[:,4])
    assert np.array_equal(changed,sorted(records))
    assert (a[changed,9]==0.).all() and (b[changed,4]<a[changed,4]).all()
    assert ((b[changed,4]>=4.53)&(b[changed,4]<27.)).all()
    expect=defaultdict(dict)
    for k in changed:
        x,z,base,_,h,_,_,_,seed,_=b[k]
        tile=(math.floor(float(x)/2000.),math.floor(float(z)/2000.))
        assert float(seed) not in expect[tile]
        expect[tile][float(seed)]=(float(base),float(h))
        assert abs(records[k][0]-a[k,4])<.002 and abs(records[k][1]-h)<.002
    touched=0
    for old,new in zip(pages(before/(key+".walls")),pages(after/(key+".walls")),strict=True):
        tile,p,u,m,s,payload=old
        key2,q,v,n,t,payload2=new
        assert tile==key2 and payload==payload2 and np.array_equal(m,n)
        assert np.array_equal(p[:,::2],q[:,::2]) and np.array_equal(u[:,0],v[:,0])
        moved=(p[:,1]!=q[:,1])
        assert np.array_equal(u[~moved,1],v[~moved,1])
        assert np.array_equal(u[n[:,1]>.5,1],v[n[:,1]>.5,1])
        assert not np.any(moved&(p[:,1]<q[:,1]))
        codes=expect.pop(tile,{})
        assert set(map(float,t[moved]))==set(codes)
        for seed,(base,h) in codes.items():
            part=t==seed
            upper=part&moved
            lower=part&~moved
            assert upper.any() and lower.any()
            assert np.allclose(q[upper,1],base+h,atol=.003,rtol=0)
            assert np.allclose(q[lower,1],base-3.7,atol=.003,rtol=0)
            assert np.allclose(v[upper&(n[:,1]<.5),1],h,atol=.003,rtol=0)
        touched+=int(moved.sum())
    assert not expect
    a0,b0=[(root/(key+".cells")).read_bytes() for root in (before,after)]
    assert a0[:12]==b0[:12] and len(a0)==len(b0)
    for i in range(12,len(a0),28):
        assert a0[i:i+20]==b0[i:i+20] and a0[i+24:i+28]==b0[i+24:i+28]
        _,_,kind,k,n,ceiling,_=struct.unpack_from("<iiiIIff",b0,i)
        if kind!=4:
            assert a0[i:i+28]==b0[i:i+28]
            continue
        assert abs(ceiling-float(np.max(b[k:k+n,2]+b[k:k+n,4]))-2.45)<.002
    return touched


def audit(before,after,manifest):
    by_key=defaultdict(dict)
    changed=Counter()
    with manifest.open(encoding="ascii",newline="") as f:
        for row in csv.DictReader(f):
            name=row["name"]
            changed[Path(name).stem]+=1
            assert sha256((before/name).read_bytes()).hexdigest()==row["previous_sha256"]
            assert sha256((after/name).read_bytes()).hexdigest()==row["updated_sha256"]
    with manifest.with_name("roof-samples.csv").open(encoding="ascii",newline="") as f:
        for row in csv.DictReader(f):
            by_key[row["key"]][int(row["block"])]=float(row["before_m"]),float(row["after_m"])
    assert set(changed)==set(by_key)
    vertices=sum(compare(key,before,after,entries) for key,entries in by_key.items())
    print(len(changed),"sectors",sum(map(len,by_key.values())),"solids",vertices,"matching moved vertices")


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("before",type=Path)
    cli.add_argument("after",type=Path)
    cli.add_argument("manifest",type=Path)
    a=cli.parse_args()
    audit(a.before,a.after,a.manifest)
