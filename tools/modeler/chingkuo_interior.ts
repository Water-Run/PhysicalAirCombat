// SPDX-License-Identifier: GPL-3.0-or-later
// Separate left/right paths. The airframe table supplies engine axes,
// service equipment volumes and the aft transition from the pressure shell.
import * as T from "three";
import {box,bulb,disc,group,hoop,lerp,line,loft,mesh,quad,ring,rod,sectionPoint,smooth,station,
  surface,tau,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import {openWell} from "./bays";
import type {ChingKuoFinish} from "./chingkuo_finish";
import fleet from "../../data/fleet.json";
import shell from "../../data/shells/F-CK-1A.json";
import installed from "../../data/installations.json";

const spec=fleet["F-CK-1A"];
function axis(i:number,z:number):V{
  const [,x,y]=spec.engines[i].point;
  return [x,y,z];
}
const radial=(a:number,r:number,z:number):V=>[r*Math.sin(a),r*Math.cos(a),z];

const inletCurve:Station[]=[[-2.152,.338,-.239,.239,.895],[-2.07,.329,-.233,.233,.895],[-1.861,.321,-.242,.242,.849],
    [-1.574,.301,-.248,.248,.767],[-1.28,.279,-.246,.246,.647],
    // Between the wheel bays and the fuselage tank each path is tall and
    // narrow. It keeps 0.19 m2, enough for 42.5 kg/s below choking.
    [-.894,.205,-.292,.292,.478,.88],[-.76,.190,-.300,.300,.447,.85],
    [-.559,.187,-.300,.300,.446,.85],[.123,.186,-.300,.300,.446,.85],
    [.824,.190,-.300,.300,.446,.87],[1.418,.273,-.295,.295,.452,.95],[1.618,.316,-.316,.316,.498]];
const liner=smoothLoft(inletCurve,4);
const blendAt=(z:number)=>smooth((z+.656)/2.274);
const bankAt=(z:number)=>.583*Math.max(0.,Math.min(1.,(-z-.661)/1.108));
const liftAt=(z:number)=>lerp(lerp(-.237,-.143,Math.min(1.,Math.max(0.,(z+2.02)*.776))),
  spec.engines[0].point[2],blendAt(z));

// Intersect each body triangle with both canted inlet volumes. The
// radial functions are evaluated on the same sections used by the loft.
// This leaves a continuous annulus without hiding the fan behind a cap.
export function clearIntakes(body:T.Mesh){
  const source=body.geometry;
  const geometry=source.index?source.toNonIndexed():source;
  const {position,normal,uv}=geometry.attributes;
  const points:number[]=[],normals:number[]=[],tex:number[]=[];
  const vertex=(i:number)=>[position.getX(i),position.getY(i),position.getZ(i),
    normal.getX(i),normal.getY(i),normal.getZ(i),uv.getX(i),uv.getY(i)];
  const extent=(a:number[])=>{
    const x=Math.abs(a[0]),y=a[1];
    let z=a[2];
    for(let i=0;i<3;i++)z=a[2]-.164*(y-liftAt(z))*(1.-blendAt(z));
    const [,w,low,high,c]=station(liner,z);
    const angle=bankAt(z),cs=Math.cos(angle),sn=Math.sin(angle),dx=x-c,dy=y-liftAt(z);
    const u=(dx*cs+dy*sn)/w,v=(-dx*sn+dy*cs)*2/(high-low);
    return Math.max(-2.151-z,z+.751,u*u+v*v-1.056);
  };
  const append=(a:number[])=>{points.push(...a.slice(0,3));normals.push(...a.slice(3,6));tex.push(a[6],a[7]);};
  const interpolate=(a:number[],b:number[],t:number)=>a.map((x,j)=>lerp(x,b[j],t));
  for(let i=0;i<position.count;i+=3){
    const tri=[vertex(i),vertex(i+1),vertex(i+2)];
    if(tri.every(q=>q[2]< -2.224)||tri.every(q=>q[2]>-.669)){
      tri.forEach(append);continue;
    }
    const polygon:number[][]=[];
    for(let j=0;j<3;j++){
      const a=tri[j],b=tri[(j+1)%3],sa=extent(a),sb=extent(b);
      if(sa>=0)polygon.push(a);
      if(sa*sb>=0)continue;
      let lo=0,hi=1;
      for(let n=0;n<21;n++){
        const m=(lo+hi)*.5;
        if(extent(interpolate(a,b,m))*sa<0)hi=m;else lo=m;
      }
      polygon.push(interpolate(a,b,(lo+hi)*.5));
    }
    for(let k=2;k<polygon.length;k++){
      append(polygon[0]);append(polygon[k-1]);append(polygon[k]);
    }
  }
  const result=new T.BufferGeometry();
  result.setAttribute("position",new T.Float32BufferAttribute(points,3));
  result.setAttribute("normal",new T.Float32BufferAttribute(normals,3));
  result.setAttribute("uv",new T.Float32BufferAttribute(tex,2));
  result.normalizeNormals();body.geometry=result;
  geometry.dispose();if(source!==geometry)source.dispose();
}

function intake(parent:T.Group,p:ChingKuoFinish,s:number){
  const inlet=group(parent,"intake duct");
  const x0=.895;
  function tilt(row:Station,angle:number):V{
    const [x,y,z]=sectionPoint(row,angle);
    const bank=bankAt(z);
    const dx=x-(row[4]??0),u=dx*Math.cos(bank)-y*Math.sin(bank),
      v=dx*Math.sin(bank)+y*Math.cos(bank);
    // Recover the installed fan axis behind the wheel pocket. Carrying
    // the lip's tilt downstream would put the liner through the first rotor.
    return [s*((row[4]??0)+u),v+liftAt(z),z+.164*v*(1.-blendAt(z))];
  }
  const duct=(rows:Station[],mat:T.Material,reverse=false)=>{
    const xyz:number[]=[],uv:number[]=[],ix:number[]=[];
    for(let i=0;i<rows.length;i++){
      for(let j=0;j<=56;j++){
        xyz.push(...tilt(rows[i],tau*j/56));uv.push(i/(rows.length-1),j/56);
        if(!i||!j)continue;
        const n=xyz.length/3-1,m=n-57;
        if((s<0)===reverse)ix.push(m-1,n-1,n,m-1,n,m);
        else ix.push(m-1,n,n-1,m-1,m,n);
      }
    }
    return mesh(inlet,surface(xyz,uv,ix),mat);
  };
  const exterior=shell.intake as Station[];
  const pod=duct(smoothLoft(exterior,5),p.pale);
  // The pod skin ends where it enters the fuselage. Its hidden part would
  // otherwise close the passage behind it.
  const hull=smoothLoft(shell.barrel as Station[],4),gap=.014;
  openWell(pod,[[Math.min(0,s*1.4),-.62,-1.75],[Math.max(0,s*1.4),.46,-.70]],false,undefined,undefined,[(x,z,y)=>{
    const [,w,lo,hi,,k=1]=station(hull,z);
    return Math.pow(Math.abs(x)/(w-gap),2/k)+Math.pow(Math.abs(y-(lo+hi)*.5)/((hi-lo)*.5-gap),2/k)-1;
  }]);
  const edges:Station[]=[exterior[0],[-2.162,.355,-.257,.257,x0],[-2.171,.348,-.25,.25,x0],
    [-2.168,.343,-.244,.244,x0],[-2.152,.338,-.239,.239,x0]];
  // Turn the front edge over onto an inward-facing wall.
  duct(edges,p.steel,true);
  duct(liner,p.cavity,true);
  const seat=group(inlet,"compressor inlet",axis(s<0?0:1,1.618));
  rod(seat,p.blueMetal,[0,0,0],[0,0,.089],.316,.325,54,true);
  for(const z of [-2.072,-1.811,-1.317,-.74]){
    const points:V[]=Array.from({length:49},(_,i)=>tilt(station(liner,z),i*tau/48));
    line(inlet,p.blueMetal,points,.0032,6,1);
  }
  // A dark return behind the splitter, with the light-coloured boundary
  // strip and a service marking aft of the intake lip.
  const cheek=group(parent,"intake fairing");
  loft(cheek,p.dark,[[-2.234,.009,-.363,-.082,s*.563],[-2.078,.019,-.391,-.072,s*.559],
    [-1.95,.016,-.395,-.064,s*.521]],26);
  rod(cheek,p.steel,[s*.554,-.383,-2.23],[s*.594,-.056,-2.194],.007,.008,10);
  const box_=group(cheek,"air inlet beacon");
  bulb(box_,p.blueMetal,[s*1.243,-.173,-1.863],[.023,.039,.087],15);
  bulb(box_,s<0?p.stripe:p.dark,[s*1.261,-.165,-1.86],[.018,.029,.068],14);
}

function rotor(parent:T.Group,p:ChingKuoFinish,i:number,z:number,r:number,back=false){
  const fan=group(parent,"front fan",axis(i,z));
  fan.userData.engine=i;fan.userData.side=i?1:-1;
  const n=28,k=back?1:-1;
  for(let m=0;m<n;m++){
    const a=m*tau/n;
    quad(fan,m%2?p.steel:p.blueMetal,[radial(a,.099,.016*k),radial(a+.209,.093,.019*k),
      radial(a+.349,r,.038*k),radial(a+.165,r,.003*k)]);
  }
  rod(fan,p.chrome,[0,0,0],[0,0,k*.143],.105,.018,30);
  ring(fan,p.steel,[0,0,0],r,.007,54);
  ring(fan,p.steel,[0,0,0],.105,.006,30);
}

function aftShell(tail:T.Group,p:ChingKuoFinish,skin:Station[],i:number,s:number){
  const edge=skin.at(-1)!;
  const [x0,y0]=axis(i,0);
  const thread:V[]=[];
  // The skin ahead has 96 sides. Other steps would weave through its last ring.
  for(let j=0;j<=48;j++)thread.push(sectionPoint(edge,s*Math.PI*j/48));
  for(let j=1;j<24;j++)thread.push([0,lerp(edge[2],edge[3],j/24),edge[0]]);
  const xyz:number[]=[],uv:number[]=[],ix:number[]=[],count=thread.length;
  for(let k=0;k<=11;k++){
    const t=k/11,u=t*t*(3-2*t);
    for(let j=0;j<count;j++){
      const [x,y,z]=thread[j];
      const a=Math.atan2(s*(x-x0),y-y0);
      xyz.push(lerp(x,x0+s*.451*Math.sin(a),u),lerp(y,y0+.451*Math.cos(a),u),lerp(z,5.019,t));
      uv.push(t,j/count);
      if(!k)continue;
      const m=k*count+j,n=k*count+(j+1)%count;
      if(s>0)ix.push(m-count,m,n,m-count,n,n-count);
      else ix.push(m-count,n,m,m-count,n-count,n);
    }
  }
  mesh(tail,surface(xyz,uv,ix),p.pale);
  const seal=group(tail,"heated fairing",axis(i,5.008));
  ring(seal,p.dark,[0,0,0],.451,.006,60);
  for(const j of [0,1,2]){
    const u=.26+j*.476;
    bulb(seal,p.steel,[s*.45*Math.cos(u),.45*Math.sin(u),-.011],[.009,.009,.015],10);
  }
}

function jet(parent:T.Group,p:ChingKuoFinish,i:number){
  const base=group(parent,"jet pipe",axis(i,4.915));
  const length=.791,hinge=.18*length;
  const ring_=group(base,"nozzle seating");
  // Inside the sealing ring that closes the fairing, clear of its tube.
  rod(ring_,p.blueMetal,[0,0,.068],[0,0,hinge-.001],.443,.441,72,true);
  rod(ring_,p.titanium,[0,0,-.947],[0,0,hinge-.001],.31,.353,72,true);
  ring(ring_,p.steel,[0,0,hinge-.019],.437,.007,72);
  for(let j=0;j<64;j++){
    const a=tau*j/64,b=tau*(j+1)/64,z=hinge-.001;
    quad(ring_,p.dark,[radial(a,.353,z),radial(a,.449,z),radial(b,.449,z),radial(b,.353,z)]);
  }
  const burner=group(base,"flameholder");
  disc(burner,p.core,[0,0,-.937],.314,64);
  for(const r of [.091,.188,.265])ring(burner,p.titanium,[0,0,-.54],r,.008,48);
  for(let j=0;j<11;j++){
    const a=tau*j/11;
    rod(burner,p.steel,radial(a,.069,-.542),radial(a,.329,-.542),.009,.006,9);
  }
  for(let j=0;j<32;j++){
    const a=tau*j/32;
    quad(burner,p.blueMetal,[radial(a,.04,-.782),radial(a+.19,.044,-.782),
      radial(a+.245,.31,-.766),radial(a+.073,.316,-.796)]);
  }
  ring(burner,p.after,[0,0,-.613],.284,.016,60);
  const moving=group(base,"variable nozzle");
  moving.userData.engine=i;moving.userData.extension=length;
  rod(moving,p.cavity,[0,0,hinge],[0,0,length-.038],.353,.301,64,true);
  rod(moving,p.titanium,[0,0,length-.038],[0,0,length],.301,.306,64,true);
  rod(moving,p.steel,[0,0,length],[0,0,length-.021],.306,.347,64,true);
  rod(moving,p.blueMetal,[0,0,length-.021],[0,0,hinge],.347,.427,64,true);
  for(let j=0;j<16;j++){
    const a=tau*j/16,b=tau*(j+1)/16-.004;
    const tip=length-(j%2?.041:.008);
    quad(moving,j%2?p.steel:p.titanium,[radial(a,.451,hinge),radial(b,.451,hinge),
      radial(b-.008,.35,tip),radial(a+.008,.35,tip)]);
    quad(moving,p.blueMetal,[radial(a-.038,.452,hinge),radial(a+.04,.452,hinge),
      radial(a+.029,.353,tip-.01),radial(a-.031,.353,tip-.01)]);
  }
  const plume=group(base,"plume",[0,0,length*.92]);
  plume.userData.engine=i;plume.userData.extension=.302;
}

export function idfPropulsion(parts:T.Group[],p:ChingKuoFinish,skin:Station[],i:number,s:number){
  intake(parts[0],p,s);
  aftShell(parts[2],p,skin,i,s);
  const motor=parts[7+i];
  const engine=group(motor,"engine core");
  engine.userData.internals=true;
  rotor(motor,p,i,1.684,.296);
  for(const [z,r] of [[1.858,.302],[2.131,.294],[2.49,.263],[3.317,.284],[3.611,.301]])
    rotor(engine,p,i,z,r,z>3.);
  for(const [j,[a,b,r,v]] of [[1.688,2.53,.348,.313],[2.53,3.175,.334,.355],
    [3.175,3.911,.338,.362],[3.911,4.992,.369,.398]].entries()){
    rod(engine,j%2?p.titanium:p.steel,axis(i,a),axis(i,b),r,v,42,true);
    for(const dz of [.035,b-a-.056])ring(engine,p.chrome,axis(i,a+dz),lerp(r,v,dz/(b-a)),.009,42);
  }
  for(let j=0;j<7;j++){
    const points:V[]=[1.89,2.741,3.387,3.577,4.126].map((z,k)=>{
      const [x,y]=axis(i,z),a=tau*j/7+.052*k;
      return [x+Math.cos(a)*.38,y+Math.sin(a)*.384,z];
    });
    line(engine,p.bronze,points,.0075,6,3);
  }
  jet(motor,p,i);
}

export function idfFrames(parts:T.Group[],p:ChingKuoFinish,skin:Station[]){
  const members=new Map<number,T.Group>();
  const inner=(i:number)=>{
    if(!members.has(i)){
      const body=group(parts[i],"airframe frames");
      body.userData.internals=true;
      members.set(i,body);
    }
    return members.get(i)!;
  };
  for(const [part,start,end] of [[1,-6.778,-5.892],[1,-3.927,-2.476],
    [0,-2.272,-.861],[0,1.317,2.249],[2,2.396,4.51]]){
    if(part===0 && start<0.)continue;
    const units=Math.ceil((end-start)/.328);
    const stations:Station[]=[];
    for(let i=0;i<=units;i++){
      const [z,w,lo,hi,x,k]=station(skin,lerp(start,end,i/units));
      const partTop=part===1&&z>-4.1?-.078:hi-.066;
      const r:Station=[z,w*(part===1?.83:.92),lo+.077,partTop,x,k];
      stations.push(r);hoop(inner(part),p.blueMetal,r,.011,-Math.PI,Math.PI,38);
    }
    for(let i=0;i<11;i++)line(inner(part),p.steel,
      stations.map(r=>sectionPoint(r,tau*(i+.5)/11)),.006,6,1);
  }
  const box_=inner(0);
  for(const side of [-1,1]){
    const conduit:V[]=[-.901,-.647,.181,1.034,1.319].map(z=>[side*.343,.292,z]);
    line(box_,p.steel,conduit,.012,7,2);
    for(const z of [-.693,.126,1.19]){
      rod(box_,p.bronze,[side*.351,.08,z],[side*.365,.327,z],.013,.01,9);
      rod(box_,p.blueMetal,[0,.333,z],[side*.993,.27,z],.019,.017,11);
    }
  }
  for(const [id_,slot,pos,vol] of installed["F-CK-1A"]){
    const id=String(id_),part=inner(Number(slot)),half=vol as V;
    if(id.startsWith("tank"))continue;
    const bracket=group(part,id,pos as V);
    if(id==="radar"){
      const antenna=group(bracket,"antenna");
      rod(antenna,p.steel,[0,0,.111],[0,0,0],.137,.205,40);
      disc(antenna,p.brass,[0,0,-.002],.201,49).rotation.y=Math.PI;
      for(const r of [.051,.114,.191])ring(antenna,p.chrome,[0,0,-.005],r,.003,48);
      for(let i=-4;i<5;i++){
        const y=i*.041,b=Math.sqrt(.196*.196-y*y);
        rod(antenna,p.steel,[-b,y,-.009],[b,y,-.009],.003,.003,7);
      }
      for(const s of [-1,1])box(bracket,p.blueMetal,[s*.199,0,.085],[.044,.127,.142],.011);
    }else{
      box(bracket,id.startsWith("hydraulic")?p.bronze:p.steel,
        [0,0,0],half.map(d=>2*d) as V,Math.min(.024,half[1]*.522));
      for(const s of [-1,1]){
        box(bracket,p.blueMetal,[s*half[0]*.665,0,0],[.015,half[1]*2+.006,half[2]*2+.006]);
        rod(bracket,p.chrome,[half[0]*.2*s,0,0],[half[0]*.25*s,half[1]+.012,0],.012,.009,8);
      }
    }
  }
}
