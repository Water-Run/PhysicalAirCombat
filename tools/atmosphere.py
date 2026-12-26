# SPDX-License-Identifier: GPL-3.0-or-later
"""Build periodic scalar fields used by the 3D atmosphere and surface shaders."""
from pathlib import Path
from scipy.ndimage import zoom
from scipy.spatial import cKDTree
import numpy as np

TARGET=Path(__file__).resolve().parents[1]/"data/atmosphere"


def smooth(rng,n,res,dim):
    lattice=rng.standard_normal((res,)*dim,dtype=np.float32)
    return zoom(lattice,n/res,order=3,mode='grid-wrap',grid_mode=True)


def worley(rng,n,count):
    # The point set lives in a periodic unit cube. Distances, including those
    # on opposite edges, are sampled with the same half-texel convention.
    centers=(rng.random((count,count,count,3)) +
             np.moveaxis(np.indices((count,)*3),0,-1)).reshape(-1,3)/count
    search=cKDTree(centers,boxsize=1.)
    field=np.empty((n,n,n),dtype=np.float32)
    for k in range(0,n,16):
        points=np.moveaxis(np.mgrid[k:k+16,0:n,0:n],0,-1)
        distance=search.query((points+.5)/n,workers=4)[0]*count
        field[k:k+16]=np.clip(1.-distance,0,1)
    return field


def write(name,x):
    x=np.clip(x*255.+.5,0,255).astype('uint8')
    (TARGET/name).write_bytes(x.tobytes(order='C'))
    print(name,x.shape,x.nbytes,flush=True)


def main():
    TARGET.mkdir(parents=True,exist_ok=True)
    rng=np.random.default_rng(19861018)
    n=128
    lattice=sum(smooth(rng,n,4*2**j,3)*(.526**j) for j in range(5))
    cells=[worley(rng,n,c) for c in (5,11,23,41)]
    density=.47+.172*lattice+.147*cells[0]
    lobes=.593*cells[0]+.297*cells[1]+.11*cells[2]
    erosion=.538*cells[1]+.30*cells[2]+.162*cells[3]
    write("cumulus.rgba",np.stack([density,lobes,erosion,cells[3]],axis=-1))
    f=sum(smooth(rng,1024,7*2**j,2)*(.613**j) for j in range(7))
    cirrus=sum(smooth(rng,1024,12*2**j,2)*(.62**j) for j in range(6))
    write("weather.rg",np.stack([.504+.187*f,.51+.183*cirrus],axis=-1))
    n=512
    rough=sum(smooth(rng,n,6*2**j,2)*(.64**j) for j in range(6))
    wind=sum(smooth(rng,n,9*2**j,2)*(.77**j) for j in range(6))
    dx,dy=np.gradient(wind)
    write("roughness.rgba",np.stack([.5+rough*.168,.5+dx*.87,.5+dy*.87,
                                   rng.random((n,n),dtype=np.float32)],axis=-1))
if __name__=="__main__":
    main()
