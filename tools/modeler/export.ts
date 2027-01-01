// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {GlobalFonts} from "@napi-rs/canvas";
import {mkdirSync,writeFileSync,existsSync,readFileSync} from "node:fs";
import {createHash} from "node:crypto";
import {component,storeCount} from "./stores";
import {installWetCarriers} from "./external_stores";
import {fuelCells} from "./fuel_cells";
import {installGunPorts} from "./gun_ports";
import {Freedom} from "./freedom";
import {Nanchang} from "./nanchang";
import {NanchangCockpit} from "./nanchang_cockpit";
import {Chengdu} from "./chengdu";
import {Firebird} from "./firebird";
import {DragonFinish} from "./firebird_finish";
import {FirebirdCockpit} from "./firebird_cockpit";
import {Eagle} from "./eagle";
import {Boeing} from "./boeing";
import {NgFlightDeck} from "./ng_deck";
import {Badger,BadgerCockpit} from "./badger";
import {Stratofortress} from "./strato";
import {StratoCockpit} from "./strato_cockpit";
import {Antei} from "./antei";
import {Flagon} from "./flagon";
import {FlagonCockpit} from "./flagon_cockpit";
import {Lightning} from "./lightning";
import {LightningCockpit} from "./lightning_cockpit";
import {Mirage} from "./mirage";
import {MirageCockpit} from "./mirage_cockpit";
import {Model as A340} from "./fleet/A340-313";
import {Trident} from "./trident";
import {Tupolev} from "./tupolev";
import {Shenyang} from "./shenyang";
import {ChingKuo} from "./chingkuo";
import {ChingKuoCockpit} from "./chingkuo_cockpit";
import {ShenyangCockpit} from "./shenyang_cockpit";
import {Jet} from "./aircraft";
import {Cockpit} from "./cockpit";
import {parked} from "./mechanics";
import {initialPanel} from "./state";
import {type AircraftId,type PlayerId} from "./livery";
import {albedos,replacement,swatch} from "./finish";

const target="local/bake";
mkdirSync(target,{recursive:true});
GlobalFonts.registerFromPath("native/fonts/NotoSansSC.ttf","Noto Sans SC");
const digest=(x:Buffer)=>createHash("sha256").update(x).digest("hex").slice(0,18);
const compact=(v:number)=>Math.round(v*1.e7)/1.e7;
const transform=(m:T.Matrix4)=>[...m.elements.slice(0,3),...m.elements.slice(4,7),
    ...m.elements.slice(8,11),...m.elements.slice(12,15)].map(compact);
function save(path:string,data:Buffer) {
  if(!existsSync(path)||!readFileSync(path).equals(data))writeFileSync(path,data);
}

interface NodeData {
  name:string;parent:number;part:number;local:number[];absolute:number[];
  props:Record<string,unknown>;kind?:string;mat?:number;mesh?:number[];binding?:string;
}

export function bake(key:string,root:T.Group,parts:T.Group[],eye:number[]) {
  installWetCarriers(key,parts);
  fuelCells(key,parts);
  installGunPorts(key,root,parts);
  const arrays:Buffer[]=[];
  let bytes=0,verts=0,faces=0;
  const nodes:NodeData[]=[];
  const mats:Record<string,unknown>[]=[];
  const materialIndex=new Map<T.Material,number>();
  const paintIndex=new Map<T.Texture,string>();
  const liveries:Record<string,string>[]=[];
  const manifest="native/components/known/aircraft/"+key+".json";
  const slots=existsSync(manifest)?Object.keys(JSON.parse(readFileSync(manifest,"utf8")).roles.liveries??{}).length:0;
  const painted=new Set<string>();
  const add=(array:Float32Array|Uint32Array)=>{
    const offset=bytes;
    const buf=Buffer.from(array.buffer,array.byteOffset,array.byteLength);
    arrays.push(buf);bytes+=buf.byteLength;
    return offset;
  };
  function paint(map:T.Texture|undefined|null){
    if(!map)return "";
    if(paintIndex.has(map))return paintIndex.get(map);
    const buffer=(map.image as {toBuffer:(type:string)=>Buffer}).toBuffer("image/png") as Buffer;
    const tag=digest(buffer);
    save(target+"/"+tag+".png",buffer);
    paintIndex.set(map,tag);
    return tag;
  }
  function getMaterial(m:T.MeshStandardMaterial) {
    if(materialIndex.has(m))return materialIndex.get(m)!;
    const matId=mats.length;
    const screen=["primary","alerts","powerplant","alpha_g","rpm_pair","tape","checks"].includes(m.name);
    const solid=slots&&!m.map?swatch(m):undefined;
    const map=solid??m.map;
    const sheet=screen?"":paint(map);
    if(sheet&&slots&&!painted.has(sheet)){
      painted.add(sheet);
      albedos(()=>{
        for(let slot=1;slot<=slots;slot++){
          const variant=replacement(map!,slot);
          if(!variant)break;
          const tag=paint(variant);
          if(tag&&sheet!==tag)(liveries[slot-1]??={})[sheet]=tag;
          paintIndex.delete(variant);
        }
      });
    }
    mats.push({label:m.name,color:solid?[1,1,1]:m.color.toArray().map(compact),solid:solid?true:undefined,rough:m.roughness??.58,
      metal:m.metalness??.08,alpha:m.transparent?m.opacity:1,glass:m.transparent,
      light:m.emissive?.toArray().map(compact)??[0,0,0],
      map:sheet,grain:m.bumpMap&&m.bumpMap!==m.map?paint(m.bumpMap):"",
      flip:m.side===T.BackSide,face:m.side===T.FrontSide,
      vertex:m.vertexColors,unlit:m instanceof T.MeshBasicMaterial,
    });
    materialIndex.set(m,matId);
    return matId;
  }
  function visit(o:T.Object3D,parent:number,part:number){
    if(o instanceof T.InstancedMesh || o.name==="collimated image")return;
    if(o instanceof T.Mesh && o.material instanceof T.ShaderMaterial)return;
    if(parent===0 && parts.length>0) part=parts.indexOf(o as T.Group);
    if(o.userData.pylon!==undefined)part=24+Number(o.userData.pylon);
    const c:NodeData={name:o.name,parent,part,local:transform(o.matrix),
      absolute:transform(o.matrixWorld),props:{}};
    const id=nodes.push(c)-1;
    for(const k of ["internals","inside_part","pylon","pylon_station","hinge","optics","extension","followsWing","axis","bearing","pointers","slot","motion","engine","side","origin","leg","guide","apart"])
      if(k in o.userData)c.props[k]=o.userData[k];
    if(o.name==="jet pipe" || (parent>=0 && nodes[parent].props.exhaustAssembly))
      c.props.exhaustAssembly=true;
    if(parent>=0 && (nodes[parent].props.internals || nodes[parent].props.inside_part))c.props.inside_part=true;
    if(o instanceof T.Mesh) {
      if(part>=3 && part<=6 && parent>=0){
        let index=parent;
        while(index>0){
          const owner=nodes[index];
          if(owner.props.followsWing){c.props.supported=true;break;}
          if(owner.props.hinge!==undefined) {
            c.props.hinge=owner.props.hinge;
            c.props.joint=owner.name;
            if(owner.props.slot!==undefined)c.props.element=owner.props.slot;
          }
          index=owner.parent;
        }
      }
      const geo=o.geometry as T.BufferGeometry;
      if(!geo.getAttribute("normal"))geo.computeVertexNormals();
      const {position:p,normal:n,uv,color}=geo.attributes;
      if(!p||p.count<3)throw Error("Empty mesh "+o.name);
      if(Array.isArray(o.material))throw Error("Multiple materials on "+o.name);
      const mat=o.material as T.MeshStandardMaterial;
      c.mat=getMaterial(mat);
      if(o.userData.live) c.binding=part===11 || part===12?"beacon":"lamp";
      if(mat.name)c.kind=mat.name;
      const stream=new Float32Array(p.count*11);
      for(let i=0;i<p.count;++i){
        const row=i*11;
        stream[row]=p.getX(i);stream[row+1]=p.getY(i);stream[row+2]=p.getZ(i);
        stream[row+3]=n.getX(i);stream[row+4]=n.getY(i);stream[row+5]=n.getZ(i);
        stream[row+6]=uv?uv.getX(i):0.;stream[row+7]=uv?1.-uv.getY(i):0.;
        stream[row+8]=color?color.getX(i):1;stream[row+9]=color?color.getY(i):1;
        stream[row+10]=color?color.getZ(i):1;
      }
      if(!stream.every(Number.isFinite))throw Error("Non-finite "+(o.name||o.parent!.name));
      const index=geo.index?.array??null;
      const idx=index?new Uint32Array(index):Uint32Array.from({length:p.count},(_,i)=>i);
      c.mesh=[add(stream),p.count,add(idx),idx.length];
      verts+=p.count;faces+=idx.length/3;
    }
    for(const child of o.children)visit(child,id,part);
  }
  root.updateMatrixWorld(true);
  visit(root,-1,-1);
  for(let i=0;i<slots;i++)if(!liveries[i])throw Error("Missing paint "+key+" / "+(i+1));
  const info={format:1,key,eye,nodes,materials:mats,liveries};
  writeFileSync(target+"/"+key+".json",JSON.stringify(info));
  writeFileSync(target+"/"+key+".bin",Buffer.concat(arrays));
  console.log(key,{nodes:nodes.length,materials:mats.length,paint:paintIndex.size,verts,faces});
}

// The fleet exporter also imports bake(). Only the main CLI dispatches these models.
export function bakeSelected(entries:string[]) {
  for(let id=2;id<storeCount;id++){
    const key="store-"+id;
    if(!entries.length||entries.includes(key))bake(key,component(id),[],[0,0,0]);
  }
  if(!entries.length||entries.includes("F-5A")){
    const plane=new Freedom();
    const pose=parked();pose.compression=[0,0,0];pose.nozzle=[.846153846,.846153846];
    plane.pose(pose);
    bake("F-5A",plane.root,plane.parts,plane.eye);
  }
  if(!entries.length||entries.includes("J-12")){
    const plane=new Nanchang();
    const pose=parked();pose.compression=[0,0,0];pose.nozzle=[.846153846,.846153846];
    plane.pose(pose);
    bake("J-12",plane.root,plane.parts,plane.eye);
  }
  if(!entries.length||entries.includes("B-52H.pit")){
    const crew=new StratoCockpit();
    bake("B-52H.pit",crew.root,[],[0,0,0]);
  }
  if(!entries.length||entries.includes("B737-800.pit")){
    const deck=new NgFlightDeck();
    bake("B737-800.pit",deck.root,[],[0,0,0]);
  }
  if(!entries.length||entries.includes("J-12.pit")){
    const cabin=new NanchangCockpit();
    bake("J-12.pit",cabin.root,[],[0,0,0]);
  }
  if(!entries.length||entries.includes("F-15C")){
    const plane=new Eagle();
    const pose=parked();pose.compression=[0,0,0];pose.nozzle=[.846153846,.846153846];
    plane.pose(pose);
    bake("F-15C",plane.root,plane.parts,plane.eye);
  }
  if(!entries.length||entries.includes("J-10A")){
    const plane=new Firebird();
    const pose=parked();
    pose.compression=[0,0,0];
    plane.pose(pose);
    bake("J-10A",plane.root,plane.parts,plane.eye);
  }
  if(!entries.length||entries.includes("J-10A.pit")){
    const cabin=new FirebirdCockpit(new DragonFinish());
    bake("J-10A.pit",cabin.root,[],[0,0,0]);
  }
  if(!entries.length||entries.includes("J-7G")){
    const plane=new Chengdu();
    const pose=parked();pose.compression=[0,0,0];pose.nozzle=[.846153846,.846153846];
    plane.pose(pose);
    bake("J-7G",plane.root,plane.parts,plane.eye);
  }
  if(!entries.length||entries.includes("F-15C.pit")){
    const cabin=new Cockpit("F-15C");
    cabin.update(initialPanel("F-15C"));
    bake("F-15C.pit",cabin.root,[],[0,0,0]);
  }
  if(!entries.length||entries.includes("J-7G.pit")){
    const cabin=new Cockpit("J-7G");
    cabin.update(initialPanel("J-7G"));
    bake("J-7G.pit",cabin.root,[],[0,0,0]);
  }
  if(!entries.length||entries.includes("F-CK-1A")){
    const plane=new ChingKuo();
    const pose=parked();
    pose.compression=[0,0,0];
    plane.pose(pose);
    bake("F-CK-1A",plane.root,plane.parts,plane.eye);
  }
  if(!entries.length||entries.includes("F-CK-1A.pit")){
    const cabin=new ChingKuoCockpit();
    bake("F-CK-1A.pit",cabin.root,[],[0,0,0]);
  }
  if(!entries.length||entries.includes("J-8I")){
    const plane=new Shenyang();
    const pose=parked();pose.compression=[0,0,0];
    plane.pose(pose);
    bake("J-8I",plane.root,plane.parts,plane.eye);
  }
  if(!entries.length||entries.includes("J-8I.pit")){
    const cabin=new ShenyangCockpit();
    bake("J-8I.pit",cabin.root,[],[0,0,0]);
  }
  for(const [id,Liner] of [["Trident-1E",Trident],["Tu-154",Tupolev],["A340-313",A340],["B-52H",Stratofortress],["Lightning-F6",Lightning],["Mirage-2000-5",Mirage],["An-22",Antei],["Su-15TM",Flagon]] as const){
    if(entries.length&&!entries.includes(id))continue;
    const liner=new Liner();
    const pose=parked();
    pose.compression=[0,0,0];
    liner.pose(pose);
    bake(id,liner.root,liner.parts,liner.eye);
  }
  if(!entries.length||entries.includes("Su-15TM.pit")){
    const cabin=new FlagonCockpit();
    bake("Su-15TM.pit",cabin.root,[],[0,0,0]);
  }
  if(!entries.length||entries.includes("Lightning-F6.pit")){
    const cabin=new LightningCockpit();
    bake("Lightning-F6.pit",cabin.root,[],[0,0,0]);
  }
  if(!entries.length||entries.includes("Mirage-2000-5.pit")){
    const cabin=new MirageCockpit();
    bake("Mirage-2000-5.pit",cabin.root,[],[0,0,0]);
  }
  if(!entries.length||entries.includes("H-6N")){
    const jet=new Badger();
    const pose=parked();
    pose.compression=[0,0,0];
    jet.pose(pose);
    bake("H-6N",jet.root,jet.parts,jet.eye);
  }
  if(!entries.length||entries.includes("H-6N.pit")){
    const cabin=new BadgerCockpit();
    bake("H-6N.pit",cabin.root,[],[0,0,0]);
  }
  if(!entries.length||entries.includes("B737-800")){
    const liner=new Boeing();
    const pose=parked();pose.compression=[0,0,0];
    liner.pose(pose);
    bake("B737-800",liner.root,liner.parts,liner.eye);
  }
  for(const id of ["F-20","MiG-29A","F-5E"] as AircraftId[]){
    if(!entries.length || entries.includes(id)){
      const jet=new Jet(id);
      const pose=parked();pose.compression=[0,0,0];pose.nozzle=[.846153846,.846153846];
      jet.pose(pose);bake(id,jet.root,jet.parts,jet.eye);
    }
    if(id!=="F-5E" && (!entries.length || entries.includes(id+".pit"))){
      const cabin=new Cockpit(id as PlayerId);
      cabin.update(initialPanel(id));
      bake(id+".pit",cabin.root,[],[0,0,0]);
    }
  }
}
