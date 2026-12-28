// SPDX-License-Identifier: GPL-3.0-or-later
import {build} from "esbuild";
import {fileURLToPath,pathToFileURL} from "node:url";
import {mkdirSync,readFileSync,statSync} from "node:fs";
import path from "node:path";
const root=fileURLToPath(new URL("../",import.meta.url));
process.chdir(root);
mkdirSync("local/bake",{recursive:true});
const outfile=path.resolve("local/bake/firebird-reference.mjs");
await build({entryPoints:["tools/modeler/firebird_export.ts"],bundle:true,platform:"node",target:"node22",
  format:"esm",outfile,packages:"external",logLevel:"warning",sourcemap:true});
process.argv.splice(2,process.argv.length-2,"--isolated-firebird");
const start=Date.now();
await import(pathToFileURL(outfile).href);
for(const name of ["J-10A","J-10A.pit"]){
  const base="local/bake/"+name;
  const meta=JSON.parse(readFileSync(base+".json","utf8"));
  if(meta.key!==name||!meta.nodes.some(n=>n.mesh)||statSync(base+".bin").mtimeMs<start-1)
    throw new Error("Missing fresh airframe geometry for "+name);
}
