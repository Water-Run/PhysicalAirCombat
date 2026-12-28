// SPDX-License-Identifier: GPL-3.0-or-later
// Compile only the offline asset tool. The shipped simulator consumes the
// resulting native Godot scenes directly and has no Node.js dependency.
import {build} from "esbuild";
import {fileURLToPath, pathToFileURL} from "node:url";
import path from "node:path";
import fs from "node:fs";
const root = path.dirname(fileURLToPath(new URL("../package.json",import.meta.url)));
process.chdir(root);
fs.mkdirSync("local/bake",{recursive:true});
const tool = path.resolve("local/bake/export.mjs");
await build({entryPoints:["tools/modeler/export.ts"],bundle:true,platform:"node",target:"node22",
  format:"esm",outfile:tool,packages:"external",logLevel:"warning",sourcemap:true});
const {bakeSelected} = await import(pathToFileURL(tool).href);
bakeSelected(process.argv.slice(2));
