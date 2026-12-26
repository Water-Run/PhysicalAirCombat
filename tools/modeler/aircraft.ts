// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {batch,box,bulb,foil,group,hoop,lerp,line,loft,quad,rod,station,surface,mesh,
        type Station,type Rib,type V} from "./geometry";
import {hull,smoothLoft} from "./sections";
import {canopy} from "./canopy";
import fleet from "../../data/fleet.json";
import plans from "../../data/planforms.json";
import {Paints, type AircraftId,type Livery} from "./livery";
import {jetPipe,landingGear,parked,stores,type Animate,type JetPose} from "./mechanics";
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
  loft(nose,paint.body,sections.slice(radome*3,split*3+1),48,undefined,undefined,uv);
  loft(base,paint.body,sections.slice(split*3,aft*3+1),48,undefined,undefined,uv);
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
    const cut=station(rows,-1.425)[2];
    rod(base,paint.steel,[0,cut,-1.425],[0,cut-.208,-1.324],.019,.008);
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
  function sweep(rows:Station[],scale:number[],mat:T.Material){
    const points:number[]=[],uv:number[]=[],index:number[]=[];
    const resolution=44;
    for(const [i,row] of rows.entries()){
      for(let j=0;j<=resolution;j++){
        const theta=j*Math.PI*2/resolution-Math.PI;
        points.push(...point(row,theta,scale[i]));
        uv.push((row[0]-nose)/(back-nose),side<0?j/resolution:1-j/resolution);
        if(i&&j) {
          const k=points.length/3-1,a=k-resolution-1;
          index.push(a-1,k-1,k,a-1,k,a);
        }
      }
    }
    mesh(parent,surface(points,uv,index),mat);
  }
  const shell=smoothLoft(rows,3);
  sweep(shell,shell.map(()=>1),p.intake);
  const lip=(d:number):Station=>[nose+d,rows[0][1],rows[0][2],rows[0][3],rows[0][4],rows[0][5]];
  sweep([lip(0),lip(-.009),lip(-.007),lip(.014)],[1,.987,.961,.946],p.plain);
  const throat=mig?1.69:1.271;
  sweep([lip(.014),lip(.119),lip(.48),lip(.767),lip(throat)],
    [.946,.943,.916,.858,.79],p.darkMetal);
  // The duct ends at a recessed compressor. A dark annulus seals the
  // circular blades into the rectangular throat without blocking the lip.
  const end=lip(throat),mid=point(end,0,0);
  const hub=group(parent,"front fan",mid);
  hub.userData.engine=shark?0:i;
  hub.userData.side=side;
  const radius=end[1]*.75;
  sweep([end,lip(throat+.02)],[.79,.001],p.cavity);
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
    const lower=group(parent,"intake ramp",[.932*side,.056,-3.486]);
    box(lower,p.darkMetal,[0,-.035,.396],[.762,.05,.798],.019);
    for(let k=0;k<9;k++) box(lower,p.black,[(k-4)*.076,-.068,.195],[.005,.014,.315]);
    animate.push(s=>{lower.rotation.x=.789*(s.gear>.95 && s.power[i]>.39?.96:.084);});
    const hatch=group(parent,"auxiliary intake");
    for(let j=0;j<5;++j){
      const z=-2.471+.19*j;
      const louvre=group(hatch,"louvre",[1.052*side,.52-.016*j,z]);
      box(louvre,p.cavity,[0,-.021,0],[.53,.009,.183]);
      box(louvre,p.plain,[0,0,0],[.513,.01,.159],.004);
      animate.push(s=>{louvre.rotation.x=.09+(s.gear>.95 ? s.power[i]*.68 : 0);});
    }
    hoop(parent,p.darkMetal,rows[9],.008);
    hoop(parent,p.steel,rows[10],.01);
    const x=1.468*side;
    bulb(parent,p.frame,[x,-.682,-.32],[.094,.131,.169]);
    bulb(parent,p.chrome,[x,-.678,-.425],[.087,.104,.067]);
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
    hoop(motor,p.darkMetal,hull[p.id].at(-1)!, .015);
  }
}

function liftingSurfaces(parts:T.Group[],p:Paints,mig:boolean,side:number,i:number,anim:Animate[]) {
  const root=parts[Part.RootL+i], wing=parts[Part.WingL+i], stab=parts[Part.StabL+i];
  const shark=p.id==="F-20";
  const mat=p.wings[i], span=mig?5.654:shark?4.039:4.065;
  const fillet:Rib[]=mig?[
    [.371,-7.416,2.373,.376,.394],[.533,-6.92,2.378,.408,.482],
    [.808,-5.89,2.354,.4,.483],[1.087,-4.949,2.29,.36,.37],
    [1.317,-4.233,2.273,.302,.245],[1.56,-3.546,2.267,.259,.187],
    [1.715,-3.039,2.27,.227,.187],[1.8,-2.336,2.29,.213,.194],
  ]:shark?[
    [.777,-1.895,2.019,-.351,.074],[1.09,-2.015,2.011,-.332,.087],
    [1.327,-1.954,1.97,-.282,.083],[1.51,-.589,1.905,-.242,.072],
    [1.652,-.37,1.898,-.226,.067]
  ]:[
    [.479,-2.396,2.036,-.143,.175],[1.067,-1.732,2.091,-.135,.172],
    [1.431,-1.161,2.02,-.133,.147],[1.698,-.333,1.98,-.14,.119],
  ];
  foil(root,mat,fillet,side,{uvScale:span});
  if (mig) {
    // Unbroken wing-body blend, over the inclined inlet lip and up to the
    // cockpit shoulders. Each station gives a spanwise shoulder section.
    const fairing=[
      [-6.752,.581,.82,.93,.411],[-5.92,.859,.951,1.171,.447],
      [-4.842,1.193,.917,1.183,.447],[-3.793,1.507,.875,1.135,.381],
      [-2.579,1.745,.747,1.061,.31],[-1.592,1.845,.613,.904,.253],
      [-.323,1.924,.486,.751,.164],[.948,1.931,.378,.498,.127],
      [1.886,1.966,.288,.282,.091],[2.45,1.984,.228,.146,.005],
      [3.64,1.971,.119,.042,-.083],[4.21,1.935,.085,.029,-.14],
      [4.421,1.916,.057,.008,-.152],
    ];
    const pts:number[]=[],uv:number[]=[],index:number[]=[];
    for (const [k,[z,w,control,top,edge]] of fairing.entries()) {
      for(let h=0;h<=22;++h) {
        const t=h/22,x=w*t;
        const upper=lerp(lerp(top,control,t),lerp(control,edge,t),t);
        const y=z>3.4 && Math.abs(x-.861)<.533?
          Math.max(upper,-.534+Math.sqrt(.533**2-(x-.861)**2)):upper;
        pts.push(x*side,y,z);uv.push((z+9.64)/15,.5-side*t*.219);
        if(!k||!h)continue;
        const b=k*23+h,a=b-23;
        index.push(a-1,b-1,b,a-1,b,a);
      }
    }
    mesh(root,surface(pts,uv,index),p.plain);
    // Inside of the lower fairing, sealing the gap between the two nacelles.
    loft(root,p.plain,[
      [-4.215,.2,.223,.62,.495*side,.57],[-3.575,.64,.073,.618,.786*side,.61],
      [-3.043,.754,.038,.602,.869*side,.56],[-1.723,.763,-.019,.49,.913*side,.68],
      [-.317,.822,-.067,.376,.947*side,.684],[1.435,.925,-.213,.29,.962*side,.689],
      [2.954,.865,-.263,.089,.963*side,.69],[4.03,.551,-.297,.034,1.314*side,.751],
      [4.31,.285,-.343,-.092,1.562*side,.756],[4.47,.192,-.335,-.112,1.611*side,.791],
      [5.338,.168,-.348,-.181,1.577*side,.842]
    ],28);
  }
  const plan=plans[p.id];
  const shape=plan.ribs as Rib[], split=plan.division;
  const inner=shape.slice(0,split+1), outer=shape.slice(split);
  const end=plan.hinge;
  for(const [g,ribs,character] of [[root,inner,"flap"],[wing,outer,"aileron"]] as const) {
    const begin=ribs[0], last=ribs[ribs.length-1];
    foil(g,mat,ribs,side,{front:.116,rear:end,uvScale:span});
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
    [1.644,3.31,5.617,-.208,.126],[1.921,3.551,5.646,-.23,.11],
    [3.687,5.749,6.64,-.511,.078],[3.89,5.971,6.353,-.548,.04],
  ]:shark?[
    [.526,2.859,4.944,.028,.138],[.948,3.084,4.871,.011,.098],
    [2.304,4.341,4.807,-.067,.046],
  ]:[
    [.524,3.383,5.237,.071,.115],[.98,3.732,5.21,.041,.084],
    [2.15,4.638,5.146,-.042,.027],
  ];
  const pivot:V=[0,horizontal[0][3],mig?4.584:shark?4.001:4.388];
  const movable=group(stab,"stabilator",pivot);
  foil(movable,p.tail,horizontal,side,{pivot,uvScale:horizontal.at(-1)![0]});
  anim.push(s=>{
    movable.rotation.x= -.406*s.pitch-(mig?.084:0)*side*s.roll;
    movable.rotation.z=s.tailFlex*side/(mig?3.89:2.3);
  });
  if(mig){
    foil(stab,p.tail,[[1.414,.873,5.434,.085,.196],[1.619,1.12,5.768,-.005,.163],
                      [1.858,1.34,5.621,-.094,.091]],side,{uvScale:2.2});
    rod(stab,p.plain,[side*1.698,.014,3.812],[side*1.72,-.218,5.575],.168,.109);
  }
}

function verticalTail(parent:T.Group,p:Paints,mig:boolean,side:number,animate:Animate[]) {
  const ribs:Rib[]=mig?[
    [-.142,1.26,5.298,1.556,.215],[.252,2.426,5.345,1.597,.178],
    [.694,3.118,5.381,1.644,.152],[1.854,4.522,5.467,1.763,.094],
    [2.572,5.21,5.582,1.837,.058],[2.617,5.298,5.512,1.84,.036],
  ]:p.id==="F-20"?[
    [.536,1.677,4.877,0,.181],[.875,2.372,4.798,0,.145],[1.484,2.832,4.678,0,.101],
    [2.625,3.547,4.329,0,.067],
  ]:[
    [.239,1.886,5.531,0,.2],[.712,2.694,5.419,0,.153],
    [1.231,3.269,5.228,0,.129],[2.49,4.111,4.832,0,.076],
  ];
  const max=ribs.at(-1)![0], split=mig?.732:.752;
  if(!mig && p.id==="F-20"){
    loft(parent,p.plain,[[1.424,.052,.698,.777],[1.564,.12,.647,.871],[3.146,.129,.64,.844],
                          [5.05,.081,.641,.806],[5.409,.009,.694,.748]],20);
  } else if(mig) {
    for(let k=0;k<3;++k) {
      const y=2.584-k*.204;
      bulb(parent,p.plain,[(1.844-.021*k)*side,y,5.476],[.076,.09,.282],14);
    }
    rod(parent,p.steel,[1.803*side,2.167,5.497],[1.803*side,2.167,5.961],.022,.008);
  }
  const mat=p.fins[side>0 ? 1:0];
  foil(parent,mat,ribs,side,{vertical:true,uvScale:max,rear:split});
  const pivot:V=[side*ribs[0][3],0,lerp(ribs[0][1],ribs[0][2],split)];
  const rudder=group(parent,"rudder",pivot);
  foil(rudder,mat,ribs,side,{vertical:true,uvScale:max,front:split+.005,pivot});
  animate.push(s=>{rudder.rotation.y=.417*s.yaw;});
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
    const a:V=[x,y,end-3.8],b:V=[x,y,end-1.06];
    rod(g,p.darkMetal,a,b,r*.938,r,28);rod(g,p.steel,b,[x,y,end],r*.889,r*.961,28);
    for(let j=0;j<9;j++)hoop(g,p.chrome,[end-3.68+j*.433,r,y-r,y+r,x],.012,-Math.PI,Math.PI,20);
    for(const side of [-1,1])rod(g,p.strut,[x+r*.85*side,y+.5*r,a[2]],[x+r*.85*side,y+.5*r,b[2]],.017);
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
    const [h,nose,main,track] = spec.contact_m;
    anim.push(landingGear(parts[Part.NoseGear],p,mig,0,[0,0,nose],h));
    for(const [i,side] of [-1,1].entries()){
      engines(parts,p,mig,side,i,anim);
      liftingSurfaces(parts,p,mig,side,i,anim);
      if(mig || i===0) verticalTail(parts[Part.FinL+i],p,mig,side,anim);
      anim.push(landingGear(parts[Part.GearL+i],p,mig,i+1,[side*track,0,main],h));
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
        const airbrake=group(parts[Part.Center],"airbrake",[side*.561,-.435,-1.244]);
        box(airbrake,p.belly,[0,0,.43],[.42,.032,.861],.015);
        for(let k=-1;k<=1;k++) box(airbrake,p.frame,[.117*k,.027,.426],[.022,.029,.736]);
        anim.push(s=>{airbrake.rotation.x=s.speedBrake*.91;});
      }
    }
    if(mig)for(const side of [-1,1]){
      const airbrake=group(parts[Part.Tail],"dorsal brake",[0,side*.133-.197,3.52]);
      box(airbrake,p.plain,[0,0,.715],[.625,.052,1.459],.021);
      for(let k=-1;k<=1;k++) box(airbrake,p.darkMetal,[.219*k,-side*.037,.706],[.048,.046,1.276]);
      anim.push(s=>{airbrake.rotation.x=side*(.073-s.speedBrake*.935);});
    }
    exposedStructure(parts,p,id);
    batch(this.root);
    this.pose(parked());
  }
  pose(s:JetPose){for(const update of this.animate) update(s);}
}
