// SPDX-License-Identifier: GPL-3.0-or-later
import {chromium} from "playwright-core";
import {mkdir} from "node:fs/promises";
import assert from "node:assert/strict";

const browser=await chromium.launch({channel:process.env.AC_BROWSER??"chrome",args:["--enable-unsafe-swiftshader"]});
let ok=false;
try {
  const page=await browser.newPage({viewport:{width:1440,height:850},hasTouch:true});
  const errors=[];
  const log=s=>{console.log(String(s).slice(0,800));};
  page.on("console",m=>{
    if(m.type()==="error"){log(m.text());errors.push(m.text());}
    if(m.type()==="warning" && !m.text().includes("ReadPixels"))log(m.text().slice(0,208));
  });
  page.on("pageerror",e=>{errors.push(e.stack);log(e.stack);});
  await mkdir("build/qa",{recursive:true});
  const shot=async name=>{
    await page.screenshot({path:"build/qa/"+name+".png",timeout:60000});
    log("captured "+name);
  };
  const action=key=>page.locator('[data-action="'+key+'"]:visible').first().click({timeout:20000});
  await page.goto(process.env.AC_URL??"http://127.0.0.1:8780/");
  try {await page.waitForSelector('#launch:enabled',{timeout:32000});}catch(error){
    log(await page.locator("#loading").textContent());throw error;
  }
  await shot("desktop");
  await action("missions");
  await shot("scenarios");
  await action("task:1");
  await page.setViewportSize({width:844,height:390});
  await action("next");
  await shot("mobile");
  await action("weather");
  await action("sky:0");await action("dismiss");
  await action("airfields");await shot("fields");await action("dismiss");
  await action("fly");
  await page.waitForSelector("#flight:visible",{timeout:60000});
  await shot("cold");
  await page.locator("#start-engine").tap();
  await page.waitForFunction(()=>document.querySelector("#start-engine").textContent.includes("启动中"),null,{timeout:16000});
  await action("systems");
  await shot("systems");
  await action("hide_drawer");
  await page.keyboard.press("F2");
  await page.waitForFunction(()=>document.querySelector("#camera").textContent==="机外");
  await shot("outside");
  await action("pause");await shot("pause");await action("hangar");
  await page.setViewportSize({width:390,height:844});
  await shot("portrait");
  await page.setViewportSize({width:1270,height:724});
  await action("previous");await action("missions");await action("task:0");
  await action("fly");await page.waitForSelector("#flight:visible",{timeout:60000});
  await page.keyboard.press("2");await page.waitForSelector('[data-action="mode:2"][aria-pressed="true"]');
  await page.keyboard.press("m");await page.waitForSelector("#mode-panel",{state:"hidden"});
  await shot("minimal");
  await page.keyboard.press("m");await page.keyboard.down("ArrowRight");
  await page.waitForFunction(()=>parseFloat(document.querySelector("#stick i").style.left)>60);
  await page.keyboard.up("ArrowRight");await shot("flying");
  await action("pause");await action("damage");await action("inject:6");
  await page.keyboard.press("F2");await page.waitForFunction(()=>document.querySelector("#camera").textContent==="机外");
  await shot("detached");
  await action("pause");await action("replay");
  await page.waitForSelector("#seek");
  await shot("review");
  await action("leave_replay");await action("hangar");
  await page.close();assert.deepEqual(errors,[]);ok=true;
} catch (e) {console.error(String(e).slice(0,1294));}
finally {await Promise.race([browser.close(),new Promise(r=>setTimeout(r,3400))]);}
process.exit(ok?0:1);
