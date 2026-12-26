// SPDX-License-Identifier: GPL-3.0-or-later
import {build} from "esbuild";
import {copyFile,mkdir,writeFile,readFile,readdir} from "node:fs/promises";
import {resolve,join} from "node:path";
import {fileURLToPath} from "node:url";
import {parseArgs} from "node:util";

const {values}=parseArgs({options:{
  native:{type:"boolean"},harness:{type:"boolean"},debug:{type:"boolean"},
  out:{type:"string"},wasm:{type:"string",default:"build-wasm"},
}});
const root=fileURLToPath(new URL("../",import.meta.url));
const out=resolve(root,values.out??(values.harness?"build/visual":values.native?"build/apk/web":"dist"));
await mkdir(out,{recursive:true});
const files=[];
const notices=["LICENSE","third_party/simgear-COPYING","third_party/simgear-xml-COPYING",
  "third_party/Fluent-LICENSE","third_party/Three-LICENSE","third_party/json/LICENSE.MIT","data/surface/NOTICE.txt"];
const content=await Promise.all(notices.map(async f=>f+"\n\n"+await readFile(join(root,f),"utf8")));
files.push(writeFile(join(out,"NOTICE.txt"),content.join("\n\n")));
if(!values.native){
  for(const name of ["aircombat.mjs","aircombat.wasm"])
    files.push(copyFile(join(root,values.wasm,name),join(out,name)));
}
files.push(copyFile(join(root,"data/terrain/strait.acd"),join(out,"strait.acd")));
const surface=join(root,"data/surface");
const tiles=(await readdir(surface)).filter(file=>/\.(webp|bin|txt)$/.test(file));
await mkdir(join(out,"surface"),{recursive:true});
for(const file of tiles)files.push(copyFile(join(surface,file),join(out,"surface",file)));
files.push(writeFile(join(out,"surface/index.json"),JSON.stringify(tiles)));
if(values.harness) {
  files.push(writeFile(join(out,"index.html"),'<!doctype html><meta charset="utf-8"><title>AirCombat Inspection</title><body><script type="module" src="app.mjs"></script></body>'));
} else {
  for(const name of ["index.html","fluent.css","icon.svg"])files.push(copyFile(join(root,"client",name),join(out,name)));
  const icons=JSON.parse(await readFile(join(root,"client/icons.json"),"utf8"));
  const symbols=await Promise.all(Object.entries(icons).map(async ([id,name])=>{
    const src=await readFile(join(root,"node_modules/@fluentui/svg-icons/icons/"+name+".svg"),"utf8");
    const body=src.substring(src.indexOf(">")+1,src.lastIndexOf("</svg>")).replaceAll(/fill="[^"]*"/g,'fill="currentColor"');
    const view=src.match(/viewBox="([^"]+)"/)?.[1]??"0 0 24 24";
    return '<symbol id="'+id+'" viewBox="'+view+'">'+body+'</symbol>';
  }));
  files.push(writeFile(join(out,"icons.svg"),'<svg xmlns="http://www.w3.org/2000/svg">'+symbols.join("")+'</svg>'));
}
await Promise.all(files);
await build({entryPoints:[join(root,"client",values.harness?"visual-check.ts":"app.ts")],
  outfile:join(out,"app.mjs"),platform:"browser",target:"chrome110",format:"esm",
  bundle:true,minify:!values.debug,legalComments:"eof",sourcemap:values.debug?"linked":false});
console.log(out);
