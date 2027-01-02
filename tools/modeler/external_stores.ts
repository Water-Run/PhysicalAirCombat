// SPDX-License-Identifier: GPL-3.0-or-later
// Original artwork in the same right / up / aft frame as the suspended
// point masses. Only these adapters move with a wing, never the keel set.
import * as T from "three";
import data from "../../data/external-stores.json";
import fleet from "../../data/fleet.json";
import eagle from "../../data/shells/F-15C.json";
import dragonGear from "../../data/gear/J-10A.json";
import {batch,box,bulb,canvas,color,disc,group,line,loft,mesh,quad,ring,rod,type Station,type V} from "./geometry";
import {hatch,joint,painted,prime} from "./finish";
import {wingBottomY} from "./bays";
import type {Rib} from "./geometry";

const alloy=color(0x849096,.41,.74),light=color(0xb9c0bd,.385,.64);
const steel=color(0x4d5456,.43,.74),hose=color(0x32373a,.79,.08);
const cradle=color(0x929da4,.49,.26),ochre=color(0xb9853d,.59,.31);
const dull=color(0x3f474a,.63,.42);
const tanks=data.tanks;
type Tank=(typeof tanks)[number];
export const tankIds=tanks.map(t=>t.id);

function skin(t:Tank){
  const c=canvas(1536,512);
  prime(c);
  c.fillStyle=({17:"#89959d",18:"#acb4ad",19:"#9eaab4",20:"#b7bcbd",21:"#b4bdc0",
      22:"#b1b9ba",23:"#c6ccca",24:"#a1aeb5",25:"#a1aeb5",27:"#d2d2c6",28:"#9ea7af"} as Record<number,string>)[t.id];
  c.fillRect(0,0,1536,512);
  for(const x of [185,437,644,918,1077,1336]){
    joint(c,x,0,0,512,false);
    c.fillStyle="#2d343825";c.fillRect(x-.6,0,1.3,512);
  }
  for(const y of [128,384]){
    joint(c,186,y,1150,0,false);
    c.save();
    c.translate(773,y);
    // The right side reads toward the nose and the left side toward
    // the tail. The two loft quadrants have opposite vertical directions.
    if(y>256)c.scale(-1,1);else c.scale(1,-1);
    c.fillStyle="#192630b8";c.font="bold 15px monospace";
    c.fillText("EXT   "+Math.round(t.litres)+" L",-167,25);
    c.font="12px monospace";c.fillText("SIM  /  "+t.id+"-03",-165,42);
    c.fillStyle="#29323789";c.fillRect(-176,12,3,32);
    for(let j=0;j<5;j++)c.fillRect(54,15+j*4,22+(j*17)%34,1.5);
    c.strokeStyle="#6f332aab";c.lineWidth=1.9;
    c.beginPath();c.moveTo(157,20);c.lineTo(181,20);c.lineTo(175,15);
    c.moveTo(181,20);c.lineTo(175,25);c.stroke();
    hatch(c,221,-36,59,29);
    c.strokeStyle="#24343b70";c.beginPath();c.roundRect(221,-36,59,29,5);c.stroke();
    c.restore();
  }
  if(t.id===28){
    // Two narrow, interrupted service straps visible on the 1448 wing tank.
    for(const u of [.39,.643])for(const y of [128,384]){
      c.fillStyle="#303941cc";c.fillRect(u*1536-4,y-63,8,117);
      joint(c,u*1536-6,y-65,0,120,false);
    }
  }
  return painted(c,.49,.29);
}

export function dropTank(id:number){
  const t=tanks.find(t=>t.id===id);
  if(!t)throw Error("Unknown external tank "+id);
  const root=new T.Group();
  root.name=t.type;
  const r=t.radius,l=t.length;
  const fore=id===18?.261:id===17?.303:.288;
  const aft=id===18?.305:id===20?.393:.363;
  const section=(u:number)=>{
    if(u<fore){
      const q=1-u/fore;
      return Math.sqrt(Math.max(0.,1-q*q))*(1-.069*q*q);
    }
    if(u<=1-aft)return 1;
    const q=1-(1-u)/aft;
    return Math.sqrt(Math.max(0.,1-q*q))*(1-.24*q*q);
  };
  // More axial rings at the poles. Keep the service collars out of the
  // volume integral, which must enclose the nominal liquid inventory.
  const rows:Station[]=[];
  const joints=[.12,.285,.419,.598,.701,.87];
  const samples=Array.from({length:65},(_,i)=>.5-.5*Math.cos(i*Math.PI/64))
    .filter(u=>joints.every(at=>Math.abs(u-at)*l>.011));
  // The low relief of a flush fastener should affect its seat, not a
  // long surrounding skin triangle. Fit both sides of each printed seam.
  for(const u of joints)samples.push(u-.006/l,u+.006/l);
  let volume=0.;
  for(const [i,u] of samples.sort((a,b)=>a-b).entries()){
    const w=Math.max(.002,r*section(u));
    const z=l*(u-.5);
    if(i>0){
      const [last,r0]=rows[i-1];
      volume+=Math.PI*(z-last)*(r0*r0+w*r0+w*w)/3;
    }
    rows.push([z,w,-w,w]);
  }
  if(volume*1000<t.litres)throw Error("Fuel volume exceeds envelope "+id);
  loft(root,skin(t),rows,48);
  disc(root,alloy,[0,0,-.5*l],.002,12).rotation.y=Math.PI;
  disc(root,steel,[0,0,.5*l],.002,12);
  for(const u of joints){
    const z=l*(u-.5),w=.5*r*(section(u-.006/l)+section(u+.006/l));
    ring(root,u===.12?light:alloy,[0,0,z],w,.0012,48);
    if(u<.2 || u>.82)continue;
    for(let i=0;i<12;i++){
      const a=i*Math.PI/6,dx=Math.cos(a),dy=Math.sin(a);
      rod(root,steel,[dx*(w-.001),dy*(w-.001),z],[dx*(w+.0013),dy*(w+.0013),z],.0034,.0032,8);
    }
  }
  for(const z of [-.371,.371]){
    const tab=group(root,"suspension eye",[0,r,z]);
    box(tab,alloy,[0,.002,0],[.093,.019,.161],.008);
    for(const side of [-1,1]){
      box(tab,steel,[side*.023,.018,0],[.012,.034,.069],.006);
      for(const end of [-1,1])rod(tab,light,[side*.033,.009,end*.052],[side*.033,.015,end*.052],.006,.006,6);
    }
    rod(tab,light,[-.036,.029,0],[.036,.029,0],.009,.009,12);
  }
  // A fuel cap, its guard and a small low-point service plug.
  const port=group(root,"filler",[0,0,-.124*l]);
  port.rotation.z=.716;
  rod(port,alloy,[0,r-.019,0],[0,r+.004,0],.061,.053,28);
  rod(port,dull,[0,r+.004,0],[0,r+.006,0],.042,.042,24);
  rod(port,light,[0,r+.006,0],[0,r+.009,0],.032,.032,24);
  box(port,ochre,[0,r+.011,0],[.05,.004,.011],.002);
  for(const s of [-1,1])rod(port,steel,[s*.047,r,0],[s*.047,r+.008,0],.004,.004,6);
  rod(root,alloy,[0,-r+.007,.081*l],[0,-r-.004,.081*l],.024,.018,12);
  rod(root,dull,[0,-r-.004,.081*l],[0,-r-.006,.081*l],.011,.011,6);
  rod(root,alloy,[0,r-.012,0],[0,r+.025,0],.043,.033,18);
  rod(root,hose,[0,r+.025,0],[0,r+.029,0],.028,.028,14);
  if(id===28){
    const tail=group(root,"tank tail fairing");
    // Shallow tail ribs remain inside the same measured contact envelope.
    const finish=color(0x939fa8,.482,.184);
    for(let k=0;k<4;k++){
      const blade=group(tail,"aft tab",[0,0,.359*l]);
      blade.rotation.z=k*Math.PI*.5;
      const geo=new T.Shape();
      geo.moveTo(.12,0);geo.lineTo(.243,0);
      geo.lineTo(.317,.138);geo.lineTo(.312,.268);
      geo.lineTo(.11,.491);geo.lineTo(.075,.469);geo.closePath();
      const g=new T.ExtrudeGeometry(geo,{depth:.009,bevelEnabled:false});
      g.translate(0,0,-.0045);g.rotateX(Math.PI*.5);
      mesh(blade,g,finish);
    }
  }
  // A removable fairing over the service connection on the centre tank.
  if(t.center)bulb(root,cradle,[0,r-.024,-.201],[.066,.046,.109],20);
  batch(root);
  return root;
}

// Height of the surface a wing tank hangs from, above the tank axis. A fixed
// pylon takes the saddle on its underside, otherwise the wing does.
function seatDepth(aircraft:string,p:V){
  if(aircraft==="F-15C"){
    const rows=eagle.wingPylon,i=rows.findIndex(r=>r[0]>p[2]);
    const [z0,,b0]=rows[i-1],[z1,,b1]=rows[i];
    return b0+(b1-b0)*(p[2]-z0)/(z1-z0)+.04-p[1];
  }
  const ribs=fleet[aircraft as keyof typeof fleet].plan.ribs;
  const x=Math.abs(p[0]);
  let i=1;
  while(i<ribs.length-1 && ribs[i][0]<x)i++;
  const a=ribs[i-1],b=ribs[i];
  const t=(x-a[0])/(b[0]-a[0]);
  return (a[3]-a[4]*.5)*(1-t)+(b[3]-b[4]*.5)*t-p[1];
}

// Both fittings on the Nanchang demonstrator meet the same wing. The
// previous flat centre-point estimate left daylight under the tank
// support and extended the other fairing into the flap cutout.
function pressurePad(p:T.Group,station:T.Group,top:number){
  const ribs=fleet["J-12"].plan.ribs as Rib[];
  const {x,y,z}=station.position;
  const point=(dx:number,dz:number,up:boolean):V=>{
    const host=wingBottomY(ribs,Math.abs(x+dx),z+dz);
    if(host==null)throw Error("Gap at the wing pad");
    return [dx,up?host-y+.004:top,dz];
  };
  const path=Array.from({length:13},(_,j)=>-.368+j*.033);
  const face=(mat:typeof alloy,a:V,b:V,c:V,d:V,reverse:boolean)=>
    quad(p,mat,reverse?[a,d,c,b]:[a,b,c,d]);
  for(const [j,d] of path.entries()){
    if(j){
      const a=path[j-1];
      for(const side of [-1,1]){
        const width=.046*side;
        face(light,point(0,a,true),point(width,a,true),point(width,d,true),point(0,d,true),side>0);
        face(alloy,point(width,a,true),point(width,a,false),point(width,d,false),point(width,d,true),side>0);
      }
    }
    if(!j||j===path.length-1)
      face(alloy,point(-.046,d,false),point(.046,d,false),point(.046,d,true),point(-.046,d,true),!j);
  }
  quad(p,alloy,[point(-.046,path[0],false),point(.046,path[0],false),
    point(.046,path.at(-1)!,false),point(-.046,path.at(-1)!,false)]);
}

function adapter(station:T.Group,t:Tank,index:number,seat:number){
  const p=group(station,"tank adapter");
  p.userData.slot=index;
  // The centre beam runs between the two inboard bay lips.
  if(t.center && station.position.x===0)p.scale.x=t.id===24?.29:t.id===21?.55:1.;
  const y=t.radius,h=seat-y;
  if(t.aircraft==="J-12"){
    pressurePad(p,station,seat-.036);
    box(p,steel,[0,y+.004,-.127],[.041,.018,.487],.004);
  }
  if(h<.006)throw Error(t.aircraft+" insufficient tank saddle "+index+" / "+h);
  const web=(z:number,w:number,start:number,end:number):Station=>[z,w,y+h*start,y+h*end,0,.57];
  loft(p,cradle,[web(-.828,.009,.28,.51),web(-.728,.037,.155,.88),web(-.489,.054,.047,1),
    web(.315,.061,.04,1),web(.681,.044,.17,.88),web(.796,.008,.44,.58)],20);
  for(const side of [-1,1]){
    const x=.055*side;
    for(const z of [-.371,.371]){
      rod(p,alloy,[x*.5,y+h*.92,z+.075],[x,y+h*.11,z],.012,.015,8);
      box(p,alloy,[x,y+h*.16,z],[.021,Math.min(.04,h*.32),.172],Math.min(.006,.12*h));
      rod(p,steel,[x*.7,y+h*.15,z],[x*1.28,y+h*.15,z],.013,.013,10);
      box(p,dull,[x,y+h*.061,z],[.036,Math.min(.019,h*.12),.103],Math.min(.004,.05*h));
    }
    if(h>.09){
      box(p,steel,[x,y+h*.58,-.084],[.012,.066,.189],.005);
      for(const z of [-.153,-.015])rod(p,light,[x,y+h*.58,z],[x*1.16,y+h*.58,z],.0065,.0065,8);
    }
  }
  if(h>.066){
    line(p,hose,[[0,y+.016,0],[.071,y+h*.52,.067],[.07,y+h*.74,.211],[0,seat,.235]],.011,10,4);
    for(const u of [.36,.71])rod(p,light,[.058,y+h*u,.11],[.078,y+h*u,.11],.008,.008,8);
  }
  for(const z of [-.371,.371]){
    const latch=group(p,"tank latch",[0,y+Math.min(.043,h*.78),z]);
    latch.userData.slot=index;
    latch.userData.side=z<0?-1:1;
    box(latch,steel,[0,0,0],[.036,.021,.068],.006);
    rod(latch,light,[-.041,0,0],[.041,0,0],.008,.008,12);
  }
  batch(p);
}

// The centreline carrier occupies the former inward door arc. Reuse the
// exact rolled contours and UVs of the closed doors. The narrow outboard
// seal goes with the swinging leaf, two guided panels withdraw fore/aft.
// This is a fitted game mechanism, not a manufacturer's linkage drawing.
function divideDoor(leg:T.Group,side:number){
  const leaf=leg.children.find(n=>n.name==="inner leaf");
  const outer=leg.children.find(n=>n.name==="hinged door");
  if(!leaf || !outer)throw Error("Missing main bay surfaces");
  const stop=dragonGear.legs[1].leaves![0].angle_deg*Math.PI/180;
  const seal=group(outer,"meeting strip");
  seal.position.copy(leaf.position).sub(outer.position);
  const rail=group(leg,"inner guide");
  rail.position.copy(leaf.position);
  rail.position.y+=.017;
  const panels=[-1,1].map(direction=>{
    const panel=group(leg,"sliding door");
    panel.position.copy(leaf.position);
    panel.position.z+=direction*.0015;
    panel.scale.set(.998,1,.9982); // leave the edge seals clear at the stops
    panel.userData.side=side;
    panel.userData.motion=[stop,.066,.9*direction];
    return panel;
  });
  let edge=0.;
  for(const source of leaf.children){
    if(!(source instanceof T.Mesh))throw Error("Unexpected door geometry");
    const p=source.geometry.getAttribute("position");
    for(let j=0;j<p.count;j++)edge=Math.max(edge,Math.abs(p.getX(j)));
  }
  for(const source of [...leaf.children]){
    if(!(source instanceof T.Mesh))throw Error("Unexpected door geometry");
    const g:T.BufferGeometry=source.geometry;
    const p=g.getAttribute("position");
    // The short inboard pins are fixed to the stationary guide. Comparing
    // each mesh with its own extent would move the pins onto the far door.
    let width=0.;
    for(let j=0;j<p.count;j++)width=Math.max(width,Math.abs(p.getX(j)));
    if(width<.07){
      rail.add(source);
      continue;
    }
    const bins:number[][]=[[],[],[]];
    const count=g.index?g.index.count:p.count;
    const vertex=(k:number)=>g.index?g.index.getX(k):k;
    for(let j=0;j<count;j+=3){
      const a=vertex(j),b=vertex(j+1),c=vertex(j+2);
      const x=Math.abs((p.getX(a)+p.getX(b)+p.getX(c))/3);
      const z=p.getZ(a)+p.getZ(b)+p.getZ(c);
      bins[x>edge-.048?2:z<0?0:1].push(a,b,c);
    }
    for(const [k,indices] of bins.entries()){
      if(!indices.length)continue;
      const split=g.clone();split.setIndex(indices);
      const mesh=source.clone(false);
      mesh.geometry=split.toNonIndexed();
      (k===2?seal:panels[k]).add(mesh);
      split.dispose();
    }
  }
  leg.remove(leaf);
}

// A dual-use station may have no permanent rack in the base model.
// Keep the tank saddle and dry carrier mutually exclusive. Both belong
// to the same already-deforming station as the removable visual model.
function dryCarrier(station:T.Group,index:number,ribs:Rib[],nanchang=false){
  const p=group(station,"dry adapter");
  p.userData.slot=index;
  const roof=(z:number)=>{
    const y=wingBottomY(ribs,Math.abs(station.position.x),station.position.z+z);
    if(y==null)throw Error("carrier extends beyond wing profile at "+index);
    return y-station.position.y;
  };
  // Follow the curved underside with a thin root plate. A uniform box
  // hung from the station origin would end short near the tapered edge.
  const rows:Station[]=[];
  for(const [z,w,h,rise] of [[-.641,.006,.11,.135],[-.546,.024,.111,.239],[-.443,.033,.11,.338],
                         [-.356,.036,.11,1],[-.222,.037,.11,1],[-.109,.038,.11,1],
                         [.003,.036,.11,1],[.132,.031,.11,1],[.207,.021,.174,1],[.249,.01,.29,1]]){
    const limit=nanchang?(z>.04?.32:roof(z)-.012):roof(z)+.004;
    rows.push([z,w,h,Math.min(rise,limit),0,.464]);
  }
  loft(p,light,rows,16);
  box(p,alloy,[0,.107,-.062],[.092,.035,1.189],.005);
  box(p,steel,[0,.087,-.062],[.049,.017,1.083],.002);
  if(nanchang){
    pressurePad(p,station,.36);
    box(p,dull,[0,.073,-.117],[.039,.023,.696],.003);
  }
  for(const side of [-1,1]){
    box(p,light,[side*.042,.104,-.063],[.014,.033,1.126],.003);
    for(const z of [-.306,-.162,.075]){
      const y=roof(z);
      rod(p,steel,[side*.032,y-.052,z],[side*.041,y-.052,z],.009,.009,10);
      rod(p,alloy,[side*.032,.167,z],[side*.04,.167,z],.008,.008,10);
    }
  }
  batch(p);
}

export function installWetCarriers(key:string,parts:T.Group[]){
  const fits=tanks.filter(t=>t.aircraft===key);
  if(!fits.length)return;
  const spec=fleet[key as keyof typeof fleet];
  if(key==="J-10A")for(let i=0;i<2;i++)divideDoor(parts[14+i],i?1:-1);
  const racks=new Map<number,T.Group>();
  for(const part of parts)part?.traverse(node=>{
    if(node instanceof T.Group && node.userData.pylon!==undefined)racks.set(node.userData.pylon,node);
  });
  function mount(t:Tank,index:number,pos:V,seat:number){
    let station=racks.get(index);
    const wing=pos[0]!==0;
    if(!station){
      const root=spec.plan.ribs[spec.plan.division][0];
      const parent=!wing?0:(Math.abs(pos[0])<root?3:5)+index%2;
      station=group(parts[parent],"station",pos);
      station.userData.pylon=index;
      station.userData.followsWing=wing;
      group(station,"store").userData.slot=index;
      if(wing && t.paired && index<spec.stations.length)
        dryCarrier(station,index,spec.plan.ribs as Rib[],key==="J-12");
      racks.set(index,station);
    }else{
      const support=group(station,"dry adapter");
      support.userData.slot=index;
      for(const child of [...station.children]){
        if(child!==support && child.name!=="store")support.add(child);
      }
    }
    adapter(station,t,index,seat);
  }
  let i=spec.stations.length;
  for(const t of fits){
    if(t.paired)for(let k=0;k<2;k++){
      const p=spec.stations[k] as V;
      mount(t,k,p,seatDepth(key,p));
    }
    if(t.wing)for(const s of [-1,1]){
      const p:V=[s*t.wing[0],t.wing[1],t.wing[2]];
      mount(t,i++,p,seatDepth(key,p));
    }
    if(t.center)mount(t,i++,t.center as V,t.radius+t.clearance!);
  }
}
