// SPDX-License-Identifier: GPL-3.0-or-later
// Bake the same TypeScript helpers as the aircraft exporter. Only the
// temporary module built by this test is removed when its import resolves.
import {build} from 'esbuild';
import {Group,MeshStandardMaterial,Vector3} from 'three';
import {mkdtempSync,mkdirSync,unlinkSync,rmdirSync} from 'node:fs';
import path from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import test from 'node:test';
import assert from 'node:assert/strict';

const root=fileURLToPath(new URL('../',import.meta.url));
const base=path.join(root,'local','bake');
mkdirSync(base,{recursive:true});
const folder=mkdtempSync(path.join(base,'panels-'));
const outfile=path.join(folder,'panels.mjs');
await build({entryPoints:[path.join(root,'tools/modeler/bays.ts')],bundle:true,packages:'external',
  format:'esm',platform:'node',target:'node22',outfile});
const {contourPanel,profilePanel}=await import(pathToFileURL(outfile).href);
unlinkSync(outfile);
rmdirSync(folder);

function check(group){
  const flux=new Map();
  let volume=0;
  for(const obj of group.children){
    const {attributes,index}=obj.geometry;
    const xyz=i=>new Vector3().fromBufferAttribute(attributes.position,i);
    const norm=i=>new Vector3().fromBufferAttribute(attributes.normal,i);
    const vertex=i=>xyz(i).toArray().join(',');
    for(let i=0;i<index.count;i+=3){
      const [a,b,c]=index.array.subarray(i,i+3);
      volume+=xyz(a).dot(xyz(b).cross(xyz(c)))/6;
      for(const [u,v] of [[a,b],[b,c],[c,a]]){
        assert.ok(norm(u).lengthSq()>.99,'cancelled face normals');
        const x=vertex(u),y=vertex(v);
        const edge=x<y?x+' '+y:y+' '+x;
        const use=flux.get(edge)??[0,0];
        use[x<y?0:1]++;
        flux.set(edge,use);
      }
    }
  }
  for(const [edge,use] of flux)assert.deepEqual(use,[1,1],edge);
  assert.ok(volume>0,'outward orientation');
}
const material=new MeshStandardMaterial();
test('curved belly door has a single outward wall on each edge',()=>{
  const group=new Group();
  contourPanel(group,material,material,[0,0,0],-.21,.25,-.59,.59,
      (x,z)=>.17*x*x-.021*z,.021,12,9);
  check(group);
});
for(const side of [-1,1])for(const face of [-1,1]){
  test('profiled airbrake rim, panel '+side+' surface '+face,()=>{
    const group=new Group();
    const rows=[-.3,.05,.53].map(z=>({z,
      pts:[0,.2,.37].map(x=>[side*x,face*(.6-.12*x-.04*z)]),
      nrm:[0,.2,.37].map(()=>[side*.12,face*.993])}));
    profilePanel(group,material,material,[0,0,0],rows,.017,.002);
    check(group);
  });
}
