// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {batch,box,bulb,clamp,disc,ring,foil,clearEnds,group,hoop,lerp,line,loft,verticalHinge,quad,rod,sectionPoint,smooth,station,surface,mesh,
        type Station,type Rib,type V,boxEnd,halfDepth,ribsBetween} from "./geometry";
import {beside,RUDDER,slatEnd,socket,tailRoot,tongue} from "./travel";
import {type Cut,contourPanel,loftSection,openSlot,openWell,handed,noseOpening,noseWell,sectionY,stationBottomY,wingBottomY,wheelRoof,wingBayRoof,wingBayWalls} from "./bays";
import {lineBay,thickness,type Plan} from "./skew_bay";
import {petalBrakes,sealCut} from "./fulcrum_tail";
import {tigerWell} from "./tigershark_well";
import {hull,smoothLoft,tigerDuct} from "./sections";
import fulcrum from "../../data/shells/MiG-29A.json";
import tigershark from "../../data/shells/F-20.json";
import {bayEdge,deck,extension,exhaust,gearSkin,intakeRows,shelf} from "./fulcrum";
import {canopy} from "./canopy";
import fleet from "../../data/fleet.json";
import plans from "../../data/planforms.json";
import {Paints, type AircraftId,type Livery} from "./livery";
import {casing,tailLip,tones} from "./nozzle";
import {jetPipe,landingGear,parked,stores,ventralStrake,type Animate,type JetPose} from "./mechanics";
import {frameAround,seatAperture} from "./flight_crew";
import installations from "../../data/installations.json";
import {openRuns} from "./installation_hardware";

// Right / up / aft in metres from the reference CG. The exterior and
// aerodynamics use the same wheel positions, span and eye station.
export const enum Part {
  Center, Nose, Tail, RootL, RootR, WingL, WingR, MotorL, MotorR, StabL, StabR,
  FinL, FinR, NoseGear, GearL, GearR, Count,
}
const groupNames=["keel","forward","tailcone","left root","right root","left wing","right wing",
  "left engine","right engine","left stabilator","right stabilator","port fin","starboard fin",
  "nose strut","left strut","right strut"];

function tunnel(x:number,y:number,z:number) {
  const d=Math.max(0,Math.abs(x)-.324);
  const a=clamp((z+5.83)/1.76)*clamp((1.35-z)/1.1)*clamp((.295-y)/.235);
  const turn=.324+.109*Math.tanh(d/.109);
  return d>0?lerp(x,Math.sign(x)*turn,a*a*(3.-2.*a)):x;
}

// The F-5E main wheel folds inboard under wing, duct and centre barrel. The
// three skins are opened together, each up to its own height.
const mainBay=(side:number,top:number,outer=1.939):Cut=>handed(side,[.269,-.82,.261],[outer,top,1.149]);

function fuselage(parts:T.Group[],paint:Paints,mig:boolean,eye:V,anim:Animate[]) {
  const [base,nose,tail]=parts;
  const shark=paint.id==="F-20", rows=shark?tigershark.barrel as Station[]:hull[paint.id];
  const radome=mig?4:shark?4:3, split=mig?7:shark?8:7, aft=mig?19:shark?19:16;
  // The separate finish atlas still references the station drawing.
  // Reject stale paint or attachment indices before exporting the loft.
  if(shark && (tigershark.surfaceSegments!==48 || JSON.stringify(rows)!==JSON.stringify(hull[paint.id]) ||
      rows[split][0]!==tigershark.seams[0] || rows[aft][0]!==tigershark.seams[1]))
    throw new Error("F-20 pressure shell, finish and section joints disagree");
  const uv:[number,number]=[rows[0][0],rows.at(-1)![0]];
  const sections=smoothLoft(rows);
  loft(nose,paint.radome,sections.slice(0,radome*3+1),48);
  const fore=loft(nose,paint.body,sections.slice(radome*3,split*3+1),48,undefined,undefined,uv);
  const barrel=loft(base,paint.body,sections.slice(split*3,aft*3+1),48,undefined,undefined,uv);
  if(mig||shark){
    if(mig){
      // Neck the cheek into the central tunnel. Cutting away a rectangular
      // window here exposed the nose well ahead of the inclined inlet.
      const v=barrel.geometry.attributes.position;
      for(let i=0;i<v.count;i++){
        const x=v.getX(i),y=v.getY(i),z=v.getZ(i);
        v.setX(i,tunnel(x,y,z));
      }
      barrel.geometry.computeVertexNormals();
    }
    const spans=[fore,barrel].map(thickness);
    const belly=(x:number,z:number)=>{
      const y=spans.map(f=>f(x,z)?.[0]).find(v=>v!==undefined);
      if(y===undefined)throw new Error("No belly skin beside the nose wheel bay");
      return y;
    };
    openWell(fore,noseOpening(mig),true);openWell(barrel,noseOpening(mig),true);
    seatAperture([fore,barrel],eye);
    // The pointed upper cheek reaches its lowest section at the
    // forward end of the Tigershark bay. Retain the full tyre aperture.
    noseWell(parts[Part.NoseGear],paint,mig,undefined,mig?-.104:-.44,shark?.042:0.,
      shark?(x,z)=>stationBottomY(sections,x,z)??-.44:belly);
    if(shark)for(const side of [-1,1])tigerWell(barrel,side);
  }else{
    const bay:Cut=[[-.22,-.771,-5.842],[.22,.139,-3.952]];
    openWell(fore,bay,true);openWell(barrel,bay,true);
    noseWell(parts[Part.NoseGear],paint,mig,[[-.22,-.46,-5.842],[.22,.139,-3.952]],-.326,0.,
      (x,z)=>stationBottomY(sections,x,z)??-.44,{deck:-.2,half:.22,z:[-5.842,-4.25]});
    // The pilot sits over the rear of that bay. Without this opening the
    // upper skin ran on across the lap.
    seatAperture([fore,barrel],eye);
    for(const side of [-1,1])openWell(barrel,mainBay(side,-.122),true);
  }
  // The Fulcrum's body closes under its two petal brakes, around the chute tube.
  const stern=mig?sections.filter((r,i)=>i>=aft*3&&r[0]<3.5):sections.slice(aft*3);
  loft(tail,paint.body,stern,48,undefined,undefined,uv);
  if(!mig&&!shark){
    // Firewall between the two jet pipes. The skin ends open behind it.
    const [z,w,lo,hi,x,k]=station(sections,5.399);
    loft(tail,paint.frame,[[z,w,lo,hi,x,k],[z+.002,.001,(lo+hi)*.5-.001,(lo+hi)*.5+.001,x,k]],48);
  }
  hoop(nose,paint.black,rows[radome],.007);
  if(!shark){
    hoop(nose,paint.steel,rows[radome+1],.0035);
    // On the F-5E this joint runs across the open nose wheel bay.
    const gap=mig?0:.53;
    hoop(base,paint.frame,rows[split],.004,gap-Math.PI,Math.PI-gap);
  }
  if(!shark) {
    const pitotStart:V=mig?[0,-.194,-9.538]:[0,-.159,-8.41];
    const pitotEnd:V=mig?[0,-.277,-10.425]:[0,-.159,-8.957];
    rod(nose,paint.darkMetal,pitotStart,pitotEnd,mig?.052:.03,.012);
    rod(nose,paint.chrome,pitotEnd,[0,pitotEnd[1]-(mig?.026:.008),pitotEnd[2]-.255],.011,.004);
  }
  for(const side of [-1,1]) {
    const port=mig?-6.86:shark?-5.38:-5.97;
    const s=station(rows,port), y=(s[2]+s[3])*.5;
    const x=s[1]*side;
    bulb(nose,paint.steel,[x,y,port],[.017,.038,.079]);
    rod(nose,paint.steel,[x,y,port],[x+side*.066,y-.018,port-.183],.012,.007);
    if (!mig && !shark) {
      const z=-6.332;
      const corner=station(rows,z), yy=corner[3]-.067;
      bulb(nose,paint.darkMetal,[side*.216,yy,z],[.046,.027,.129]);
      rod(nose,paint.black,[side*.215,yy,z],[side*.223,yy+.012,z-.125],.028,.018);
    } else if(mig) {
      // Flush pressure tabs and staggered vents at the real cheek height.
      for(let j=0;j<4;++j) {
        const z=-6.087+j*.181;
        const [,w,b,h]=station(sections,z);
        const y=lerp(b,h,.552);
        const louvre=box(nose,paint.darkMetal,[side*(w-.003),y,z],[.009,.059,.073],.003);
        louvre.rotation.x=-.103;
        rod(nose,paint.strut,[side*w,y+.024,z-.036],[side*w,y+.024,z+.037],.004,.004,6);
      }
    }
  }
  anim.push(canopy(nose,paint,eye,base,tail,rows[split][0],rows[aft][0]));
  if(mig) {
    const end=stern.at(-1)!,[z,w,lo,hi,,k]=end;
    loft(tail,paint.frame,[end,[z+.004,w*.02,(lo+hi)*.5-.002,(lo+hi)*.5+.002,0,k]],48);
    // Brake-chute canister of the 9.12, with its domed door between the petals.
    const y=-.203,canister=group(tail,"chute canister",[0,y,0]);
    rod(canister,paint.frame,[0,0,3.43],[0,0,4.40],.121,.113,40);
    const door=new T.SphereGeometry(.108,40,16,0,Math.PI*2,0,Math.PI*.5);
    door.rotateX(Math.PI*.5);
    mesh(canister,door,paint.darkMetal,[0,0,4.40]).scale.z=.86;
    ring(canister,paint.steel,[0,0,4.402],.111,.005,40);
  }
  if(!mig)for(const s of [-1,1])
    ventralStrake(tail,paint.plain,[s*.185,-.392,3.146],[s*.205,-.397,4.79],
                  [s*.218,-.702,4.683],[s*.213,-.71,4.46]);
  if (!shark) {
    // Keep the ventral blade antenna clear of the aft-retracting nose gear bay.
    const az=mig?-3.8:-1.425;
    const cut=station(rows,az)[2];
    rod(base,paint.steel,[0,cut,az],[0,cut-.208,az+.101],.019,.008);
  }
  const z=mig?-3.213:.472, y=mig?1.053:.696;
  box(base,paint.frame,[0,y,z],[.072,.046,.349],.017);
  const blade:V[]=[[0,y,z-.125],[0,y,z+.181],[0,y+.181,z+.156],[0,y+.19,z+.051]];
  const point=(n:number,s:number):V=>[s*(n<2?.012:.006),blade[n][1],blade[n][2]];
  for(const s of [-1,1]){
    const face:[V,V,V,V]=[point(0,s),point(1,s),point(2,s),point(3,s)];
    if(s>0)face.reverse();
    quad(base,paint.plain,face);
  }
  for(let i=1;i<4;i++){
    const j=(i+1)%4;
    quad(base,paint.plain,[point(i,-1),point(i,1),point(j,1),point(j,-1)]);
  }
}

function centroid(ring:[number,number][]):[number,number]{
  const n=ring.length-1;
  return [0,1].map(k=>ring.slice(0,n).reduce((a,q)=>a+q[k],0)/n) as [number,number];
}
// Where sheets from points above the duct land on its flank: on the tangent,
// two millimetres proud of the skin, with an edge turned square into it. A
// sheet run into the skin at the tangent would cross it along the whole joint.
// Averaging along the duct keeps the joint a fair line.
function flank(rings:[number,number][][],from:[number,number][],outer:boolean):[number,number][][]{
  const at=rings.map((ring,i)=>{
    const [px,py]=from[i];
    let inside=false;
    for(let j=1;j<ring.length;j++){
      const [ax,ay]=ring[j-1],[bx,by]=ring[j];
      if((ay>py)!==(by>py)&&px<ax+(py-ay)/(by-ay)*(bx-ax))inside=!inside;
    }
    if(inside)return outer?66:22;
    // The ring runs from the keel up the inboard flank, then down outboard.
    let best=outer?48:40,top=-9;
    for(let j=best;outer?j<77:j>11;j+=outer?1:-1){
      const [x,y]=ring[j];
      const slope=y<py?Math.atan2(y-py,x-px)*(outer?1:-1):-9;
      if(slope>top){top=slope;best=j;}
    }
    return best;
  });
  return rings.map((ring,i)=>{
    const near=at.slice(Math.max(0,i-5),i+6),mean=near.reduce((a,b)=>a+b)/near.length;
    const j=Math.floor(mean),f=mean-j,[cx,cy]=centroid(ring);
    const x=lerp(ring[j][0],ring[j+1][0],f),y=lerp(ring[j][1],ring[j+1][1],f);
    const d=1/Math.hypot(cx-x,cy-y);
    return [-.002,.009].map(q=>[lerp(x,cx,q*d),lerp(y,cy,q*d)] as [number,number]);
  });
}

// Intake lip sections are not perpendicular to the engine centreline.
// The outer shell, lip radius, inner walls and ramp share a single boundary.
function engines(parts:T.Group[],p:Paints,mig:boolean,side:number,i:number,animate:Animate[]) {
  const shark=p.id==="F-20";
  const parent=parts[shark ? Part.Center : Part.MotorL+i];
  const rows:Station[]=mig?intakeRows(side):shark?[
    [-2.411,.226,-.541,.173,.828*side,.429],[-2.31,.247,-.561,.192,.835*side,.487],
    [-2.079,.274,-.572,.209,.839*side,.571],[-1.516,.299,-.571,.253,.821*side,.687],
    [-.87,.325,-.52,.274,.776*side,.789],[.07,.336,-.48,.304,.706*side,.88],
    [.861,.302,-.443,.345,.648*side,.94],[1.798,.297,-.418,.344,.569*side],
    [2.722,.227,-.385,.277,.564*side],[3.459,.207,-.327,.277,.494*side],
    [4.485,.163,-.246,.222,.361*side],
  ]:tigerDuct(side);
  const nose=rows[0][0], back=rows.at(-1)![0];
  const spow=(a:number,k:number)=>Math.abs(a)<1.e-12?0:Math.sign(a)*Math.pow(Math.abs(a),k);
  function point(row:Station,theta:number,scale=1):V {
    const [z,w,l,h,x=0,n=1]=row;
    const s=Math.sin(theta), c=Math.cos(theta);
    const taper=Math.max(0,1-(z-nose)/(mig?2.843:1.45));
    const exponent=shark && s<0 ? n-.25*taper : n;
    const u=spow(s,exponent)*w*scale,v=spow(c,n)*(h-l)*.5*scale;
    const xoffset=(mig?.117:-.06)*taper*v;
    const yoffset=(mig?.118:.034)*taper*u;
    const shift=mig ? (.605-v*1.416) : shark ? (.118+u*.414-v*.075) : 0;
    return [x+side*(u+xoffset), (l+h)/2+v+yoffset, z+shift*taper];
  }
  function sweep(rows:Station[],scale:number[],mat:T.Material,carrier=parent,inward=false){
    const points:number[]=[],uv:number[]=[],index:number[]=[];
    const resolution=44;
    for(const [i,row] of rows.entries()){
      for(let j=0;j<=resolution;j++){
        const theta=j*Math.PI*2/resolution-Math.PI;
        const xyz=point(row,theta,scale[i]);
        points.push(...xyz);
        // Project the number onto the flank in metres. Ring index UVs
        // sheared the digits along the raked lip and stretched the corners.
        let v=j/resolution;
        if(mig){
          const edge=Math.abs(Math.sin(theta));
          const sign=Math.sign(Math.sin(theta));
          const centre=.5*(row[2]+row[3]);
          const flank=.5+sign*(.25-(xyz[1]-centre)*.203);
          v=lerp(v,flank,clamp((edge-.51)/.35));
        }
        uv.push(((mig?xyz[2]:row[0])-nose)/(back-nose),side<0?v:1-v);
        if(i&&j) {
          const k=points.length/3-1,a=k-resolution-1;
          // Mirroring across the keel reverses the triangle winding.
          // The inlet liner faces the air channel on both sides.
          if((side<0)!==inward)index.push(a-1,k,k-1,a-1,a,k);
          else index.push(a-1,k-1,k,a-1,k,a);
        }
      }
    }
    return mesh(carrier,surface(points,uv,index),mat);
  }
  const shell=smoothLoft(rows,3);
  const section=shark?shell.findIndex(row=>row[0]>=2.24):
    mig?shell.findIndex(row=>row[0]>=exhaust.z-1.70):shell.length-1;
  const outer=sweep(shell.slice(0,section+1),shell.map(()=>1),p.intake);
  if(shark){
    sweep(shell.slice(section),shell.map(()=>1),p.intake,parts[Part.Tail]);
    tigerWell(outer,side);
  }
  if(!mig&&!shark)openWell(outer,mainBay(side,-.036));
  if(mig){
    const heatShield=group(parent,"exhaust heat shield");
    // Painted skin stops 1.7 m ahead of the lip. Bare rings of different
    // alloys follow, each closed by a riveted joint, up to the petals.
    const metal=tones(),rings=casing(),last=shell.findIndex(row=>row[0]>=exhaust.z-exhaust.depth*.82-.05);
    const joints=[0,.27,.68,1.].map(f=>Math.round(lerp(section,last,f)));
    for(const [j,tone] of (["slate","straw","burnt"] as const).entries())
      sweep(shell.slice(joints[j],joints[j+1]+1),shell.map(()=>1),rings[tone],heatShield);
    for(const k of joints)hoop(heatShield,k===section?p.darkMetal:metal.bright,shell[k],k===section?.0065:.004);
    // Turn the last ring inwards onto the fixed collar. An open slot here
    // shows the engine casing from dead astern.
    const [rimZ,rimW,rimLow,rimHigh,rimX=0,rimK=1]=shell[last],inset=.024;
    sweep([shell[last],[rimZ-.006,rimW-inset,rimLow+inset,rimHigh-inset,rimX,rimK]],[1,1],p.darkMetal,heatShield);
    for(const k of joints.slice(1))for(let j=0;j<40;j++){
      const q=point(shell[k-1],j*Math.PI/20,1.);
      box(heatShield,metal.slate,q,[.007,.007,.007]);
    }
    openWell(outer,handed(side,[.885,.042,-2.591],[1.354,.35,-1.594]));
    const bay=group(parent,"gear bay");
    // Thin pressure web between the upper intake and the wheel. The
    // corresponding air passage section is lowered in the contact model.
    // Carry the side skin all the way from the inlet lip to the rear
    // trunnion. The return follows the hinge along the wheel opening
    // and fairs into the original nacelle at either end.
    const cove=group(parent,"intake return");
    const outline=(z:number):[number,number][]=>Array.from({length:89},(_,j)=>{
      // Sections of the raked lip are not flat. Take each point of the ring
      // from the station that reaches this plane.
      const theta=j*Math.PI/44-Math.PI;
      let row=station(shell,z);
      for(let k=0;k<9;k++)row=station(shell,row[0]+z-point(row,theta)[2]);
      const q=point(row,theta);
      return [side*q[0],q[1]];
    });
    // Both returns are flat sheets that leave the duct along its tangent, so
    // neither sheet passes through the round flank at a shallow angle.
    const wall:number[]=[],st:number[]=[],idx:number[]=[];
    // `turned` is the edge inside the duct, at the start of the outer sheet
    // and at the end of the inner one.
    const web=(z:number,first:boolean,from:[number,number],to:[number,number],turned:[number,number],outer:boolean)=>{
      const n=7,row=station(shell,z),half=.5*(row[2]+row[3]);
      for(let k=0;k<=n;k++){
        const edge=outer?k===0:k===n,t=(outer?k-1:k)/(n-1);
        const x=edge?turned[0]:lerp(from[0],to[0],t),y=edge?turned[1]:lerp(from[1],to[1],t);
        wall.push(side*x,y,z);
        const v=outer?.75-(y-half)*.203:.25+(y-half)*.203;
        st.push((z-nose)/(back-nose),side<0?v:1-v);
        if(first||!k)continue;
        const a=wall.length/3-1,b=a-n-1;
        if(side>0)idx.push(b-1,b,a,b-1,a,a-1);
        else idx.push(b-1,a,b,b-1,a-1,a);
      }
    };
    const m=124;
    const levels=Array.from({length:m+1},(_,j)=>lerp(-3.196,1.552,j/m)),ducts=levels.map(outline);
    const lips=levels.map((z,j):[number,number]=>{
      const duct=ducts[j];
      const weight=clamp((z+3.196)/.555)*clamp((1.552-z)/.488);
      const reach=weight*weight*(3-2*weight);
      const edge=deck(z),lip=Math.min(1.38,edge.w-.074);
      const shoulder=gearSkin(lip,z,null);
      const h=Math.min(edge.at(lip,true)-.006,shoulder+.009);
      const [cx,cy]=centroid(duct),rest=duct[55];
      return [lerp(lerp(cx,rest[0],.97),lip+.007,reach),lerp(lerp(cy,rest[1],.97),h,reach)];
    });
    const feet=flank(ducts,lips,true);
    levels.forEach((z,j)=>web(z,!j,feet[j][0],lips[j],feet[j][1],true));
    // The centre body and the duct are one skin around the tunnel between the
    // engines. Without this strip the wheel shows through the slot above it.
    const belly=smoothLoft(hull[p.id]),span=64;
    const depths=Array.from({length:span+1},(_,j)=>lerp(-2.62,.74,j/span)),tubes=depths.map(outline);
    const corners=depths.map((z):[number,number]=>{
      const keel=loftSection(belly,48,z,1).map(([x,y])=>[tunnel(x,y,z),y] as [number,number]);
      const [x,y]=keel.reduce((a,b)=>b[0]-b[1]>a[0]-a[1]?b:a);
      return [x-.004,y+.004];
    });
    const landing=flank(tubes,corners,false);
    depths.forEach((z,j)=>{
      const start=corners[j],[x,y]=start,[far,turned]=landing[j],near=tubes[j].reduce((a,b)=>
        Math.hypot(b[0]-x,b[1]-y)<Math.hypot(a[0]-x,a[1]-y)?b:a);
      const open=smooth((z+2.62)/.5);
      const to=(q:[number,number]):[number,number]=>[lerp(near[0],q[0],open),lerp(near[1],q[1],open)];
      web(z,!j,start,to(far),to(turned),false);
    });
    mesh(cove,surface(wall,st,idx),p.intake);
    // Follow the inside of the upper skin rather than passing a
    // horizontal plate through the tyre at its widest section.
    const roof=(x:number,z:number):V=>[side*x,deck(z).at(x,true)-.012,z];
    for(let j=0;j<8;j++){
      const a=-1.26+.15*j,b=a+.15;
      for(let k=0;k<10;k++){
        const l=.727+k*.089,r=l+.089;
        const q:[V,V,V,V]=[roof(l,a),roof(r,a),roof(r,b),roof(l,b)];
        if(side<0)q.reverse();
        quad(bay,p.darkMetal,q);
      }
      if(j%2===1)line(bay,p.steel,[roof(.774,a),roof(1.101,a),roof(1.495,a)],.004,6,4);
    }
  }
  const lip=(d:number):Station=>[nose+d,rows[0][1],rows[0][2],rows[0][3],rows[0][4],rows[0][5]];
  sweep([lip(0),lip(-.009),lip(-.007),lip(.014)],[1,.987,.961,.946],p.plain,parent,true);
  const throat=mig?3.946:1.271;
  const passage=(d:number)=>mig?station(shell,nose+d):lip(d);
  const passageRows=[lip(.014),lip(.119),passage(.48),passage(.767),passage(throat*.58)];
  if(mig)for(const d of [2.733,3.238,3.682])passageRows.push(passage(d));
  passageRows.push(passage(throat));
  const throatWall=sweep(passageRows,mig?[.946,.943,.914,.887,.824,.787,.806,.818,.79]:
    [.946,.943,.914,.887,.824,.79],p.darkMetal,parent,true);
  if(mig)openWell(throatWall,handed(side,[.885,.04,-2.591],[1.354,.35,-1.594]));
  // The duct ends at a recessed compressor. A dark annulus seals the
  // circular blades into the rectangular throat without blocking the lip.
  const end=passage(throat),mid=point(end,0,0);
  const hub=group(parent,"front fan",mid);
  hub.userData.engine=shark?0:i;
  hub.userData.side=side;
  const radius=end[1]*.75;
  sweep([end,passage(throat+.02)],[.79,.001],p.cavity,parent,true);
  rod(hub,p.black,[0,0,.013],[0,0,.033],radius,radius,32);
  for(let j=0;j<27;j++){
    const at=(d:number,r:number,z:number):V=>{
      const a=(j+d)*Math.PI*2/27.;
      return [Math.cos(a)*r*radius,Math.sin(a)*r*radius,z];
    };
    quad(hub,p.steel,[at(0,.24,-.025),at(.77,.25,.002),at(.33,.99,.004),at(-.39,.96,-.045)]);
  }
  rod(hub,p.darkMetal,[0,0,-radius*.48],[0,0,-.007],.009,.259*radius,24);
  for(const s of [-1,1]){
    const a=point(passage(.867),Math.PI*.5*s,.833);
    const b=point(passage(throat-.128),Math.PI*.5*s,.783);
    rod(parent,p.steel,a,b,.01,.012,8);
  }
  animate.push(s=>{hub.rotation.z=side*s.time*s.power[shark?0:i]*87;});
  if(mig) {
    // Fit the closing door to the canted, rounded rectangle of this
    // duct. Work back from the closed contour to the unrotated mesh.
    const hinge:V=[.871*side,-.034,-3.612],travel=.528;
    const lower=group(parent,"intake ramp",hinge);
    lower.userData.engine=i;
    lower.userData.extension=travel;
    const back=(x:number,y:number,z:number):V=>{
      y-=hinge[1];z-=hinge[2];
      return [x-hinge[0],y*Math.cos(travel)+z*Math.sin(travel),-y*Math.sin(travel)+z*Math.cos(travel)];
    };
    const pt=(u:number,t:number,d=0):V=>{
      const taper=1.-.139*t;
      const x=.363*u*taper*(1.-.049*Math.pow(Math.abs(2*t-1),8));
      return back(side*(.871+x-.026*t),-.036-.704*t+x*.091,-3.604+1.132*t+.015*Math.cos(u*1.571)+d);
    };
    const plate=group(lower,"inlet guard leaf");
    for(let a=0;a<24;a++)for(let b=0;b<8;b++){
      const x=a/12-1,y=b/8;
      const v=[pt(x,y),pt(x+1/12,y),pt(x+1/12,y+.125),pt(x,y+.125)] as [V,V,V,V];
      if(side<0)v.reverse();
      quad(plate,p.frame,v);
    }
    for(const sign of [-1,1]){
      const edge=(q:number)=>pt(sign,q,-.003);
      line(plate,p.darkMetal,Array.from({length:17},(_,j)=>edge(j/16)),.013);
      const pin=pt(sign*.75,.026,-.007);
      rod(plate,p.steel,[pin[0]-.044,pin[1],pin[2]],[pin[0]+.044,pin[1],pin[2]],.017);
    }
    for(const t of [.025,.415,.973])
      line(plate,p.darkMetal,Array.from({length:17},(_,j)=>pt(j/8-1,t,-.006)),.008);
    for(let j=-6;j<=6;j++){
      const x=j*.142;
      rod(plate,p.darkMetal,pt(x,.115,-.006),pt(x,.346,-.006),.007,.006,8);
      rod(plate,p.steel,pt(x,.51,-.004),pt(x,.912,-.004),.0034,.0034,6);
    }
    animate.push(s=>{lower.rotation.x=.025+(travel-.025)*(s.inlet?.[i]??(s.gear>.95 && s.power[i]>.39?.96:0));});
    for(const k of [11,14])hoop(parent,p.steel,rows[k],.0035);
  } else {
    const x=shark?.579:.522;
    const z=shark?-2.469:-2.73;
    const y=shark?-.173:-.044;
    // Flat splitter with a boundary-layer gap and inboard support lugs.
    box(parent,p.plain,[x*side,y,z],[.021,.627,.355],.009).rotation.x=-.157;
    for(const k of [-1,1])rod(parent,p.darkMetal,[side*(x-.066),y+k*.2,z],[side*x,y+k*.2,z],.012);
    for(let j=0;j<5;++j) {
      const zz=2.022+j*.108;
      const yy=shark?-.016:.029;
      const xx=shark?.834-j*.01:.766;
      box(parent,p.darkMetal,[xx*side,yy,zz],[.011,.174,.092],.005);
    }
  }
  const last=rows[rows.length-1];
  if(!mig&&!shark)tailLip(parent,p.darkMetal,last,p.id,[last[4]!,-.033,last[0]-.063],44);
  if(!shark) animate.push(jetPipe(parent,p,side,
    mig?[exhaust.x*side,exhaust.y,exhaust.z-exhaust.depth]:[last[4]!,-.033,last[0]-.063],
    mig?(z,r)=>station(shell,exhaust.z-exhaust.depth+z)[2]+.02+r-exhaust.y:undefined));
  if(shark && i===0) {
    const motor=parts[Part.MotorL];
    animate.push(jetPipe(motor,p,-1,[0,.111,5.28]));
    // Taper from the elliptic tail station to the nozzle bearing.
    const end=hull[p.id].at(-1)!;
    const seat:Station=[5.364,.448,-.337,.559];
    loft(motor,p.darkMetal,[end,seat],48);
    hoop(motor,p.darkMetal,end,.015);
    tailLip(motor,p.heat,seat,p.id,[0,.111,5.28],48);
  }
}

// One closed extension per side. The root profile is the actual boundary of
// the swept wing. The centreline side runs inside the fuselage instead of
// stacking a flat fillet, a second fairing and an intersecting oval loft.
function fulcrumShoulder(root:T.Group,p:Paints,side:number) {
  const rows:Station[]=[];
  for(const [i,row] of extension.entries()){
    const next=extension[i+1];
    rows.push(row);
    if(next&&row[0]>=-1.82&&row[0]<1.59)for(const u of [.25,.5,.75])rows.push(station(extension,lerp(row[0],next[0],u)));
  }
  const pts:number[]=[],uv:number[]=[],index:number[]=[];
  const div=34,rim:[number[],boolean][]=[];
  for(const [k,row] of rows.entries()){
    const z=row[0];
    const {inner:inboard,w,at}=deck(z);
    for(const sign of [1,-1]){
      for(let j=0;j<=div;++j){
        const s=Math.sin(j*Math.PI*.5/div);
        const x=lerp(inboard,w,s);
        const y=at(x,sign>0);
        const skin=sign<0 && x>.89 && z>-1.62 && z<1.58 ? gearSkin(x,z,y) : y;
        pts.push(side*x,skin,z);
        // The light underside has its own half of the sheet.
        uv.push((sign<0?.5:0)+.001+.498*(z+7.41)/12.8,.5-sign*side*x*.25);
        const b=pts.length/3-1,a=b-2*(div+1);
        if(!k)continue;
        const face=(i:number,j:number,l:number,m:number)=>
          side*sign>0?index.push(i,j,l,i,l,m):index.push(i,l,j,i,m,l);
        if(j)face(a-1,b-1,b,a);
        if(sign<0&&j===div)rim.push([[a-div-1,a,b,b-div-1],true]);
        if(sign<0&&j===0)rim.push([[a-div-1,b-div-1,b,a],false]);
      }
    }
  }
  // These strips join both halves of the sheet. The leading edge is painted as
  // underside, the cheek beside the spine as upper surface.
  for(const [strip,outer] of rim){
    const n=pts.length/3;
    for(const v of strip){
      pts.push(pts[v*3],pts[v*3+1],pts[v*3+2]);
      uv.push(uv[v*2]%.5+(outer?.5:0),uv[v*2+1]);
    }
    index.push(...(side<0?[n,n+1,n+2,n,n+2,n+3]:[n,n+2,n+1,n,n+3,n+2]));
  }
  // Turn the narrowing inner flange down onto the fixed case. The
  // old square cut left an exposed edge above the exhaust jacket.
  const shoulder=mesh(root,surface(pts,uv,index),p.shoulder);
  openWell(shoulder,handed(side,[.885,-.11,-2.591],[1.354,.95,-1.594]));
  // Trim the deck square across the bare exhaust rings. Beside them only the
  // blade that carries the fin and the tailplane continues aft.
  openWell(shoulder,handed(side,[exhaust.x-.414,-.74,3.58],[shelf,.428,5.348]));
  // Inboard, end ahead of the petal hinge. The end webs stand beside the
  // upper hinge as on the aircraft, and close the skins onto the hot case.
  const inner=exhaust.x-.414,root3=3.437;
  openWell(shoulder,handed(side,[.2,-.74,root3],[inner,.428,5.348]));
  sealCut(root,p.plain,shoulder,2,root3,...handed(side,[.2,-.74,root3],[inner,.428,root3]),1);
  sealCut(root,p.plain,shoulder,0,side*inner,...handed(side,[inner,-.74,root3],[inner,.428,3.58]),-side);
  sealCut(root,p.plain,shoulder,2,3.58,...handed(side,[inner,-.74,3.58],[exhaust.x+.401,.428,3.58]),1);
  const wall=(a:V,b:V,c:V,d:V)=>{
    const q:[V,V,V,V]=side>0?[a,b,c,d]:[d,c,b,a];
    quad(root,p.plain,q.map(v=>[side*v[0],v[1],v[2]]) as [V,V,V,V]);
  };
  const lipOf=(x:number,z:number,upper:boolean):V=>[x,deck(z).at(x,upper),z];
  const stop=4.02;
  openWell(shoulder,handed(side,[shelf-.02,-.74,stop],[1.95,.428,5.4]));
  for(let j=0;j<16;j++){
    const a=lerp(3.58,stop,j/16),b=lerp(3.58,stop,(j+1)/16);
    wall(lipOf(shelf,a,true),lipOf(shelf,a,false),lipOf(shelf,b,false),lipOf(shelf,b,true));
  }
  for(let j=0;j<10;j++){
    const edge=(k:number)=>lerp(shelf,station(extension,stop)[1],k/10);
    wall(lipOf(edge(j),stop,true),lipOf(edge(j),stop,false),lipOf(edge(j+1),stop,false),lipOf(edge(j+1),stop,true));
    const front=(k:number)=>lerp(exhaust.x+.40,shelf,k/10);
    wall(lipOf(front(j),3.58,true),lipOf(front(j),3.58,false),lipOf(front(j+1),3.58,false),lipOf(front(j+1),3.58,true));
  }
  // Line the deck over the wheel bay before its lower face is opened.
  wingBayRoof(root,shoulder,handed(side,[.89,-.62,-1.59],[1.69,.95,.974]),p.strut);
  openWell(shoulder,handed(side,[.43,-.62,-1.65],[1.38,.241,.974]),true);
  openWell(shoulder,handed(side,[1.379,-.62,-1.252],[1.696,.209,.139]),true);
  openWell(shoulder,handed(side,[1.382,-.62,.12],[1.696,.203,.98]),true);
  openWell(shoulder,handed(side,[1.675,-.174,-1.156],[1.707,.264,.061]));
  const duct=group(root,"upper intake duct");
  // One closed box that ends 1 mm under the facets of the deck. The rear wall
  // stands 2 mm behind the opening of the louvres. Inside the opening it left a
  // slit, and a view from ahead passed over it into the wheel bay.
  const down=new T.Vector3(0,-1,0);
  const ductLip=(x:number,z:number):V=>{
    const arch=deck(z).at(x,true);
    const hit=new T.Raycaster(new T.Vector3(side*x,2,z),down).intersectObject(shoulder)[0];
    return [side*x,hit&&Math.abs(hit.point.y-arch)<.03?hit.point.y-.001:arch-.009,z];
  };
  // The nacelle and the throat below are cut to the same opening. The foot
  // stays inside it and ends at the upper wall of the throat.
  const foot=(z:number)=>Math.min(-1.598,z);
  const ductRun=(a:[number,number],b:[number,number],n:number)=>{
    for(let j=0;j<n;j++){
      const [x,z]=a.map((v,k)=>lerp(v,b[k],j/n)),[u,w]=a.map((v,k)=>lerp(v,b[k],(j+1)/n));
      quad(duct,p.darkMetal,[ductLip(x,z),ductLip(u,w),[side*u,.045,foot(w)],[side*x,.045,foot(z)]]);
    }
  };
  const ductBox=[[.887,-2.589],[1.352,-1.592]];
  for(const [x] of ductBox)ductRun([x,ductBox[0][1]],[x,ductBox[1][1]],24);
  for(const [,z] of ductBox)ductRun([ductBox[0][0],z],[ductBox[1][0],z],24);
  // Hinges sit on the same curved deck as the inboard air doors, outboard of the fuselage barrel.
  for(let j=0;j<5;j++){
    const z=-2.584+j*.198;
    const x=1.119,row=deck(z);
    const y=(x:number)=>row.at(x,true);
    const high=y(.89),low=y(1.35);
    const cradle=group(root,"intake frame",[x*side,.5*(high+low)+.003,z]);
    cradle.rotation.z=side*Math.atan2(low-high,.46);
    const louvre=group(cradle,"louvre",[0,0,.004]);
    louvre.userData.engine=side<0?0:1;
    louvre.userData.slot=j;
    const width=Math.hypot(.437,high-low);
    box(louvre,p.plain,[0,0,.092],[width,.012,.18],.005);
    rod(louvre,p.steel,[-width*.446,-.01,.149],[width*.446,-.01,.149],.004);
    rod(cradle,p.darkMetal,[-width*.51,0,0],[width*.51,0,0],.007,.007,9);
  }
}

function liftingSurfaces(parts:T.Group[],p:Paints,mig:boolean,side:number,i:number,anim:Animate[]) {
  const root=parts[Part.RootL+i], wing=parts[Part.WingL+i], stab=parts[Part.StabL+i];
  const shark=p.id==="F-20";
  const mat=p.wings[i], span=mig?5.654:shark?4.039:4.065;
  const fillet:Rib[]=shark?[
    [.755,-.765,2.019,-.351,.074],[1.041,-.892,2.011,-.332,.087],[1.143,-1.988,2.001,-.316,.081],
    [1.327,-1.954,1.97,-.282,.083],[1.51,-.589,1.905,-.242,.072],
    [1.652,-.37,1.898,-.226,.067]
  ]:[
    [.479,-2.396,2.036,-.143,.175],[1.067,-1.732,2.091,-.135,.172],
    [1.431,-1.161,2.02,-.133,.147],[1.698,-.333,1.98,-.14,.119],
  ];
  const plan=plans[p.id];
  const shape=plan.ribs as Rib[], split=plan.division;
  const inner=shape.slice(0,split+1), outer=shape.slice(split);
  const end=plan.hinge,slatLine=mig?.084:.115;
  // Flaps start at the body side, leading edges outboard of the root extension.
  // The foot of the MiG-29 fin stands 30 mm outboard of the wing root.
  const flapStart=plan.flap_start_m??(shark?.835:shape[0][0]),slatStart=plan.slat_start_m!;
  if(mig)fulcrumShoulder(root,p,side);
  else {
    const filletSkin=foil(root,mat,fillet,side,{uvScale:span});
    // The flap sweeps the space behind its cove. The fillet ends there.
    openWell(filletSkin,handed(side,[flapStart,-.7,.9],[1.9,.4,2.3]),false,undefined,undefined,[(x,z)=>{
      const [r]=ribsBetween(shape,Math.abs(x));
      return lerp(r[1],r[2],boxEnd(r,end))-z;
    }]);
    if(shark)openWell(filletSkin,handed(side,[.326,-.81,.087],[1.89,-.14,1.167]));
    else {
      // The fillet has its own upper skin below that of the wing.
      wingBayRoof(root,filletSkin,handed(side,[.80,-.82,.261],[1.686,.4,1.149]),p.strut);
      // Both faces go where the duct hides them, only the lower one outboard.
      openWell(filletSkin,mainBay(side,.06,.722));
      openWell(filletSkin,mainBay(side,-.15));
      openWell(filletSkin,handed(side,[1.688,-.34,.337],[1.708,-.112,1.207]));
      const roof:[V,V,V,V]=[[side*.262,.014,.252],[side*.83,.014,.252],[side*.83,.014,1.158],[side*.262,.014,1.158]];
      if(side<0)roof.reverse();
      quad(group(root,"well lining"),p.darkMetal,roof);
    }
  }
  for(const [g,ribs,character] of [[root,inner,"flap"],[wing,outer,"aileron"]] as const) {
    const begin=ribs[0], last=ribs[ribs.length-1];
    const mainSkin=foil(g,mat,ribs,side,{...socket(p.id,"leading edge",slatLine),
      ...socket(p.id,character,end),uvScale:span,
      underside:g===root&&mig?gearSkin:g===root&&!mig?(_x,_z,y)=>y:undefined});
    if(shark && g===root){
      // Cut only the lower wing skin above the retracting main strut/oleo.
      openWell(mainSkin,handed(side,[.326,-.81,.149],[1.98,-.13,1.167]),true);
      // Open the internal rib end cap without cutting through the upper shell.
      wheelRoof(mainSkin,.624,.067);
      openWell(mainSkin,handed(side,[.84,-.411,.243],[.858,-.198,1.011]));
      wingBayRoof(root,mainSkin,handed(side,[.326,-.81,.149],[1.98,-.13,1.167]),p.strut);
      wingBayWalls(root,mainSkin,handed(side,[.326,-.81,.149],[1.98,-.13,1.167]),p.strut);
    }
    if(!mig&&!shark&&g===root)
      lineBay(root,mainSkin,([[.72,.261],[2.056,.261],[2.056,1.149],[.72,1.149]] as Plan).map(([x,z])=>[side*x,z]),[0,1,2],p.strut);
    if(!mig&&!shark&&g===root){
      openWell(mainSkin,mainBay(side,-.043,2.056),true);
      openWell(mainSkin,handed(side,[.703,-.34,.337],[.724,-.052,1.207]));
      wheelRoof(mainSkin,.795,.063,1.149);
    }
    if(mig&&g===root){
      // Two boxes: the swept wheel slot and the strut lane behind it.
      const at=(plan:Plan)=>plan.map(([x,z])=>[side*x,z]) as Plan,x0=begin[0]+.004;
      lineBay(root,mainSkin,at([[x0,-1.25],[bayEdge(-1.25),-1.25],[2.45,(2.45-1.888)*.811-1.226],
        [2.45,.137],[1.895,.137],[x0,.137]]),[0,1,2,3],p.strut);
      lineBay(root,mainSkin,at([[x0,.137],[1.895,.137],[1.895,.977],[x0,.977]]),[1,2],p.strut);
    }
    if(mig&&g===root)openSlot(mainSkin,handed(side,[1.68,-.37,-1.25],[2.45,.149,.137]),side,bayEdge);
    if(mig&&g===root)openWell(mainSkin,handed(side,[1.68,-.4,.116],[1.895,.179,.977]),true);
    if(mig&&g===root)openWell(mainSkin,handed(side,[1.677,.101,-1.17],[1.7,.263,.081]));
    for(const [label,line,from] of [[character,end,flapStart],["leading edge",slatLine,slatStart]] as const){
      // Inboard of the body side or the root extension nothing can turn.
      // That part of the edge belongs to the wing.
      // Outboard of the last bearing both edges are fixed as well.
      const own=g===root&&from>begin[0],to=Math.min(last[0],label==="leading edge"?slatEnd(p.id):label==="aileron"?plan.aileron_end_m??Infinity:Infinity);
      const strip=own||to<last[0]?ribsBetween(ribs,own?from:begin[0],to):ribs,first=strip[0];
      for(const [a,b] of [[begin[0],first[0]],[to,last[0]]])
        if(b>a)foil(g,mat,ribsBetween(ribs,a,b),side,{...tongue(p.id,label,line),uvScale:span});
      const anchor:V=[first[0]*side,first[3],lerp(first[1],first[2],line)];
      const panel=group(g,label,anchor);
      foil(panel,mat,clearEnds(strip,undefined,g===wing&&to===last[0]?.026:0),side,{...tongue(p.id,label,line),free:beside(p.id,label),pivot:anchor,uvScale:span});
      const stop=strip.at(-1)!;
      panel.userData.axis=new T.Vector3(stop[0]-first[0],side*(stop[3]-first[3]),
        side*(lerp(stop[1],stop[2],line)-anchor[2])).normalize().toArray();
      // Native skinning resolves the axis at every rib from the live beams.
      panel.userData.hinge=line;
    }
  }
  // The jacks under the wing end ahead of the cove, clear of the panel. The
  // last ribs only trace the rounded tip and carry none.
  for(const rib of mig?shape.slice(1,6).filter((_,i)=>i!==split-1):[]) {
    // Half of the fairing stands out of the lower skin.
    const z=lerp(rib[1],rib[2],boxEnd(rib,end))-.211;
    const holder=rib[0]<shape[split][0]?root:wing;
    const actuator=group(holder,"flap actuator",[side*rib[0],rib[3]-halfDepth(rib,(z-rib[1])/(rib[2]-rib[1]))-.004,z]);
    actuator.userData.followsWing=true;
    bulb(actuator,p.belly,[0,0,0],[.05,.042,.211],10);
  }
  const tip=shape[shape.length-1];
  const endcap=group(wing,"tip",[side*tip[0],tip[3],(tip[1]+tip[2])*.5]);
  endcap.userData.followsWing=true;
  box(endcap,p.stripe,[0,0,0],[.052,.055,tip[2]-tip[1]+.014],.019);
  const lamp=bulb(endcap,side<0?p.port:p.starboard,[side*(mig?-.007:.024),.021,(tip[1]-tip[2])*.5+.064],[mig?.033:.043,.031,.062],12);
  lamp.userData.live=true;
  anim.push(s=>{lamp.visible=s.lamps;});
  const tail=mig?fulcrum:shark?tigershark:null;
  const horizontal:Rib[]=tail?tail.tailplane as Rib[]:[
    [.524,3.383,5.237,.071,.115],[.98,3.732,5.21,.041,.084],
    [2.15,4.638,5.146,-.042,.027],
  ];
  const pivot:V=tail?[side*tail.tailPin[0],tail.tailPin[1],tail.tailPin[2]]:[0,horizontal[0][3],4.388];
  // Torque tube, from inside the tail cone into the root rib.
  if(!mig)rod(stab,p.plain,[side*(shark?.34:.5),pivot[1],pivot[2]],[side*(shark?.72:.82),pivot[1],pivot[2]],shark?.052:.042,shark?.046:.036,14);
  const movable=group(stab,"stabilator",pivot);
  const spindle=new T.Vector3(1,side*(tail?.tailSlope??0),0).normalize();
  movable.userData.axis=spindle.toArray();
  const fit=mig?{ribs:horizontal}:tailRoot([parts[0],parts[2],parts[7],parts[8]],side,pivot,horizontal);
  foil(movable,p.tail,fit.ribs,side,{root:"root" in fit?fit.root:undefined,pivot,uvScale:horizontal.at(-1)![0]});
  anim.push(s=>{
    movable.setRotationFromAxisAngle(spindle,-.406*s.pitch-(mig?.084:0)*side*s.roll);
    movable.position.y=pivot[1]+s.tailFlex;
  });
  if(mig){
    // The fin stands directly on the flat shelf, whose edge is the only thing
    // seen below it (9.12 "08" at the USAF museum, from the left rear). Ahead
    // of the tailplane its foot is buried in the shelf. Further aft the shelf
    // falls away and a slab no thicker than the fin carries the root down.
    const saddle=group(root,"fin saddle");
    loft(saddle,p.plain,smoothLoft([
      [3.40,.004,-.06,.02,side*1.612,.3],[3.47,.056,-.09,.036,side*1.612,.3],
      [3.90,.066,-.17,.036,side*1.614,.3],[4.35,.062,-.20,.036,side*1.613,.3],
      [4.75,.046,-.20,.036,side*1.611,.3],[4.97,.030,-.18,.036,side*1.610,.3],
      [4.99,.003,-.10,.0,side*1.610,.3]],3),44);
    // Thin, flat-bottomed blade below the fin. It ends square at the fin's
    // trailing edge. Nothing trails aft of the tailplane bearing.
    loft(saddle,p.plain,smoothLoft([
      [3.86,.150,-.262,.060,side*1.64,.5],[4.23,.160,-.238,-.012,side*1.645,.46],
      [4.60,.160,-.219,-.071,side*1.645,.42],[4.98,.157,-.186,-.112,side*1.645,.36],
      [5.098,.154,-.169,-.131,side*1.645,.3],[5.101,.004,-.152,-.148,side*1.645,.3]],3),44);
    // The pivot actually enters the rotating sleeve. The blade clears the
    // stationary fairing through its entire pitch arc, including roll input.
    const socket=group(root,"tail socket",[0,fulcrum.tailPin[1]+.234,0]);
    loft(socket,p.tail,[
      [3.74,.004,-.26,-.22,1.735*side],[3.93,.094,-.341,-.07,1.738*side,.9],
      [4.28,.137,-.385,-.024,1.731*side,.75],[4.59,.147,-.389,-.037,1.727*side,.71],
      [4.84,.121,-.374,-.082,1.735*side,.8],[4.99,.062,-.338,-.157,1.742*side],
      [5.045,.004,-.27,-.23,1.742*side]],36);
    // Body-space tail stations must only be translated to pivot space
    // once. A second translation left a black pin beside the tip.
    const blade=horizontal[0][0];
    const axle=(x:number):V=>[side*x,pivot[1]+(x-fulcrum.tailPin[0])*fulcrum.tailSlope,pivot[2]];
    const fixed=(x:number):V=>new T.Vector3(...axle(x)).sub(socket.position).toArray();
    rod(socket,p.plain,fixed(1.718),fixed(blade-.044),.096,.078,32);
    rod(socket,p.steel,fixed(blade-.063),fixed(blade-.035),.066,.063,24);
    const collar=group(movable,"root spindle",[-pivot[0],-pivot[1],-pivot[2]]);
    rod(collar,p.steel,axle(blade-.084),axle(blade+.047),.024,.022,24);
    rod(collar,p.plain,axle(blade-.049),axle(blade+.017),.033,.031,24);
  }
}

function verticalTail(parent:T.Group,p:Paints,mig:boolean,side:number,animate:Animate[]) {
  const tail=mig?fulcrum:p.id==="F-20"?tigershark:null;
  const ribs:Rib[]=tail?tail.fin as Rib[]:[
    [.239,1.886,5.531,0,.2],[.712,2.694,5.419,0,.153],
    [1.231,3.269,5.228,0,.129],[2.49,4.111,4.832,0,.076],
  ];
  const max=ribs.at(-1)![0];
  const [split,lower,upper]=tail?.rudder??[.752,ribs[0][0],max-.08];
  let outline=ribs;
  if(!mig && p.id==="F-20"){
    // The slab-sided fairing under the fin of 82-0062, 82-0063 and 82-0064.
    // Its thin upper lip overhangs a black, undercut bow, each cheek
    // has one square louvre and the back ends in a cone above the
    // nozzle. Stations were scaled against the fin root chord. See
    // docs/model-verification.md for the photographs and the residuals.
    const fairing=group(parent,"fin-root scoop");
    // Borrow the plain dorsal panels of the fuselage sheet at close to
    // their true scale. The full wrap repeated the serial number here.
    const skin=(m:T.Mesh)=>{
      const {position,uv}=m.geometry.attributes;
      for(let i=0;i<uv.count;i++)
        uv.setXY(i,.745+(position.getZ(i)-2.118)*.0552,.5+(uv.getY(i)-.5)*.34);
      return m;
    };
    const contour:Station[]=[[2.118,.121,.54,.88,0,.4],[2.3,.14,.53,.891,0,.4],
      [2.62,.153,.5,.892,0,.42],[3.2,.15,.48,.882,0,.44],[4.1,.132,.46,.856,0,.5],
      [4.75,.116,.46,.838,0,.64],[5.,.108,.5,.822,0,.82],[5.17,.1,.585,.806,0,.96],
      [5.3,.089,.61,.79],[5.42,.064,.638,.765],[5.5,.038,.666,.738],
      [5.545,.014,.689,.715],[5.556,.002,.7,.704]];
    const shell=smoothLoft(contour,4);
    const cheek=skin(loft(fairing,p.body,shell,56));
    // Closed bow below the lip. It keeps the slow air next to the
    // spine out of the scoop and is painted black on all three aircraft.
    loft(fairing,p.black,smoothLoft([[1.95,.0004,.55,.812,0,.4],[1.957,.031,.55,.812,0,.4],
      [1.985,.059,.55,.812,0,.4],[2.03,.086,.55,.812,0,.4],[2.08,.106,.55,.812,0,.4],
      [2.122,.12,.545,.826,0,.4]],3),40);
    const upper:Station[]=smoothLoft([[1.902,.105,.798,.865,0,.52],[1.915,.11,.796,.869,0,.5],
      [1.972,.115,.795,.873,0,.46],[2.12,.119,.79,.8785,0,.4],[2.27,.134,.8,.888,0,.4]],4);
    loft(fairing,p.black,upper.slice(0,9),40);
    skin(loft(fairing,p.body,upper.slice(8),40));
    const throat:Station=[1.911,.094,.808,.856,0,.55];
    loft(fairing,p.black,[upper[0],[1.897,.0995,.803,.8605,0,.54]],40);
    // The lining is seen from inside, so it runs forward.
    loft(fairing,p.cavity,[[2.25,.002,.827,.829],[2.24,.082,.806,.85,0,.7],
      [2.02,.09,.809,.854,0,.6],throat],40);
    loft(fairing,p.black,[throat,[1.897,.0995,.803,.8605,0,.54]],40);
    // Cheek louvres are deepest at the front and run out flush aft.
    const wall=(z:number,y:number)=>{
      const [,w,lo,hi,,k]=station(shell,z),t=Math.abs(y-(lo+hi)*.5)/((hi-lo)*.5);
      return w*Math.pow(Math.max(0,1-Math.pow(t,2/k)),k*.5);
    };
    const vent={a:2.71,b:2.885,lo:.712,hi:.85,depth:.074};
    for(const sign of [-1,1]){
      openWell(cheek,handed(sign,[.1,vent.lo,vent.a],[.2,vent.hi,vent.b]));
      openWell(cheek,handed(sign,[.046,.846,2.682],[.134,.94,2.71]));
      const inner=(y:number):V=>[sign*(wall(vent.a,y)-vent.depth),y,vent.a];
      const outer=(z:number,y:number):V=>[sign*wall(z,y),y,z];
      const rise=[0,.35,.7,1].map(t=>lerp(vent.lo,vent.hi,t));
      for(let j=1;j<rise.length;j++){
        const [a,b]=[rise[j-1],rise[j]];
        const ramp:[V,V,V,V]=[inner(a),outer(vent.b,a),outer(vent.b,b),inner(b)];
        const front:[V,V,V,V]=[inner(a),inner(b),outer(vent.a,b),outer(vent.a,a)];
        if(sign>0){ramp.reverse();front.reverse();}
        quad(fairing,p.plain,ramp);
        quad(fairing,p.cavity,front);
      }
      for(const [k,y] of [vent.lo,vent.hi].entries())
        mesh(fairing,surface([...inner(y),...outer(vent.a,y),...outer(vent.b,y)],
          [0,0,1,0,1,1],(sign>0)===(k===0)?[0,2,1]:[0,1,2]),p.darkMetal);
      box(fairing,p.cavity,[sign*.088,.829,2.694],[.104,.012,.031]);
    }
    // The leading edge flares forward into the crown of the fairing.
    outline=[ribs[0],...[[.86,2.2],[.9,2.255],[.93,2.33],[.97,2.408],[1.03,2.475],[1.1,2.542]].map(([h,le])=>{
      const n=ribs.findIndex(r=>r[0]>=h),q=(h-ribs[n-1][0])/(ribs[n][0]-ribs[n-1][0]);
      return ribs[n].map((x,k)=>k===1?le:lerp(ribs[n-1][k],x,q)) as Rib;
    }),...ribs.slice(2)];
  } else if(mig) {
    // Sloping tip cap. The pair of aerials sits on the fixed portion,
    // above the rudder and distinctly below the peak.
    for(const [y,nose,r] of [[2.12,4.62,.056],[2.285,4.93,.036]]){
      const x=side*(1.797+(y-1.672)*.1067);
      const bullet=new T.SphereGeometry(r,20,12);
      mesh(parent,bullet,p.frame,[x,y,nose+.09]).scale.z=.13/r;
      rod(parent,p.frame,[x,y,nose+.09],[x,y,5.13],r,r*.82,20);
      rod(parent,p.darkMetal,[x,y,5.13],[x,y,5.235],r*.82,r*.16,20);
    }
  }
  const mat=p.fins[side>0 ? 1:0];
  const rudder=verticalHinge(parent,mat,p.steel,ribs,side,split,lower,upper,undefined,outline,RUDDER);
  const axis=new T.Vector3(...rudder.userData.axis);
  animate.push(s=>{rudder.setRotationFromAxisAngle(axis,.417*s.yaw);});
  if(mig){
    // The shelf thins out ahead of the tailplane. A level foot came out
    // through its underside, so the root ends inside the lower skin.
    for(const part of parent.children)if(part instanceof T.Mesh){
      const at=part.geometry.getAttribute("position");
      let cut=false;
      for(let i=0;i<at.count;i++){
        const x=Math.abs(at.getX(i)+part.position.x),z=at.getZ(i)+part.position.z;
        const floor=deck(z).at(x,false)+.012;
        if(at.getY(i)+part.position.y<floor){at.setY(i,floor-part.position.y);cut=true;}
      }
      if(cut)at.needsUpdate=true;
    }
    const light=bulb(parent,p.light,[1.881*side,2.49,5.142],[.029,.027,.052],10);
    light.userData.live=true;
    animate.push(s=>{light.visible=s.lamps && (s.time%1.25)<.095;});
    return;
  }
  const top=ribs[ribs.length-1];
  // The dark cap stops just inside the blunt front of the light fairing.
  // Carried on, it came out again through the fairing's slow taper.
  rod(parent,p.black,[top[3]*side,max-.009,top[1]],[top[3]*side,max-.009,top[2]-.28],.044,.042);
  rod(parent,p.plain,[top[3]*side,max-.01,top[2]-.319],[top[3]*side,max-.01,top[2]+.277],.054,.022);
  const strobe=bulb(parent,p.light,[top[3]*side,max,top[2]+.28],[.034,.03,.049],10);
  strobe.userData.live=true;
  animate.push(s=>{strobe.visible=s.lamps && (s.time%1.25)<.095;});
}

function exposedStructure(parts:T.Group[],p:Paints,id:AircraftId,eye:V){
  const body=hull[id],plan=plans[id],wide=id==="MiG-29A";
  const make=(idx:number)=>{
    const part=group(parts[idx],"airframe frames");
    part.userData.internals=true;
    return part;
  };
  const nose=make(Part.Nose),center=make(Part.Center),tail=make(Part.Tail);
  // Rings and ribs stop at a case that is built into them.
  const hoopFrame=(g:T.Group,loop:V[],r:number)=>{
    for(const run of openRuns(id,loop,r))line(g,p.steel,run,r,6,1);
  };
  const web=(g:T.Group,m:T.Material,a:V,b:V,r0:number,r1:number)=>{
    const along=(q:V)=>Math.hypot(q[0]-a[0],q[1]-a[1],q[2]-a[2])/Math.hypot(b[0]-a[0],b[1]-a[1],b[2]-a[2]);
    for(const [u,v] of openRuns(id,[a,b],Math.max(r0,r1)))rod(g,m,u,v,lerp(r0,r1,along(u)),lerp(r0,r1,along(v)),6);
  };
  const members=body.filter((r,i)=>i>2 && i<body.length-1 && (!wide||r[0]<3.42));
  for(let j=0;j<members.length-1;j++){
    const r=members[j],next=members[j+1];
    const g=r[0]<body[wide?7:id==="F-20"?8:7][0]?nose:r[0]>body[wide||id==="F-20"?19:16][0]?tail:center;
    const half=r[1]*.9,h=(r[3]-r[2])*.43,y=(r[3]+r[2])*.5;
    if(wide&&r[0]>-5.98&&r[0]<1.45) {
      const frame=Array.from({length:37},(_,j):V=>{
        const a=j*Math.PI/18,py=y+Math.cos(a)*h;
        const x=Math.sin(a)*half;
        return [tunnel(x,py,r[0])*.923,py,r[0]];
      });
      const open=frameAround(frame,eye);
      if(open.length)hoopFrame(g,open,.012);
    }else{
      const row:Station=[r[0],half,y-h,y+h];
      const open=frameAround(Array.from({length:21},(_,j)=>sectionPoint(row,(j/10-1)*Math.PI)),eye);
      if(open.length)hoopFrame(g,open,.014);
    }
    for(const side of [-1,1])for(const lower of [-1,1]){
      const spar=(row:Station):V=>{
        const x=row[1]*.657*side;
        const y=(row[2]+row[3])*.5+(row[3]-row[2])*.2395*lower;
        return [wide?tunnel(x,y,row[0])*.925:x,y,row[0]];
      };
      rod(g,lower>0?p.frame:p.darkMetal,spar(r),spar(next),.018,.018,6);
    }
  }
  for(const s of [-1,1]){
    const roots=make(Part.RootL+(s+1)/2),tips=make(Part.WingL+(s+1)/2);
    for(let j=0;j<plan.ribs.length-1;j++){
      const g=j<plan.division?roots:tips,a=plan.ribs[j],b=plan.ribs[j+1];
      const at=(f:number,q:number):V=>[s*lerp(a[0],b[0],f),lerp(a[3],b[3],f),
        lerp(lerp(a[1],a[2],q),lerp(b[1],b[2],q),f)];
      // A constant 22 mm flange used to emerge through the thin
      // outboard sections. Follow both terminal ribs.
      const radius=(f:number,nominal:number,scale:number)=>
        Math.min(nominal,scale*lerp(a[4],b[4],f));
      // Nothing of the frame crosses the closing wall ahead of the flap, or
      // the rib that closes the tip.
      const edge=Math.min(1,(plan.ribs.at(-1)![0]-.04-a[0])/(b[0]-a[0]));
      if(edge<=0)break;
      for(const q of [.185,.419,.686]){
        const scale=q>.55?.164:.234;
        const spar=(f:number)=>at(f,Math.min(q,boxEnd(a.map((v,k)=>lerp(v,b[k],f)) as Rib,plan.hinge,radius(0,.022,scale)+.003)));
        rod(g,p.steel,spar(0),spar(edge),radius(0,.022,scale),radius(edge,.017,scale),8);
      }
      for(const f of [0,.333,.667])
        web(g,p.frame,at(f,.146),at(f,boxEnd(a.map((v,k)=>lerp(v,b[k],f)) as Rib,plan.hinge,radius(f,.014,.143)+.003)),radius(f,.014,.194),radius(f,.014,.143));
      if(wide){
        // Carry the spar webs into the root. The outboard flanges taper
        // with the thinning wing section, clear of the tip light.
        for(const q of [.185,.419,.686]){
          const ends=(j:number,sign:number):V=>{
            const f=b===plan.ribs.at(-1)&&j?.44:j;
            const v=at(f,q);
            v[1]+=sign*lerp(a[4],b[4],f)*(q>.55?.128:.216);
            return v;
          };
          const flange=Math.min(q>.55?.008:.011,b[4]*.082);
          for(const side of [-1,1])rod(g,p.frame,ends(0,side),ends(1,side),flange,flange*.91,6);
          quad(g,p.steel,[ends(0,1),ends(1,1),ends(1,-1),ends(0,-1)]);
        }
        for(let k=0;k<3;k++){
          const f=k/3;
          const point=(d:number,q:number):V=>{
            const v=at(f,q);v[1]+=d*lerp(a[4],b[4],f);return v;
          };
          for(const q of [.216,.503]){
            const L=point(0,q),R=point(0,q+.118);
            const centre:V=[L[0],L[1],(L[2]+R[2])*.5];
            const radius=Math.min(.017,.115*lerp(a[4],b[4],f));
            const open=openRuns(id,[L,R],radius+.003);
            if(open.length!==1||open[0][0][2]!==L[2]||open[0][1][2]!==R[2])continue;
            const hub=ring(g,p.steel,centre,radius,.003,12);
            hub.rotation.y=Math.PI/2;
            web(g,p.frame,point(.21,q),point(-.21,q+.118),.005,.005);
          }
        }
      }
    }
  }
  for(let i=0;i<(id==="F-20"?1:2);i++){
    const g=make(Part.MotorL+i);
    if(wide){
      // Rotate about the exhaust, not the group origin. The same axis
      // sets the line of thrust, including its moment about the CG.
      const pivot=new T.Vector3(0,exhaust.y,exhaust.z);
      g.rotation.x=exhaust.pitch;
      g.position.copy(pivot).sub(pivot.clone().applyEuler(g.rotation));
    }
    const x=(i*2-1)*(wide?exhaust.x:id==="F-20"?0:.343),y=wide?exhaust.y:id==="F-20"?.087:-.03;
    const r=wide?.402:id==="F-20"?.392:.259,end=wide?exhaust.z-1.108:5.096;
    const station=(z:number):V=>[x,y,end+z];
    const rings=[-3.8,-3.59,-3.38,-3.08,-2.78,-2.47,-2.24,-2.,-1.72,-1.51,-1.24,-1.06,-.782,-.514,-.284,0.];
    const widths=[.96,1.,.975,.924,.867,.792,.823,.901,.972,.894,.872,.894,.88,.925,.974,.947];
    const modules=["fan case","compressor","combustor","turbine","afterburner"].map(name=>group(g,name));
    for(let j=0;j<rings.length-1;j++){
      const section=modules[j<2?0:j<6?1:j<9?2:j<11?3:4];
      const z=rings[j],w=r*widths[j];
      rod(section,j>=11?p.darkMetal:j>=6?p.heat:j>=2?p.steel:p.frame,station(z),station(rings[j+1]),w,r*widths[j+1],28,wide&&j>=11);
      hoop(section,p.chrome,[end+z,w,y-w,y+w,x],.011,-Math.PI,Math.PI,22);
    }
    if(wide){
      // Annular joints behind the inlet and ahead of the visible mixer.
      // Keep the rear casing open instead of covering the flameholders
      // with the flat end of the last cylinder.
      for(const z of [-3.94,-3.89,-3.83]){
        rod(modules[0],p.darkMetal,station(z),station(z+.061),r*.92,r*.967,40,true);
        hoop(modules[0],p.frame,[end+z,r*.966,y-r*.966,y+r*.966,x],.006);
      }
      rod(modules[4],p.heat,station(-.003),station(.061),r*.947,r*.982,40,true);
      for(let j=0;j<12;j++){
        const a=j*Math.PI/6;
        const at=(z:number,k:number):V=>[x+Math.cos(a)*r*k,y+Math.sin(a)*r*k,end+z];
        line(modules[3],p.heat,[at(-1.53,.917),at(-1.498,.974),at(-1.206,.978),
             at(-1.15,.936),at(-.751,.922)],.009,6,4);
        for(const z of [-1.472,-1.202])rod(modules[3],p.steel,at(z,.899),at(z,.996),.015,.011,8);
      }
    }
    const core=group(g,"drive shaft");
    rod(core,p.chrome,station(-3.895),station(-.923),.073,.074,20);
    for(let j=0;j<14;++j){
      const a=j*Math.PI/7;
      const around=(z:number,d:number):V=>[x+Math.cos(a)*r*d,y+Math.sin(a)*r*d,end+z];
      rod(modules[0],p.steel,around(-3.827,.21),around(-3.816,.928),.026,.012,6);
      rod(modules[2],p.darkMetal,around(-2.227,.842),around(-1.773,1.01),r*.076,r*.067,7);
      if(j%2===0)line(modules[1],p.strut,[around(-3.27,.951),around(-3.13,1.02),around(-2.45,.922),around(-2.19,.87)],.009,6,4);
    }
    box(modules[1],p.darkMetal,[x,y-r*.869,end-2.894],[r*1.26,r*.404,.415],.027);
    for(const side of [-1,1])rod(g,p.strut,[x+r*.86*side,y+.5*r,end-3.534],[x+r*.84*side,y+.5*r,end-1.171],.016);
  }
}

// The same installation coordinates are compiled into the simulation.
// Dimensions and individual equipment housings are approximations.
export function equipment(parts:T.Group[],p:Paints<any>,id:AircraftId|"F-15C"|"J-12"|"F-5A"|"B737-800") {
  const fit=installations[id as keyof typeof installations];
  if(!fit)return;
  for(const row of fit) {
    const [key,carrier,position,size]=row as [string,number,V,V];
    const [w,h,d]=size;
    if(key.startsWith("tank"))continue;
    const unit=group(parts[carrier],key,position);
    unit.userData.internals=true;
    if(key==="radar"){
      // The trunnions belong to the rotating yoke and sit behind the
      // aperture. A fixed through-shaft would sweep across the array.
      const r=Math.min(w,h)*.88;
      const bearingFrame=group(unit,"antenna pedestal",[0,0,-d*.24]);
      const plate=group(bearingFrame,"antenna");
      const face=-r*.24;
      const bearing=r*.078;
      rod(plate,p.darkMetal,[0,0,face],[0,0,face+r*.108],r,r*.96,48);
      rod(plate,p.heat,[0,0,face-r*.029],[0,0,face],r*.962,r*.962,48);
      ring(plate,p.frame,[0,0,face],r*.975,r*.021,56);
      for(let j=-10;j<=10;j++){
        const y=r*j/11,x=Math.sqrt(r*r*.909-y*y);
        rod(plate,p.steel,[-x,y,face-.03*r],[x,y,face-.03*r],r*.009,r*.009,6);
      }
      for(const side of [-1,1]){
        const x=side*r*.49;
        rod(plate,p.steel,[x,0,face+.07*r],[x,0,0],bearing*.65,bearing,14);
        rod(plate,p.chrome,[side*r*.37,0,0],[side*r*.635,0,0],bearing,bearing,16);
        rod(plate,p.frame,[side*r*.60,0,0],[side*r*.07,0,r*.065],bearing,bearing*1.43,14);
        rod(bearingFrame,p.frame,[0,side*r*.624,0],[0,side*r*.49,d*.75],r*.076,r*.11,12);
        bulb(bearingFrame,p.steel,[0,side*r*.624,0],[r*.108,r*.078,r*.108],16);
      }
      rod(plate,p.darkMetal,[0,-.621*r,0],[0,.621*r,0],r*.089,r*.089,18);
      box(unit,p.seat,[0,0,.701*d],[1.21*w,1.37*h,.508*d],.032);
    }else if(key==="irst"){
      const optic=group(unit,"tracking head");
      bulb(optic,p.frame,[0,0,0],[w,h,d*.74]);
      rod(optic,p.black,[0,0,-.047],[0,0,-.172],w*.68,w*.52,24);
      disc(optic,p.chrome,[0,0,-.173],w*.419).rotation.y=Math.PI;
      rod(unit,p.steel,[-w,0,0],[w,0,0],.021);
    }else if(key.startsWith("hydraulic")){
      // The F-5A casing tapers below the rear constant-chord hinge.
      rod(unit,p.steel,[0,0,-d],[0,0,d*.66],h*.86,h*(id==="F-5A"?.565:.86));
      for(const side of [-1,1]){
        const x=w*.53*side;
        line(unit,side<0?p.heat:p.chrome,[[x,0,-d],[x,0,d*.83],[0,0,d],[0,0,d*.56]],.011,7,4);
        for(const z of [-.65,0,.66])rod(unit,p.frame,[-w*.7,0,d*z],[w*.7,0,d*z],.014);
      }
    }else if(key.startsWith("generator")){
      rod(unit,p.frame,[0,0,-d],[0,0,d],h*.8,h*.8,22);
      for(let j=-2;j<=2;++j)ring(unit,p.chrome,[0,0,d*j*.39],h*.807,.009,18);
      rod(unit,p.steel,[0,0,d],[0,0,d+.085],.039);
    }else{
      box(unit,key==="battery"?p.darkMetal:p.seat,[0,0,0],[2*w,2*h,2*d],.016);
      for(const side of [-1,1]){
        const x=w*.57*side;
        rod(unit,side<0?p.black:p.red,[x,h*.87,-d*.6],[x,h+.029,-d*.6],.027);
        line(unit,side<0?p.black:p.red,[[x,h+.022,-d*.6],[x,h+.044,d*.67],[x*.41,h*.8,d*1.18]],.009);
      }
    }
  }
}

export class Jet {
  readonly root=new T.Group();
  readonly parts:T.Group[];
  readonly eye:V;
  readonly paints:Paints;
  readonly animate:Animate[]=[];
  constructor(readonly id:AircraftId,style:Livery="strait"){
    const mig=id==="MiG-29A";
    const p=this.paints=new Paints(id,style);
    this.root.name=id;
    const spec=fleet[id];
    this.eye=[spec.eye_m[1],spec.eye_m[2],spec.eye_m[0]];
    const parts=this.parts=groupNames.map(k=>group(this.root,k));
    const anim=this.animate;
    fuselage(parts,p,mig,this.eye,anim);
    const bodyLoft=smoothLoft(hull[id]);
    const planRibs=plans[id].ribs as Rib[];
    const f20Duct=(side:number):Station[]=>smoothLoft([
      [-2.411,.226,-.541,.173,.828*side,.429],[-2.31,.247,-.561,.192,.835*side,.487],
      [-2.079,.274,-.572,.209,.839*side,.571],[-1.516,.299,-.571,.253,.821*side,.687],
      [-.87,.325,-.52,.274,.776*side,.789],[.07,.336,-.48,.304,.706*side,.88],
      [.861,.302,-.443,.345,.648*side,.94],[1.798,.297,-.418,.344,.569*side],
    ],3);
    const f20Fillet:Rib[]=[
      [.755,-.765,2.019,-.351,.074],[1.041,-.892,2.011,-.332,.087],[1.143,-1.988,2.001,-.316,.081],
      [1.327,-1.954,1.97,-.282,.083],[1.51,-.589,1.905,-.242,.072],[1.652,-.37,1.898,-.226,.067],
    ];
    const f5eDuct=[-1,1].map(s=>smoothLoft(tigerDuct(s),3));
    const f20DL=id==="F-20"?f20Duct(-1):[],f20DR=id==="F-20"?f20Duct(1):[];
    const skinY=(wx:number,wz:number):number=>{
      const ys:number[]=[];
      const fy=stationBottomY(bodyLoft,wx,wz);if(fy!==null)ys.push(fy);
      if(id==="F-20"){
        const dy=stationBottomY(wx<0?f20DL:f20DR,wx,wz);if(dy!==null)ys.push(dy);
        const fiy=wingBottomY(f20Fillet,Math.abs(wx),wz);if(fiy!==null)ys.push(fiy);
      }
      if(id==="F-5E"){
        const dy=stationBottomY(f5eDuct[wx<0?0:1],wx,wz);if(dy!==null)ys.push(dy);
      }
      const wy=wingBottomY(planRibs,Math.abs(wx),wz);if(wy!==null)ys.push(wy);
      // The forward corner of the outer door reaches the swept edge.
      // Sample the wing root there, well clear of the centre barrel.
      if(!ys.length&&id==="F-20"&&Math.abs(wx)>1.8&&wz>0.&&wz<.32)
        return wingBottomY(planRibs,Math.abs(wx),.282)??-.236;
      const underside=ys.length?Math.min(...ys):station(bodyLoft,wz)[2];
      if(mig&&Math.abs(wx)>1.201)return gearSkin(Math.abs(wx),wz,wy);
      return underside;
    };
    const [h,nose,main,track] = spec.contact_m;
    anim.push(landingGear(parts[Part.NoseGear],p,mig,0,[0,0,nose],h,skinY));
    // Gaskets return inside the fixed skin, leaving the full moving
    // leaf clearance at the inclined ducts and the rear of the nose bay.
    const reveal=(owner:T.Group,x0:number,z0:number,x1:number,z1:number,rise:number)=>{
      const trim=group(owner,"bay sill return");
      const lengthwise=Math.abs(z1-z0)>Math.abs(x1-x0);
      const point=(i:number,j:number):V=>{
        const u=lengthwise?j:i/34,v=lengthwise?i/34:j;
        const x=lerp(x0,x1,u),z=lerp(z0,z1,v);
        return [x,skinY(x,z)+rise,z];
      };
      for(let i=0;i<34;i++){
        const q:[V,V,V,V]=[point(i,0),point(i+1,0),point(i+1,1),point(i,1)];
        if(lengthwise===(x1>x0))q.reverse();
        quad(trim,p.strut,q);
      }
    };
    if(mig){
      const [lo,hi]=noseOpening(true);
      reveal(parts[Part.Center],lo[0]-.008,lo[2]-.013,hi[0]+.008,lo[2]+.021,.024);
      for(const x of [lo[0],hi[0]])
        reveal(parts[Part.Center],x-Math.sign(x)*.019,lo[2],x+Math.sign(x)*.009,hi[2],.024);
      for(const [i,side] of [-1,1].entries()){
        const parent=parts[Part.MotorL+i];
        reveal(parent,side*1.369,-1.263,side*1.69,-1.215,.027);
        reveal(parent,side*1.367,.127,side*1.432,.984,.032);
        // The line behind the forward leaf, outboard of the strut's lane.
        reveal(parts[Part.RootL+i],side*1.93,.106,side*2.38,.146,.022);
      }
    }
    for(const [i,side] of [-1,1].entries()){
      engines(parts,p,mig,side,i,anim);
      liftingSurfaces(parts,p,mig,side,i,anim);
      if(mig || i===0) verticalTail(parts[Part.FinL+i],p,mig,side,anim);
      anim.push(landingGear(parts[Part.GearL+i],p,mig,i+1,[side*track,0,main],h,skinY));
      const panel=plans[id].ribs;
      for(let slot=0;slot<3;slot++) {
        const pos=fleet[id].stations[2*slot+i] as V;
        const x=Math.abs(pos[0]);
        const k=panel.findIndex(v=>v[0]>=x);
        let lift=0.;
        if(k>0){
          const a=panel[k-1],b=panel[k],u=(x-a[0])/(b[0]-a[0]);
          lift=lerp(a[3],b[3],u)-lerp(a[4],b[4],u)*.31-pos[1];
        }
        const surface=x<panel[plans[id].division][0]?Part.RootL:Part.WingL;
        anim.push(stores(parts[surface+i],p,side,slot,pos,!mig&&slot===1,lift));
      }
      if(!mig) {
        const bx=side*.52,bz=-1.244,by=skinY(bx,bz);
        const airbrake=group(parts[Part.Center],"airbrake",[bx,by,bz]);
        contourPanel(airbrake,p.belly,p.frame,[bx,by,bz],side*.34,side*.70,bz,bz+.84,skinY,.022,6,6);
        anim.push(s=>{airbrake.rotation.x=s.speedBrake*.91;});
      }
    }
    if(mig)petalBrakes(parts[Part.Tail],p,anim,(x,z,top)=>sectionY(loftSection(bodyLoft,48,z,1),Math.abs(x),top));
    exposedStructure(parts,p,id,this.eye);
    equipment(parts,p,id);
    batch(this.root);
    this.pose(parked());
  }
  pose(s:JetPose){for(const update of this.animate) update(s);}
}
