// SPDX-License-Identifier: GPL-3.0-or-later
import {build,stop} from "esbuild";
import {chromium} from "playwright-core";
import {mkdir} from "node:fs/promises";
import {join} from "node:path";
import {fileURLToPath} from "node:url";
import {parseArgs} from "node:util";

const root=fileURLToPath(new URL("../",import.meta.url));
const {values}=parseArgs({options:{
  plane:{type:"string",default:"F-5E,MiG-29A"},
  view:{type:"string",default:"front,left,top,back"},
  width:{type:"string",default:"1280"},
  style:{type:"string",default:"strait"},
  out:{type:"string",default:"build/inspection"},
}});
const out=join(root,values.out);
await mkdir(out,{recursive:true});
const width=Number(values.width);
const result=await build({entryPoints:[join(root,"client/inspection.ts")],
  bundle:true,format:"iife",platform:"browser",target:"chrome110",write:false});
const browser=await chromium.launch({channel:process.env.AC_BROWSER??"chrome",args:["--enable-unsafe-swiftshader"]});
try {
  const page=await browser.newPage({viewport:{width,height:Math.round(width*9/16)}});
  const errors=[];
  page.on("pageerror",e=>errors.push(e));
  page.on("console",msg=>{
    if(msg.type()==="error") errors.push(msg.text());
    if(msg.type()==="warning" && !msg.text().includes("ReadPixels")) console.warn(msg.text());
  });
  await page.setContent('<!doctype html><body></body>');
  await page.addScriptTag({content:result.outputFiles[0].text});
  for(const plane of values.plane.split(",")) for (const view of values.view.split(",")) {
    if(errors.length) throw Error(errors.join("\n"));
    const info=await page.evaluate(args=>window.inspect(...args),[plane,view,values.style]);
    await page.screenshot({path:join(out,plane+"-"+view+".png")});
    console.log(plane,view,info);
  }
  if(errors.length) throw Error(errors.join("\n"));
} finally {
  stop();
  await Promise.race([browser.close(), new Promise(r=>setTimeout(r,3000))]);
}
process.exit(0);
