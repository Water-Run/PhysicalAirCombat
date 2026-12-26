// SPDX-License-Identifier: GPL-3.0-or-later
// Standalone orthographic / perspective model inspection for screenshot tests.
import * as T from "three";
import {RoomEnvironment} from "three/addons/environments/RoomEnvironment.js";
import {Jet} from "./render/aircraft";
import {parked} from "./render/mechanics";
import {disposeTree,type V} from "./render/geometry";
import type {AircraftId,Livery} from "./render/livery";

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
scene.environmentIntensity=.63;
room.dispose();
pmrem.dispose();
scene.background=new T.Color(0x697581);
const key=new T.DirectionalLight(0xfff3e2,2.89);
key.position.set(-12,18,-15);
key.castShadow=true;
key.shadow.mapSize.set(2048,2048);
Object.assign(key.shadow.camera,{left:-11,right:11,bottom:-11,top:11,near:.1,far:80});
key.shadow.bias=-.00012;
key.shadow.normalBias=.015;
const rim=new T.DirectionalLight(0xb1ccf7,2.1);
rim.position.set(6,2,8);
scene.add(key,rim,new T.HemisphereLight(0xcee4f7,0x81796a,.8));
const ground=new T.Mesh(new T.PlaneGeometry(200,200),new T.MeshStandardMaterial({color:"#71797e",roughness:.77}));
ground.rotation.x=-Math.PI/2;
ground.receiveShadow=true;
scene.add(ground);
let previous:Jet,latest="";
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
};
function inspect(id:AircraftId,view:string,style:Livery="strait") {
  const idKey=id+style;
  const start=performance.now();
  if(idKey!==latest){
    if(previous) {scene.remove(previous.root); disposeTree(previous.root);}
    previous=new Jet(id,style);
    scene.add(previous.root);
    latest=idKey;
  }
  const mig=id==="MiG-29A";
  const [pos,look,fov]=cameras[view]??cameras.front;
  const pose=parked();
  if (view==="lower" || view==="top" || view==="tail") {
    pose.gear=0;pose.power=[1,1];pose.burner=view==="tail"?[.53,.62]:[0,0];
  }
  previous.pose(pose);
  ground.position.y=(mig?-1.91:-1.57)+.10;
  ground.visible=pos[1]>ground.position.y && pose.gear===1;
  const camera=new T.PerspectiveCamera(fov,innerWidth/innerHeight,.029,200);
  camera.position.set(...pos).multiplyScalar(mig?1.217:1);
  if(view==="top")camera.up.set(0,0,-1);
  camera.lookAt(new T.Vector3(...look).multiplyScalar(mig?1.177:1));
  const setup=performance.now()-start;
  renderer.render(scene,camera);
  return {setup:Math.round(setup),calls:renderer.info.render.calls,
    triangles:renderer.info.render.triangles,textures:renderer.info.memory.textures};
}
Object.assign(window,{inspect});
