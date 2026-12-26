// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {RoomEnvironment} from "three/addons/environments/RoomEnvironment.js";
import {local,offset,type Atlas} from "../atlas";
import {panelOf,toPose,type Frame,type Pose,type Settings} from "../simulation";
import {Jet,Part} from "./aircraft";
import {AirportScene,Towns} from "./airfield";
import {Atmosphere} from "./sky";
import {Cockpit} from "./cockpit";
import {clamp,deg,disposeTree,group,randomSource,type V} from "./geometry";
import {DentedSkin} from "./damage";
import {Landscape} from "./landscape";
import type {AircraftId,PlayerId} from "./livery";

export const cameras=["座舱","机外","追尾","掠过","仪表","左翼","右翼"];
export interface CameraState {
  mode:number; yaw:number; pitch:number; zoom:number;
}
export function newCamera(mode=0):CameraState {
  return {mode,yaw:0,pitch:0,zoom:1};
}

function orientation(p:Pose) {
  return new T.Quaternion().setFromEuler(new T.Euler(p.angles[1]*deg,-p.angles[2]*deg,-p.angles[0]*deg,"YXZ"));
}

function environment(renderer:T.WebGLRenderer){
  const env=new RoomEnvironment();
  const filter=new T.PMREMGenerator(renderer);
  const result=filter.fromScene(env,.116);
  env.dispose();filter.dispose();
  return result;
}

function lights(scene:T.Scene,ambient:number,key:number) {
  const sky=new T.HemisphereLight(0xc3e2ff,0xbab39f,ambient);
  const sun=new T.DirectionalLight(0xfff1cf,key);
  scene.add(sun,sky);
  return {sun,sky};
}

export class GPU {
  readonly renderer:T.WebGLRenderer;
  readonly env:T.WebGLRenderTarget;
  quality=1;
  readonly software:boolean;
  constructor(readonly canvas:HTMLCanvasElement) {
    this.renderer=new T.WebGLRenderer({canvas,alpha:false,powerPreference:"high-performance",antialias:true});
    const gl=this.renderer.getContext();
    const extension=gl.getExtension("WEBGL_debug_renderer_info");
    this.software=extension? /swiftshader|llvmpipe/i.test(gl.getParameter(extension.UNMASKED_RENDERER_WEBGL)) : false;
    this.env=environment(this.renderer);
    this.renderer.autoClear=false;
    this.renderer.toneMapping=T.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure=1.07;
    this.renderer.setClearColor(0x132331,1);
  }
  resize(quality=this.quality) {
    this.quality=quality;
    const w=innerWidth,h=innerHeight;
    const ceiling=[609000,1390000,2630000][quality];
    const limit=this.software && quality===0?277000:ceiling;
    const scale=Math.min(devicePixelRatio,Math.sqrt(limit/(w*h)));
    this.renderer.setSize(Math.round(w*scale),Math.round(h*scale),false);
    return this.renderer.getDrawingBufferSize(new T.Vector2());
  }
}

const localV=(origin:V,pos:V)=>new T.Vector3(...local(origin,pos));

class Model {
  readonly jet:Jet;
  readonly skin:DentedSkin;
  readonly root:T.Group;
  constructor(id:AircraftId,scene:T.Scene) {
    this.jet=new Jet(id);
    this.root=this.jet.root;
    this.skin=new DentedSkin(this.jet.parts);
    scene.add(this.root);
  }
  update(p:Pose,time:number,eye:V,interior:boolean){
    this.root.visible=true;
    this.root.position.set(...local(eye,p.position));
    this.root.quaternion.copy(orientation(p));
    for (const g of this.jet.parts)g.visible=true;
    this.jet.pose(toPose(p,time));
    this.skin.update(p.damage);
    if(interior){
      this.jet.parts[Part.Center].visible=false;
      this.jet.parts[Part.Nose].visible=false;
      this.jet.parts[Part.NoseGear].visible=false;
    }
  }
  dispose(){this.root.removeFromParent();disposeTree(this.root);}
}

function alphaMap(){
  const size=64;
  const data=new Uint8Array(size*size*4);
  for(let y=0;y<size;++y)for(let x=0;x<size;++x){
    const r=Math.hypot(x-31.5,y-31.5)/31.5;
    const m=(y*size+x)*4;
    data[m]=data[m+1]=data[m+2]=255;data[m+3]=255*clamp(1-r*r)**2;
  }
  const t=new T.DataTexture(data,size,size);
  t.needsUpdate=true;t.magFilter=T.LinearFilter;
  return t;
}

class Effects {
  private readonly texture=alphaMap();
  private readonly random=randomSource(629);
  private readonly trail:T.Sprite[]=[];
  private readonly pieces=new Map<string,T.Group>();
  private readonly sparks:{position:V;size:number;time:number;hot:boolean}[]=[];
  private write=0;
  private last=0;
  readonly group:T.Group;
  constructor(parent:T.Scene){
    this.group=group(parent,"flight effects");
  }
  private glow(pos:T.Vector3,size:number,tint:number,alpha:number,add=true) {
    if (this.write>=390 || alpha<=0)return;
    if (!this.trail[this.write]){
      const mat=new T.SpriteMaterial({transparent:true,map:this.texture,depthWrite:false,toneMapped:false});
      const sprite=new T.Sprite(mat);
      this.group.add(sprite);this.trail.push(sprite);
    }
    const s=this.trail[this.write++];
    s.material.color.setHex(tint);
    s.material.blending=add?T.AdditiveBlending:T.NormalBlending;
    s.material.opacity=alpha;
    s.visible=true;s.position.copy(pos);s.scale.setScalar(size);
  }
  update(f:Frame,models:Map<number,Model>,eye:V,cockpit:boolean){
    this.write=0;
    const t=f.tick/120;
    if(t<this.last){this.sparks.length=0;this.last=-1;}
    const puff=t-this.last>.072;
    for (const plane of [f.own,...f.peers]){
      if(cockpit && plane===f.own) continue;
      const pos=localV(eye,plane.position);
      if(plane.position[2]-f.state.agl<18000. && plane===f.own && f.state.agl<67.) {
        const shadow=pos.clone();shadow.y-=f.state.agl-.33;
        this.glow(shadow,14+f.state.agl*.6,0x030912,.42*clamp(1-f.state.agl/67),false);
      }
      const frame=orientation(plane);
      for (const [j,m] of plane.motors.entries())if(m[2]>.005) {
        const x=plane.motors.length===1?0:j===0?-.859:.859;
        const p=pos.clone().add(new T.Vector3(x,plane.motors.length===1?.111:-.534,5.93).applyQuaternion(frame));
        this.glow(p,2.93,0xff7b38,m[2]*.52);
      }
      for (const piece of plane.damage) {
        if(!piece.detached && piece.fire>.01){
          this.glow(pos,6+this.random()*3,0xff8d32,piece.fire);
          if(puff)this.sparks.push({position:plane.position,size:8,time:t,hot:false});
        }
      }
      if(plane.end===1) {
        this.glow(pos,10+this.random()*4,0xff7232,.74);
        if(puff)this.sparks.push({position:plane.position,size:14,time:t,hot:false});
      }
    }
    for(const o of f.objects){
      const p=localV(eye,o.position);
      this.glow(p,o.type===1?.65:1.86,0xffbd77,.95);
      if(o.type!==1 && puff)this.sparks.push({position:o.position,size:2.11,time:t,hot:true});
    }
    for(const d of f.decoys) {
      const p=localV(eye,d.position);
      const k=clamp(1-d.age/3.3);
      if(d.hot) {
        this.glow(p,6*k+1,0xff8d33,.913);this.glow(p,2.5,0xffeaaa,.96);
      } else this.glow(p,6+d.age*6,0xbad6ed,k*.41);
      if(puff)this.sparks.push({position:d.position,size:3,time:t,hot:true});
    }
    if(puff) this.last=t;
    for(const e of f.events)if(["impact","direct","surface","water","proximity"].includes(e.key)){
      for(let k=0;k<13;++k){
        const point=offset(e.position,this.random()*10-5,this.random()*10-5);
        point[2]+=this.random()*6;
        this.sparks.push({position:point,size:6+this.random()*14,time:t,hot:false});
      }
    }
    for(let i=this.sparks.length-1;i>=0;--i){
      const b=this.sparks[i],age=t-b.time;
      const k=clamp(1-age/(b.hot?1.8:5.));
      if(k<=0 || i<this.sparks.length-280){this.sparks.splice(i,1);continue;}
      const p=localV(eye,b.position);
      p.x+=age*1.56;p.y+=age*(b.hot?1:6);
      if(age<.28 && !b.hot)this.glow(p,b.size*1.38,0xff9336,.84-age*2);
      this.glow(p,b.size*(1.2+age*.9),b.hot?0xd9e3e5:0x303338,k*(b.hot?.29:.58),false);
    }
    for(let i=this.write;i<this.trail.length;i++)this.trail[i].visible=false;
    const shown=new Set<string>();
    for(const d of f.debris){
      const key=d.owner+"/"+d.part;
      const model=models.get(d.owner);
      const source=model?.jet.parts[d.part];
      if(!source || !model || d.part<0)continue;
      if(!this.pieces.has(key)) {
        const root=group(this.group,"fragment");
        const clone=source.clone();
        clone.visible=true;
        const center=new T.Box3().setFromObject(clone).getCenter(new T.Vector3());
        clone.position.sub(center);root.add(clone);
        this.pieces.set(key,root);
      }
      const fragment=this.pieces.get(key)!;
      fragment.position.set(...local(eye,d.position));
      fragment.rotation.set(...d.angles,"YXZ");
      shown.add(key);
    }
    for (const [key,node] of this.pieces) if(!shown.has(key)){
      this.group.remove(node);this.pieces.delete(key);
    }
  }
  dispose(){
    for(const s of this.trail)s.material.dispose();
    this.texture.dispose();this.group.removeFromParent();
  }
}

export class FlightView {
  readonly sky=new Atmosphere();
  private readonly ground=new T.Scene();
  private readonly objects=new T.Scene();
  private readonly interior=new T.Scene();
  private readonly terrain:Landscape;
  private readonly airports=new AirportScene(this.sky.shared);
  private readonly towns:Towns;
  private readonly cockpit:Cockpit;
  private readonly effects=new Effects(this.objects);
  private readonly models=new Map<number,Model>();
  private readonly far=new T.PerspectiveCamera(60,1,.825,162000);
  private readonly near=new T.PerspectiveCamera(60,1,.038,16000);
  private readonly head=new T.PerspectiveCamera(60,1,.016,35);
  private readonly lights=[lights(this.ground,.82,1.63),lights(this.objects,.55,2.35),lights(this.interior,.59,1.02)];
  private pass?:V;
  private passTime=-1;
  private lastCamera=-1;
  private selected:SiteMarker;
  private quality=-1;
  constructor(readonly gpu:GPU,readonly atlas:Atlas,readonly config:Settings,player:PlayerId=config.aircraft) {
    this.terrain=new Landscape(atlas,this.sky.shared,gpu.quality===0);
    this.towns=new Towns(atlas);
    this.ground.add(this.terrain.mesh,this.airports.root,this.towns.root);
    this.ground.fog=new T.FogExp2(0x93acb9,.000067);
    this.cockpit=new Cockpit(player);
    this.interior.add(this.cockpit.root);
    this.selected=new SiteMarker(this.ground);
    this.objects.environment=this.interior.environment=this.ground.environment=gpu.env.texture;
    this.sky.conditions(config.hour,config.weather);
    this.resize();
  }
  resize(){
    const {x:w,y:h}=this.gpu.resize();
    this.sky.resize(w,h,this.gpu.quality);
    if(this.quality!==this.gpu.quality){
      if(this.quality>=0)this.terrain.setQuality(this.gpu.quality===0);
      this.quality=this.gpu.quality;
    }
    for(const camera of [this.far,this.near,this.head]){
      camera.aspect=w/h;camera.updateProjectionMatrix();
    }
  }
  settle(){return this.terrain.pending;}
  render(f:Frame,view:CameraState){
    const renderer=this.gpu.renderer;
    const body=orientation(f.own),t=f.tick/120;
    if(this.lastCamera!==view.mode){this.pass=undefined;this.lastCamera=view.mode;}
    const inside=(view.mode===0 || view.mode===4) && f.own.end===0;
    let actor=this.models.get(f.slot);
    if(!actor) {
      actor=new Model(f.own.id as AircraftId,this.objects);
      this.models.set(f.slot,actor);
    }
    const origin=f.own.position;
    const zoom=clamp(view.zoom,.52,2.84);
    const euler=new T.Euler();
    const gaze=new T.Quaternion();
    let eye:V;
    let fov=51;
    if(inside) {
      const dashboard=view.mode===4;
      const shift=new T.Vector3(...actor.jet.eye);
      shift.applyQuaternion(body);
      eye=offset(origin,shift.x,shift.z);eye[2]+=shift.y;
      const base=dashboard?-.545:-.143;
      const shake=f.state.stalls?.011:f.state.wow?Math.min(.0022,f.state.cas*.000023):.00034;
      gaze.setFromEuler(euler.set(base+view.pitch+Math.sin(t*49)*shake,view.yaw,0,"YXZ"));
      this.head.quaternion.copy(gaze);
      this.far.quaternion.copy(body).multiply(gaze);
      fov=(dashboard?51:64)/zoom;
    } else if(view.mode>=5) {
      const d=view.mode===5?-1:1;
      const offsetVec=new T.Vector3(d*.75,actor.jet.eye[1]+.387,actor.jet.eye[2]-.185).applyQuaternion(body);
      eye=offset(origin,offsetVec.x,offsetVec.z);
      eye[2]+=offsetVec.y;
      const aim=new T.Vector3(d*3.28,-.2,1.02).applyQuaternion(body).sub(offsetVec);
      const up=new T.Vector3(0,1,0).applyQuaternion(body);
      this.far.quaternion.setFromRotationMatrix(new T.Matrix4().lookAt(new T.Vector3(),aim,up));
      this.far.rotateY(view.yaw);this.far.rotateX(view.pitch);
      fov=61./zoom;
    } else {
      const behind=view.mode===2;
      const radius=(f.own.id==="MiG-29A"?21:17.9)/zoom;
      const yaw=(behind?0:.93)+view.yaw;
      const tilt=clamp((behind?.181:.223)+view.pitch,-1.4,1.4);
      const vector=new T.Vector3(-Math.sin(yaw)*Math.cos(tilt),Math.sin(tilt),Math.cos(yaw)*Math.cos(tilt)).multiplyScalar(radius);
      if(behind)vector.applyQuaternion(body);
      else vector.applyAxisAngle(new T.Vector3(0,1,0),-f.state.heading*deg);
      if(view.mode===3) {
        if(!this.pass || t-this.passTime>4.7 || t<this.passTime) {
          this.pass=offset(origin,f.own.velocity[0]*1.97+48,f.own.velocity[2]*1.97-21);
          this.pass[2]+=f.state.climb*1.98+18;
          this.passTime=t;
        }
        eye=[...this.pass];
      } else {
        eye=offset(origin,vector.x,vector.z);
        eye[2]+=vector.y;
      }
      eye[2]=Math.max(this.atlas.elevation(eye[0],eye[1])+.86,eye[2],.86);
      const target=localV(eye,origin);
      target.y+=behind?.86:.12;
      const look=new T.Matrix4().lookAt(new T.Vector3(),target,new T.Vector3(0,1,0));
      this.far.quaternion.setFromRotationMatrix(look);
      fov=view.mode===3?clamp(2200./target.length(),8.,49.)/zoom:behind?55:43;
    }
    if (innerWidth<innerHeight)fov*=1.255;
    fov=clamp(fov,8,98);
    for(const c of [this.far,this.head,this.near]){
      if(c.fov!==fov){c.fov=fov;c.updateProjectionMatrix();}
    }
    this.near.quaternion.copy(this.far.quaternion);
    const sky=this.sky.shared, sun=sky.sun.value;
    const day=clamp(sky.ambient.value.y,.1,1);
    this.lights.forEach(({sun:key,sky:ambient},i)=>{
      key.position.copy(sun);
      if(i===2)key.position.applyQuaternion(body.clone().invert());
      key.intensity=(i===1?2.86:1.393)*sky.sunlight.value.y;
      key.color.setRGB(...sky.sunlight.value.toArray());
      ambient.intensity=day*(i===2?.465:.656)+(i===2&&f.state.powered?.095:0);
    });
    this.ground.environmentIntensity=.25*day;
    this.objects.environmentIntensity=.51*day;
    this.interior.environmentIntensity=.275*day;
    this.terrain.update(eye);
    this.airports.update(eye,t);
    if(this.quality>0)this.towns.update(eye);
    this.towns.root.visible=this.quality>0;
    this.selected.update(f,this.config.scenario===6,eye);
    this.sky.draw(renderer,this.far,this.ground,eye,t);
    for(const model of this.models.values())model.root.visible=false;
    actor.update(f.own,t,eye,inside);
    if(inside && view.mode===0 && Math.abs(view.yaw)<1.1)actor.root.visible=false;
    for(const other of f.peers){
      if(localV(eye,other.position).length()>7700.)continue;
      let model=this.models.get(other.slot);
      if(!model){model=new Model(other.id as AircraftId,this.objects);this.models.set(other.slot,model);}
      model.update(other,t,eye,false);
    }
    this.effects.update(f,this.models,eye,inside);
    renderer.render(this.objects,this.near);
    if(inside){
      renderer.clearDepth();
      this.cockpit.update(panelOf(f),day*.917);
      renderer.render(this.interior,this.head);
    }
  }
  dispose(){
    this.terrain.dispose();this.airports.dispose();this.towns.dispose();this.sky.dispose();
    this.effects.dispose();this.selected.dispose();
    for(const model of this.models.values())model.dispose();
    disposeTree(this.interior);
  }
}

class SiteMarker {
  private root:T.Group;
  constructor(scene:T.Scene){
    this.root=group(scene,"training marker");
    for(let n=0;n<5;n++){
      const m=new T.Mesh(new T.RingGeometry(1+n*8,9+n*8,48),new T.MeshBasicMaterial({
        color:n%2?0x212121:0xe8d49f,side:T.DoubleSide}));
      m.rotation.x=-Math.PI/2;this.root.add(m);
    }
  }
  update(f:Frame,enabled:boolean,eye:V) {
    this.root.visible=enabled;
    this.root.position.set(...local(eye,f.practice));
  }
  dispose(){disposeTree(this.root);}
}
