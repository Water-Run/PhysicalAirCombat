// SPDX-License-Identifier: GPL-3.0-or-later
// Offline render harness, excluded from the application build.
import {Atlas} from "./atlas";
import {Simulator,defaultFlight,type Settings} from "./simulation";
import {FlightView,GPU,newCamera} from "./render/view";

const canvas=document.createElement("canvas");
canvas.style.cssText="position:fixed;inset:0;width:100%;height:100%";
document.body.append(canvas);
const gpu=new GPU(canvas);
const atlas=await Atlas.open();
const sim=await Simulator.open(atlas.bytes);
let view:FlightView|undefined,previous="";
async function demo(options:Partial<Settings>,mode:number,high=1,ticks=1){
  const config={...defaultFlight,...options};
  const stamp=JSON.stringify(config);
  gpu.quality=high;
  if(previous!==stamp){
    previous=stamp; view?.dispose();
    view=new FlightView(gpu,atlas,config);
  }
  const cam=newCamera(mode);
  let sample=sim.start(config);
  if(ticks>1)sample=sim.request({op:"frame",steps:ticks});
  gpu.renderer.info.autoReset=false;gpu.renderer.info.reset();
  view!.render(sample,cam);
  await view!.settle();
  gpu.renderer.info.reset();view!.render(sample,cam);
  return {alt:sample.state.altitude,triangles:gpu.renderer.info.render.triangles,
    calls:gpu.renderer.info.render.calls,textures:gpu.renderer.info.memory.textures};
}
Object.assign(window,{demo});
