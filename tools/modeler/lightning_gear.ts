// SPDX-License-Identifier: GPL-3.0-or-later
// Forward-retracting nose leg and two outward/aft main legs. In each
// wing the independent root and outboard leaves meet on the same skin.
import * as T from "three";
import {box,line,mesh,quad,ring,rod,surface,type Station,type Rib,type V} from "./geometry";
import {stationBottomY,wingBottomY} from "./bays";
import {carrier,cutDoor,doorBrace,fighterLeg,jamb} from "./airframe_gear";
import {gearPose,type GearSet} from "./fleet/gear";
import type {Animate} from "./mechanics";
import type {LightningFinish} from "./lightning_finish";
import data from "../../data/gear/Lightning-F6.json";

const trucks=data as unknown as GearSet;
type XZ=[number,number];
type Skin=(x:number,z:number)=>number;

// The punched opening sets the outer lip. Offset the rigid leaf slightly
// into this opening while retaining the exact skin camber at each point.
function seat(path:XZ[],floor:Skin,dx:number,dz:number){
  const cx=path.reduce((sum,[x])=>sum+x,0)/path.length;
  const cz=path.reduce((sum,[,z])=>sum+z,0)/path.length;
  const point=(x:number,z:number):XZ=>[x+dx*(cx-x),z+dz*(cz-z)];
  const inset=(x:number,y:number,z:number):V=>{
    const [u,v]=point(x,z);
    return [u,y+floor(u,v)-floor(x,z),v];
  };
  return {inset,path:path.map(([x,z])=>point(x,z))};
}

// A wheel door turns on two split bearings just below the curved lip.
// Fixed lugs and the spindle stay on the wing. The centre sleeve and
// reinforcing gusset leave with the hinged plate when its support fails.
function journals(well:T.Group,gate:T.Group,p:LightningFinish,floor:Skin,into:number,zs:number[],slope=0){
  const [x,y,z]=gate.position.toArray();
  const pin=(u:number):V=>[x,y+slope*(u-z),u];
  const at=(t:number):V=>[0,slope*t,t];
  for(const q of zs){
    const t=q-z;
    const gap=floor(x,q)-pin(q)[1];
    if(gap<.007||gap>.046)throw Error("Door journal outside sill "+[x,q,gap]);
    rod(well,p.piston,pin(q-.084),pin(q+.084),.009,.009,16);
    for(const side of [-1,1]){
      const u=q+side*.054;
      const a=pin(u),b:V=[x-into*.042,floor(x-into*.042,u)+.012,u];
      rod(well,p.gear,pin(u-.014),pin(u+.014),.017,.017,18);
      rod(well,p.gear,a,b,.014,.022,12);
      box(well,p.alloy,[b[0],b[1]-.011,b[2]],[.061,.015,.053],.004);
      rod(well,p.trim,pin(q+side*.071),pin(q+side*.084),.013,.013,8);
    }
    rod(gate,p.steel,at(t-.037),at(t+.037),.016,.016,18);
    for(const end of [-.031,.031])ring(gate,p.silver,at(t+end),.016,.002,16).rotation.x=-Math.atan(slope);
    const pick=(run:number,dz:number,h=0):V=>[into*run,floor(x+into*run,q+dz)-y+.007+h,t+dz];
    for(const sign of [-1,1]){
      const a=at(t+sign*.022),b=pick(.081,sign*.024);
      rod(gate,p.alloy,a,b,.01,.013,13);
      rod(gate,p.steel,b,pick(.169,sign*.016),.01,.006,11);
    }
    box(gate,p.gear,pick(.072,0,.003),[.078,.015,.067],.005);
  }
}

// The wheel pocket has its own roof. The upper wing's painted *outside*
// face must not double as the lining or leave ribs hanging below it.
function ceiling(well:T.Group,path:XZ[],roof:Skin,p:LightningFinish){
  const x0=path.reduce((n,[x])=>n+x,0)/path.length;
  const z0=path.reduce((n,[,z])=>n+z,0)/path.length;
  const edge:XZ[]=[];
  for(const [i,[x,z]] of path.entries()){
    const [a,b]=path[(i+1)%path.length];
    const count=Math.ceil(Math.hypot(x-a,z-b)/.07);
    for(let j=0;j<count;j++)edge.push([x+(a-x)*j/count,z+(b-z)*j/count]);
  }
  const pos=[x0,roof(x0,z0),z0],uv=[0.,0.],indices:number[]=[];
  const n=edge.length,rings=11;
  for(let j=1;j<=rings;j++)for(const [k,[x,z]] of edge.entries()){
    const u=x0+(x-x0)*j/rings,v=z0+(z-z0)*j/rings;
    pos.push(u,roof(u,v),v);
    uv.push(u-x0,v-z0);
    const a=1+(j-1)*n+k,b=1+(j-1)*n+(k+1)%n;
    if(j===1)indices.push(0,a,b);
    else indices.push(a-n,a,b,b,b-n,a-n);
  }
  if(x0<0)indices.reverse();
  mesh(well,surface(pos,uv,indices),p.wall);
}

// Close the visible edge of the two skins and add a pressed inner return.
function edgeReturn(gate:T.Group,path:XZ[],floor:Skin,p:LightningFinish){
  const [cx,cy,cz]=gate.position.toArray();
  const mx=path.reduce((sum,[x])=>sum+x,0)/path.length;
  const mz=path.reduce((sum,[,z])=>sum+z,0)/path.length;
  for(const [i,[x,z]] of path.entries()){
    const [a,b]=path[(i+1)%path.length];
    const n=Math.ceil(Math.hypot(a-x,b-z)/.044);
    const location=(j:number,h:number,r=0):V=>{
      const u=x+(a-x)*j/n,v=z+(b-z)*j/n;
      const px=u+(mx-u)*r,pz=v+(mz-v)*r;
      return [px-cx,floor(px,pz)-cy+h,pz-cz];
    };
    const rim:V[]=[];
    for(let j=0;j<=n;j++){
      if(j)quad(gate,p.gear,[location(j-1,-.0004),location(j,-.0004),location(j,.0045),location(j-1,.0045)]);
      rim.push(location(j,.008,.069));
    }
    line(gate,p.gear,rim,.0048,6,1);
  }
}

export function noseGear(parent:T.Group,body:T.Mesh,skin:Station[],part:T.Group,p:LightningFinish,actions:Animate[]){
  const door=data.legs[0].door;
  const w=door.width*.5,a=door.hinge[2]-door.length*.5,b=a+door.length;
  const floor=(x:number,z:number)=>stationBottomY(skin,x,z)!;
  const outline:XZ[]=[[-w,a],[w,a],[w,b],[-w,b]];
  const slope=(floor(-w,b)-floor(-w,a))/door.length;
  const leaf=seat(outline,floor,.022,.011);
  const gate=cutDoor(trucks,0,part,[body],p.barrel,p,outline,door.hinge as V,
    [0,slope,1],1,0,actions,false,leaf.inset);
  edgeReturn(gate,leaf.path,floor,p);
  for(const z of [a+.081,a+.777,b-.801,b-.16])doorBrace(gate,p,floor,[-w+.022,z],[w-.022,z]);
  for(const x of [-.139,.137])doorBrace(gate,p,floor,[x,a+.045],[x,b-.035],.0061);
  const well=jamb(parent,p,outline,floor,()=>-.006,.018);
  journals(well,gate,p,floor,1,[-6.106,-5.404,-4.579],slope);
  box(well,p.cavity,[0,.004,door.hinge[2]],[2*w,.018,door.length],.004);
  const [,py,pz]=data.legs[0].pivot;
  for(const x of [-.161,.161]){
    rod(well,p.gear,[x*1.16,py,pz],[x*.91,py,pz],.049,.043,18,true);
    ring(well,p.gear,[x*.87,py,pz],.044,.007,24).rotation.y=Math.PI/2;
    box(well,p.steel,[x*1.06,py+.018,pz],[.028,.167,.136],.009);
    rod(well,p.gear,[x,-.048,a+.027],[x,-.048,b-.031],.011,.01);
    for(let j=0;j<7;j++)box(well,p.alloy,[x,-.127,a+.125+j*.291],[.017,.221,.012]);
  }
  fighterLeg(trucks,0,part,p,actions,swivel=>{
    rod(swivel,p.steel,[-.15,0,0],[.15,0,0],.027,.027,18);
    for(const s of [-1,1]){
      const x=.098*s;
      rod(swivel,p.wall,[x,0,0],[0,-.211,.159],.016,.026,14);
      rod(swivel,p.gear,[x-.012,0,0],[x+.012,0,0],.038,.038,18);
    }
  });
}

export function wingGear(parent:T.Group,panels:T.Mesh[],ribs:Rib[],part:T.Group,p:LightningFinish,actions:Animate[],index:number){
  const side=index?1:-1,n=index+1;
  const leg=data.legs[n];
  const route=(rows:XZ[])=>rows.map(([x,z])=>[side*x,z] as XZ);
  const floor=(x:number,z:number)=>wingBottomY(ribs,Math.abs(x),z)!;
  const roof=(x:number,z:number)=>{
    const at=Math.abs(x);
    const k=Math.max(1,ribs.findIndex(v=>v[0]>=at));
    const a=ribs[k-1],b=ribs[k];
    const y=a[3]+(b[3]-a[3])*(at-a[0])/(b[0]-a[0]);
    return 2*y-floor(x,z)-.009;
  };
  // A long, narrow oleo recess runs into the wider tyre cut-out.
  const root=route([[1.745,.543],[2.202,.543],[2.667,1.091],[2.667,2.594],[1.745,1.083]]);
  const outer=route([[2.667,1.091],[3.241,1.519],[3.704,1.982],[3.704,2.501],
    [3.456,2.862],[2.861,2.862],[2.667,2.594]]);
  const hinge:V=[1.745*side,-.072,.811];
  const inboard=seat(root,floor,.012,.012),outboard=seat(outer,floor,.009,.009);
  const a=cutDoor(trucks,n,part,panels,p.wing[index],p,root,hinge,[0,0,1],-1,0,actions,false,inboard.inset);
  const b=cutDoor(trucks,n,part,panels,p.wing[index],p,outer,leg.door.hinge as V,[0,0,1],1,0,actions,false,outboard.inset);
  edgeReturn(a,inboard.path,floor,p);
  edgeReturn(b,outboard.path,floor,p);
  for(const x of [1.863,2.172,2.544]){
    const from=Math.max(.613,(x-2.202)*1.21+.641);
    const to=1.016+(x-1.745)*1.293;
    doorBrace(a,p,floor,[x*side,from],[x*side,to]);
  }
  for(const z of [1.931,2.368,2.584])doorBrace(b,p,floor,[2.719*side,z],[(z<2?3.528:z>2.54?3.583:3.651)*side,z]);
  doorBrace(b,p,floor,[2.913*side,1.563],[2.913*side,2.746]);
  const outline=[...root.slice(0,2),...outer,...root.slice(4)];
  const well=jamb(parent,p,outline,floor,roof,.009);
  ceiling(well,root,roof,p);
  ceiling(well,outer,roof,p);
  journals(well,a,p,floor,side,[.668,.958]);
  journals(well,b,p,floor,-side,[2.109,2.387]);
  const [ax,ay,az]=leg.pivot;
  for(const dx of [-.199,.199]){
    const x=ax+dx;
    const height=roof(x,az);
    // The exposed cross shaft seats into both sides of the trunnion.
    rod(well,p.steel,[x-.017,ay,az],[x+.017,ay,az],.045,.045,22,true);
    for(const k of [-1,1])ring(well,p.alloy,[x+k*.015,ay,az],.039,.008,22).rotation.y=Math.PI/2;
    rod(well,p.gear,[x,ay+.035,az],[x,height-.014,az+.042],.014,.027,18);
    box(well,p.gear,[x,height-.009,az+.04],[.063,.025,.157],.006);
  }
  for(const t of [.18,.42,.68,.86]){
    const z=1.761+t*.704;
    const pts:V[]=[];
    for(let i=0;i<=13;i++){
      const x=side*(2.632+i*.055);
      pts.push([x,roof(x,z)-.003,z]);
    }
    line(well,p.gear,pts,.009,8,1);
  }
  const duct:V[]=[];
  for(let k=0;k<15;k++){
    const x=side*(1.793+k*.054),z=.593+k*.061;
    duct.push([x,roof(x,z)-.011,z]);
    if(k%4===0)box(well,p.alloy,[x,roof(x,z)-.008,z],[.022,.027,.037],.003);
  }
  line(well,p.steel,duct,.0075,8);
  fighterLeg(trucks,n,part,p,actions,swivel=>{
    // The upper yoke only pitches about the spar. A second journal
    // inside it lets the swinging arm roll out toward the wheel recess.
    const yoke=carrier(swivel,"upright fork",n);
    rod(swivel,p.trim,[0,0,-.088],[0,0,.088],.016,.016,20);
    for(const s of [-1,1]){
      rod(yoke,p.piston,[s*.112,0,0],[s*.225,0,0],.022,.022,18);
      for(const d of [-1,1]){
        rod(yoke,p.gear,[s*.121,0,0],[s*.032,0,d*.076],.019,.012,12);
        rod(yoke,p.gear,[s*.035,0,d*.076],[s*.024,0,d*.076],.012,.009,12);
      }
      ring(yoke,p.trim,[0,0,s*.076],.026,.006,20);
    }
    actions.push(state=>yoke.rotation.z=-gearPose(trucks,n,state.gear).roll);
  });
}
