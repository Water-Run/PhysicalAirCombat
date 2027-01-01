// SPDX-License-Identifier: GPL-3.0-or-later
// Exterior pilot, pressure equipment and cockpit furniture, in metres
// relative to the same eye used by the flight deck. The three fits describe
// the visible envelope. Harness and seat fittings are visual approximations.
import * as T from "three";
import {box,bulb,color,group,lerp,line,mesh,quad,rod,surface,tau,vec,
        type Paint,type V} from "./geometry";
import {openWell} from "./bays";

export type SeatType = "J-8I"|"F-CK-1A"|"J-10A"|"Lightning-F6"|"Mirage-2000-5"|"Su-15TM";
// Approximate fabric and helmet colours for the airframes with an
// independently modelled seat. No external artwork or material maps.
const suits={
  "MiG-29A":["#d6d6c9","#444e48","#7e8171","#3c4532"],
  "F-20":["#aeb5b3","#54604b","#828a73","#424c39"],
  "F-5A":["#e4e1d8","#525c3e","#6d7555","#363f30"],
  "F-5E":["#d5d4cf","#575e46","#6e7553","#374332"],
  "J-7G":["#d8dcd2","#47534c","#778178","#384841"],
  "J-12":["#e5dfcd","#525c3c","#777550","#414834"]
} as const;
type Kit=keyof typeof suits;
const charcoal=color("#232930",.68,.102),rubber=color("#151a1e",.89,.023),
  steel=color("#8c989f",.38,.76),pale=color("#d4d8d5",.46,.32),
  enamel=color("#576463",.445,.232),alloy=color("#435158",.355,.74),
  web=color("#a89e79",.834,.018),leather=color("#373e31",.81,.02),
  warning=color("#e2ae37",.652,.071),oxide=color("#b23824",.438,.183);
const lens=color("#182934",.108,.53);
// Retain the optically smooth highlight rather than using the general dark rubber batch.
lens.name="visor";lens.userData.dynamic=true;
type Slice=[number,number,number,number,number?];

// Knees clear the instrument block of the Mirage and the battery bay of the J-12.
const kneeAt=(id:SeatType|Kit,s:number,floor:number):V=>
  [s*(id==="J-12"?.104:.124),floor+.148,id==="Mirage-2000-5"?-.402:-.433];

// Horizontal rings, over a vertical centreline. Vary both radii with
// height and shift the centres fore/aft. Keep continuous normals at the back.
function form(parent:T.Group,mat:Paint,rows:Slice[],count=22){
  const xyz:number[]=[],uv:number[]=[],faces:number[]=[];
  for(let i=0;i<rows.length;i++){
    const [y,rx,rz,z,exp=1]=rows[i];
    const signed=(a:number)=>Math.sign(a)*Math.pow(Math.abs(a),exp);
    for(let j=0;j<count;j++){
      const a=tau*j/count;
      xyz.push(rx*signed(Math.sin(a)),y,z-rz*signed(Math.cos(a)));
      uv.push(j/count,i/(rows.length-1));
      if(!i)continue;
      const b=i*count+j,c=i*count+(j+1)%count;
      faces.push(b-count,b,c,c,c-count,b-count);
    }
  }
  for(const [n,first] of [[0,true],[(rows.length-1)*count,false]] as const)
    for(let j=1;j<count-1;j++)faces.push(...(first?[n,n+j,n+j+1]:[n,n+j+1,n+j]));
  return mesh(parent,surface(xyz,uv,faces),mat);
}

function sleeve(parent:T.Group,mat:Paint,from:V,to:V,r0:number,r1:number){
  const segment=vec(to).sub(vec(from)),length=segment.length();
  const rows:Slice[]=[[0,r0*.78,r0*.78,0],[.16*length,r0,r0*.98,0],[.46*length,r0*.93,r0*.955,.003],
    [.69*length,r1*1.12,r1*1.13,0],[.79*length,r1*1.23,r1*1.19,-.003],[.86*length,r1,r1,0],
    [.91*length,r1*1.11,r1*1.15,0],[length,r1*.92,r1*.94,0]];
  const shape=form(parent,mat,rows,14);
  shape.position.set(...from);
  shape.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),segment.normalize());
}

function tape(parent:T.Group,mat:Paint,path:V[],width:number){
  const arc=new T.CatmullRomCurve3(path.map(vec),false);
  const left:V[]=[],right:V[]=[];
  for(let i=0;i<=16;i++){
    const p=arc.getPoint(i/16);
    left.push([p.x-width*.5,p.y,p.z]);
    right.push([p.x+width*.5,p.y,p.z]);
    if(i)quad(parent,mat,[left[i-1],right[i-1],right[i],left[i]]);
  }
  for(const edge of [left,right])line(parent,leather,edge,.00145,5,1);
}

function oxygen(parent:T.Group,shell:Paint,side:number){
  // Moulded mask. The two side straps return to the visor pivots.
  form(parent,shell,[[-.122,.024,.02,-.143],[-.098,.053,.041,-.141,.78],
    [-.072,.061,.042,-.139,.825],[-.054,.05,.032,-.14],
    [-.032,.023,.017,-.149],[-.02,.008,.011,-.147]],16);
  for(const s of [-1,1]){
    line(parent,rubber,[[s*.043,-.066,-.164],[s*.078,-.056,-.114],[s*.11,-.057,-.051]],.006,7,3);
    line(parent,leather,[[s*.046,-.103,-.139],[s*.084,-.098,-.092],[s*.113,-.074,-.044]],.006,7,3);
    box(parent,alloy,[s*.086,-.077,-.096],[.011,.026,.023],.003).rotation.y=s*.662;
  }
  rod(parent,charcoal,[0,-.088,-.159],[0,-.112,-.193],.029,.022,22);
  const curve=new T.CatmullRomCurve3([[0,-.112,-.193],[.032*side,-.159,-.225],
    [.124*side,-.217,-.224],[.176*side,-.294,-.172],[.155*side,-.391,-.13]].map(a=>vec(a as V)));
  mesh(parent,new T.TubeGeometry(curve,44,.0154,10),rubber);
  const up=new T.Vector3(0,1,0);
  for(let i=0;i<=29;i++){
    const a=i/29,tip=i<2||i>27;
    const c=new T.CylinderGeometry(tip?.019:.0173,tip?.019:.0173,tip?.0105:.0044,11,1,true);
    const ridge=mesh(parent,c,tip?steel:shell);
    ridge.position.copy(curve.getPointAt(a));
    ridge.quaternion.setFromUnitVectors(up,curve.getTangentAt(a));
  }
}

function helmet(member:T.Group,id:SeatType|Kit){
  const idf=id==="F-CK-1A",early=id==="J-8I"||id==="J-12";
  const fit=suits[id as Kit];
  const shell=color(fit?fit[0]:id==="Mirage-2000-5"?"#6e7883":id==="Lightning-F6"?"#d0d3c6":idf?"#abb5b6":early?"#eae4cc":"#c4ced1",.39,.18);
  const trim=color(early?"#515c48":"#4c574e",.82,.018);
  form(member,shell,[[-.128,.078,.089,.028,.827],[-.111,.106,.108,.019,.829],
    [-.071,.122,.129,.015,.907],[-.012,.126,.139,.012],
    [.028,.12,.13,.012],[.061,.107,.12,.015],[.091,.086,.097,.017],
    [.108,.064,.076,.02],[.12,.034,.041,.023],[.124,.003,.004,.024]],32);
  const xyz:number[]=[],uv:number[]=[],tri:number[]=[],seal:V[][]=[[],[]];
  const count=30;
  for(let j=0;j<=9;j++){
    const v=j/9;
    for(let i=0;i<=count;i++){
      const half=fit?(early?1.856:id==="MiG-29A"||id==="J-7G"?2.08:2.176):early?1.204:idf?1.312:1.39;
      const a=(i/count-.5)*half,edge=Math.pow(Math.abs(a)/half*(fit?2:1),3);
      const y=lerp((early?.043:idf?.054:.059)-.036*edge,-.056+.031*edge+.014*Math.exp(-a*a*16),v);
      const r=1-.091*(2*v-1)**2;
      const p:V=[.137*Math.sin(a)*r,y,-.164*Math.cos(a)*r-.006];
      xyz.push(...p);uv.push(i/count,v);
      if(j===0||j===9)seal[j===0?0:1].push(p);
      const n=j*(count+1)+i;
      if(i&&j)tri.push(n-count-2,n-count-1,n,n-count-2,n,n-1);
    }
  }
  mesh(member,surface(xyz,uv,tri),lens);
  for(const edge of seal)line(member,rubber,edge,.004,7,1);
  if(fit){
    // Form a swept brow behind the visor, returning into the shell at
    // both temples. A flat cap across the face leaves a gap at the sides.
    const brim=(v:V,step:number):V=>[v[0]*(1.-.064*step),v[1]+[.002,.013,.018][step],
      v[2]+[.002,.021,.069][step]];
    for(let k=1;k<seal[0].length;k++)for(let i=0;i<2;i++){
      const a=seal[0][k-1],b=seal[0][k];
      quad(member,i?trim:charcoal,[brim(a,i),brim(a,i+1),brim(b,i+1),brim(b,i)]);
    }
  }
  for(const s of [-1,1]){
    const axis=(x:number,y=-.021,z=-.029):V=>[s*x,y,z];
    bulb(member,shell,axis(.107,-.045,.012),[.024,.059,.063],17);
    line(member,charcoal,[axis(.133,.019,-.045),axis(.135,-.034,-.041),axis(.119,-.078,-.025)],.006,8,2);
    rod(member,charcoal,axis(.107),axis(.14),.021,.019,18);
    rod(member,steel,axis(.139),axis(.143),.012,.012,12);
    rod(member,rubber,axis(.143),axis(.145),.005,.005,10);
    line(member,trim,[axis(.104,-.083,-.067),axis(.108,-.106,.014),axis(.061,-.119,.108)],.009,8,2);
    const clip=box(member,early?oxide:alloy,axis(.126,-.044,.029),[.007,.018,.025],.002);
    clip.rotation.x=.215;
    if(fit){
      const lo=seal[1][s>0?count:0],hi=seal[0][s>0?count:0];
      line(member,charcoal,[hi,axis(.129,.023,-.06),axis(.137,.004,-.041),axis(.139,-.02,-.021)],.007,8,2);
      line(member,rubber,[lo,hi],.004,6,1);
      line(member,alloy,[axis(.119,-.070,-.016),axis(.109,-.082,-.055),axis(.087,-.07,-.091)],.004,7,2);
      rod(member,steel,axis(.105,-.059,.059),axis(.125,-.059,.059),.011,.008,12);
      line(member,trim,[axis(.076,-.100,-.063),axis(.079,-.123,.004),axis(.06,-.122,.074)],.008,7,3);
      const strap=Array.from({length:15},(_,i):V=>{
        const a=1.019+i*(Math.PI-1.019)/14;
        return axis(.1207*Math.sin(a),.028,.012-.1307*Math.cos(a));
      });
      line(member,id==="MiG-29A"||id==="J-7G"?shell:trim,strap,.0028,8,1);
      for(const p of [strap[1],strap[6]]){
        rod(member,steel,[p[0]-s*.004,p[1],p[2]],[p[0]+s*.005,p[1],p[2]],.004,.003,10);
      }
      box(member,charcoal,axis(.107,-.055,-.055),[.016,.019,.025],.004).rotation.y=s*.41;
    }
    for(let j=0;j<3;j++)bulb(member,alloy,axis(.11-.005*j,.03+.012*j,.052),[.003,.003,.004],7);
  }
  oxygen(member,trim,idf?-1:1);
}

function headBox(seat:T.Group,id:SeatType){
  const idf=id==="F-CK-1A",early=id==="J-8I";
  const pad=color(idf?"#474935":early?"#374033":"#655f3c",.845,.022);
  const width=early?.262:idf?.288:.305;
  const h=id==="Mirage-2000-5"?.101:early?.104:idf?.11:.146;
  const rear=idf?.312:.347;
  box(seat,charcoal,[0,h-.128,rear-.074],[width,.247,.143],.024);
  box(seat,pad,[0,h-.125,.173],[width*.827,.204,.054],.023);
  for(const side of [-1,1]){
    const x=side*(width*.5+.002);
    box(seat,alloy,[x,h-.122,rear-.052],[.008,.179,.082],.004);
    for(const y of [h-.05,h-.187])rod(seat,steel,[x,y,rear-.042],[x+side*.006,y,rear-.042],.006,.006,8);
    for(const z of [rear-.08,rear-.029])line(seat,leather,[[x,h-.219,z],[x,h-.012,z],[x*.91,h,z],[0,h,z]],.007,6,2);
    for(let j=0;j<4;j++)box(seat,steel,[x+side*.005,h-.14+.013*j,rear-.046],[.004,.004,.04]);
    // The two families use different headrests. Keep the upper envelope
    // clear of both the glazing and the rolling edge of the canopy.
    if(!idf){
      const loop=new T.CatmullRomCurve3([[side*.056,h-.038,.191],[side*.069,h+.006,.202],
        [side*.091,h+.01,.23],[side*.104,h-.04,.259]].map(p=>vec(p as V)));
      const samples=loop.getPoints(12);
      for(let i=0;i<12;i++)rod(seat,i%2?rubber:warning,samples[i].toArray(),samples[i+1].toArray(),.006,.006,8);
    }
    const label=box(seat,warning,[x+side*.005,h-.076,rear-.053],[.005,.023,.043],.001);
    label.rotation.x=.077;
    box(seat,rubber,[x+side*.008,h-.076,rear-.054],[.002,.006,.032]);
    box(seat,pale,[side*.083,h-.066,rear-.002],[.046,.033,.007]);
    for(let i=0;i<3;i++)box(seat,charcoal,[side*.083,h-.075+i*.008,rear+.002],[.036,.003,.002]);
  }
}

// The elbows stay inside the consoles and the right hand comes to the
// centre stick. The Ching-kuo has its stick on the starboard console.
const hand=(side:number,idf:boolean):V=>[side<0?-.199:idf?.185:.022,-.401,-.289];
function figure(pilot:T.Group,id:SeatType|Kit,floor:number,canvas:Paint,nylon:Paint,dark:Paint){
  const idf=id==="F-CK-1A",tight=id==="J-12";
  form(pilot,canvas,[[floor+.049,.146,.12,-.073],[floor+.151,.177,.154,-.078,.86],
    [-.362,.178,.148,-.069,.79],[-.232,.198,.142,-.048,.75],[-.18,.185,.117,-.039,.867],
    [-.138,.123,.087,-.018],[-.119,.096,.078,-.018]],24);
  bulb(pilot,rubber,[0,-.133,0],[.096,.099,.092],16);
  helmet(id in suits?group(pilot,"flight helmet"):pilot,id);
  for(const s of [-1,1]){
    const shoulder:V=[s*(tight?.16:.169),-.217,-.044],elbow:V=[s*.171,-.389,-.046],wrist=hand(s,idf);
    bulb(pilot,canvas,shoulder,[.068,.073,.095],17);
    sleeve(pilot,canvas,shoulder,elbow,.066,.053);
    bulb(pilot,canvas,elbow,[.056,.056,.06],13);
    sleeve(pilot,canvas,elbow,wrist,.053,.037);
    const glove=group(pilot,"pilot hand",wrist);
    bulb(glove,charcoal,[0,0,0],[.042,.038,.051],13);
    for(let k=0;k<4;k++)rod(glove,rubber,[-.023+k*.014,.004,-.019],
      [-.022+k*.014,-.016,-.043],.008,.006,7);
    const thigh:V=[s*(tight?.096:.107),floor+.117,-.091],knee=kneeAt(id,s,floor);
    sleeve(pilot,canvas,thigh,knee,tight?.071:.077,tight?.059:.066);
    bulb(pilot,dark,knee,[.065,.072,.068],14);
    // Collar, yoke, two webbing layers and the metal adjustment slides.
    const belts=group(pilot,"harness");
    line(belts,nylon,[[s*.076,-.169,.056],[s*.124,-.14,.006],[s*.155,-.204,-.1],[s*.154,-.28,-.15]],.027,10,3);
    tape(belts,web,[[s*.091,-.17,.136],[s*.114,-.129,.023],[s*.126,-.154,-.096],
      [s*.112,-.207,-.184],[s*.092,-.334,-.208],[s*.038,-.452,-.208]],.039);
    for(const y of [-.209,-.252]){
      const x=s*(y<-.221?.102:.113),z=y<-.221?-.209:-.194;
      box(pilot,alloy,[x,y,z],[.054,.027,.013],.004);
      box(pilot,web,[x,y,z-.007],[.037,.018,.006]);
      rod(pilot,steel,[x-.021,y+.001,z-.012],[x+.021,y+.001,z-.012],.003,.003,8);
    }
    box(pilot,nylon,[s*.124,-.349,-.187],[.077,.106,.041],.012).rotation.y=-s*.253;
    box(pilot,dark,[s*.124,-.317,-.207],[.077,.023,.013],.005);
    const cuff=s*(tight?.214:.226);
    box(pilot,nylon,[cuff,-.252,-.058],[.027,.065,.093],.01);
    for(let j=0;j<3;j++)box(pilot,j===1?web:dark,[cuff+s*.015,-.238-.011*j,-.05],[.003,.006,.053]);
  }
  rod(pilot,steel,[0,-.45,-.198],[0,-.45,-.223],.033,.033,12);
  rod(pilot,charcoal,[0,-.45,-.224],[0,-.45,-.23],.023,.023,12);
}

// The two upper skins used to run across the pilot's chest. Clip only
// the fixed tub aperture, preserving the lower shell and nose wheel well.
export function seatAperture(skins:T.Mesh[],eye:V){
  const [x,y,z]=eye;
  for(const skin of skins)openWell(skin,[[x-.297,y-.623,z-.565],[x+.297,y+.03,z+.385]]);
}

// A fuselage frame stops at the cockpit sides. Take the closed loop of one
// frame and leave out the part that would cross the seat and the pilot.
export function frameAround(loop:V[],eye:V):V[]{
  const [x,y,z]=eye,points=loop.slice(0,-1),n=points.length;
  const clear=points.map(q=>Math.abs(q[0]-x)>.332||q[1]<y-1.09||q[2]<z-.77||q[2]>z+.47);
  if(clear.every(v=>v))return loop;
  const first=points.findIndex((_,i)=>clear[i]&&!clear[(i+n-1)%n]);
  if(first<0)return [];
  const open:V[]=[];
  for(let i=first;clear[i%n]&&open.length<n;i++)open.push(points[i%n]);
  return open.length>2?open:[];
}

export function seatTub(layout:T.Group,lip:number){
  const pit=group(layout,"seat well");
  const deep=-1.052,h=lip-deep;
  // The boots reach 80 mm beyond the front wall, so the lower half of the
  // well carries on below a shelf to its own toe board.
  const shelf=-.557;
  box(pit,charcoal,[0,deep,-.126],[.64,.042,1.254],.014);
  box(pit,charcoal,[0,(lip+shelf)*.5,-.581],[.624,lip-shelf,.071],.012);
  box(pit,charcoal,[0,shelf,-.664],[.624,.028,.172],.008);
  box(pit,charcoal,[0,(deep+shelf)*.5,-.731],[.624,shelf-deep,.038],.01);
  box(pit,alloy,[0,deep+h*.5,.412],[.624,h,.069],.01);
  for(const s of [-1,1]){
    box(pit,charcoal,[s*.294,deep+h*.5,-.1],[.071,h,.998],.013);
    box(pit,charcoal,[s*.294,(deep+shelf)*.5,-.664],[.071,shelf-deep,.17],.01);
    box(pit,rubber,[s*.288,lip+.003,-.15],[.055,.011,.779],.004);
    for(let i=0;i<8;i++){
      const z=-.407+i*.063;
      rod(pit,alloy,[s*.283,lip+.005,z],[s*.283,lip+.017,z],.012,.012,10);
      rod(pit,i===1?oxide:steel,[s*.283,lip+.013,z],[s*.279,lip+.034,z-.003],.004,.005,8);
    }
    line(pit,charcoal,[[s*.264,lip-.065,-.417],[s*.258,lip-.076,-.383],
       [s*.257,lip-.121,-.298],[s*.259,lip-.164,-.15]],.008,7,3);
  }
}

export function seatedFighter(pilot:T.Group,name:string,drop:number){
  const id=name as Kit;
  if(!(id in suits))throw Error("No flight equipment for "+name);
  const [,cloth,belts,boots]=suits[id];
  const canvas=color(cloth,.863,.022),nylon=color(belts,.753,.041),dark=color(boots,.892,.019);
  // The common pan is measured below the trunnion. Restore the eye
  // datum once and keep the helmet and harness in this local frame.
  const shallow=id==="J-7G"||id==="J-12";
  const floor=shallow?-.724:-.697-drop;
  figure(pilot,id,floor,canvas,nylon,dark);
  for(const side of [-1,1]){
    const knee=kneeAt(id,side,floor),narrow=id==="J-12";
    // In the two cabins above the nose well, the feet reach forward
    // over its roof. Dropping the boots vertically put them in the bay.
    // The J-12 pilot's feet stand on either side of the tyre recess.
    const shin:V=[side*(narrow?.132:.142),shallow?-.648:floor-.167,shallow?-.751:-.507];
    sleeve(pilot,canvas,knee,shin,narrow?.061:.067,narrow?.044:.048);
    box(pilot,leather,[shin[0],shin[1]-.047,shin[2]-.055],[narrow?.084:.106,.109,.197],.024).rotation.x=shallow?.197:0.;
    box(pilot,rubber,[shin[0],shin[1]-.097,shin[2]-.043],[narrow?.088:.111,.02,.201],.008).rotation.x=shallow?.197:0.;
    for(const p of [.048,.086]){
      line(pilot,nylon,[[knee[0]+side*.045,knee[1]-p,knee[2]-.011],
        [knee[0]-side*.001,knee[1]-p,knee[2]-.077],[knee[0]-side*.041,knee[1]-p,knee[2]-.028]],.004,6,2);
    }
    const glove=group(pilot,"pilot hand",hand(side,false));
    bulb(glove,rubber,[-side*.031,.005,-.017],[.017,.019,.033],12);
    rod(glove,leather,[0,-.001,.023],[side*.009,-.001,.052],.043,.045,14);
  }
}

export function flightCrew(pit:T.Group,id:SeatType){
  const idf=id==="F-CK-1A",early=id==="J-8I"||id==="Su-15TM",lean=idf?.301:early?.159:.189;
  if(id!=="Mirage-2000-5" && id!=="Su-15TM")coaming(pit,id);
  const seat=group(pit,"ejection seat"),pilot=group(pit,"crew member");
  const canvas=color(idf?"#354438":early?"#515943":"#43483c",.852,.019);
  const nylon=color(idf?"#687263":early?"#787657":"#6c765e",.734,.054);
  const dark=color(idf?"#34403b":"#454a35",.91,.014);
  const floor=id==="Mirage-2000-5"?-.704:id==="Lightning-F6"?-.678:early?-.602:idf?-.61:-.771;
  box(seat,alloy,[0,floor+.016,-.038],[.453,.086,.435],.024);
  box(seat,dark,[0,floor+.066,-.082],[.424,.079,.398],.033);
  box(seat,charcoal,[0,-.307,.206],[.406,.607,.086],.037).rotation.x=lean;
  box(seat,dark,[0,-.34,.127],[.372,.49,.111],.036).rotation.x=lean;
  headBox(seat,id);
  for(const s of [-1,1]){
    const rail:V=[s*.169,.031,.306],base:V=[s*.204,floor+.027,.117];
    rod(seat,alloy,rail,base,.018,.026,12);
    rod(seat,steel,[rail[0],rail[1]+.032,rail[2]],[rail[0],-.133,rail[2]-.033],.012,.012,10);
    box(seat,enamel,[s*.204,-.316,.166],[.034,.399,.162],.012).rotation.x=lean;
    for(let i=0;i<4;i++){
      const y=-.17-i*.067, z=.166+(y+.316)*Math.tan(lean);
      rod(seat,rubber,[s*.219,y,z],[s*.222,y,z],.021,.021,14);
      rod(seat,steel,[s*.222,y,z],[s*.223,y,z],.015,.015,12);
      rod(seat,charcoal,[s*.223,y,z],[s*.224,y,z],.012,.012,10);
    }
    line(seat,rubber,[base,[s*.192,-.251,.313],[s*.16,-.075,.341],[s*.116,-.051,.29]],.009,6,4);
    for(const k of [-.13,-.192,-.39])box(seat,steel,[s*.202,k,.165],[.029,.028,.122],.006);
  }
  figure(pilot,id,floor,canvas,nylon,dark);
  // Rear instrument shelf and restrained looms, fixed to the airframe.
  const rearEnd=id==="Mirage-2000-5"?.616:id==="Lightning-F6"?.878:early?.875:idf?1.384:1.146;
  const deck=id==="Mirage-2000-5"?-.334:id==="Lightning-F6"?-.327:early?-.304:idf?-.193:-.209;
  box(pit,charcoal,[0,deck-.126,(rearEnd+.318)/2],[.512,.213,rearEnd-.318],.033);
  for(const s of [-1,1]){
    box(pit,alloy,[s*.131,deck-.001,.56],[.183,.102,.314],.014);
    for(let k=0;k<8;k++)box(pit,rubber,[s*.136,deck+.052,.443+.031*k],[.13,.004,.009]);
    for(let k=0;k<3;k++)line(pit,k===2?enamel:rubber,[[s*(.036+.017*k),deck+.015,.331],
      [s*(.111+.024*k),deck+.058,.384],[s*(.235+.008*k),deck+.03,.456],
      [s*(.234+.009*k),deck+.024,.696],[s*.179,deck-.065,rearEnd-.05]],.007,6,5);
  }
  for(const z of [.405,id==="Mirage-2000-5"?.548:.718]){
    rod(pit,alloy,[-.236,deck-.004,z],[.236,deck-.004,z],.015,.016,12);
    for(const s of [-1,1])bulb(pit,steel,[s*.229,deck+.004,z],[.013,.008,.014],9);
  }
}


// Fixed light shield and equipment between sill and glare glass. No baked
// symbology: the separate first-person instruments read the live state.
function coaming(tub:T.Group,id:SeatType){
  const idf=id==="F-CK-1A",old=id==="J-8I"||id==="Lightning-F6";
  const z=idf?-.666:old?-.632:-.691;
  const top=idf?-.124:old?-.174:-.181;
  const width=idf?.302:old?.29:.337;
  const fascia=color(id==="Lightning-F6"?"#292d31":old?"#425755":idf?"#414955":"#3b4346",.583,.245);
  const shroud=color("#1a222b",.844,.067);
  const lip:V[]=[];
  const at=(t:number,f:number):V=>{
    const a=Math.abs(t),curve=.037*t*t+(idf?.073:old?.03:.048)*Math.pow(a,5);
    return [t*width*(1-.11*f),top-curve-.052*f*f,z+.103-f*(.326-.073*t*t)];
  };
  for(let i=0;i<=24;i++){
    const t=i/12-1,t0=(i-1)/12-1;
    const q=at(t,0);lip.push(q);
    if(i){
      const foot=(u:number):V=>[u*width*.937,top-.303,z+.091];
      quad(tub,fascia,[foot(t0),foot(t),q,at(t0,0)]);
      for(let j=0;j<6;j++){
        const f=j/6,g=(j+1)/6;
        quad(tub,shroud,[at(t0,f),at(t,f),at(t,g),at(t0,g)]);
      }
    }
  }
  line(tub,rubber,lip,.01,8,1);
  for(const s of [-1,1]){
    const board:V=[width*s*.932,top-.142,z-.031];
    box(tub,shroud,board,[.025,.156,.206],.012);
    for(let j=0;j<5;j++){
      const x=s*(.528+.077*j);
      const slot=(t:number):V=>{const [x_,y,z_]=at(x,t);return [x_,y+.003,z_];};
      line(tub,charcoal,[slot(.182),slot(.325),slot(.475),slot(.616)],.0052,6,1);
      bulb(tub,steel,slot(.706),[.0032,.0029,.0032],7);
    }
    if(idf){
      const x=s*.201;
      box(tub,shroud,[x,top-.018,z+.045],[.085,.07,.077],.009);
      for(const dx of [-.018,.018]){
        const k=dx<0?warning:oxide;
        box(tub,rubber,[x+dx,top-.019,z+.085],[.029,.025,.01],.003);
        box(tub,k,[x+dx,top-.02,z+.091],[.024,.019,.003]);
      }
    }
    const tube=old?1:0;
    for(let row=0;row<2+tube;row++)for(let k=0;k<3;k++){
      const x=s*(.048+(width-.086)*k/2);
      const y=top-.103-.065*row;
      if(!old && row===0)continue;
      rod(tub,rubber,[x,y,z+.089],[x,y,z+.11],.03,.03,18);
      rod(tub,alloy,[x,y,z+.11],[x,y,z+.112],.027,.026,18);
      rod(tub,charcoal,[x,y,z+.112],[x,y,z+.115],.024,.024,18);
    }
    if(!old){
      box(tub,rubber,[s*.157,top-.107,z+.109],[.151,.113,.022],.008);
      box(tub,color("#182731",.29,.42),[s*.157,top-.107,z+.122],[.124,.093,.006]);
      for(let i=0;i<6;i++)box(tub,alloy,[s*(.098+.024*i),top-.056,z+.13],[.014,.007,.01]);
    }
    // Side console combs, stepped switch rails and a throttle quadrant.
    const ry=old?-.35:idf?-.268:-.425;
    for(let n=0;n<5;n++){
      const x=s*(old?.296:idf?.287:.302),base=.16-.131*n,w=idf?.06:.077;
      box(tub,fascia,[x,ry-.018,base],[w,.068,.122],.006);
      box(tub,charcoal,[x,ry+.018,base],[w-.006,.006,.114],.003);
      for(const dz of [-.031,0,.031]){
        box(tub,steel,[x+s*.014,ry+.022,base+dz],[.022,.004,.003]);
        const pin:V=[x-s*.016,ry+.036,base+dz-.004];
        rod(tub,n===1?oxide:pale,[pin[0],ry+.018,pin[2]+.004],pin,.004,.0035,6);
      }
    }
    const x=s===1?(idf?.182:.019):-.194,grip=group(tub,"control grip",[x,-.401,-.306]);
    // The throttle arm comes in from the console, outside the thigh.
    rod(grip,alloy,[s<0?-.04:0,ry+.21,.03],[0,-.011,0],.016,.012,10);
    box(grip,shroud,[0,.01,-.001],[.041,.09,.055],.012).rotation.x=.122;
  }
  const w=idf?.145:old?.093:.144;
  for(const s of [-1,1]){
    line(tub,rubber,[[w*s,top+.005,z+.06],[w*s*1.01,top+.018,z+.028],
      [w*s*.92,top+.008,z-.098],[w*s*.765,top-.027,z-.191]],.0065,7,3);
  }
}

// The fasteners follow each moving rim rather than remaining on the body
// when the hood is lifted. Pass physical points in the parent frame.
export function retainers(node:T.Group,points:V[],s:number,gauge:number){
  const count=Math.max(2,Math.round(Math.abs(points.at(-1)![2]-points[0][2])/.091));
  const arc=new T.CatmullRomCurve3(points.map(vec));
  const gasket:V[]=[];
  for(let k=0;k<=count;k++){
    const q=arc.getPointAt(k/count);
    gasket.push([q.x-s*gauge*.72,q.y-.009,q.z]);
    if(k===0||k===count)continue;
    const x=q.x+s*gauge;
    rod(node,alloy,[x-s*.003,q.y,q.z],[x+s*.002,q.y,q.z],.0053,.0053,8);
    rod(node,pale,[x+s*.002,q.y,q.z],[x+s*.0027,q.y,q.z],.00275,.00275,6);
  }
  line(node,rubber,gasket,.0048,7,2);
}
