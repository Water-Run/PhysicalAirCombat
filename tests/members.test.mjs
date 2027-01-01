// SPDX-License-Identifier: GPL-3.0-or-later
// Node 22 with --experimental-strip-types or newer Node with native TS.
import test from 'node:test';
import assert from 'node:assert/strict';
import {runsBeside} from '../tools/modeler/geometry.ts';

const close=(a,b)=>a.forEach((v,k)=>assert.ok(Math.abs(v-b[k])<1e-9,a+' is not '+b));

test('a rib stops on both sides of a case and runs on past it',()=>{
  const box=[[0,0,1],[.2,.1,.3]];
  const runs=runsBeside([[0,0,0],[0,0,2]],.05,[box]);
  assert.equal(runs.length,2);
  close(runs[0][1],[0,0,.65]);close(runs[1][0],[0,0,1.35]);
  for(const run of runs)for(const p of run)assert.ok(Math.abs(p[2]-1)>=.35-1e-9);
});
test('a member clear of every case comes back whole',()=>{
  const path=[[.3,0,0],[.3,0,1],[.3,.2,2]];
  assert.deepEqual(runsBeside(path,.05,[[[0,0,1],[.2,.1,.3]]]),[path]);
  assert.deepEqual(runsBeside(path,.05,[]),[path]);
});
test('a ring opens where the case stands in it',()=>{
  const ring=Array.from({length:37},(_,i)=>[Math.sin(i*Math.PI/18),Math.cos(i*Math.PI/18),0]);
  const runs=runsBeside(ring,.01,[[[1,0,0],[.15,.2,.1]]]);
  assert.equal(runs.length,2);
  for(const p of runs.flat())assert.ok(Math.abs(p[0]-1)>=.16-1e-9||Math.abs(p[1])>=.21-1e-9);
  // Both loose ends stand at the case, so the rest of the ring is one piece each side.
  assert.ok(runs[0].at(-1)[1]>.2&&runs[1][0][1]<-.2);
});
test('nothing is left of a member inside a case, and scraps are dropped',()=>{
  assert.deepEqual(runsBeside([[0,0,.9],[0,0,1.1]],0,[[[0,0,1],[.2,.1,.3]]]),[]);
  assert.deepEqual(runsBeside([[0,0,.68],[0,0,1.1]],0,[[[0,0,1],[.2,.1,.3]]]),[]);
});
