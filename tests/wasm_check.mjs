// SPDX-License-Identifier: GPL-3.0-or-later
import {resolve} from "node:path";
import {pathToFileURL} from "node:url";
import {readFile} from "node:fs/promises";
import assert from "node:assert/strict";
const create = (await import(pathToFileURL(resolve(process.argv[2]??"build-wasm/aircombat.mjs")))).default;
const wasm=await create({print:()=>{},printErr:msg=>console.error(msg)});
const fs=wasm.FS;
fs.mkdirTree("/data/terrain");
fs.writeFile("/data/terrain/strait.acd",new Uint8Array(await readFile(process.argv[3]??"data/terrain/strait.acd")));
const open=wasm.cwrap("ac_open","number",["string"]);
const send=wasm.cwrap("ac_request","string",["number","string"]);
const close=wasm.cwrap("ac_close",null,["number"]);
const id=open("/data");
assert.ok(id,"WebAssembly terrain");
const cmd=q=>{
  const state=JSON.parse(send(id,JSON.stringify(q)));
  assert.equal(state.ok,true,state.error);
  return state;
};
const samples=[];
for(const aircraft of ["F-20","MiG-29A","F-15C","J-7G","J-10A"]){
  const one=cmd({op:"start",config:{aircraft,weather:1}});
  assert.equal(one.state.id,aircraft);
  assert.equal(one.state.engines.length,["F-15C","MiG-29A"].includes(aircraft)?2:1);
  for(const axes of [{},{roll:.15,pitch:.12},{roll:-.13,pitch:.05},{throttle:.7},{}]){
    const f=cmd({op:"frame",steps:60,axes});
    samples.push([f.tick,...f.own.position,...f.own.angles,f.state.tas,f.state.fuel]);
  }
  const cold=cmd({op:"start",config:{aircraft,weather:0,scenario:1}});
  assert.equal(cold.state.engines[0].n2,0);
  const hot=cmd({op:"frame",steps:5200,buttons:[["start",1]]});
  assert.ok(hot.state.engines.every(e=>e.stage===3));
}
close(id);
console.log(JSON.stringify(samples));
