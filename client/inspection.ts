// SPDX-License-Identifier: GPL-3.0-or-later
// Standalone orthographic / perspective model inspection for screenshot tests.
import * as T from "three";
import {RoomEnvironment} from "three/addons/environments/RoomEnvironment.js";
import {Jet} from "./render/aircraft";
import {Cockpit} from "./render/cockpit";
import {initialPanel} from "./state";
import {parked} from "./render/mechanics";
import {disposeTree,type V} from "./render/geometry";
import type {AircraftId,Livery} from "./render/livery";
import profiles from "../data/aircraft.json";

const renderer=new T.WebGLRenderer({antialias:true,preserveDrawingBuffer:true});
renderer.setSize(innerWidth,innerHeight);
renderer.setPixelRatio(1);
renderer.shadowMap.enabled=true;
renderer.shadowMap.type=T.PCFShadowMap;
renderer.toneMapping=T.ACESFilmicToneMapping;
renderer.toneMappingExposure=1.17;
document.body.style.cssText="margin:0;overflow:hidden";
document.body.append(renderer.domElement);
const scene = new T.Scene();
const room = new RoomEnvironment();
const pmrem = new T.PMREMGenerator(renderer);
const env=pmrem.fromScene(room,.085);
scene.environment=env.texture;
scene.environmentIntensity=.39;
room.dispose();
pmrem.dispose();
scene.background=new T.Color(0x697581);
const key=new T.DirectionalLight(0xfff3e2,2.04);
key.position.set(-12,18,-15);
key.castShadow=true;
key.shadow.mapSize.set(2048,2048);
Object.assign(key.shadow.camera,{left:-11,right:11,bottom:-11,top:11,near:.1,far:80});
key.shadow.bias=-.00012;
key.shadow.normalBias=.015;
const rim=new T.DirectionalLight(0xb1ccf7,1.4);
rim.position.set(6,2,8);
scene.add(key,rim,new T.HemisphereLight(0xcee4f7,0x81796a,.38));
const ground=new T.Mesh(new T.PlaneGeometry(200,200),new T.MeshStandardMaterial({color:"#71797e",roughness:.77}));
ground.rotation.x=-Math.PI/2;
ground.receiveShadow=true;
scene.add(ground);
let previous:Jet,latest="";
let cockpit:Cockpit|undefined;
const cameras: Record<string,[V,V,number]>={
  front:[[-9.83,3.83,-14.87],[0,.16,-1.2],36],
  back:[[8.6,2.71,11.16],[0,.14,.75],42],
  lower:[[-6.7,-8.46,-8.234],[0,-.32,-1],51],
  top:[[0,14,-1.07],[0,0,-1],59],
  left:[[-21,.66,-1.1],[0,.38,-1.1],25],
  right:[[21,.66,-1.1],[0,.38,-1.1],25],
  cockpit:[[-3.9,1.921,-6.4],[0,.443,-4.015],43],
  wheel:[[-4.188,-.721,-6.325],[0,-.86,-4.436],32],
  tail:[[2.356,1.866,8.78],[0,.707,4.54],48],
  photo:[[-19,9.91,-9.61],[0,.12,-.798],26],
  museum:[[-7.832,-.594,-16.123],[0,.401,-3.687],30],
};
const ortho=(jet:Jet,view:string)=>{
  const spec=profiles[jet.id];
  const width=spec.length_m*1.17;
  const aspect=innerWidth/innerHeight;
  const height=view==="plan"?width:width/aspect;
  const camera=new T.OrthographicCamera(-height*aspect/2,height*aspect/2,height/2,-height/2,.01,110);
  const z=spec.nose_m+.5*spec.length_m;
  if(view==="plan") {camera.up.set(0,0,-1);camera.position.set(0,35,z);camera.lookAt(0,0,z);}
  else if(view==="profile"){camera.position.set(-35,.341,z);camera.lookAt(0,.341,z);}
  else {camera.position.set(0,.341,-35);camera.lookAt(0,.341,0);}
  camera.updateProjectionMatrix();return camera;
};
function inspect(id:AircraftId,view:string,style:Livery="strait") {
  const idKey=id+style;
  const start=performance.now();
  if(idKey!==latest){
    if(previous) {scene.remove(previous.root); disposeTree(previous.root);}
    if(cockpit) {scene.remove(cockpit.root);disposeTree(cockpit.root);cockpit=undefined;}
    previous=new Jet(id,style);
    scene.add(previous.root);
    latest=idKey;
  }
  const mig=id==="MiG-29A";
  const inside=["pilot","instruments","radio","cold","wide","forward","port"].includes(view);
  previous.root.visible=!inside;
  if(cockpit)cockpit.root.visible=inside;
  if(inside && id!=="F-5E") {
    if(!cockpit) {cockpit=new Cockpit(id);scene.add(cockpit.root);}
    ground.visible=false;
    scene.background=new T.Color("#76a7c4");
    const s=initialPanel(id);
    if(view!=="cold") {
      Object.assign(s,{time:19.8,roll:14.7,pitch:4.4,cas:168,altitude:3105,nz:1.4,
        agl:2300,heading:27,climb:8,fuel:1603,alpha:3.6,volts:28,generator:true,parking:false,
        brake:0,pressure:[1,1],throttle:.54,powered:true,mach:.58,bearing:58,range:13823,
        radar:true,scanAngle:18,tracks:[{bearing:44,elevation:2,distance:12300,friendly:false}]});
      s.controls.gear=0;s.engines.forEach(e=>Object.assign(e,{n1:68,n2:83,egt:522,flow:1180,oil:49}));
    }
    cockpit.update(s,.91);
    const lens=new T.PerspectiveCamera(view==="instruments"?39:view==="wide"?78:view==="radio"?50:61,innerWidth/innerHeight,.022,100);
    lens.rotation.order="YXZ";
    lens.rotation.x=view==="radio"?-.989:view==="pilot"?-.15:view==="forward"?0:view==="port"?-.262:-.54;
    if(view==="port")lens.rotation.y=.947;
    if(view==="radio")lens.rotation.y=-.689;
    renderer.render(scene,lens);
    return {calls:renderer.info.render.calls,triangles:renderer.info.render.triangles,textures:renderer.info.memory.textures};
  }
  scene.background=new T.Color(0x697581);
  const [pos,look,fov]=cameras[view]??cameras.front;
  const pose=parked();
  if (view==="lower" || view==="top" || view==="tail" || view==="plan" || view==="photo") {
    pose.gear=0;pose.power=[1,1];pose.burner=view==="tail"?[.53,.62]:[0,0];
  }
  if(["plan","photo","profile","frontal","museum"].includes(view)) pose.stores=[0,0];
  if(view==="photo")pose.stores=[2,2];
  if(view==="bend" || view==="neutral") {
    pose.gear=0;
    if(view==="bend") pose.flex=[[.329,.018,-.026],[.178,.012,-.021]];
  }
  previous.pose(pose);
  ground.position.y=(mig?-2.19:id==="F-20"?-1.64:-1.57)+.10;
  ground.visible=pos[1]>ground.position.y && pose.gear===1;
  const orthographic=["profile","plan","frontal","bend","neutral"].includes(view);
  const camera=orthographic?ortho(previous,view):new T.PerspectiveCamera(fov,innerWidth/innerHeight,.029,200);
  if(orthographic) ground.visible=false;
  else {
    camera.position.set(...pos).multiplyScalar(mig && view!=="museum"?1.217:1);
    if(view==="top")camera.up.set(0,0,-1);
    camera.lookAt(new T.Vector3(...look).multiplyScalar(mig && view!=="museum"?1.177:1));
  }
  const setup=performance.now()-start;
  renderer.render(scene,camera);
  if(view==="profile" || view==="frontal") {
    const bounds=new T.Box3();
    previous.root.traverseVisible(obj=>{
      if(obj instanceof T.Mesh) {
        // Measure the neutral geometry, not Three's conservative morph bounds.
        const attr=obj.geometry.getAttribute("position");
        const local=new T.Box3().setFromBufferAttribute(attr as T.BufferAttribute);
        bounds.union(local.applyMatrix4(obj.matrixWorld));
      }
    });
    const d=bounds.getSize(new T.Vector3());
    const ref=profiles[id];
    const emptySpan=id==="F-20"?8.14:ref.span_m;
    if(Math.abs(d.z-ref.length_m)>.14 || Math.abs(d.y-(mig?4.73:id==="F-5E"?4.06:4.17))>.12 ||
       Math.abs(d.x-emptySpan)>.11) throw Error("Profile limits "+id+" "+d.toArray());
    return {measured:d.toArray().map(x=>x.toFixed(3)),fore:bounds.min.z,aft:bounds.max.z};
  }
  return {setup:Math.round(setup),calls:renderer.info.render.calls,
    triangles:renderer.info.render.triangles,textures:renderer.info.memory.textures};
}
Object.assign(window,{inspect});
