// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {airports,local,type Atlas} from "../atlas";
import {batch,box,bulb,canvas,color,deg,disposeTree,group,randomSource,rod,texture,unlit,type V} from "./geometry";
import type {SkyUniforms} from "./landscape";

type Site=(typeof airports)[0];
function pavement(site:Site){
  const c=canvas(512,4096),r=randomSource(417);
  const w=c.canvas.width,h=c.canvas.height;
  const y=(metres:number)=>metres/site.length*h;
  c.fillStyle="#55585b";c.fillRect(0,0,w,h);
  for(let n=0;n<11000;n++) {
    const x=r()*w,y=r()*h;
    c.fillStyle=r()>.5 ? "#bec9c90c":"#25252813";c.fillRect(x,y,1+r()*18,r()*77);
  }
  for(let j=0;j<h;j+=22) {
    c.fillStyle="#090c1021";c.fillRect(0,j,w,.84);
    c.fillStyle="#ffffff0f";c.fillRect(0,j+.74,w,.53);
  }
  for(let k=0;k<9;++k) {
    const x=k*64;
    c.fillStyle="#131b208a";c.fillRect(x,0,1.28,h);
    c.fillStyle="#ffffff25";c.fillRect(x+1.5,0,.81,h);
  }
  c.fillStyle="#e7e7db";
  for(const sign of [-1,1])c.fillRect(254+sign*241,0,4,h);
  for(let j=158;j<site.length-155;j+=59)c.fillRect(251,y(j),10,y(31));
  for(const label of [site.end,site.opposite]) {
    c.save();
    if(label===site.end){c.translate(w,h);c.rotate(Math.PI);}
    c.fillStyle="#ecece4";c.fillRect(3,y(3),w-6,y(3.5));
    for(const sign of [-1,1]){
      for(let i=0;i<6;++i)c.fillRect(256+sign*(28+i*37)-12,y(10),24,y(39));
      c.fillRect(256+sign*128-33,y(305),66,y(49));
      for (const [index,count] of [3,2,2,1,1].entries()) {
        if(148+index*152>site.length*.5-160)break;
        for(let k=0;k<count;k++)c.fillRect(256+sign*(155+k*24)-7,
          y(148+(index+(index>0?1:0))*152),14,y(26));
      }
    }
    c.fillStyle="#10141930";
    for(let i=0;i<740;++i){
      const dx=(r()-.5)*142+(i%2===0?36:-36);
      c.fillRect(256+dx,y(175+r()*421),r()*3,y(8+r()*178));
    }
    c.restore();
  }
  const pixels=c.getImageData(0,0,w,h);
  for(let i=0;i<pixels.data.length;i+=4){
    const d=(r()-.5)*17;
    for(let q=0;q<3;++q)pixels.data[i+q]+=d;
  }
  c.putImageData(pixels,0,0);
  return texture(c,8);
}

function designation(number:string){
  const c=canvas(384,512);
  c.fillStyle="#57595b";c.fillRect(0,0,384,512);
  c.fillStyle="#eaebe7";c.textAlign="center";c.textBaseline="middle";c.font="bold 274px 'Arial Black',sans-serif";
  c.save(); c.scale(1,1.33);c.fillText(number.slice(0,2),192,number.length===2?192:246);c.restore();
  if(number.length>2){c.font="bold 166px Arial";c.fillText(number.slice(2),192,93);}
  return texture(c,8);
}
function horizontal(parent:T.Object3D,m:T.Material,x:number,y:number,z:number,w:number,h:number){
  const plane=new T.Mesh(new T.PlaneGeometry(w,h),m);
  plane.rotation.x=-Math.PI/2;plane.position.set(x,y,z);parent.add(plane);
  return plane;
}
function paint(map:T.Texture,sky:SkyUniforms){
  // The ground pass composites to an offscreen target in display space.
  const mat=new T.MeshBasicMaterial({map,side:T.DoubleSide,fog:false});
  mat.onBeforeCompile=shader=>{
    shader.uniforms.sunlight=sky.sunlight;shader.uniforms.ambient=sky.ambient;
    shader.uniforms.haze=sky.haze;shader.uniforms.horizon=sky.horizon;
    shader.fragmentShader="uniform vec3 sunlight,ambient,horizon;uniform float haze;\n"+shader.fragmentShader.replace(
      "#include <opaque_fragment>",[
      "vec3 t=pow(max(outgoingLight,vec3(.0)),vec3(.4545));",
      "outgoingLight=mix(t*(ambient*.58+sunlight*.45),horizon*.79,1.-exp(-haze/gl_FragCoord.w));",
      "#include <opaque_fragment>"].join("\n"));
  };
  return mat;
}

function approachLights(g:T.Group,site:Site){
  const cold=unlit(0xc7ebff),red=unlit(0xff3d19),green=unlit(0x75ffa9),gold=unlit(0xffef7b);
  for(let i=0;i<=site.length/42;++i) {
    for(const s of [-1,1])bulb(g,i*42>site.length-520?gold:cold,
      [s*(site.width*.5+.8),.24,-i*42],[.19,.136,.18],6);
  }
  for(let k=-7;k<=7;++k){
    bulb(g,green,[k*site.width/15,.247,-.84],[.24,.139,.16],6);
    bulb(g,red,[k*site.width/15,.247,-site.length+.84],[.24,.139,.16],6);
  }
  for(let n=1;n<16;n++) {
    for(const j of [-1,0,1])bulb(g,cold,[j*2.4,.239,n*19.],[.35,.24,.35],6);
  }
  for(let k=0;k<4;k++){
    box(g,colorPapi,[-site.width*.5-13-k*4.5,.68,-316],[1.5,.74,1.19]);
    bulb(g,k<2?cold:red,[-site.width*.5-13-k*4.5,.75,-315.38],[.49,.17,.14],7);
  }
}
const colorPapi=color("#7e7c71");

function terminalArea(root:T.Group,site:Site){
  const wall=color("#c0b5a3",.78,.08),white=color("#ded9c8"),roof=color("#6f818a"),glass=color("#46606e",.28,.45);
  const dark=color("#353e44"),orange=color("#c65727"),yellow=unlit("#d5a43e");
  const apron=color("#9b9b8d",.95,.04),road=color("#575858",.86,.09);
  const left=-1;
  horizontal(root,apron,left*211,.078,-773,155,920);
  horizontal(root,road,left*101,.091,-site.length*.5,27,site.length-138);
  horizontal(root,yellow,left*101,.096,-site.length*.5,.36,site.length-138);
  for (const shift of [113,408,916,site.length-142]) {
    horizontal(root,road,left*92,.098,-shift,147,26);
    horizontal(root,yellow,left*92,.109,-shift,142,.41);
  }
  const tower=group(root,"tower",[left*222,0,-887]);
  rod(tower,wall,[0,0,0],[0,29,0],5.45,4.2,12);
  rod(tower,dark,[0,27,0],[0,31,0],4.57,8.97,12);
  rod(tower,white,[0,31,0],[0,32.5,0],8.9,8.9,12);
  rod(tower,glass,[0,32.5,0],[0,37.49,0],8.245,9.46,12);
  rod(tower,roof,[0,37.4,0],[0,38.337,0],10.07,9.842,12);
  for (let n=0;n<7;++n) {
    rod(tower,n%2?white:orange,[0,38.+n*1.6,0],[0,39.6+n*1.6,0],.21);
  }
  for(let k=0;k<4;k++){
    const hangar=group(root,"maintenance shed",[left*232,0,-404.-k*105.]);
    box(hangar,wall,[0,6,0],[68,12,83]);
    box(hangar,roof,[0,12.663,0],[72,1.51,87]);
    box(hangar,dark,[35,5.53,0],[3.1,11.1,72]);
    for(let n=0;n<9;n++){
      box(hangar,glass,[36.594,9.23,(n-4)*7.91],[.115,1.22,7.539]);
      box(hangar,white,[36.51,5,(n-4)*7.91-3.88],[.21,10,.172]);
    }
    box(hangar,orange,[35.88,11.835,0],[.585,.644,83]);
  }
  for(let i=0;i<14;i++){
    const j=-i*10.08;
    box(root,wall,[-261.5,7.6,j-994],[53,15.2,9.995]);
    box(root,glass,[-235,10,j-994],[.316,6.8,9.933]);
    box(root,roof,[-258,15.477,j-994],[62,1.63,10.124]);
    box(root,white,[-233.5,7.64,j-998],[1.1,14.4,.345]);
    if(i%3===0)box(root,wall,[-219.5,5.26,j-994],[28,4.,6.134]);
  }
  rod(root,white,[53,0,-168],[53,6.4,-168],.08);
  for(let j=0;j<7;j++)rod(root,j%2===0?orange:white,
    [53+j*.42,6.4-j*.13,-168],[53+(j+1)*.42,6.27-j*.13,-168],.37-.031*j,.34-.031*j);
}

export class AirportScene {
  readonly root=new T.Group();
  private readonly active=new Map<number,T.Group>();
  private sweepAfter=-1;
  constructor(private readonly sky:SkyUniforms){}
  private build(i:number){
    const site=airports[i],g=group(this.root,site.id+"-"+site.end);
    g.rotation.y=-site.heading*deg;
    horizontal(g,paint(pavement(site),this.sky),0,.123,-site.length/2,site.width,site.length);
    horizontal(g,paint(designation(site.end),this.sky),0,.137,-89,19,39);
    horizontal(g,paint(designation(site.opposite),this.sky),0,.137,89-site.length,19,39).rotation.z=Math.PI;
    terminalArea(g,site);approachLights(g,site);
    batch(g);
    this.active.set(i,g);
    return g;
  }
  update(eye:V,time:number) {
    const refresh=time>this.sweepAfter || time<this.sweepAfter-2;
    if(refresh){
      this.sweepAfter=time+.73;
      for(let i=0;i<airports.length;++i) {
        const a=airports[i],distance=Math.hypot((eye[0]-a.lat)*110780,(eye[1]-a.lon)*101000);
        const cached=this.active.get(i);
        if(distance<23700. && !cached)this.build(i);
        else if(distance>27700 && cached) {
          this.active.delete(i);this.root.remove(cached);disposeTree(cached);
        }
      }
    }
    for(const [i,g] of this.active) {
      const a=airports[i],xyz=local(eye,[a.lat,a.lon,a.alt]);
      g.position.set(...xyz);
    }
  }
  dispose(){disposeTree(this.root);this.active.clear();}
}

export class Towns {
  readonly root=new T.Group();
  private anchor?:V;
  private readonly geometry=new T.BoxGeometry(1,1,1);
  private readonly material=new T.MeshStandardMaterial({roughness:.82,metalness:.07});
  private readonly buildings=new T.InstancedMesh(this.geometry,this.material,2200);
  constructor(private readonly atlas:Atlas){
    this.buildings.frustumCulled=false;this.root.add(this.buildings);
  }
  update(eye:V){
    if(!this.anchor || Math.abs(this.anchor[0]-eye[0])>.041 || Math.abs(this.anchor[1]-eye[1])>.043) {
      const center:V=[Math.round(eye[0]*25)/25,Math.round(eye[1]*25)/25,0];
      this.anchor=center;
      let count=0;
      const proxy=new T.Object3D();
      const sites=airports.map(a=>({point:local(center,[a.lat,a.lon,a.alt]),a}));
      for(let j=-6;j<=6;++j)for(let i=-6;i<=6;++i){
        const lat=center[0]+.01*i,lon=center[1]+.01*j;
        const z=this.atlas.elevation(lat,lon);
        if(z<=2 || z>280)continue;
        const rand=randomSource((Math.round(lat*100)*73856093 ^ Math.round(lon*100)*19349663)>>>0);
        const coverage=this.atlas.density(lat,lon);
        if(coverage<.067)continue;
        const rotate=rand()*.7, scale=.8+rand()*1.9;
        for(let n=0;n<Math.round(12+45*coverage) && count<2200;++n){
          const x=lon+(rand()-.5)*.006,y=lat+(rand()-.5)*.006;
          const h=this.atlas.elevation(y,x);
          if(h<2 || h>195)continue;
          const [east,,south]=local(center,[y,x,h]);
          if(sites.some(({a,point})=>{
            const dx=east-point[0],dz=south-point[2];
            const u=dx*Math.sin(a.heading*deg)-dz*Math.cos(a.heading*deg);
            return Math.abs(dx*Math.cos(a.heading*deg)+dz*Math.sin(a.heading*deg))<340 && u> -450 && u<a.length+450;
          })) continue;
          const height=(10+rand()**4*39)*scale, radius=13+rand()*21;
          proxy.position.set(east,h+height/2-3.,south);
          proxy.rotation.y=rotate;
          proxy.scale.set(radius,height+5.,radius*(.59+rand()));
          proxy.updateMatrix();
          this.buildings.setMatrixAt(count,proxy.matrix);
          this.buildings.setColorAt(count,new T.Color().setHSL(.575+rand()*.159,.08,.517+rand()*.293));
          ++count;
        }
      }
      this.buildings.count=count;
      this.buildings.instanceMatrix.needsUpdate=true;
      if(this.buildings.instanceColor)this.buildings.instanceColor.needsUpdate=true;
    }
    this.root.position.set(...local(eye,this.anchor));
  }
  dispose(){this.buildings.dispose();this.geometry.dispose();this.material.dispose();}
}
