// SPDX-License-Identifier: GPL-3.0-or-later
// Bake one fleet airframe per bundle. Each requested id is compiled on its
// own, so a module that fails to build cannot stop the other airframes.
//   node tools/bake_airframe.mjs <ID> [<ID> ...]
// The module tools/modeler/fleet/<ID>.ts must export a class Model with
// root, parts, eye and pose(s: JetPose); an optional bakePose() overrides
// the parked pose used for the rest state.
import {build} from "esbuild";
import {fileURLToPath,pathToFileURL} from "node:url";
import path from "node:path";
import fs from "node:fs";
const root = path.dirname(fileURLToPath(new URL("../package.json",import.meta.url)));
process.chdir(root);
const ids = [...new Set(process.argv.slice(2))];
if (!ids.length) {
  console.error("usage: node tools/bake_airframe.mjs <ID> [<ID> ...]");
  process.exit(2);
}
async function run(id) {
  if (!/^[A-Za-z0-9][A-Za-z0-9-]*$/.test(id)) throw Error("Bad airframe id "+id);
  const tool = path.resolve("local/bake/fleet/"+id+".mjs");
  const entry = 'import {bake} from "./tools/modeler/export";\n'+
    'import {parked} from "./tools/modeler/mechanics";\n'+
    'import * as mod from "./tools/modeler/fleet/'+id+'";\n'+
    'const plane=new mod.Model();\n'+
    'const pose=mod.bakePose?mod.bakePose():parked();\n'+
    'if(!mod.bakePose)pose.compression=[0,0,0];\n'+
    'plane.pose(pose);\n'+
    'bake('+JSON.stringify(id)+',plane.root,plane.parts,plane.eye);\n';
  await build({stdin:{contents:entry,resolveDir:root,sourcefile:id+".entry.ts",loader:"ts"},
    bundle:true,platform:"node",target:"node22",format:"esm",outfile:tool,
    packages:"external",logLevel:"warning",sourcemap:true});
  await import(pathToFileURL(tool).href);
}
fs.mkdirSync("local/bake/fleet",{recursive:true});
for (const id of ids) {
  try {
    await run(id);
  } catch (error) {
    console.error("Failed to export "+id, error);
    process.exitCode=1;
  }
}
