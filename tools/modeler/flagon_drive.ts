// SPDX-License-Identifier: GPL-3.0-or-later
// Paired rectangular inlets. A fixed splitter rejects the boundary layer.
// The powered ramp and the passive side hatch have separate bearings.
import * as T from "three";
import shell from "../../data/shells/Su-15TM.json";
import fleet from "../../data/fleet.json";
import {axialCore,jetPipe} from "./axial";
import {handed,openWell} from "./bays";
import {box,bulb,clamp,disc,group,hoop,lerp,line,loft,mesh,quad,ring,rod,sectionPoint,smooth,station,surface,tau,
  type Face,type Station,type V} from "./geometry";
import {FlagonFinish,intakeUV,marking} from "./flagon_finish";
import {smoothLoft} from "./sections";
import type {Animate} from "./mechanics";

const spec=fleet["Su-15TM"];
const cant=Math.tan(2.5*Math.PI/180);

function mirror(rows:number[][],s:number):Station[]{
  return rows.map(([z,w,a,b,x,t])=>[z,w,a,b,s*x,t??1]);
}
function ductPoint(row:Station,t:number,s:number):V{
  const [x,y,z]=sectionPoint(row,t);
  return [x+s*cant*y*clamp((-z-2.84)/1.849),y,z];
}
function slant(m:T.Mesh,s:number,inner=false){
  const coords=m.geometry.attributes.position;
  const uv=m.geometry.attributes.uv;
  for(let i=0;i<coords.count;i++){
    const z=coords.getZ(i),y=coords.getY(i);
    const amount=clamp((-z-2.84)/1.849);
    const x=coords.getX(i)+s*cant*y*amount;
    coords.setX(i,x);
    if(inner){
      // The main-wheel box reduces the lower outboard quadrant. Carry
      // the stream above this opening before the circular compressor.
      const r=smooth((Math.abs(x)-.528)/.142)*smooth((z+.455)/.676)*smooth((2.144-z)/.656);
      const lower=.126+.011*Math.cos(z*3.1);
      coords.setY(i,y+Math.max(0.,lower-y)*r);
    }else{
      const scale=1/(intakeUV[1]-intakeUV[0]);
      uv.setXY(i,(z-intakeUV[0])*scale,.5+.75*y);
    }
  }
  m.geometry.computeVertexNormals();
}
// Aft of the lip the boxy cowl turns into the round body over two metres
// (72 at Kosice from above the wing). Its outside stays just proud of the
// barrel until both have the same section, then runs under it.
const hull=smoothLoft(shell.barrel as Station[],5);
function fuse(m:T.Mesh,s:number,rows:Station[]){
  const pos=m.geometry.attributes.position;
  for(let i=0;i<pos.count;i++){
    const x=pos.getX(i),y=pos.getY(i),z=pos.getZ(i);
    if(z<-3.36)continue;
    const [,w,lo,hi,,k=1]=station(hull,z),mid=(lo+hi)*.5,half=(hi-lo)*.5,e=2/k;
    const r=Math.pow(Math.pow(Math.abs(x)/w,e)+Math.pow(Math.abs(y-mid)/half,e),1/e);
    const own=station(rows,z),u=s*(x-own[4]!)/own[1];
    const skin=1.+lerp(.012,-.010,smooth((z+1.6)/.9)),t=smooth((z+3.2)/2.2);
    const f=lerp(r,Math.max(skin,lerp(r,skin,t)),clamp((u+.1)/.5))/r;
    pos.setX(i,x*f);pos.setY(i,mid+(y-mid)*f);
  }
  m.geometry.computeVertexNormals();
}
function openDuct(wall:T.Mesh,s:number,rows:Station[]){
  // Cut the *intersection* of the shell and the inlet, not a projection
  // of the mouth onto the belly. The outer lip overlaps this cut edge.
  const aperture=(x:number,z:number,y:number)=>{
    const [,w,f,g,x0,k]=station(rows,z);
    const h=(g-f)*.5;
    const lateral=x-s*cant*y*clamp((-z-2.84)/1.849);
    return Math.pow(Math.abs((lateral-x0)/(w+.007)),2/k)+
           Math.pow(Math.abs((y-f-h)/(h+.008)),2/k)-1.;
  };
  openWell(wall,handed(s,[.204,-.575,-4.951],[1.153,.582,-1.754]),false,undefined,undefined,[aperture]);
}

function transition(owner:T.Group,p:FlagonFinish,s:number,x:number,y:number){
  // Bridge each half of the final superellipse to a round jet-pipe exit.
  // At the centre plane the two halves meet in the same narrow web.
  const last=station(shell.barrel as Station[],6.54);
  const [,w,b,t,,k]=last,h=(t-b)*.5;
  const radial=(a:number)=>{
    const u=s*Math.cos(a),v=Math.sin(a);
    let lo=0.,hi=1.829;
    for(let j=0;j<36;j++){
      const r=(lo+hi)*.5,q=x+u*r;
      const d=Math.pow(Math.abs(q/w),2/k)+Math.pow(Math.abs((y+v*r-b-h)/h),2/k);
      if(q*s>=0. && d<=1.)lo=r;else hi=r;
    }
    return lo;
  };
  const vertices:number[]=[],uv:number[]=[],faces:number[]=[];
  // Split both shoulders exactly where the centreline meets the
  // upper and lower skin. Linear interpolation over either corner
  // would leave a triangular opening between adjacent nacelles.
  const knots=Array.from({length:141},(_,i)=>tau*i/140);
  for(const v of [b,t])knots.push((Math.atan2(v-y,-Math.abs(x))+tau)%tau);
  knots.sort((u,v)=>u-v);
  const n=knots.length-1;
  for(let j=0;j<=6;j++)for(let i=0;i<=n;i++){
    const a=knots[i],u=j/6;
    const v=lerp(radial(a),.458,u*u*(2.-u));
    vertices.push(x+s*Math.cos(a)*v,y+Math.sin(a)*v,6.54+u*.437);
    uv.push(i/n,u);
    if(i&&j){
      const c=j*(n+1)+i,d=c-n-1;
      if(s>0)faces.push(d-1,d,c,c,c-1,d-1);
      else faces.push(d-1,c,d,c,d-1,c-1);
    }
  }
  mesh(owner,surface(vertices,uv,faces),p.nickel);
  // Each nacelle terminates at an annular frame ahead of the nozzle
  // shoulder. The paired frames meet on the centre web. Leave the
  // actual jet pipes open all the way to the flame holders.
  const frame=(i:number,outer:boolean):V=>{
    const a=knots[i],r=outer?radial(a):.401;
    return [x+s*Math.cos(a)*r,y+Math.sin(a)*r,6.525];
  };
  for(let j=0;j<n;j++){
    const wall:Face=[frame(j,false),frame(j,true),frame(j+1,true),frame(j+1,false)];
    if(s<0)wall.reverse();
    quad(owner,p.hot,wall);
  }
  for(const [z,r] of [[6.954,.459],[7.029,.454],[7.066,.449]])
    ring(owner,p.hot,[x,y,z],r,.008,52);
  rod(owner,p.nickel,[x,y,6.944],[x,y,7.087],.459,.45,80,true);
  rod(owner,p.hot,[x,y,7.087],[x,y,7.0874],.451,.384,80,true);
  rod(owner,p.exhaust,[x,y,7.087],[x,y,6.613],.384,.399,80,true);
  for(let j=0;j<28;j++){
    const a=tau*j/28;
    const at=(r:number,z:number):V=>[x+r*Math.cos(a),y+r*Math.sin(a),z];
    rod(owner,j%3?p.hot:p.nickel,at(.459,6.969),at(.45,7.08),.0036,.0046,7);
  }
}
function verticalPlate(part:T.Group,p:FlagonFinish,s:number){
  const leaf=(y:number,z:number,offset=0.):V=>[s*(.609+cant*y+offset),y,z];
  const top=.419,bottom=-.485;
  // Blunt metal lip, black and yellow stripes in two vertical groups.
  const panel=group(part,"splitter plate");
  const near=-5.38,far=-4.91;
  for(const h of [0,.012]){
    const wall:Face=[leaf(top,near,h),leaf(top,far,h),leaf(bottom,far,h),leaf(bottom,near,h)];
    if((s>0)===(h===0))wall.reverse();
    quad(panel,p.skin,wall);
  }
  for(const z of [near,far])rod(panel,p.nickel,leaf(bottom,z,.006),leaf(top,z,.006),.007,.007,10);
  for(const y of [top,bottom]){
    rod(panel,p.nickel,leaf(y,near,.006),leaf(y,far,.006),.007,.007,10);
    const a=leaf(y,-5.325),b=leaf(y,-4.906);
    const cap:Face=[a,b,[.464*s,y*.84,b[2]],[.493*s,y*.86,-5.128]];
    if(s*y>0)cap.reverse();
    quad(panel,p.nickel,cap);
  }
  for(const y of [.012,-.451]){
    for(let i=0;i<6;i++){
      const z=near+.046+i*.054;
      const pt:Face=[leaf(y,z,.013),leaf(y,z+.054,.013),leaf(y+.368,z+.054,.013),leaf(y+.368,z,.013)];
      if(s>0)pt.reverse();
      quad(panel,i%2?p.brasspaint:p.night,pt);
    }
    const decal=marking("ОПАСНО","#c7c9bf","#79251c");
    const z=near+.09,py=y+.373;
    quad(panel,decal,[leaf(py,z,.014),leaf(py,z+.237,.014),leaf(py+.026,z+.237,.014),leaf(py+.026,z,.014)]);
  }
  const carrier=group(part,"intake guides");
  for(const y of [-.363,.28]){
    rod(carrier,p.trim,[s*.631,y,-4.641],[s*.771,y,-4.641],.013,.017,12);
    rod(carrier,p.dark,[s*.632,y,-4.322],[s*.784,y,-4.322],.012,.013,12);
  }
  let z=-4.934;
  const lengths=[.268,.336,.422];
  for(const [j,l] of lengths.entries()){
    const panel=group(part,"intake ramp",[s*.664,-.039,z]);
    panel.userData.side=s;panel.userData.engine=s<0?0:1;panel.userData.slot=j;
    panel.userData.axis=[0,1,0];panel.userData.extension=.087;
    panel.userData.motion={lengths};
    const m=box(panel,j===1?p.nickel:p.vane,[0,0,l*.5],[.015,.748,l-.003],.003);
    m.rotation.z=-s*.0436332;
    for(const y of [-.311,.307]){
      const x=s*(cant*y+.009);
      rod(panel,p.trim,[x,y,.017],[x,y,l-.017],.0031,.0031,8);
    }
    rod(panel,p.steel,[-s*.015,-.361,0],[s*.015,.361,0],.009,.009,10);
    z+=l;
  }
}

function auxiliary(parent:T.Group,outer:T.Mesh,p:FlagonFinish,s:number,rows:Station[]){
  const a=-3.638,b=-3.372,lo=-.171,hi=.061;
  openWell(outer,handed(s,[.988,lo,a],[1.19,hi,b]));
  const point=(y:number,z:number):V=>{
    const [,w,f,g,x,q]=station(rows,z);
    const d=Math.abs((y-(f+g)/2)/(.5*(g-f)));
    return [x+s*(w*Math.pow(1-d**(2/q),q*.5)+cant*y*clamp((-z-2.84)/1.849)),y,z];
  };
  const slot=group(parent,"auxiliary inlet");
  for(const z of [a,b]){
    const v=point(lo,z),w=point(hi,z);
    quad(slot,p.trim,[v,[s*.962,lo,z],[s*.962,hi,z],w]);
  }
  for(const y of [lo,hi]){
    quad(slot,p.steel,[point(y,a),point(y,b),[s*.962,y,b],[s*.962,y,a]]);
  }
  box(slot,p.cavity,[s*.966,(hi+lo)*.5,(a+b)*.5],[.007,hi-lo+.016,b-a+.004]);
  const pin=point(hi-.004,(a+b)/2);
  const door=group(parent,"inlet cowl",pin);
  door.userData.engine=s<0?0:1;door.userData.side=s;door.userData.axis=[0,0,1];door.userData.extension=.415;
  const local=(y:number,z:number):V=>{const v=point(y,z);return [v[0]-pin[0],y-pin[1],z-pin[2]];};
  const f=a+.005,g=b-.005;
  for(let i=0;i<6;i++){
    const y=lerp(lo+.006,hi-.005,i/6),v=lerp(lo+.006,hi-.005,(i+1)/6);
    const face:Face=[local(y,f),local(y,g),local(v,g),local(v,f)];
    if(s>0)face.reverse();
    quad(door,p.skin,face);
  }
  rod(slot,p.nickel,point(hi,a),point(hi,b),.006,.006,9);
}

export function propulsion(parts:T.Group[],p:FlagonFinish,actions:Animate[],walls:T.Mesh[]){
  const nose=parts[1],body=parts[0],tail=parts[2];
  for(const [i,s] of [-1,1].entries()){
    const outer=smoothLoft(mirror(shell.inlet,s),5);
    for(const [owner,set] of [[nose,outer.filter(r=>r[0]<=shell.seams[0])],
      [body,outer.filter(r=>r[0]>=shell.seams[0])]] as const){
      const cowl=loft(owner,p.intake[i],set,84,undefined,undefined,intakeUV);
      slant(cowl,s);fuse(cowl,s,outer);
      if(owner===body)auxiliary(owner,cowl,p,s,outer);
    }
    const path=smoothLoft(mirror(shell.duct,s),5);
    for(const wall of walls)openDuct(wall,s,path);
    for(const [owner,set] of [[nose,path.filter(r=>r[0]<=-3.873)],
       [body,path.filter(r=>r[0]>=-3.873)]] as const){
      const duct=group(owner,"intake duct");
      slant(loft(duct,p.wall,set,72),s,true);
      for(const row of [set[0],set.at(-1)!]){
        line(duct,p.steel,Array.from({length:81},(_,j)=>ductPoint(row,Math.PI*(j/40-1),s)),.0039,6,1);
      }
    }
    // The intake is open from the lip to the compressor face.
    const rim=group(nose,"intake collar");
    for(let k=0;k<84;k++){
      const a=k*Math.PI/42,b=(k+1)*Math.PI/42;
      quad(rim,p.silver,[ductPoint(outer[0],a,s),ductPoint(outer[0],b,s),
        ductPoint(path[0],b,s),ductPoint(path[0],a,s)]);
    }
    verticalPlate(nose,p,s);
    const [z,x,y]=spec.engines[i].point;
    const core=parts[7+i];
    const [first,back,radius]=shell.engineCases[i];
    // The 4.60 m installation includes the afterburner. Last turbine
    // stages terminate ahead of the flameholder, never at the nozzle.
    axialCore(core,p,i,x,y,[first,back-1.498,radius],false,true);
    jetPipe(core,p,i,[x,y,z],.4535,.632,18);
    const shoulder=group(tail,"nozzle shoulder");
    transition(shoulder,p,s,x,y);
    const fair=group(tail,"cooling intake");
    for(const [z,h,k] of [[4.941,.247,1.032],[5.316,.386,.975],[5.646,-.417,.948]]){
      const at:V=[s*k,h,z];
      bulb(fair,p.skin,at,[.116,.102,.411],20);
      disc(fair,p.cavity,[s*k,h,z-.364],.053,18).rotation.y=Math.PI;
      ring(fair,p.nickel,[s*k,h,z-.365],.055,.0052,20);
    }
  }
  // The long tapered outline in the plan view is the top of
  // the fin. The centre heat shield ends close to the jet pipes.
  const nib:Station[]=[[6.54,.012,-.457,.528],[6.914,.012,-.453,.527],
      [7.084,.012,-.447,.516],[7.185,.036,-.362,.39],
      [7.287,.052,-.293,.335],[7.344,.016,-.267,.279]];
  const fair=group(tail,"thermal shield");
  loft(fair,p.hot,smoothLoft(nib,5),42);
  for(const row of [nib[2],nib[3]])hoop(fair,p.steel,row,.0041);
  // Keep both nozzle throats free between the upper and lower fairings.
  for(const s of [-1,1]){
    const at=(x:number,w:number,h:number,d:number):Station=>[x,w,.031+s*h-d,.031+s*h+d];
    loft(fair,p.exhaust,smoothLoft([at(6.534,.318,.524,.054),at(6.941,.282,.487,.031),
      at(7.125,.168,.429,.043),at(7.36,.081,.35,.054),at(7.522,.022,.373,.018)],5),32);
  }
  actions.push(state=>{
    for(const node of nose.children)if(node.name==="intake ramp" && node.userData.slot===0){
      node.rotation.y=node.userData.side*.329*(state.inlet?.[node.userData.engine]??0);
    }
  });
}
