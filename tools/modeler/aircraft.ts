// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {batch,box,bulb,clamp,disc,ring,foil,group,hoop,lerp,line,loft,verticalHinge,quad,rod,station,surface,mesh,
        type Station,type Rib,type V} from "./geometry";
import {contourPanel,openWell,handed,noseOpening,noseWell,stationBottomY,wingBottomY} from "./bays";
import {hull,smoothLoft} from "./sections";
import {canopy} from "./canopy";
import fleet from "../../data/fleet.json";
import plans from "../../data/planforms.json";
import {Paints, type AircraftId,type Livery} from "./livery";
import {jetPipe,landingGear,parked,stores,type Animate,type JetPose} from "./mechanics";
import installations from "../../data/installations.json";
import profiles from "../../data/aircraft.json";

// Right / up / aft in metres from the reference CG. The exterior and
// aerodynamics use the same wheel positions, span and eye station.
export const enum Part {
  Center, Nose, Tail, RootL, RootR, WingL, WingR, MotorL, MotorR, StabL, StabR,
  FinL, FinR, NoseGear, GearL, GearR, Count,
}
const groupNames=["keel","forward","tailcone","left root","right root","left wing","right wing",
  "left engine","right engine","left stabilator","right stabilator","port fin","starboard fin",
  "nose strut","left strut","right strut"];

function fuselage(parts:T.Group[],paint:Paints,mig:boolean,eye:V,anim:Animate[]) {
  const [base,nose,tail]=parts;
  const shark=paint.id==="F-20", rows=hull[paint.id];
  const radome=mig?4:shark?4:3, split=mig?7:shark?8:7, aft=mig?19:shark?19:16;
  const uv:[number,number]=[rows[0][0],rows.at(-1)![0]];
  const sections=smoothLoft(rows);
  loft(nose,paint.radome,sections.slice(0,radome*3+1),48);
  const fore=loft(nose,paint.body,sections.slice(radome*3,split*3+1),48,undefined,undefined,uv);
  const barrel=loft(base,paint.body,sections.slice(split*3,aft*3+1),48,undefined,undefined,uv);
  if(mig||shark){
    openWell(fore,noseOpening(mig),true);openWell(barrel,noseOpening(mig),true);
    noseWell(parts[Part.NoseGear],paint,mig,undefined,mig?.154:-.44);
    if(shark)for(const side of [-1,1])openWell(barrel,handed(side,[.326,-.81,.087],[1.89,-.145,1.167]),true);
  }
  loft(tail,paint.body,sections.slice(aft*3),48,undefined,undefined,uv);
  hoop(nose,paint.black,rows[radome],.007);
  hoop(nose,paint.steel,rows[radome+1],.0035);
  hoop(base,paint.frame,rows[split],.004);
  if(!shark) {
    const pitotStart:V=mig?[0,.552,-9.515]:[0,-.159,-8.41];
    const pitotEnd:V=mig?[0,.509,-10.425]:[0,-.159,-8.957];
    rod(nose,paint.darkMetal,pitotStart,pitotEnd,mig?.052:.03,.012);
    rod(nose,paint.chrome,pitotEnd,[0,pitotEnd[1]-.008,pitotEnd[2]-.255],.011,.004);
  }
  for(const side of [-1,1]) {
    const port=mig?-6.86:shark?-5.38:-5.97;
    const s=station(rows,port), y=(s[2]+s[3])*.5;
    const x=s[1]*side;
    bulb(nose,paint.steel,[x,y,port],[.017,.038,.079]);
    rod(nose,paint.steel,[x,y,port],[x+side*.066,y-.018,port-.183],.012,.007);
    if (!mig) {
      const z=shark?-5.84:-6.332;
      const corner=station(rows,z), yy=corner[3]-.067;
      bulb(nose,paint.darkMetal,[side*.216,yy,z],[.046,.027,.129]);
      rod(nose,paint.black,[side*.215,yy,z],[side*.223,yy+.012,z-.125],.028,.018);
    } else {
      const z=-6.013;
      line(nose,paint.steel,[[side*.505,.95,z+.026],[side*.586,.979,z],[side*.627,1.012,z+.126]],.009);
      for(let j=0;j<4;++j)
        box(nose,paint.darkMetal,[side*(.556+j*.011),.636,z+j*.145],[.014,.076,.053],.006);
    }
  }
  anim.push(canopy(nose,paint,eye));
  if(mig) {
    loft(tail,paint.plain,[[4.32,.126,-.335,-.205],[4.73,.231,-.479,-.16],
                          [5.211,.296,-.538,-.109],[5.56,.235,-.536,-.141],[5.59,.02,-.328,-.29]],24);
    rod(tail,paint.darkMetal,[0,-.331,5.526],[0,-.332,5.624],.184,.155);
  }
  if(!mig)for(const s of [-1,1])
    quad(tail,paint.plain,[[s*.185,-.392,3.146],[s*.205,-.407,4.79],
                           [s*.218,-.702,4.683],[s*.213,-.71,4.46]]);
  if (!shark) {
    // Keep the ventral blade antenna clear of the aft-retracting nose gear bay.
    const az=mig?-3.68:-1.425;
    const cut=station(rows,az)[2];
    rod(base,paint.steel,[0,cut,az],[0,cut-.208,az+.101],.019,.008);
  }
  const z=mig?-3.57:.472, y=mig?1.68:.696;
  box(base,paint.frame,[0,y,z],[.072,.046,.349],.017);
  quad(base,paint.plain,[[0,y,z-.125],[0,y,z+.181],[0,y+.181,z+.156],[0,y+.19,z+.051]]);
}

// Intake lip sections are not perpendicular to the engine centreline.
// The outer shell, lip radius, inner walls and ramp share a single boundary.
function engines(parts:T.Group[],p:Paints,mig:boolean,side:number,i:number,animate:Animate[]) {
  const shark=p.id==="F-20";
  const parent=parts[shark ? Part.Center : Part.MotorL+i];
  const rows:Station[]=mig?[
    [-3.59,.454,-.724,.131,side*.889,.304],[-3.42,.476,-.807,.146,.938*side,.32],
    [-3.13,.508,-.868,.165,.968*side,.366],[-2.51,.529,-.904,.192,.98*side,.434],
    [-1.85,.532,-.934,.201,.957*side,.478],[-.88,.535,-.973,.174,.914*side,.538],
    [0,.546,-.985,.134,.89*side,.638],[.97,.569,-.999,.119,.88*side,.727],
    [1.874,.553,-1.023,.082,.87*side,.858],[2.927,.556,-1.048,.06,.863*side,.979],
    [3.961,.526,-1.036,.006,.86*side],[4.53,.513,-1.032,-.029,.861*side],
  ]:shark?[
    [-2.411,.226,-.541,.173,.828*side,.429],[-2.31,.247,-.561,.192,.835*side,.487],
    [-2.079,.274,-.572,.209,.839*side,.571],[-1.516,.299,-.571,.253,.821*side,.687],
    [-.87,.325,-.52,.274,.776*side,.789],[.07,.336,-.48,.304,.706*side,.88],
    [.861,.302,-.443,.345,.648*side,.94],[1.798,.297,-.418,.344,.569*side],
    [2.722,.227,-.385,.277,.564*side],[3.459,.207,-.327,.277,.494*side],
    [4.485,.163,-.246,.222,.361*side],
  ]:[
    [-2.844,.238,-.361,.264,side*.746,.633],[-2.616,.257,-.399,.288,side*.748,.737],
    [-2.234,.281,-.421,.319,side*.726,.856],[-1.556,.291,-.448,.351,side*.683,.896],
    [-.95,.271,-.439,.398,side*.643],[.12,.243,-.466,.388,side*.585],
    [1.067,.228,-.447,.341,side*.574],[2.556,.331,-.422,.284,side*.462],
    [3.84,.371,-.399,.343,side*.366],[4.985,.346,-.378,.31,side*.343],
    [5.476,.314,-.341,.276,side*.343],
  ];
  const nose=rows[0][0], back=rows.at(-1)![0];
  const spow=(a:number,k:number)=>Math.sign(a)*Math.pow(Math.abs(a),k);
  function point(row:Station,theta:number,scale=1):V {
    const [z,w,l,h,x=0,n=1]=row;
    const s=Math.sin(theta), c=Math.cos(theta);
    const taper=Math.max(0,1-(z-nose)/(mig?2.3:1.45));
    const exponent=shark && s<0 ? n-.25*taper : n;
    const u=spow(s,exponent)*w*scale,v=spow(c,n)*(h-l)*.5*scale;
    const xoffset=(mig?.189:-.06)*taper*v;
    const yoffset=(mig?.183:.034)*taper*u;
    const shift=mig ? (.28-v*.746) : shark ? (.118+u*.414-v*.075) : 0;
    return [x+side*(u+xoffset), (l+h)/2+v+yoffset, z+shift*taper];
  }
  function sweep(rows:Station[],scale:number[],mat:T.Material,carrier=parent,inward=false){
    const points:number[]=[],uv:number[]=[],index:number[]=[];
    const resolution=44;
    for(const [i,row] of rows.entries()){
      for(let j=0;j<=resolution;j++){
        const theta=j*Math.PI*2/resolution-Math.PI;
        points.push(...point(row,theta,scale[i]));
        uv.push((row[0]-nose)/(back-nose),side<0?j/resolution:1-j/resolution);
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
  const section=shark?shell.findIndex(row=>row[0]>=2.24):shell.length-1;
  const outer=sweep(shell.slice(0,section+1),shell.map(()=>1),p.intake);
  if(shark){
    sweep(shell.slice(section),shell.map(()=>1),p.intake,parts[Part.Tail]);
    openWell(outer,handed(side,[.326,-.81,.087],[1.89,-.145,1.167]),true);
  }
  if(mig){
    // Keep the engine nacelle outer wall intact — only open the upper-inboard
    // auxiliary louver vent slot. Main gear retracts into the wing-root bay
    // outboard/above the lower engine barrel (sealed by flush doors in cruise).
    openWell(outer,handed(side,[.885,.042,-2.591],[1.354,.35,-1.594]));
    const bay=group(parent,"gear bay");
    // The roof sits between the folded tyre and the curved upper wing.
    // Keep the trunnion sides inside the recess and carry the cross ribs
    // above the axle, including the wheel's 90 degree swivel.
    const roof:Station[]=[
      [-1.297,.298,.171,.186,side*1.896,.64],[-1.154,.435,.192,.205,side*1.896,.57],
      [-.685,.465,.198,.21,side*1.896,.61],[-.208,.432,.193,.205,side*1.896,.57],
      [.081,.229,.169,.184,side*1.896,.69]];
    loft(bay,p.darkMetal,smoothLoft(roof,3),32);
    for(let j=0;j<5;j++){
      const z=-1.048+.187*j;
      line(bay,p.steel,[[1.49*side,.18,z],[1.89*side,.19,z],[2.30*side,.18,z]],.006,6,3);
    }
  }
  const lip=(d:number):Station=>[nose+d,rows[0][1],rows[0][2],rows[0][3],rows[0][4],rows[0][5]];
  sweep([lip(0),lip(-.009),lip(-.007),lip(.014)],[1,.987,.961,.946],p.plain,parent,true);
  const throat=mig?1.69:1.271;
  const throatWall=sweep([lip(.014),lip(.119),lip(.48),lip(.767),lip(throat)],
    [.946,.943,.916,.858,.79],p.darkMetal,parent,true);
  if(mig)openWell(throatWall,handed(side,[.885,.04,-2.591],[1.354,.35,-1.594]));
  // The duct ends at a recessed compressor. A dark annulus seals the
  // circular blades into the rectangular throat without blocking the lip.
  const end=lip(throat),mid=point(end,0,0);
  const hub=group(parent,"front fan",mid);
  hub.userData.engine=shark?0:i;
  hub.userData.side=side;
  const radius=end[1]*.75;
  sweep([end,lip(throat+.02)],[.79,.001],p.cavity,parent,true);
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
    const a=point(lip(.867),Math.PI*.5*s,.833);
    const b=point(lip(throat-.128),Math.PI*.5*s,.783);
    rod(parent,p.steel,a,b,.01,.012,8);
  }
  animate.push(s=>{hub.rotation.z=side*s.time*s.power[shark?0:i]*87;});
  if(mig) {
    // Fit the closing door to the canted, rounded rectangle of this
    // duct. Work back from the closed contour to the unrotated mesh.
    const hinge:V=[.926*side,.056,-3.257],travel=.98;
    const lower=group(parent,"intake ramp",hinge);
    lower.userData.engine=i;
    const back=(x:number,y:number,z:number):V=>{
      y-=hinge[1];z-=hinge[2];
      return [x-hinge[0],y*Math.cos(travel)+z*Math.sin(travel),-y*Math.sin(travel)+z*Math.cos(travel)];
    };
    const pt=(u:number,t:number,d=0):V=>{
      const taper=1.-.139*t;
      const x=.424*u*taper*(1.-.049*Math.pow(Math.abs(2*t-1),8));
      return back(side*(.934+x-.047*t),.069-.793*t+x*.131,-3.248+.638*t+.03*Math.cos(u*1.571)+d);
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
    animate.push(s=>{lower.rotation.x=.056+.924*(s.inlet?.[i]??(s.gear>.95 && s.power[i]>.39?.96:0));});
    hoop(parent,p.darkMetal,rows[9],.008);
    hoop(parent,p.steel,rows[10],.01);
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
  if(!shark) animate.push(jetPipe(parent,p,mig,side,[last[4]!,mig?-.534:-.033,last[0]-.063]));
  if(shark && i===0) {
    const motor=parts[Part.MotorL];
    animate.push(jetPipe(motor,p,false,-1,[0,.111,5.28]));
    // Taper from the elliptic tail station to the nozzle bearing.
    const end=hull[p.id].at(-1)!;
    loft(motor,p.darkMetal,[end,[5.364,.448,-.337,.559]],48);
    hoop(motor,p.darkMetal,end,.015);
  }
}

// One closed extension per side. The root profile is the actual boundary of
// the swept wing. The centreline side runs inside the fuselage instead of
// stacking a flat fillet, a second fairing and an intersecting oval loft.
function fulcrumShoulder(root:T.Group,p:Paints,side:number) {
  const [x0,le,te,h,t]=plans["MiG-29A"].ribs[0];
  // z, half breadth, chine height, leading edge radius, deck crown, underside
  const stations:Station[]=[
    [-7.38,.417,.634,.004,.881,.532],[-6.95,.538,.571,.011,.915,.5],
    [-6.3,.717,.492,.017,.921,.429],[-5.51,.956,.437,.021,.938,.35],
    [-4.79,1.169,.371,.022,.946,.266],[-4.13,1.374,.307,.026,.941,.183],
    [-3.55,1.523,.238,.025,.904,.078],[-3.04,1.624,.209,.019,.84,.019],
    [le,x0,h,.003,.802,-.014],[-1.7,x0,h,.003,.735,-.041],
    [-.49,x0,h,.003,.608,-.098],[.48,x0,h,.003,.492,-.148],
    [1.54,x0,h,.003,.368,-.218],[te,x0,h,.003,.257,-.267],
    [2.77,1.712,.086,.046,.193,-.274],[3.54,1.782,-.063,.067,.094,-.278],
    [4.23,1.816,-.139,.073,.016,-.324],[4.6,1.77,-.191,.072,-.04,-.369],
    [5.19,1.698,-.248,.03,-.174,-.33],[5.36,1.63,-.252,.003,-.243,-.26]
  ];
  const rows=smoothLoft(stations,5);
  const body=smoothLoft(hull["MiG-29A"]);
  const pts:number[]=[],uv:number[]=[],index:number[]=[];
  const div=22;
  for(const [k,row] of rows.entries()){
    const [z,w,edge,radius,crown,base]=row as Required<Station>;
    const section=station(body,z);
    const inboard=z>4.21?lerp(.313,1.535,Math.min(1,(z-4.21)/.435)):section[1]*.60;
    const u=Math.max(0,Math.min(1,(z-le)/(te-le)));
    const wingDepth=t*(1.49*Math.sqrt(u)-.63*u-1.758*u*u+1.421*u**3-.5075*u**4+.012);
    const depth=z>=le&&z<=te?wingDepth:radius;
    for(const sign of [1,-1]){
      for(let j=0;j<=div;++j){
        const s=Math.sin(j*Math.PI*.5/div);
        const x=lerp(inboard,w,s);
        const top=edge+depth,low=edge-depth;
        let y=sign>0?lerp(top,crown,Math.pow(1.-s,1.46)):
          lerp(low,base,Math.pow(1.-s,.66));
        if(sign<0 && z<=-1.31 && z>=-4.13){
          // Carry the chine over the top of the swept intake lip. The
          // lower skin must clear the full bore up to the fan station.
          const weight=clamp((z+4.13)/.5)*clamp((-1.31-z)/.5)*clamp((1.531-x)/.145);
          const ceiling=lerp(top,crown,Math.pow(1.-s,1.46))-.012;
          const target=Math.min(ceiling,.15+.155*(x-.889));
          y=lerp(y,Math.max(y,target),weight);
        }
        // The shoulder used to extend down through the circular jet
        // pipe and cross the visible flame holder. Wrap the lower surface
        // onto the fixed sleeve upstream of the moving petals.
        if(z>3.44&&z<4.78){
          const lateral=x-.861;
          const radius=.497;
          if(Math.abs(lateral)<radius){
            const clearance=-.534+Math.sqrt(radius*radius-lateral*lateral);
            const lift=clamp((z-3.44)/.36);
            y=Math.max(y,lerp(-.59,clearance+(sign>0?.019:0),lift));
          }
        }
        pts.push(side*x,y,z);
        uv.push((z+7.41)/12.8,.5-sign*side*x*.25);
        const b=pts.length/3-1,a=b-2*(div+1);
        if(!k)continue;
        const face=(i:number,j:number,l:number,m:number)=>
          side*sign>0?index.push(i,j,l,i,l,m):index.push(i,l,j,i,m,l);
        if(j)face(a-1,b-1,b,a);
        if(sign<0&&j===div)face(a-div-1,a,b,b-div-1);
      }
    }
  }
  const deck=mesh(root,surface(pts,uv,index),p.shoulder);
  openWell(deck,handed(side,[.885,-.11,-2.591],[1.354,.95,-1.594]));
  openWell(deck,handed(side,[1.358,-.61,-1.31],[1.69,.124,.16]),true);
  const duct=group(root,"upper intake duct");
  for(const x of [.887,1.352]){
    const h=x<1?.568:.359;
    box(duct,p.darkMetal,[side*x,.5*h-.076,-2.092],[.006,h+.052,.995]);
  }
  for(const z of [-2.588,-1.598]){
    quad(duct,p.darkMetal,[[.885*side,.527,z],[1.353*side,.319,z],[1.353*side,-.094,z],[.885*side,-.094,z]]);
  }
  box(duct,p.cavity,[side*1.119,-.108,-2.092],[.468,.022,.996]);
  // Hinges sit on the same curved deck as the inboard air doors, outboard of the fuselage barrel.
  for(let j=0;j<5;j++){
    const z=-2.584+j*.198;
    const [,w,edge,,crown]=station(rows,z);
    const x=1.119,from=station(body,z)[1]*.60;
    const u=Math.max(0,(z-le)/(te-le));
    const outer=edge+(z<le?.01:t*(1.49*Math.sqrt(u)-.63*u-1.758*u*u+1.421*u**3-.5075*u**4+.012));
    const y=(x:number)=>lerp(outer,crown,Math.pow((w-x)/(w-from),1.46));
    const high=y(.89),low=y(1.35);
    const cradle=group(root,"intake frame",[x*side,.5*(high+low)+.003,z]);
    cradle.rotation.z=side*Math.atan2(low-high,.46);
    const louvre=group(cradle,"louvre",[0,0,.004]);
    louvre.userData.engine=side<0?0:1;
    louvre.userData.slot=j;
    const width=Math.hypot(.448,high-low);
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
  if(mig)fulcrumShoulder(root,p,side);
  else {
    const filletSkin=foil(root,mat,fillet,side,{uvScale:span});
    if(shark)openWell(filletSkin,handed(side,[.326,-.81,.087],[1.89,-.14,1.167]),true);
  }
  const plan=plans[p.id];
  const shape=plan.ribs as Rib[], split=plan.division;
  const inner=shape.slice(0,split+1), outer=shape.slice(split);
  const end=plan.hinge;
  for(const [g,ribs,character] of [[root,inner,"flap"],[wing,outer,"aileron"]] as const) {
    const begin=ribs[0], last=ribs[ribs.length-1];
    const mainSkin=foil(g,mat,ribs,side,{front:.116,rear:end,uvScale:span});
    if(shark && g===root){
      // Cut only the lower wing skin above the retracting main strut/oleo.
      openWell(mainSkin,handed(side,[.326,-.81,.159],[1.98,-.13,1.15]),true);
      // Open the internal rib end cap without cutting through the upper shell.
      openWell(mainSkin,handed(side,[.84,-.292,.244],[.858,-.221,.987]),true);
    }
    if(mig && g===root)openWell(mainSkin,handed(side,[1.68,-.37,-1.315],[2.47,.126,.15]),true);
    const anchor:V=[begin[0]*side,begin[3],lerp(begin[1],begin[2],end)];
    const hinge=group(g,character,anchor);
    foil(hinge,mat,ribs,side,{front:end+.004,pivot:anchor,uvScale:span});
    const axis=new T.Vector3(last[0]-begin[0],side*(last[3]-begin[3]),side*(lerp(last[1],last[2],end)-anchor[2])).normalize();
    const front:V=[begin[0]*side,begin[3],lerp(begin[1],begin[2],.115)];
    const slat=group(g,"leading edge",front);
    foil(slat,mat,ribs,side,{rear:.113,pivot:front,uvScale:span});
    const slatAxis=new T.Vector3(last[0]-begin[0],side*(last[3]-begin[3]),side*(lerp(last[1],last[2],.115)-front[2])).normalize();
    hinge.userData.axis=axis.toArray();
    slat.userData.axis=slatAxis.toArray();
    // Native skinning resolves the axis at every rib from the live beams.
    hinge.userData.hinge=end;
    slat.userData.hinge=.115;
  }
  for(const rib of shape.slice(1,-1)) {
    const z=lerp(rib[1],rib[2],end);
    const holder=rib[0]<shape[split][0]?root:wing;
    const actuator=group(holder,"flap actuator",[side*rib[0],rib[3]-.035,z]);
    actuator.userData.followsWing=true;
    bulb(actuator,p.belly,[0,0,0],[.05,.042,.211],10);
  }
  const tip=shape[shape.length-1];
  const endcap=group(wing,"tip",[side*tip[0],tip[3],(tip[1]+tip[2])*.5]);
  endcap.userData.followsWing=true;
  box(endcap,p.stripe,[0,0,0],[.052,.055,tip[2]-tip[1]+.014],.019);
  const lamp=bulb(endcap,side<0?p.port:p.starboard,[side*.024,.021,(tip[1]-tip[2])*.5+.064],[.043,.031,.062],12);
  lamp.userData.live=true;
  anim.push(s=>{lamp.visible=s.lamps;});
  const horizontal:Rib[]=mig?[
    [1.886,3.32,5.57,-.234,.128],[1.94,3.39,5.61,-.236,.126],[2.02,3.58,5.64,-.244,.11],
    [3.687,5.749,6.64,-.511,.078],[3.89,5.971,6.353,-.548,.04],
  ]:shark?[
    [.38,2.94,4.94,.020,.122],[.78,3.00,4.90,.020,.114],[1.06,3.16,4.86,.007,.092],
    [2.304,4.341,4.807,-.067,.046],
  ]:[
    [.524,3.383,5.237,.071,.115],[.98,3.732,5.21,.041,.084],
    [2.15,4.638,5.146,-.042,.027],
  ];
  const pivot:V=[0,horizontal[0][3],mig?4.584:shark?4.001:4.388];
  if(shark)rod(stab,p.plain,[side*.34,.020,4.001],[side*.50,.020,4.001],.085,.068,14);
  const movable=group(stab,"stabilator",pivot);
  foil(movable,p.tail,horizontal,side,{pivot,uvScale:horizontal.at(-1)![0]});
  anim.push(s=>{
    movable.rotation.x= -.406*s.pitch-(mig?.084:0)*side*s.roll;
    movable.rotation.z=s.tailFlex*side/(mig?3.89:2.3);
  });
  if(mig){
    // A single fairing seats the bottom edge of the fin on the engine
    // shoulder. Its outboard side blends into the stabilator bearing.
    const saddle=group(root,"fin saddle");
    const stations:Station[]=[
      [1.123,.025,.026,.102,side*1.54],[1.40,.139,-.081,.128,side*1.533,.81],
      [2.14,.184,-.152,.154,side*1.543,.76],[2.84,.217,-.224,.147,side*1.546,.72],
      [3.51,.248,-.316,.129,side*1.574,.78],[4.12,.239,-.374,.114,side*1.598,.73],
      [4.593,.222,-.386,.086,side*1.613,.78],[5.12,.184,-.326,.075,side*1.632,.82],
      [5.33,.159,-.299,.049,side*1.645,.841],[5.47,.118,-.277,-.038,side*1.668],
      [5.617,.074,-.257,-.157,side*1.703],[5.69,.004,-.228,-.208,side*1.745]];
    loft(saddle,p.plain,smoothLoft(stations,4),48);
    for(const k of [4,6,8])hoop(saddle,p.steel,stations[k],.0027,-Math.PI,Math.PI,42);
    // The pivot actually enters the rotating sleeve. The blade clears the
    // stationary fairing through its entire pitch arc, including roll input.
    const socket=group(root,"tail socket");
    loft(socket,p.tail,[
      [3.12,.054,-.245,.006,1.712*side],[3.36,.114,-.312,-.004,1.750*side,.83],
      [4.26,.145,-.385,-.018,1.728*side,.73],[4.59,.147,-.389,-.049,1.727*side,.71],
      [5.28,.116,-.344,-.112,1.754*side,.82],[5.62,.04,-.29,-.155,1.762*side],
      [5.69,.004,-.236,-.216,1.756*side]],36);
    rod(socket,p.darkMetal,[side*1.718,-.234,4.584],[side*1.879,-.234,4.584],.093,.081,32);
    rod(socket,p.steel,[side*1.854,-.234,4.584],[side*1.925,-.234,4.584],.047,.047,24);
    rod(movable,p.darkMetal,[side*1.881,0,0],[side*1.944,0,0],.065,.052,24);
  }
}

function verticalTail(parent:T.Group,p:Paints,mig:boolean,side:number,animate:Animate[]) {
  const ribs:Rib[]=mig?[
    [.015,1.26,5.298,1.556,.202],[.252,2.426,5.345,1.597,.178],
    [.694,3.118,5.381,1.644,.152],[1.854,4.522,5.467,1.763,.094],
    [2.572,5.21,5.582,1.837,.058],[2.617,5.298,5.512,1.84,.036],
  ]:p.id==="F-20"?[
    [.36,1.56,4.90,0,.190],[.875,2.372,4.798,0,.145],[1.484,2.832,4.678,0,.101],
    [2.625,3.547,4.329,0,.067],
  ]:[
    [.239,1.886,5.531,0,.2],[.712,2.694,5.419,0,.153],
    [1.231,3.269,5.228,0,.129],[2.49,4.111,4.832,0,.076],
  ];
  const max=ribs.at(-1)![0], split=mig?.732:.752;
  if(!mig && p.id==="F-20"){
    // Full-depth dorsal fillet rooted deep inside the fuselage crown so the
    // fin and spine never look detached or floating above the tailcone.
    loft(parent,p.body,smoothLoft([
      [1.30,.12,.42,.74],[1.62,.16,.44,.83],[2.45,.15,.46,.82],
      [3.45,.13,.48,.78],[4.45,.10,.46,.72],[5.08,.07,.44,.65],[5.28,.012,.48,.58]
    ],3),24,undefined,undefined,[hull["F-20"][0][0],hull["F-20"].at(-1)![0]]);
  } else if(mig) {
    // Sleek MiG-29A 9.12 dielectric fin-tip fairing cap and slender rear probe.
    bulb(parent,p.plain,[1.836*side,2.54,5.42],[.042,.048,.22],12);
    rod(parent,p.steel,[1.825*side,2.47,5.48],[1.825*side,2.47,5.88],.014,.005);
  }
  const mat=p.fins[side>0 ? 1:0];
  const rudder=verticalHinge(parent,mat,p.steel,ribs,side,split,mig?.252:p.id==="F-20"?.865:ribs[0][0],mig?2.02:max-.08);
  const axis=new T.Vector3(...rudder.userData.axis);
  animate.push(s=>{rudder.setRotationFromAxisAngle(axis,.417*s.yaw);});
  const top=ribs[ribs.length-1];
  rod(parent,p.black,[top[3]*side,max-.009,top[1]],[top[3]*side,max-.009,top[2]],.044,.041);
  rod(parent,p.plain,[top[3]*side,max-.01,top[2]-.319],[top[3]*side,max-.01,top[2]+.277],.054,.022);
  const strobe=bulb(parent,p.light,[top[3]*side,max,top[2]+.28],[.034,.03,.049],10);
  strobe.userData.live=true;
  animate.push(s=>{strobe.visible=s.lamps && (s.time%1.25)<.095;});
}

function exposedStructure(parts:T.Group[],p:Paints,id:AircraftId){
  const body=hull[id],plan=plans[id],wide=id==="MiG-29A";
  const make=(idx:number)=>{
    const part=group(parts[idx],"airframe frames");
    part.userData.internals=true;
    return part;
  };
  const nose=make(Part.Nose),center=make(Part.Center),tail=make(Part.Tail);
  const members=body.filter((_,i)=>i>2 && i<body.length-1);
  for(let j=0;j<members.length-1;j++){
    const r=members[j],next=members[j+1];
    const g=r[0]<body[wide?7:id==="F-20"?8:7][0]?nose:r[0]>body[wide||id==="F-20"?19:16][0]?tail:center;
    const half=r[1]*.9,h=(r[3]-r[2])*.43,y=(r[3]+r[2])*.5;
    hoop(g,p.steel,[r[0],half,y-h,y+h],.014,-Math.PI,Math.PI,20);
    for(const side of [-1,1])for(const lower of [-1,1]){
      const x=half*.73*side;
      rod(g,lower>0?p.frame:p.darkMetal,[x,y+h*lower*.557,r[0]],
        [next[1]*.657*side,(next[2]+next[3])*.5+(next[3]-next[2])*.2395*lower,next[0]],.018,.018,6);
    }
  }
  for(const s of [-1,1]){
    const roots=make(Part.RootL+(s+1)/2),tips=make(Part.WingL+(s+1)/2);
    for(let j=0;j<plan.ribs.length-1;j++){
      const g=j<plan.division?roots:tips,a=plan.ribs[j],b=plan.ribs[j+1];
      const at=(f:number,q:number):V=>[s*lerp(a[0],b[0],f),lerp(a[3],b[3],f),
        lerp(lerp(a[1],a[2],q),lerp(b[1],b[2],q),f)];
      for(const q of [.185,.419,.686])rod(g,p.steel,at(0,q),at(1,q),.022,.017,8);
      for(const f of [0,.333,.667])rod(g,p.frame,at(f,.146),at(f,.725),.014,.014,6);
    }
  }
  for(let i=0;i<(id==="F-20"?1:2);i++){
    const g=make(Part.MotorL+i);
    const x=(i*2-1)*(wide?.87:id==="F-20"?0:.343),y=wide?-.51:id==="F-20"?.087:-.03;
    const r=wide?.402:id==="F-20"?.392:.259,end=wide?4.24:5.096;
    const station=(z:number):V=>[x,y,end+z];
    const rings=[-3.8,-3.59,-3.38,-3.08,-2.78,-2.47,-2.24,-2.,-1.72,-1.51,-1.24,-1.06,-.782,-.514,-.284,0.];
    const widths=[.96,1.,.975,.924,.867,.792,.823,.901,.972,.894,.872,.894,.88,.925,.974,.947];
    const modules=["fan case","compressor","combustor","turbine","afterburner"].map(name=>group(g,name));
    for(let j=0;j<rings.length-1;j++){
      const section=modules[j<2?0:j<6?1:j<9?2:j<11?3:4];
      const z=rings[j],w=r*widths[j];
      rod(section,j>=11?p.darkMetal:j>=6?p.heat:j>=2?p.steel:p.frame,station(z),station(rings[j+1]),w,r*widths[j+1],28);
      hoop(section,p.chrome,[end+z,w,y-w,y+w,x],.011,-Math.PI,Math.PI,22);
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
    }else if(key.startsWith("tank")){
      box(unit,p.harness,[0,0,0],[w*1.98,h*1.91,d*1.985],Math.min(h*.52,.069));
      for(let j=-2;j<3;++j)
        box(unit,p.frame,[0,0,d*j*.393],[2*w,1.98*h,.018],.006);
      const sign=Math.sign(position[0]);
      const pickup:V=[-w*.53*sign,-h*.91,d*.018];
      rod(unit,p.darkMetal,pickup,[pickup[0],0,pickup[2]],.052);
      line(unit,p.chrome,[pickup,[pickup[0],0,-d*.64],[-sign*w*1.13,0,-d*.7]],.013,6,4);
    }else if(key.startsWith("hydraulic")){
      rod(unit,p.steel,[0,0,-d],[0,0,d*.66],h*.86,h*.86);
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
    const spec=profiles[id];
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
    const f20DL=id==="F-20"?f20Duct(-1):[],f20DR=id==="F-20"?f20Duct(1):[];
    const migShoulderStations=mig?smoothLoft([
      [-3.55,1.523,.238,.025,.904,.078],[-3.04,1.624,.209,.019,.84,.019],
      [-2.42,1.687,.178,.003,.802,-.014],[-1.7,1.687,.178,.003,.735,-.041],
      [-.49,1.687,.178,.003,.608,-.098],[.48,1.687,.178,.003,.492,-.148],
      [1.54,1.687,.178,.003,.368,-.218],[2.286,1.687,.178,.003,.257,-.267],
    ],4):[];
    const skinY=(wx:number,wz:number):number=>{
      const ys:number[]=[];
      const fy=stationBottomY(bodyLoft,wx,wz);if(fy!==null)ys.push(fy);
      if(id==="F-20"){
        const dy=stationBottomY(wx<0?f20DL:f20DR,wx,wz);if(dy!==null)ys.push(dy);
        const fiy=wingBottomY(f20Fillet,Math.abs(wx),wz);if(fiy!==null)ys.push(fiy);
      }
      if(mig && Math.abs(wx)>=1.15 && Math.abs(wx)<=1.72 && wz>=-2.45 && wz<=2.25){
        const row=station(migShoulderStations,wz);
        const bodyRow=station(bodyLoft,wz);
        const inboard=bodyRow[1]*.60, w=row[1], edge=row[2], base=row[5];
        const s=clamp((Math.abs(wx)-inboard)/Math.max(1e-4,w-inboard));
        const u=clamp((wz+2.42)/(2.286+2.42));
        const wd=.241*(1.49*Math.sqrt(u)-.63*u-1.758*u*u+1.421*u**3-.5075*u**4+.012);
        const sy=lerp(edge-wd,base,Math.pow(1-s,.66));
        ys.push(sy);
      }
      const wy=wingBottomY(planRibs,Math.abs(wx),wz);if(wy!==null)ys.push(wy);
      // The forward corner of the outer door reaches the swept edge.
      // Sample the wing root there, well clear of the centre barrel.
      if(!ys.length&&id==="F-20"&&Math.abs(wx)>1.8&&wz>0.&&wz<.32)
        return wingBottomY(planRibs,Math.abs(wx),.282)??-.236;
      const underside=ys.length?Math.min(...ys):station(bodyLoft,wz)[2];
      if(mig&&Math.abs(wx)>1.3){
        // The main wheel lies flat beside the intake. Blend one long
        // root fairing over the wheel and the retracted shock absorber.
        const x=Math.abs(wx);
        const along=clamp((wz+.76)/1.77);
        const center=1.812-.339*along;
        const u=(x-center)/(.801-.189*along);
        const v=(wz+.028)/1.817;
        const weight=Math.max(0,1-u*u-v*v);
        const arc=.062-(.339-.035*along)*weight**1.20;
        const native=wy??underside;
        const blend=clamp(weight/.25);
        return lerp(native+.012,Math.min(native,arc),blend*blend*(3-2*blend));
      }
      return underside;
    };
    const [h,nose,main,track] = spec.contact_m;
    anim.push(landingGear(parts[Part.NoseGear],p,mig,0,[0,0,nose],h,skinY));
    for(const [i,side] of [-1,1].entries()){
      engines(parts,p,mig,side,i,anim);
      liftingSurfaces(parts,p,mig,side,i,anim);
      if(mig){
        // Continuous fairing beyond the moving boundaries. The aperture
        // rims use exactly the same samples as the two door leaves.
        const surround=group(parts[Part.RootL+i],"wheel fairing");
        const patch=(x0:number,x1:number,z0:number,z1:number,nx:number,nz:number)=>{
          const xyz:number[]=[],uv:number[]=[],faces:number[]=[];
          for(let v=0;v<=nz;v++)for(let u=0;u<=nx;u++){
            const z=lerp(z0,z1,v/nz), x=lerp(x0,x1,u/nx);
            const le=lerp(-2.420,-1.508,clamp((x-1.687)/.873));
            const off=Math.min(1,Math.max(0,(le+.27-z)/.21));
            const y=skinY(x*side,z);
            xyz.push(side*x,y-.002+off*.12,z);
            uv.push((x-1.30)/1.48,(z+1.78)/3.91);
            if(u&&v){
              const k=v*(nx+1)+u;
              if(z<le+.045)continue;
              if(side>0)faces.push(k-nx-2,k-nx-1,k,k-nx-2,k,k-1);
              else faces.push(k-nx-2,k,k-nx-1,k-nx-2,k-1,k);
            }
          }
          mesh(surround,surface(xyz,uv,faces),p.belly);
        };
        patch(1.355,2.475,-1.710,-1.319,36,12);
        patch(2.475,2.746,-1.319,.157,10,32);
        patch(2.077,2.746,.157,1.167,22,26);
        patch(1.355,2.077,1.167,2.014,18,24);
      }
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
    if(mig)for(const side of [-1,1]){
      const pivot:V=[0,side>0?.084:-.324,3.549];
      const airbrake=group(parts[Part.Tail],"dorsal brake",pivot);
      airbrake.userData.side=side;
      // The two doors have different cambers. In the stowed position
      // the outer surfaces continue the spine and the chute housing.
      const ribs:Station[]=side>0 ? [
        [0,.305,-.014,.018,0,.68],[.291,.319,-.063,-.014,0,.74],
        [.692,.335,-.157,-.097,0,.773],[1.051,.282,-.202,-.146,0,.77],
        [1.372,.233,-.208,-.164,0,.716],[1.448,.204,-.195,-.162,0,.734]
      ] : [
        [0,.285,-.017,.019,0,.64],[.47,.291,-.068,-.021,0,.735],
        [.84,.308,-.119,-.063,0,.812],[1.17,.269,-.194,-.15,0,.76],
        [1.396,.205,-.234,-.201,0,.766]];
      const panel=smoothLoft(ribs,3);
      loft(airbrake,p.plain,panel,36);
      const last=ribs.at(-1)!;
      loft(airbrake,p.steel,[last,[last[0]+.011,.005,(last[2]+last[3])*.5-.002,
                         (last[2]+last[3])*.5+.002]],36);
      rod(airbrake,p.steel,[-.312,0,0],[.312,0,0],.017,.017,24);
      for(const dx of [-1,1]){
        line(airbrake,p.frame,panel.map(r=>[dx*r[1]*.64,(side>0?r[2]:r[3])+side*.009,r[0]] as V),.009,6,1);
      }
      anim.push(s=>{airbrake.rotation.x=-side*s.speedBrake*.935;});
    }
    exposedStructure(parts,p,id);
    equipment(parts,p,id);
    batch(this.root);
    this.pose(parked());
  }
  pose(s:JetPose){for(const update of this.animate) update(s);}
}
