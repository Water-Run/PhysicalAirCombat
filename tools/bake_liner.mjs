// SPDX-License-Identifier: GPL-3.0-or-later
// Standalone airliner checks do not change the installed client inventory.
import {build} from "esbuild";
import {mkdirSync,readFileSync,statSync} from "node:fs";
import {fileURLToPath,pathToFileURL} from "node:url";
import path from "node:path";

const targets=new Map([["Trident-1E","trident"],["Tu-154","tupolev"]]);
const id=process.argv[2];
if(!targets.has(id))throw new Error("Expected one of "+[...targets.keys()].join(", "));
process.chdir(fileURLToPath(new URL("../",import.meta.url)));
mkdirSync("local/bake",{recursive:true});
const name=targets.get(id),base="local/bake/"+id;
const outfile=path.resolve("local/bake/"+name+"-reference.mjs");
await build({entryPoints:["tools/modeler/"+name+"_export.ts"],bundle:true,platform:"node",target:"node22",
  format:"esm",outfile,packages:"external",logLevel:"warning",sourcemap:true});
process.argv.splice(2,process.argv.length-2,"--isolated-airliner");
const start=Date.now();
await import(pathToFileURL(outfile).href);
const model=JSON.parse(readFileSync(base+".json","utf8"));
if(model.key!==id||!model.nodes.some(n=>n.mesh)||statSync(base+".bin").mtimeMs<start-1)
  throw new Error("Missing new geometry for "+id);
