// SPDX-License-Identifier: GPL-3.0-or-later
// Node 22 with --experimental-strip-types or newer Node with native TS.
import test from 'node:test';
import assert from 'node:assert/strict';
import {Group, Vector3} from 'three';
import {color, foil, sectionPoint} from '../tools/modeler/geometry.ts';

test('rounded-square sections meet exactly on both axes',()=>{
  for(const k of [.315,.641,.825,1]){
    const r=[.178,1.067,-.74634,.839,0,k];
    assert.deepEqual(sectionPoint(r,-Math.PI),sectionPoint(r,Math.PI));
    assert.equal(sectionPoint(r,-Math.PI)[0],0);
    const mid=(r[2]+r[3])/2;
    for(const a of [-Math.PI/2,Math.PI/2])assert.equal(sectionPoint(r,a)[1],mid);
  }
});

function closedWing(options, side, ribs) {
  const {geometry}=foil(new Group(),color('#aaa'),ribs,side,options);
  const point=i=>new Vector3().fromBufferAttribute(geometry.attributes.position,i);
  const indices=geometry.index.array;
  // The end caps keep their own vertices, so the rim stays sharp when it is
  // shaded. They still have to lie on the same points.
  const welded=new Map();
  const at=i=>{
    const key=point(i).toArray().map(v=>Math.round(v*1e6)).join();
    if(!welded.has(key))welded.set(key,welded.size);
    return welded.get(key);
  };
  const edges=new Map();
  let volume=0;
  for(let k=0;k<indices.length;k+=3){
    const [a,b,c]=indices.subarray(k,k+3);
    volume+=point(a).dot(point(b).cross(point(c)))/6;
    const [p,q,r]=[a,b,c].map(at);
    for(const [u,v] of [[p,q],[q,r],[r,p]]){
      const key=Math.min(u,v)+','+Math.max(u,v);
      const counts=edges.get(key)??[0,0];
      counts[u<v?0:1]++;
      edges.set(key,counts);
    }
  }
  // Every edge, including the narrow leading and trailing faces, is
  // shared by exactly two triangles and traversed in opposite directions.
  for(const [key,count] of edges)assert.deepEqual(count,[1,1],'edge '+key);
  assert.ok(volume>0,'the closed skin must face outward');
}

for(const side of [-1,1]){
  const ribs=[[.75,-1.77,3.81,-.28,.2],[1.58,-.7,3.77,-.32,.14],[2.46,.39,3.66,-.36,.1]];
  const fin=[[1.2,2.37,5.82,.02,.195],[1.9,3.67,6.12,.08,.146],[2.7,4.51,6.42,.19,.089]];
  test('tapered wing panels, side '+side,()=>{
    for(const [front,rear] of [[0,.114],[.116,.805],[.807,1]]){
      closedWing({front,rear,uvScale:4.875},side,ribs);
    }
  });
  test('inclined fins and moving rudder, side '+side,()=>{
    closedWing({vertical:true,incline:[.181,.188,.199]},side,fin);
    for(const moving of [false,true]){
      closedWing({vertical:true,axis:[[.02,1.2,5.03],[.19,2.7,5.87]],moving},side,fin);
    }
  });
}
