// SPDX-License-Identifier: GPL-3.0-or-later
// Half-round intake and translating half-body. In the unmirrored frame X
// points outboard. The inner duct, lip and attached strake share one rim.
import * as T from "three";
import {clamp,color,foil,group,lerp,line,mesh,quad,smooth,station,surface,
        type Paint,type Rib,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import {openWell,handed} from "./bays";
import type {MirageFinish} from "./mirage_finish";
import shell from "../../data/shells/Mirage-2000-5.json";

const inlet=smoothLoft(shell.intake as Station[],6);
const split=shell.seams[0];
const lip=inlet[0][0];
const ribCount=60;
const edge=.546;
const lead=lip-.021;
const housing=color("#53606a",.602,.246);
const recess=color("#2a3239",.742,.155);
const throatPaint=color("#171f27",.831,.08);
const slide=color("#414b56",.571,.312);
const conePaint=color("#8999a9",.466,.24);
const nosePaint=color("#a5b0bb",.424,.281);
const keyline=color("#823c40",.605,.142);

// D sections from top to bottom, with a straight, shared splitter face.
type Section={z:number,x:number,w:number,y:number,h:number,k:number};
const circle=(r:Section,u:number,s:number):V=>{
  const a=Math.PI*u,q=Math.cos(a);
  return [s*(r.x+r.w*Math.sin(a)),r.y+Math.sign(q)*r.h*Math.abs(q)**r.k,r.z];
};
const boundary=(z:number,shrink=0.):Section=>{
  const [,w,b,t,x]=station(inlet,z);
  const shoulder=smooth((z+3.18)/1.62);
  const x0=lerp(edge,.184,shoulder);
  return {z,x:x0,w:x+w-x0-shrink,y:(b+t)*.5,h:(t-b)*.5-shrink,k:lerp(1.003,.849,shoulder)};
};
const sideAt=(z:number,y:number)=>{
  const q=boundary(z);
  const t=clamp(Math.abs(y-q.y)/q.h)**(1/q.k);
  return q.x+q.w*Math.sqrt(Math.max(0,1-t*t));
};

export function inletFloor(x:number,z:number){
  if(z<lip||z>.276)return null;
  const r=boundary(z),d=(Math.abs(x)-r.x)/r.w;
  if(d<0.||d>1.)return null;
  return r.y-r.h*(1.-d*d)**(r.k*.5);
}

const mouth=boundary(lip,.025);
const bend:Section[]=[mouth,{...boundary(-3.284,.037),x:edge},
  // Beside the half cone the duct keeps 35 mm to the outer shell. With the
  // cone at its rear stop the passage is then wide enough for the engine.
  {z:-3.04,x:edge,w:.487,y:-.223,h:.366,k:.976},
  {z:-2.808,x:edge,w:.495,y:-.212,h:.351,k:.96},
  {z:split,x:.544,w:.47,y:-.198,h:.328,k:.943}];
const trunk:Section[]=[bend.at(-1)!,{z:-2.186,x:.462,w:.432,y:-.162,h:.314,k:.948},
  {z:-1.728,x:.333,w:.479,y:-.099,h:.299,k:.976},
  {z:-1.157,x:.202,w:.539,y:-.071,h:.299,k:1.},
  {z:-.69,x:.108,w:.528,y:-.063,h:.315,k:1.},
  {z:.28,x:.024,w:.476,y:-.041,h:.393,k:1.},
  {z:1.21,x:0.,w:.453,y:-.017,h:.441,k:1.}];

// The inboard wing closure and round pressure hull used to run straight
// across the intake. Cut them back to the same sections as the duct.
// Use separate half-planes so a long rib crossing the entire aperture
// can be clipped even when neither end lies inside the opening.
export function clearPassage(sheet:T.Mesh,s:number){
  const wall=[...bend,...trunk.slice(1)];
  const edges=Array.from({length:17},(_,i)=>{
    const u=Math.sin(Math.PI*i/16),v=Math.cos(Math.PI*i/16);
    return (x:number,z:number,y:number)=>{
      let j=1;
      while(j<wall.length-1&&wall[j].z<z)j++;
      const a=wall[j-1],b=wall[j],q=clamp((z-a.z)/(b.z-a.z));
      const w=lerp(a.w,b.w,q)+.022,h=lerp(a.h,b.h,q)+.022;
      return u*(s*x-lerp(a.x,b.x,q))/w+v*(y-lerp(a.y,b.y,q))/h-1.;
    };
  });
  edges.push((x,z)=>{
    let j=1;
    while(j<wall.length-1&&wall[j].z<z)j++;
    const a=wall[j-1],b=wall[j],q=clamp((z-a.z)/(b.z-a.z));
    return lerp(a.x,b.x,q)-.018-s*x;
  });
  openWell(sheet,handed(s,[.0,-.613,-3.01],[1.056,.309,.185]),false,undefined,undefined,edges);
}

function skin(parent:T.Group,paint:Paint,s:number,rows:Section[],name:string){
  const xyz:number[]=[],uv:number[]=[],tri:number[]=[];
  for(const [i,row] of rows.entries()){
    for(let j=0;j<=ribCount;j++){
      const t=j/ribCount;
      xyz.push(...circle(row,t,s));
      uv.push((row.z-lip)/(.276-lip),.5-s*t*.5);
      if(!i || !j)continue;
      const n=i*(ribCount+1)+j,b=n-ribCount-1;
      if(s>0)tri.push(b-1,n-1,n,b-1,n,b);
      else tri.push(b-1,n,n-1,b-1,b,n);
    }
  }
  const m=mesh(parent,surface(xyz,uv,tri),paint);
  m.name=name;
}
function bead(parent:T.Group,m:Paint,s:number,r:Section,radius:number){
  line(parent,m,Array.from({length:ribCount+1},(_,i)=>circle(r,i/ribCount,s)),radius,6,1);
}

function halfCone(parent:T.Group,p:MirageFinish,s:number){
  const cone=group(parent,"intake cone");
  cone.userData.side=s;cone.userData.extension=.181;
  // All semicircles end at one plane. The sliding sole is independent
  // of the fixed separator and stays in its channel over the full throw.
  const axis=edge+.006;
  const slice=(z:number,r:number):Section=>({x:axis,z,y:-.239,w:r,h:r,k:1});
  const sections=[slice(-3.813,.0017),slice(-3.779,.012),slice(-3.521,.101),
    slice(-3.493,.111),slice(-3.479,.117),slice(-3.331,.173),slice(-3.25,.1945),
    slice(-3.156,.201),slice(-3.012,.204),slice(-2.792,.196),slice(-2.609,.165)];
  skin(cone,nosePaint,s,sections.slice(0,4),"forebody tip");
  skin(cone,conePaint,s,sections.slice(3),"half cone skin");
  for(const j of [3,4,7])bead(cone,j===4?keyline:p.ink,s,sections[j],.0018);
  for(let i=1;i<sections.length;i++){
    const a=sections[i-1],b=sections[i];
    const v:V[]=[circle(a,0,s),circle(a,1,s),circle(b,1,s),circle(b,0,s)];
    if(s<0)v.reverse();
    quad(cone,slide,v as [V,V,V,V]);
  }
  // Fair the aft end into the liner; no full circular disk faces the viewer.
  skin(cone,slide,s,[sections.at(-1)!,slice(-2.578,.002)],"return lip");
}

function strake(parent:T.Group,p:MirageFinish,s:number){
  const blade=group(parent,"intake strake");
  const ribs:Rib[]=[[0.,-3.098,-2.418,-.005,.056],[.073,-3.05,-2.464,.004,.049],
    [.205,-2.959,-2.546,.016,.037],[.3,-2.868,-2.633,.029,.019],[.321,-2.831,-2.69,.031,.012]];
  const skin=foil(blade,p.upper,ribs,s,{uvScale:1.28});
  const pos=skin.geometry.attributes.position;
  // Reference each chord sample to the *outer* skin. The previous straight
  // root passed through the duct and was visible inside both openings.
  for(let i=0;i<pos.count;i++){
    const span=Math.abs(pos.getX(i)),z=pos.getZ(i),y=pos.getY(i);
    const x=sideAt(z,y)-.003+span;
    pos.setX(i,x*s);
  }
  skin.geometry.computeVertexNormals();
  const joint:V[]=[];
  for(let j=0;j<=18;j++){
    const t=j/18,z=lerp(-3.092,-2.423,t);
    const y=-.005+.026*Math.sin(Math.PI*Math.sqrt(t));
    joint.push([s*(sideAt(z,y)+.002),y,z]);
  }
  line(blade,p.slate,joint,.004,8,2);
}

export function mirageInlet(parts:T.Group[],p:MirageFinish,s:number){
  // Body seams must still separate with their respective structural parts.
  for(const [start,end,id]of [[lip,split,1],[split,.276,0]]){
    const parent=group(parts[id],"intake collar");
    const rows=[boundary(start),...inlet.filter(r=>r[0]>start && r[0]<end).map(r=>boundary(r[0])),boundary(end)];
    skin(parent,p.diffuser[s>0?1:0],s,rows,"outer half shell");
    for(const z of (id===1?[lip+.051,split-.025]:[-1.168,-.57]))
      bead(parent,p.ink,s,boundary(z,.0006),.00165);
    // Continue both shoulders under the adjacent body. Recess, rather
    // than fill, the open boundary-layer slot ahead of the shoulder.
    for(const endCap of [0,1]){
      const shade=endCap===0?p.upper:p.belly;
      for(let i=1;i<rows.length;i++){
        const a=rows[i-1],b=rows[i];
        const turn=(r:Section):V=>{
          const [,y,z]=circle(r,endCap,s);
          const mix=smooth((z-lip)/.73);
          // Keep the lower return inside the body skin but outside
          // the nose-tyre pocket as the leg folds aft.
          const inward=endCap===1?.356-.302*smooth((z+2.5)/.85):.023;
          return [s*lerp(r.x-.013,inward,mix),y+(endCap?1:-1)*(.014+.174*mix),z];
        };
        const v:[V,V,V,V]=[circle(a,endCap,s),circle(b,endCap,s),turn(b),turn(a)];
        if((endCap===1)===(s>0))v.reverse();
        quad(parent,shade,v);
      }
    }
  }
  const duct=group(parts[1],"intake duct");
  const rolled=[boundary(lip),boundary(lip,.004),boundary(lip,.011),boundary(lip,.021),boundary(lip,.025)];
  [lip,lip-.012,lead,lip-.014,lip].forEach((z,i)=>rolled[i].z=z);
  skin(duct,p.alloy,s,rolled,"rolled lip");
  skin(duct,housing,s,bend.slice(0,2),"inner lip");
  skin(duct,recess,s,bend.slice(1,3),"diffuser entrance");
  skin(duct,throatPaint,s,bend.slice(2),"diffuser bend");
  const plate=group(parts[1],"splitter");
  const widths:Section[]=[{...boundary(lip,.008),z:lead-.007},...bend];
  for(let j=1;j<widths.length;j++){
    const a=widths[j-1],b=widths[j];
    const v:[V,V,V,V]=[circle(a,0,s),circle(b,0,s),circle(b,1,s),circle(a,1,s)];
    if(s<0)v.reverse();
    quad(plate,j<3?p.slate:recess,v);
    const inner=v.map(([x,y,z])=>[x-s*.012,y,z] as V);
    quad(plate,housing,[inner[3],inner[2],inner[1],inner[0]]);
  }
  const z=widths[0].z;
  const top=circle(widths[0],0,s)[1],bottom=circle(widths[0],1,s)[1];
  rodEdge(plate,p,s,z,bottom,top);
  halfCone(parts[1],p,s);
  strake(parts[1],p,s);

  // Dark continuation curves around the central body and joins the core.
  // Its front and the last visible section use the very same vertices.
  const passage=group(parts[0],"intake duct");
  skin(passage,throatPaint,s,trunk,"duct to fan");
  for(let i=1;i<trunk.length-1;i++){
    const a=trunk[i-1],b=trunk[i];
    const face:[V,V,V,V]=[circle(a,0,s),circle(b,0,s),circle(b,1,s),circle(a,1,s)];
    if(s<0)face.reverse();
    quad(passage,throatPaint,face);
  }
}

function rodEdge(plate:T.Group,p:MirageFinish,s:number,z:number,b:number,t:number){
  const v:[V,V,V,V]=[[s*edge,b,z],[s*edge,t,z],[s*(edge-.012),t,z],[s*(edge-.012),b,z]];
  if(s>0)v.reverse();
  quad(plate,p.alloy,v);
}
