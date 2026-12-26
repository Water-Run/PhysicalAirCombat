// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {Jet} from "./aircraft";
import {parked} from "./mechanics";
import {batch,box,canvas,clamp,color,deg,disposeTree,group,randomSource,rect,rod,texture,unlit,type V} from "./geometry";
import type {AircraftId,Livery} from "./livery";
import type {GPU} from "./view";
import profiles from "../../data/aircraft.json";

function concrete() {
  const c=canvas(1536,1536),rand=randomSource(61771);
  c.fillStyle="#65686a";c.fillRect(0,0,1536,1536);
  // Stained, polished concrete. Every structural bay has a slightly
  // different hue, tire streaks, anchors and expansion joints.
  for(let j=0;j<4;++j)for(let i=0;i<4;++i) {
    const x=i*384,y=j*384;
    c.fillStyle="rgba(50,63,68,"+rand()*.26+")";c.fillRect(x,y,384,384);
    c.fillStyle="#141d238c";c.fillRect(x,y,384,2);c.fillRect(x,y,2,384);
    c.fillStyle="#ffffff44";c.fillRect(x,y+3,384,1);c.fillRect(x+3,y,1,384);
    for(const u of [10,374])for(const v of [10,374]){
      c.beginPath();c.arc(x+u,y+v,2.41,0,2*Math.PI);c.fillStyle="#0f1e296d";c.fill();
    }
  }
  for(let n=0;n<310;++n){
    const x=rand()*1536,y=rand()*1536;
    const grad=c.createRadialGradient(x,y,0,x,y,rand()*134);
    grad.addColorStop(0,rand()<.5?"#0210182c":"#d2d5c821");grad.addColorStop(1,"#20202000");
    c.fillStyle=grad;c.fillRect(x-135,y-135,270,270);
  }
  for(let n=0;n<147;++n){
    c.beginPath();c.moveTo(rand()*1536,rand()*1536);
    c.bezierCurveTo(702,904,541,918,438,1536);
    c.strokeStyle="#080d1010";c.lineWidth=rand()*1.3;c.stroke();
  }
  const pixels=c.getImageData(0,0,1536,1536);
  for(let n=0;n<pixels.data.length;n+=4){
    const delta=rand()*28.-14.;
    for(let j=0;j<3;++j)pixels.data[n+j]+=delta;
  }
  c.putImageData(pixels,0,0);
  const map=texture(c,8);
  map.wrapS=map.wrapT=T.RepeatWrapping;map.repeat.set(5,5);
  return new T.MeshStandardMaterial({map,bumpMap:map,bumpScale:.0072,metalness:.317,roughness:.382});
}

function guard(parent:T.Group,a:V,b:V){
  const panel=group(parent);
  const ink=color("#343434"),safety=color("#d6992a");
  const start=new T.Vector3(...a),end=new T.Vector3(...b);
  for(let i=0;i<10;++i){
    const p=start.clone().lerp(end,i/10),q=start.clone().lerp(end,(i+1)/10);
    rod(panel,i%2?ink:safety,p.toArray() as V,q.toArray() as V,.097);
  }
}
function drawer(parent:T.Group,x:number,z:number,red=false){
  const g=group(parent,"tool chest",[x,0,z]);
  const steel=color(red?"#77382e":"#42505b",.44,.58),rubber=color("#15191d"),chrome=color("#b3b6ad",.39,.64);
  box(g,rubber,[0,.59,0],[1.4,.85,.648],.043);
  box(g,steel,[0,1.053,0],[1.477,.073,.697],.015);
  for(let n=0;n<6;++n){
    box(g,steel,[0,.263+n*.134,-.328],[1.362,.121,.061]);
    box(g,chrome,[0,.305+n*.134,-.374],[1.314,.017,.042]);
  }
  for(const i of [-1,1]) for(const j of [-1,1])
    rod(g,rubber,[.58*i-.043,.09,.22*j],[.58*i+.043,.09,.22*j],.091,.091,9);
}
function wallPanel() {
  const c=canvas(1024,1024);
  const grad=c.createLinearGradient(0,0,0,1024);
  grad.addColorStop(0,"#18252e");grad.addColorStop(.47,"#4a5256");grad.addColorStop(.82,"#374047");
  grad.addColorStop(.83,"#17262f");grad.addColorStop(1,"#202832");c.fillStyle=grad;c.fillRect(0,0,1024,1024);
  for(let n=0;n<1024;n+=16){
    c.fillStyle="#0e151d5c";c.fillRect(n,0,5,1024);
    c.fillStyle="#a5b6c341";c.fillRect(n+7,0,2,1024);
  }
  for(let n=0;n<1024;n+=128){c.fillStyle="#040f1993";c.fillRect(0,n,1024,3);}
  const map=texture(c,4);return new T.MeshStandardMaterial({map,metalness:.43,roughness:.57});
}
function glowSlice(parent:T.Group,x:number,y:number,z:number,width:number,height:number,intensity:number) {
  const c=canvas(256,128);
  const grad=c.createLinearGradient(0,0,0,128);
  grad.addColorStop(0,"#c9e5ff00");grad.addColorStop(.47,"#e2f7ff75");grad.addColorStop(.5,"#ffffffe1");
  grad.addColorStop(.53,"#e2f7ff75");grad.addColorStop(1,"#c9e5ff00");
  c.fillStyle=grad;c.fillRect(0,0,256,128);
  const mat=new T.MeshBasicMaterial({map:texture(c),blending:T.AdditiveBlending,transparent:true,opacity:intensity,depthWrite:false});
  const q=rect(parent,mat,[x,y,z],width,height);q.rotation.y=-Math.PI/2;
}
function architecture(scene:T.Scene){
  const wall=wallPanel();
  const pillar=color("#252e35",.41,.72),trim=color("#47525b",.5,.64),yellow=color("#c59a4a",.65,.156);
  const light=unlit("#fcf7ec"),cold=unlit("#c6e5f8"),dark=color("#101b24");
  const room=group(scene,"maintenance bay");
  const floor=new T.Mesh(new T.PlaneGeometry(90,90),concrete());
  floor.rotation.x=-Math.PI/2;floor.receiveShadow=true;scene.add(floor);
  for(const side of [1,-1]){
    // Walls are completed on all sides for free orbit inspection.
    const end=group(room);
    end.rotation.y=side>0?0:Math.PI;
    for(let j=0;j<6;j++){
      const z=-24+8*j;
      if(side<0 || j>=2){
        box(end,wall,[19,6,z+4],[.25,12,8]);
        box(end,trim,[18.717,2.6,z+4],[.34,.18,8]);
        box(end,yellow,[18.725,2.314,z+4],[.077,.065,8]);
      }
      box(end,pillar,[18.5,6,z],[.841,12,.414]);
      for(const x of [18.073,18.938])box(end,trim,[x,6,z],[.152,12,.732]);
      box(end,dark,[18.31,.821,z],[1.343,1.643,.956]);
      box(end,yellow,[18.31,1.533,z],[1.361,.126,.967]);
      for(let n=0;n<3;++n){
        box(end,trim,[17.94,3.381+n*.191,z+4],[.066,.065,8.]);
      }
      if(j>=2 || side<0){
        const windows=group(end);
        const glass=unlit(j%2?"#678497":"#879cac");
        for(let n=0;n<6;++n)for(let v=0;v<2;++v) {
          box(windows,glass,[18.47,7.527+v*1.096,z+1.12+n*1.128],[.156,1.036,1.07]);
        }
        box(end,pillar,[18.145,6.794,z+4],[.376,.238,7.93]);
        box(end,light,[17.953,6.777,z+4],[.087,.077,6.371]);
      }
      box(end,pillar,[16.965,9.373,z],[3.58,.312,.33]).rotation.z=-.61;
      box(end,pillar,[0,10.943,z],[37.,.341,.413]);
      box(end,trim,[0,11.979,z],[37.,.127,.314]);
      for(let n=0;n<14;++n){
        const x=-17.032+n*2.62;
        box(end,trim,[x,11.473,z],[2.817,.096,.118]).rotation.z=n%2?.381:-.381;
      }
      if(side>0){
        for(const i of [-1,1]) {
          box(end,trim,[8.64*i,10.326,z],[9.151,.113,.596]);
          box(end,cold,[8.64*i,10.237,z],[8.857,.111,.28]);
        }
      }
    }
    for(let k=0;k<5;++k){
      box(end,wall,[-16+k*8,5.95,23.654],[8.,12,.182]);
      box(end,trim,[-20+k*8,5,23.233],[.39,10,.81]);
      box(end,pillar,[-16+k*8,7.742,23.18],[8.,.373,.823]);
      box(end,light,[-16+k*8,7.713,22.742],[6.64,.077,.067]);
      box(end,trim,[-16+k*8,2.56,23.445],[8.,.12,.19]);
    }
    for(let k=0;k<8;++k){
      const x=k*1.28-4.84;
      box(end,pillar,[x,2.115,23.5],[1.228,4.191,.19]);
      for(let j=0;j<3;++j)box(end,trim,[x,.721+1.172*j,23.397],[1.213,1.151,.267]);
    }
  }
  box(room,pillar,[0,12.176,0],[38.46,.234,49.53]);
  box(room,trim,[18.712,10.613,-16.23],[1.368,3.165,16.19]);
  for (const z of [-19.,-17.,-15.,-13.,-11.,-9.]) {
    box(room,pillar,[18.391,5.3,z],[.095,10.6,.103]);
  }
  // Sky and distant apron beyond the high windows.
  const c=canvas(1024,512);
  const sky=c.createLinearGradient(0,0,0,512);
  sky.addColorStop(0,"#779bb8");sky.addColorStop(.48,"#bccfd7");sky.addColorStop(.855,"#e6ddca");
  sky.addColorStop(.874,"#89979a");sky.addColorStop(1,"#63707b");
  c.fillStyle=sky;c.fillRect(0,0,1024,512);
  const distant=rect(room,new T.MeshBasicMaterial({map:texture(c),toneMapped:false,side:T.DoubleSide}),
    [32.,7.316,-19.5],48,19.);
  distant.rotation.y=-Math.PI/2;
  for(let j=0;j<2;++j) {
    glowSlice(room,17.739,6.76,4+8*j,6.58,2.706,.31);
    glowSlice(room,17.739,8.095,4+8*j,6.97,4.63,.23);
  }
  const c2=canvas(1024,512);
  c2.fillStyle="#d0d7d7";c2.font="bold 340px Arial";c2.textAlign="center";c2.fillText("07",512,328);
  c2.font="bold 46px Arial";c2.fillText("M A I N T E N A N C E",512,417);
  const stencil=new T.MeshBasicMaterial({map:texture(c2),transparent:true,opacity:.71,depthWrite:false});
  rect(room,stencil,[12.37,4.644,23.416],8.452,4.226).rotation.y=Math.PI;
  const yellowLine=color("#b28b47",.712,.113),whiteLine=color("#adb2ac",.617,.137);
  for(const s of [-1,1]){
    for(let i=-1;i<=1;++i)box(room,i?whiteLine:yellowLine,[s*6.9+i*.155,.004,0],[i?.038:.127,.006,31.16]);
    box(room,yellowLine,[0,.004,s*9.811-.95],[13.82,.005,.143]);
    for(let j=0;j<34;++j)box(room,yellowLine,[s*7.323,.005,-10.923+j*.591],[.423,.007,.16]).rotation.y=s*.654;
    for(let j=0;j<7;++j)box(room,whiteLine,[s*1.369,.005,-10.+2.*j],[.066,.008,.652]);
  }
  for(const [x,z] of [[6,8],[9,10],[11,13],[-9,15],[-6,16]])guard(room,[x,0,z],[x,1.21,z]);
  drawer(room,6.68,5.72,true);drawer(room,8.32,5.63);drawer(room,-6.9,13.5);
  const ladder=group(room,"service ladder",[8.,0,-3.8]);
  ladder.rotation.y=-.372;
  for(const sign of [-1,1]){
    const x=sign*.446;
    rod(ladder,yellow,[x,.064,1.38],[x,2.489,-.3],.032);
    rod(ladder,yellow,[x,.064,-.821],[x,2.556,-.287],.034);
    rod(ladder,yellow,[x,.425,1.547],[x,3.1,-.203],.026);
    rod(ladder,yellow,[x,3.1,-.203],[x,3.1,-.816],.026);
    for(const z of [-.76,1.32])rod(ladder,dark,[x-.05,.087,z],[x+.05,.087,z],.086);
  }
  for(let n=0;n<9;++n)box(ladder,trim,[0,.274+n*.259,1.258-n*.186],[.904,.045,.366]);
  batch(room);
  room.traverse(n=>{n.castShadow=false;n.receiveShadow=false;});
}

function contact(size:number){
  const c=canvas(256,256);
  const g=c.createRadialGradient(128,128,5,128,128,127);
  g.addColorStop(0,"#000000db");g.addColorStop(.42,"#05090c9b");g.addColorStop(1,"#05090c00");
  c.fillStyle=g;c.fillRect(0,0,256,256);
  const m=new T.MeshBasicMaterial({map:texture(c),transparent:true,depthWrite:false,opacity:.79});
  const q=new T.Mesh(new T.PlaneGeometry(size,size),m);
  q.rotation.x=-Math.PI/2;
  return q;
}

export class Hangar {
  readonly scene=new T.Scene();
  private readonly camera=new T.PerspectiveCamera(37,1,.08,180);
  private current?:Jet;
  private readonly holder=group(this.scene,"stand");
  private readonly sun=new T.DirectionalLight(0xffebce,3.02);
  private readonly key=new T.DirectionalLight(0xd6eaff,1.173);
  private dirty=true;
  azimuth=.678;
  tilt=.176;
  zoom=1;
  width=.7;
  constructor(private gpu:GPU){
    this.scene.background=new T.Color("#51626f");
    this.scene.fog=new T.FogExp2(0x435261,.018);
    this.scene.environment=gpu.env.texture;
    this.scene.environmentIntensity=.352;
    this.sun.position.set(8.23,9.95,-5.879);
    this.sun.castShadow=true;
    this.sun.shadow.mapSize.set(1536,1536);
    Object.assign(this.sun.shadow.camera,{left:-10,right:10,top:10,bottom:-10,near:.5,far:45});
    this.sun.shadow.bias=-.00007;
    this.sun.shadow.normalBias=.019;
    this.sun.shadow.radius=2.65;
    this.key.position.set(-8,9,-5);
    this.scene.add(this.sun,this.key,new T.HemisphereLight(0xc9e2f1,0x73776e,.51));
    const fill=new T.PointLight(0xd4f4ff,61,26,1.77);
    fill.position.set(-1.8,6.6,5.2);this.scene.add(fill);
    architecture(this.scene);
  }
  select(id:AircraftId,style:Livery="strait",withStores=true,opened=false){
    if(this.current){
      disposeTree(this.holder);this.holder.clear();
    }
    const jet=this.current=new Jet(id,style);
    const profile=profiles[id];
    const h=profile.contact_m;
    jet.root.position.y=h[0]-.102;
    const configuration=parked();
    if(!withStores)configuration.stores=[0,0];
    configuration.canopy=opened?1:0;
    jet.pose(configuration);
    this.holder.add(jet.root);
    const shade=contact(9);
    shade.scale.y=1.65;shade.position.set(0,.022,-.81);
    this.holder.add(shade);
    for(const [x,z] of [[0,h[1]],[-h[3],h[2]],[h[3],h[2]]]) {
      const s=contact(1.784);
      s.position.set(x,.026,z);this.holder.add(s);
    }
    this.dirty=true;
  }
  resize(width:number){
    this.gpu.resize();this.width=width;this.dirty=true;
  }
  move(az:number,tilt:number,magnify:number){
    this.azimuth+=az;this.tilt=clamp(this.tilt+tilt,.023,1.43);this.zoom=clamp(this.zoom*magnify,.66,2.85);
    this.dirty=true;
  }
  reset(){this.azimuth=.678;this.tilt=.176;this.zoom=1;this.dirty=true;}
  render(force=false){
    if(!this.current || (!this.dirty&&!force))return;
    const w=innerWidth,h=innerHeight,aspect=w/h;
    const portrait=aspect<1.;
    this.camera.aspect=aspect;
    const subject=profiles[this.current.id];
    const room=clamp(this.width/w,.47,1.);
    // Choose distance for perspective and focal length for framing. A narrow
    // viewport must not push the camera back through a maintenance-bay wall.
    const distance=Math.min(17.04,subject.length_m*1.074);
    const lateral=distance*Math.cos(this.tilt);
    const z=subject.nose_m+subject.length_m*.52;
    const center:V=[0,subject.contact_m[0]+.155,z];
    this.camera.position.set(-lateral*Math.cos(this.azimuth),center[1]+distance*Math.sin(this.tilt),
                             center[2]-lateral*Math.sin(this.azimuth));
    this.camera.lookAt(...center);this.camera.updateMatrixWorld();
    this.camera.clearViewOffset();this.camera.aspect=aspect;this.camera.fov=37;this.camera.updateProjectionMatrix();
    const half=subject.span_m*.5,head=subject.nose_m,aft=head+subject.length_m;
    const extrema:V[]=[
      [0,center[1]-.25,head], [0,center[1],aft],
      [-half,center[1],1.84],[half,center[1],1.84],
      [-half*.618,center[1],aft-.16],[half*.618,center[1],aft-.16],
      [0,subject.contact_m[0]+2.59,aft-1.61],
      [0,.02,subject.contact_m[1]],[0,.02,subject.contact_m[2]],
    ];
    const points=extrema.map(v=>new T.Vector3(...v).project(this.camera));
    const xs=points.map(v=>v.x),ys=points.map(v=>v.y);
    const spanX=Math.max(...xs)-Math.min(...xs),spanY=Math.max(...ys)-Math.min(...ys);
    const multiplier=clamp(Math.min(1.671*room/spanX,(portrait?.502:.93)/spanY)*this.zoom,.204,4.);
    this.camera.fov=clamp(2*Math.atan(Math.tan(18.5*deg)/multiplier)/deg,10.,123.);
    const cx=(Math.max(...xs)+Math.min(...xs))*.5*multiplier;
    const cy=(Math.max(...ys)+Math.min(...ys))*.5*multiplier;
    this.camera.setViewOffset(w,h,(w-this.width+cx*w)*.5,h*((portrait?.106:-.084)-.5*cy),w,h);
    this.camera.updateProjectionMatrix();
    const r=this.gpu.renderer;
    r.shadowMap.enabled=true;
    r.shadowMap.type=T.PCFShadowMap;
    r.setRenderTarget(null);r.clear();r.render(this.scene,this.camera);
    this.dirty=false;
  }
  dispose(){
    disposeTree(this.scene);
    this.sun.shadow.dispose();
    this.gpu.renderer.shadowMap.enabled=false;
  }
}
