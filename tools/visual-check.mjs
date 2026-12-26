// SPDX-License-Identifier: GPL-3.0-or-later
import {chromium} from "playwright-core";
import {createServer} from "node:http";
import {basename,join} from "node:path";
import {readFile,mkdir} from "node:fs/promises";
import {parseArgs} from "node:util";

const {values}=parseArgs({options:{
  scenes:{type:"string",default:"flight,chase,apron,cloud,runway,formation,range"},
  width:{type:"string",default:"1240"},height:{type:"string",default:"697"},
  quality:{type:"string",default:"1"},dir:{type:"string",default:"build/visual"},
}});
const base=values.dir;
const files={"index.html":"text/html","app.mjs":"text/javascript","aircombat.mjs":"text/javascript",
             "aircombat.wasm":"application/wasm","strait.acd":"application/octet-stream"};
const server=createServer(async(req,res)=>{
  if(/^\/surface\/[A-Za-z0-9_-]+\.(webp|bin|json)$/.test(req.url)){
    const data=await readFile(join(base,req.url));
    res.writeHead(200,{"Content-Type":req.url.endsWith(".webp")?"image/webp":"application/octet-stream"});res.end(data);return;
  }
  const name=basename(req.url)||"index.html";
  if(!(name in files))return res.writeHead(404).end();
  const data=await readFile(join(base,name));
  res.writeHead(200,{"Content-Type":files[name],"Content-Length":data.length});res.end(data);
});
await new Promise(r=>server.listen(0,"127.0.0.1",r));
const browser=await chromium.launch({channel:process.env.AC_BROWSER??"chrome",args:["--enable-unsafe-swiftshader"]});
const configs={
  flight:[{hour:7.3,aircraft:"F-20"},0],
  dusk:[{hour:17.94,aircraft:"MiG-29A",runway:4},0],
  chase:[{hour:7.3,aircraft:"F-20"},2],
  apron:[{hour:7.5,aircraft:"MiG-29A",scenario:1},1],
  cloud:[{hour:10.5,aircraft:"MiG-29A",weather:2},1],
  runway:[{hour:9.5,aircraft:"F-20",scenario:2},0],
  landing:[{hour:11.5,aircraft:"MiG-29A",scenario:3},0],
  ocean:[{hour:7.8,runway:5,aircraft:"MiG-29A"},1],
  side:[{hour:15,aircraft:"F-20"},5],
  formation:[{hour:8.5,aircraft:"MiG-29A",scenario:4},1],
  range:[{hour:9.5,aircraft:"F-20",scenario:6},0],
  mountain:[{hour:9.5,aircraft:"MiG-29A",runway:11},6],
};
let ok=false;
try {
  const page=await browser.newPage({viewport:{width:+values.width,height:+values.height}});
  const errors=[];
  page.on("console",m=>{if(m.type()==="error" && !m.text().includes("404"))errors.push(m.text());
    if(m.type()==="warning" && !m.text().includes("ReadPixels")) console.warn(m.text().slice(0,256))});
  page.on("pageerror",e=>{errors.push(e.stack);console.error(e.message.slice(0,200))});
  await page.goto("http://127.0.0.1:"+server.address().port+"/");
  await page.waitForFunction(()=>typeof window.demo==="function",null,{timeout:23000});
  await mkdir("build/shots",{recursive:true});
  for(const name of values.scenes.split(",")){
    const result=await page.evaluate(a=>window.demo(...a),[...configs[name],+values.quality]);
    await page.screenshot({path:join("build/shots",name+".png"),timeout:45000});
    console.log(name,result);
    if(errors.length)throw Error(errors.join("\n"));
  }
  await page.close();ok=true;
} catch(e) {console.error(String(e).slice(0,3000));}
finally {server.close();await Promise.race([browser.close(),new Promise(r=>setTimeout(r,3100))]);}
process.exit(ok?0:1);
