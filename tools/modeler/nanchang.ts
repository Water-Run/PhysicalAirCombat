// SPDX-License-Identifier: GPL-3.0-or-later
// Original museum-inspired J-12 exterior. The intake, wing and tail stations
// are fitted to the revised prototype, in the common right/up/aft coordinates.
import * as T from "three";
import {batch,box,bulb,color,disc,foil,clearEnds,group,hoop,lerp,line,loft,mesh,quad,ring,rod,surface,
        sectionPoint,smooth,station,tau,verticalHinge,type Station,type Rib,type V,boxEnd} from "./geometry";
import {beside,RUDDER,socket,tailRoot,tongue} from "./travel";
import {handed,noseWell,openWell,stationBottomY,wingBottomY,wingBayRoof,wingBayWalls} from "./bays";
import {equipment} from "./aircraft";
import {prototypeLeg} from "./nanchang_gear";
import {ejectionSeat,jetPipe,type Animate,type JetPose} from "./mechanics";
import {Paints} from "./livery";
import {smoothLoft} from "./sections";
import profiles from "../../data/fleet.json";
import body from "../../data/shells/J-12.json";

const spec=profiles["J-12"], plan=spec.plan;
const wing=plan.ribs as Rib[];
const outline=body.barrel as Station[], rows=smoothLoft(outline,4);
const limits:[number,number]=[rows[0][0],rows.at(-1)![0]];
const aluminum=color("#aeb2b3",.365,.655),anodized=color("#78817d",.464,.666);
const dielectric=color("#39594b",.508,.084);
const primer=color("#9d9e66",.622,.224);
const railGray=color("#969689",.444,.574);
const jointSeal=color("#272927",.671,.11);
const centreFinish=color("#96978c",.504,.312);
const alloyDark=color("#687073",.452,.73);
const names=["centre barrel","forward body","rear cone","left root","right root","left wing",
  "right wing","WP-6B","reserve","left tailplane","right tailplane","fin","reserve fin",
  "nose strut","port strut","starboard strut"];

// Shape the wheel throat as a fair curve on the wing first, then
// intersect with the round fuselage. Taking the fuselage profile into
// the wing mesh directly produces a step at the last facet of the barrel.
function lowerGlove(x:number,z:number,skin:number){
  const u=Math.abs(x);
  if(u<.29||u>1.56||z<-.148||z>1.248)return skin;
  const q=(u-.887)/.718,t=(z-.535)/.676;
  const hull=-.341+.049*q+.035*q*q+.060*t*t;
  const blend=smooth((u-.288)/.136)*smooth((1.559-u)/.217)*
              smooth((z+.148)/.29)*smooth((1.248-z)/.239);
  const d=skin-hull;
  const radius=.024;
  const drop=d>=radius?d:d<=-radius?0:(d+radius)*(d+radius)/(4*radius);
  return skin-blend*drop;
}
function underside(x:number,z:number){
  const fuselage=stationBottomY(rows,x,z);
  const panel=wingBottomY(wing,Math.abs(x),z);
  if(panel===null)return fuselage??1.;
  const inside=lowerGlove(x,z,panel);
  if(fuselage===null)return inside;
  return Math.min(fuselage,inside);
}

export class Nanchang {
  readonly root=new T.Group();
  readonly parts=names.map(k=>group(this.root,k));
  readonly eye:V=[0,spec.eye_m[2],spec.eye_m[0]];
  readonly p=new Paints("J-12","strait",{swatch:"nanchang",body:"145",fin:"",sub:""});
  readonly animate:Animate[]=[];

  constructor(){
    this.root.name="J-12";
    this.fuselage();
    this.inlet();
    this.cabin();
    this.tail();
    this.animate.push(prototypeLeg(this.parts[13],this.p,0,underside));
    for(const [i,s] of [-1,1].entries()){
      this.surface(i,s);
      this.animate.push(prototypeLeg(this.parts[14+i],this.p,1+i,underside));
    }
    equipment(this.parts,this.p,"J-12");
    batch(this.root);
  }
  pose(state:JetPose){for(const update of this.animate)update(state);}

  fuselage(){
    const [center,fore,aft]=this.parts,p=this.p;
    const [a,b]=body.seams.map(v=>rows.findIndex(row=>row[0]===v));
    const front=loft(fore,p.body,rows.slice(0,a+1),56,undefined,undefined,limits);
    // One count of steps for all three lengths, or their outlines weave
    // through each other at the two joints.
    const mid=loft(center,p.body,rows.slice(a,b+1),56,undefined,undefined,limits);
    loft(aft,p.body,rows.slice(b),56,undefined,undefined,limits);
    openWell(front,[[-.183,-.765,-4.066],[.183,-.141,-2.274]],true);
    noseWell(this.parts[13],p,false,[[-.183,-.393,-4.066],[.183,.019,-2.274]],-.404,0.,underside,
      {deck:-.11,half:.0745,z:[-3.98,-3.512]});
    openWell(front,[[-.269,.145,-3.791],[.269,.726,-2.411]]);
    for(const s of [-1,1]){
      // Stop below the wing's upper skin, which falls towards the rear of the
      // well. One high cut opened the fuselage side above the wing. The middle
      // part leaves room for the wheel, with a slot where the strut crosses.
      for(const [from,to,top] of [[.093,.3,-.105],[.3,.45,-.098],[.45,.62,-.062],[.62,.85,-.098],[.85,.95,-.14],[.95,1.017,-.16]])
        openWell(mid,handed(s,[.156,-.711,from],[1.403,top,to]));
      const belly=sectionPoint(station(rows,-3.687),s*2.43);
      bulb(fore,p.plain,belly,[.075,.047,.409],18).rotation.z=-s*.526;
      const blade=sectionPoint(station(rows,-1.278),s*1.819);
      box(center,p.steel,blade,[.013,.113,.301],.009).rotation.z=s*.219;
      for(let j=0;j<3;++j){
        const uv=sectionPoint(station(rows,1.82+j*.081),s*1.018);
        bulb(center,p.darkMetal,uv,[.027,.043,.011],12).rotation.z=s*1.018;
      }
      for(let j=0;j<2;j++){
        const z=-4.53+j*.12,skin=sectionPoint(station(rows,z),s*1.974);
        bulb(fore,p.steel,skin,[.015,.024,.045],12);
      }
    }
    for(const [idx,r] of outline.entries()){
      if(!idx||idx===outline.length-1)continue;
      const z=r[0],part=z<body.seams[0]?fore:z>body.seams[1]?aft:center;
      const gap=z> -4.1&&z< -2.22||z>0.&&z<1.1;
      if(!gap&&idx%3==0)hoop(part,p.steel,r,.0028,-Math.PI,Math.PI,48);
      if(gap||z< -4.05||z>3.79)continue;
      const structure=group(part,"airframe frames");
      structure.userData.internals=true;
      const y=(r[2]+r[3])*.5,dy=(r[3]-r[2])*.397;
      hoop(structure,p.strut,[z,r[1]*.806,y-dy,y+dy],.013,-Math.PI,Math.PI,26);
    }
    // A long and broad spine fades into the dorsal fillet. Split the
    // longitudinal stringers at exactly the same frame as the barrel.
    const dorsal=smoothLoft(body.spine as Station[],5);
    const join=dorsal.findIndex(q=>q[0]===body.seams[1]);
    for(const [part,slice] of [[center,dorsal.slice(0,join+1)],[aft,dorsal.slice(join)]] as const){
      loft(part,p.plain,slice,40,undefined,undefined,limits);
      for(const dir of [-1,1]){
        const shoulder=slice.map(r=>sectionPoint(r,dir*.991));
        line(part,alloyDark,shoulder,.0027,5,1);
      }
    }
    for(const z of [-1.874,-1.277,.56,1.236]){
      const r=station(dorsal,z);
      hoop(center,anodized,r,.0032,-1.121,1.121,24);
    }
    // Two cooling scoops on each flank of the rear body, ahead of and behind
    // the insignia (photographs of 145 and 7112).
    for(const s of [-1,1])for(const [z,part] of [[1.42,center],[3.02,aft]] as const){
      const at=sectionPoint(station(rows,z),s*1.42);
      const scoop=group(part,"cooling scoop");
      loft(scoop,p.plain,[[z-.13,.050,at[1]-.056,at[1]+.056,at[0]+s*.012],[z-.02,.054,at[1]-.060,at[1]+.060,at[0]+s*.008],
        [z+.12,.042,at[1]-.046,at[1]+.046,at[0]-s*.006],[z+.25,.012,at[1]-.014,at[1]+.014,at[0]-s*.028]],24);
      const mouth=disc(scoop,p.cavity,[at[0]+s*.012,at[1],z-.122],1.,24);
      mouth.scale.set(.044,.050,1.);mouth.rotation.y=Math.PI;
    }
    const beacon=group(center,"beacon",[0,station(dorsal,.473)[3]-.007,.473]);
    bulb(beacon,alloyDark,[0,0,0],[.047,.021,.078],18);
    bulb(beacon,p.red,[0,.014,0],[.031,.021,.053],16);
    // Long shallow keel with a curved forebody, shared with contact_loft.
    const fin=group(aft,"ventral keel");
    foil(fin,p.belly,body.ventral as Rib[],1,{vertical:true,uvScale:3.37});
    for(const dir of [-1,1]){
      const pads=body.ventral.map(([height,start])=>[dir*.008,height,start] as V);
      line(fin,anodized,pads,.0032,6,2);
    }
    // A separate ventral panel on each side of the keel, clear of the
    // tail pivot. Positive rotation about body x moves its aft edge down.
    for(const dir of [-1,1]){
      const pin:V=[dir*.289,-.418,1.252];
      const brake=group(center,"airbrake",pin);
      const edge:Station[]=[[0,.059,-.01,.012],[.056,.106,-.012,.013],
        [.452,.108,-.009,.019],[.603,.087,-.007,.021],[.663,.035,.001,.018]];
      loft(brake,p.belly,edge,22);
      rod(center,p.steel,[pin[0]-.079,pin[1],pin[2]],[pin[0]+.079,pin[1],pin[2]],.013,.013,12);
      for(const side of [-1,1])rod(brake,anodized,[side*.064,.007,.063],[side*.066,.018,.577],.008,.006);
    }
  }

  inlet(){
    const p=this.p,fore=this.parts[1];
    const lip:Station[]=[outline[0],[-5.675,.366,-.345,.385],[-5.679,.356,-.336,.376],
      [-5.672,.35,-.33,.37],[-5.622,.348,-.328,.368]];
    loft(fore,aluminum,lip.slice().reverse(),80,undefined,undefined,limits);
    const wall=group(fore,"intake duct");
    const shell:Station[]=[lip.at(-1)!,[-5.34,.344,-.324,.364],[-4.98,.341,-.321,.361],
      [-4.492,.326,-.298,.339],[-4.081,.295,-.23,.315]];
    loft(wall,p.darkMetal,smoothLoft(shell,5).reverse(),80);
    disc(wall,p.cavity,[0,.042,-4.082],.298,56).rotation.y=Math.PI;
    // The museum machine numbered 145 has a pronounced centrebody.
    // It leaves a dark annulus around its shoulder. The high boom on
    // the white 01 and its diametral intake plate belong to another fit.
    const cone=group(wall,"centrebody");
    const fair:Station[]=[[-5.864,.004,.016,.024],[-5.817,.04,-.02,.06],
      [-5.742,.088,-.068,.108],[-5.635,.146,-.126,.166],[-5.543,.184,-.164,.204],
      [-5.427,.212,-.192,.232],[-5.311,.219,-.199,.239]];
    loft(cone,centreFinish,smoothLoft(fair,4),60);
    ring(cone,alloyDark,[0,.02,-5.316],.218,.003,56);
    loft(cone,p.darkMetal,[fair.at(-1)!,[-4.97,.211,-.191,.231],[-4.361,.118,-.079,.157]],48);
    for(const s of [-1,1]){
      const support:Station[]=[[-5.303,.004,.223,.365],[-5.259,.014,.224,.369],
        [-5.102,.017,.216,.363],[-4.983,.004,.222,.353]];
      const plate=group(wall,"intake brace");
      if(s<0){plate.rotation.z=Math.PI;plate.position.y=.04;}
      loft(plate,alloyDark,support,20);
    }
    const fan=group(wall,"front fan",[0,.042,-4.164]);
    for(let j=0;j<28;j++){
      const a=tau*j/28;
      const pt=(r:number,d:number,z:number):V=>[r*Math.cos(a+d),r*Math.sin(a+d),z];
      quad(fan,anodized,[pt(.074,0,-.028),pt(.253,.18,-.021),pt(.251,.345,.049),pt(.074,.21,.023)]);
    }
    rod(fan,alloyDark,[0,0,-.225],[0,0,.052],.118,.079,32);
    // Instrument boom in the lower quadrant (7112 flight photograph).
    const pickup=group(fore,"pitot head");
    const start:V=[0,-.365,-5.504];
    rod(pickup,aluminum,start,[0,-.402,-5.744],.035,.021,18);
    rod(pickup,p.steel,[0,-.402,-5.744],[0,-.418,-6.713],.019,.011,16);
    rod(pickup,p.chrome,[0,-.418,-6.713],[0,-.427,-7.111],.011,.004,10);
    for(const x of [-.024,.024])rod(pickup,anodized,[x,-.333,-5.484],[0,-.398,-5.7],.005);
  }

  cabin(){
    const p=this.p,front=this.parts[1];
    nanchangGlazing(front,p,false);
    for(const dir of [-1,1]){
      box(front,p.seat,[dir*.288,.377,-3.083],[.062,.38,1.12],.013);
      const console=group(front,"side console",[dir*.272,.512,-3.165]);
      for(let n=0;n<8;n++)box(console,n===2?p.red:p.frame,[0,.04,.094*n-.339],[.035,.035,.056],.006);
    }
    const deck=group(front,"instrument coaming");
    box(deck,p.frame,[0,.423,-3.765],[.468,.221,.081],.022);
    box(deck,p.frame,[0,.387,-2.418],[.468,.272,.098],.024);
    box(deck,p.black,[0,.532,-3.661],[.519,.213,.314],.032);
    for(const x of [-.155,-.078,0,.078,.155]){
      for(const y of [.493,.572]){
        disc(deck,p.darkMetal,[x,y,-3.499],.036,18);
        ring(deck,p.steel,[x,y,-3.498],.036,.003,18);
        rod(deck,p.strut,[x,y,-3.496],[x+.012,y+.015,-3.496],.0018);
      }
    }
    box(deck,p.darkMetal,[0,.675,-3.654],[.137,.096,.146],.017);
    box(deck,p.glass,[0,.759,-3.61],[.139,.11,.006],.003).rotation.x=-.356;
    box(front,p.frame,[0,.421,-2.382],[.481,.33,.132],.033);
    ejectionSeat(front,p,this.eye,false,true);
  }

  surface(index:number,s:number){
    const p=this.p,root=this.parts[3+index],tip=this.parts[5+index];
    const mat=p.wings[index],seam=plan.division;
    const point=(rib:Rib,u:number):V=>[s*rib[0],rib[3],lerp(rib[1],rib[2],u)];
    const fixed=wing.findIndex(r=>r[0]===plan.flap_start_m);
    if(fixed<1 || fixed>=seam)throw new Error("J-12 flap span must meet a structural rib");
    // The leg bay is in the fixed inboard trailing panel. A full flap
    // swinging through the undercarriage cutout cannot be supported here.
    const fillet=foil(root,mat,wing.slice(0,fixed+1),s,{uvScale:3.596,depthUV:5.2,
      underside:lowerGlove});
    const positions=fillet.geometry.getAttribute("position");
    const normals=fillet.geometry.getAttribute("normal");
    for(let i=0;i<positions.count;i++){
      if(normals.getY(i)<.14)continue;
      const x=Math.abs(positions.getX(i)),z=positions.getZ(i);
      // The folded tyre is flat below the barrel shoulder. Blend the
      // 40 mm clearance into the neighbouring root ribs on both axes.
      const blend=smooth((1.178-x)/.434)*smooth((z+.115)/.493)*smooth((1.185-z)/.424);
      const y=positions.getY(i);
      positions.setY(i,y+blend*.087);
    }
    fillet.geometry.computeVertexNormals();
    openWell(fillet,handed(s,[.156,-.711,.093],[1.403,.006,1.017]),true);
    // Trim the buried endplate where the wing root and fuselage bays meet.
    openWell(fillet,handed(s,[.157,-.718,.096],[.47,.074,1.014]));
    wingBayRoof(root,fillet,handed(s,[.156,-.711,.093],[1.403,.006,1.017]),p.strut);
    wingBayWalls(root,fillet,handed(s,[.156,-.711,.093],[1.403,.006,1.017]),p.strut);
    for(const k of [0,1]){
      const part=k?tip:root,ribs=k?wing.slice(seam):wing.slice(fixed,seam+1);
      foil(part,mat,ribs,s,{...socket("J-12",k?"aileron":"flap",plan.hinge),uvScale:3.596,depthUV:5.2});
      const start=point(ribs[0],plan.hinge);
      const joint=group(part,k?"aileron":"flap",start);
      joint.userData.axis=new T.Vector3(...point(ribs.at(-1)!,plan.hinge)).sub(new T.Vector3(...start)).normalize().toArray();
      joint.userData.hinge=plan.hinge;
      foil(joint,mat,clearEnds(ribs),s,{...tongue("J-12",k?"aileron":"flap",plan.hinge),free:beside("J-12",k?"aileron":"flap"),pivot:start,uvScale:3.596,depthUV:5.2});
      for(let i=1;i<ribs.length;i++){
        rod(part,p.darkMetal,point(ribs[i-1],plan.hinge),point(ribs[i],plan.hinge),.0085,.0055,10);
      }
      const structure=group(part,"airframe frames");
      structure.userData.internals=true;
      const frames=k?ribs:wing.slice(0,seam+1);
      for(let i=0;i<frames.length-1;i++){
        const a=frames[i],b=frames[i+1].slice() as Rib;
        if(k && i===frames.length-2)b[0]-=.009;
        // The spar flanges and rib webs remain visible through actual
        // damage. Keep the lower chord above the inboard wheel cut.
        for(const u of [.165,.625]){
          const da=a[4]*.19,db=b[4]*.19;
          const inner=point(a,u),outer=point(b,u);
          const offset=(q:V,y:number):V=>[q[0],q[1]+y,q[2]];
          const beam=[offset(inner,da),offset(outer,db),offset(outer,-db),offset(inner,-da)] as [V,V,V,V];
          quad(structure,primer,beam);
          for(const h of [-1,1])rod(structure,p.steel,offset(inner,h*da),offset(outer,h*db),.051*a[4],.041*b[4],8);
        }
        rod(structure,p.frame,point(a,.113),point(a,boxEnd(a,plan.hinge)),a[4]*.077,a[4]*.062,8);
        for(let j=1;j<=3;j++){
          const f=.25*j;
          const rib=a.map((v,m)=>lerp(v,b[m],f)) as Rib;
          rod(structure,primer,point(rib,.161),point(rib,.65),rib[4]*.047,rib[4]*.047,6);
        }
      }
    }
    // Fitted thin outboard fence, like the short crown visible in the
    // oblique 03 view. End it ahead of the first moving aileron station.
    const atFence=plan.fence_m;
    const j=wing.findIndex(r=>r[0]>atFence);
    const a=wing[j-1],b=wing[j],t=(atFence-a[0])/(b[0]-a[0]);
    const section=a.map((v,i)=>lerp(v,b[i],t)) as Rib;
    const fence=group(tip,"wing fence");
    const ht=(u:number)=>section[4]*(1.49*Math.sqrt(u)-.63*u-1.758*u*u+1.421*u**3-.5075*u**4+.012);
    const crown:Station[]=[];
    for(const [u,y] of [[.0001,.008],[.003,.021],[.016,.054],[.048,.081],[.106,.101],
      [.18,.105],[.273,.101],[.41,.081],[.55,.059],[.646,.036],[.691,.017],[.706,.006]]){
      const surfaceY=section[3]+ht(u);
      crown.push([lerp(section[1],section[2],u),.0054,surfaceY-.006,surfaceY+y,s*atFence,.379]);
    }
    loft(fence,p.plain,smoothLoft(crown,3),16);
    line(fence,aluminum,crown.slice(2).map(r=>[s*atFence,r[3],r[0]] as V),.0064,8,3);
    for(const dir of [-1,1]){
      line(fence,anodized,crown.slice(3,-1).map(r=>[s*atFence+dir*.006,r[2]+.008,r[0]] as V),.0057,7,2);
    }
    // Shallow gun-port fairings on both sides at the roots. Open
    // muzzles and rear blister are continuous with the barrel.
    const rootLip=group(root,"root fairing");
    const tube:Station[]=[[-2.702,.047,-.252,-.157,s*.546],[-2.578,.075,-.278,-.145,s*.563],
      [-2.236,.103,-.284,-.117,s*.591],[-1.922,.124,-.268,-.109,s*.615],
      [-1.495,.131,-.259,-.101,s*.694],[-1.121,.081,-.229,-.144,s*.717]];
    loft(rootLip,p.plain,smoothLoft(tube,5),30);
    rod(rootLip,p.heat,[s*.546,-.2045,-2.711],[s*.546,-.2045,-2.616],.046,.05,24,true);
    disc(rootLip,p.cavity,[s*.546,-.2045,-2.709],.044,28).rotation.y=Math.PI;
    ring(rootLip,aluminum,[s*.546,-.2045,-2.71],.044,.004,26);
    const crownRib=group(root,"upper fairing");
    loft(crownRib,p.plain,smoothLoft([[-1.621,.009,-.088,-.074,s*.975],
      [-1.429,.052,-.112,-.049,s*1.017],[-.959,.072,-.12,-.016,s*1.095],
      [-.393,.06,-.112,-.023,s*1.173],[.028,.023,-.091,-.073,s*1.226]],4),20);
    const cap=group(tip,"tip",point(wing.at(-1)!,.37));
    cap.userData.followsWing=true;
    const lamp=group(cap,"lamp");
    bulb(lamp,index?p.starboard:p.port,[0,0,0],[.022,.025,.053],12);
    const bearing=body.tailPin;
    const at:V=[s*bearing[0],bearing[1],bearing[2]];
    const joint=group(this.parts[9+index],"stabilator",at);
    joint.userData.axis=new T.Vector3(1,s*body.tailSlope,0).normalize().toArray();
    const fit=tailRoot([this.parts[0],this.parts[2]],s,at,body.tailplane as Rib[]);
    foil(joint,p.tail,fit.ribs,s,{root:fit.root,pivot:at,uvScale:1.96});
    rod(this.parts[2],p.steel,[s*.302,.048,at[2]],[s*.605,.046,at[2]],.059,.044,24);
    const fixedTip=group(this.parts[2],"tail bearing");
    rod(fixedTip,p.darkMetal,[s*.431,.048,at[2]],[s*.478,.046,at[2]],.068,.062,24);
  }

  tail(){
    const p=this.p,base=this.parts[11],motor=this.parts[7];
    const [fraction,low,high]=body.rudder;
    verticalHinge(base,p.fins[0],p.steel,body.fin as Rib[],1,fraction,low,high,[3.363,4.754],undefined,RUDDER);
    const fairing:Station[]=[[1.603,.031,.557,.672],[1.995,.12,.472,.717],
      [3.122,.146,.403,.694],[3.853,.143,.37,.651],[4.16,.13,.36,.621],
      [4.347,.078,.397,.551],[4.393,.004,.459,.471]];
    loft(base,p.plain,smoothLoft(fairing,4),28);
    // Two antenna panels and the round rear housing have their own
    // finish so polished metal is not carried onto the dielectric.
    const cap=group(base,"fin cap");
    const tip=body.fin.at(-1)!;
    loft(cap,dielectric,[[tip[1]-.031,.008,2.302,2.322],[tip[1]+.036,.014,2.3,2.343],
      [tip[2]-.088,.019,2.301,2.351],[tip[2]-.011,.004,2.306,2.322]],22);
    ring(base,alloyDark,[0,.491,4.146],.128,.008,38);
    for(const z of [3.266,3.473])ring(base,anodized,[0,.540,z],.139,.005,32);
    const duct=group(motor,"turbine");
    duct.userData.internals=true;
    for(const [z,r] of [[1.638,.274],[2.23,.346],[2.868,.354],[3.535,.301]])
      rod(duct,p.heat,[0,.062,z-.28],[0,.062,z+.26],r*.94,r,24);
    for(let k=0;k<6;k++)ring(duct,p.steel,[0,.062,2.44+k*.148],.352,.014,32);
    const sleeve=group(motor,"tailpipe socket");
    // The rear cover extends over the pipe as far as its rolled edge.
    // Leave an annular clearance around the moving petals.
    loft(sleeve,aluminum,[[4.35,.3935,-.331,.4545],[4.368,.385,-.323,.447],[4.427,.384,-.322,.446],
      [4.646,.372,-.31,.434],[4.761,.358,-.296,.42],[4.783,.354,-.292,.416]],72);
    loft(sleeve,p.heat,[[4.783,.354,-.292,.416],[4.789,.342,-.280,.404],
      [4.775,.337,-.275,.399],[4.506,.333,-.271,.395],[4.418,.311,-.249,.373]],72);
    for(const [z,r] of [[4.366,.392],[4.695,.367],[4.752,.359]])
      ring(sleeve,p.steel,[0,.062,z],r,.0038,64);
    this.animate.push(jetPipe(motor,p,-1,[0,.062,4.343]));
  }
}

// Common framed hood, fixed windscreen and sill for the external model
// and the pilot view. The datum is the aircraft, not the camera.
export function nanchangGlazing(front:T.Group,p:Paints<"J-12">,internal:boolean){
    const sections=body.hood as Station[],canopyRows=smoothLoft(sections,6);
    const joint=sections[3][0],end=sections.at(-1)!;
    const pivot:V=[0,end[3],end[0]-.029];
    const canopy=group(front,"canopy hinge",pivot);
    const sill=group(front,"canopy sill");
    const glass=p.glass.clone();
    glass.opacity=internal?.092:.402;glass.color.set("#6d8079");
    const fixed=station(canopyRows,joint-.027);
    const first=station(canopyRows,joint+.027);
    const last=station(canopyRows,end[0]-.043);
    // Rake the front arch away from the moving lower corners. At the
    // rear the hinge is above the glass, so the rim lifts clear of the
    // spine instead of swinging through its foremost frame.
    const local=(r:Station,t:number,shift:V):V=>{
      const [x,y,z]=sectionPoint(r,t);
      const weight=smooth(1-Math.abs(z-sections[3][0])/.774);
      return [x-shift[0],y-shift[1],z-.102*Math.cos(t)*weight-shift[2]];
    };
    for(const rear of [false,true]){
      const parent=group(rear?canopy:front,rear?"bubble canopy":"windscreen");
      const slice=rear?[first,...canopyRows.filter(r=>r[0]>first[0]&&r[0]<last[0]),last]:
        [...canopyRows.filter(r=>r[0]<fixed[0]),fixed];
      const shift:V=rear?pivot:[0,0,0];
      const coords:number[]=[],uv:number[]=[],idx:number[]=[];
      const columns=48;
      for(const [i,r] of slice.entries())for(let k=0;k<=columns;k++){
        coords.push(...local(r,Math.PI*(k/columns-.5),shift));
        uv.push(k/columns,i/(slice.length-1));
        if(!i||!k)continue;
        const n=i*(columns+1)+k,b=n-columns-1;
        idx.push(b-1,n-1,n,b-1,n,b);
      }
      mesh(parent,surface(coords,uv,idx),glass);
      for(const rib of [slice[0],slice.at(-1)!]){
        const rim=Array.from({length:49},(_,k)=>local(rib,Math.PI*(k/48-.5),shift));
        const back=rear && rib===slice.at(-1);
        // The bright rim stands well out of the seal. Two tubes on nearly the
        // same axis cross at a shallow angle and show a ragged edge.
        line(parent,jointSeal,rim,back?.021:.017,10,1);
        const out=back?.013:.010;
        line(parent,railGray,rim.map(([x,y,z])=>[x*(1.+2.75*out),y+out,z] as V),out,10,1);
      }
      for(const dir of [-1,1]){
        const sillPath=slice.map(r=>local(r,dir*Math.PI/2,shift));
        line(parent,jointSeal,sillPath,.016,10,1);
        line(parent,p.plain,sillPath.map(([x,y,z])=>[x,y-.011,z] as V),.011,10,1);
      }
    }
    const back=group(sill,"rear pressure frame");
    const middle=(end[2]+end[3])*.5,high=(end[3]-end[2])*.5;
    const face=disc(back,p.frame,[0,middle,end[0]-.003],1.,52);
    face.scale.set(end[1]-.001,high-.001,1.);
    face.rotation.y=Math.PI;
    hoop(back,jointSeal,[end[0]-.01,end[1]+.002,end[2]-.003,end[3]-.001],.008,-Math.PI*.5,Math.PI*.5,48);
    const closure=[fixed,first].map(([z,w,b,t])=>[z,w-.026,b+.026,t-.026] as Station);
    const seam=loft(sill,jointSeal,closure,48,[-Math.PI*.5,Math.PI*.5]);
    const points=seam.geometry.attributes.position;
    for(let i=0;i<points.count;i++){
      const row=closure[Math.floor(i/49)],a=Math.PI*(i%49/48-.5);
      points.setZ(i,local(row,a,[0,0,0])[2]);
    }
    seam.geometry.computeVertexNormals();
    for(const s of [-1,1]){
      rod(back,anodized,[s*.045,end[3]-.084,end[0]-.011],[s*.046,end[3]-.003,pivot[2]],.012,.007,14);
      rod(canopy,p.steel,[s*.022,0,0],[s*.064,0,0],.009,.009,15);
    }
    // The outside sill skirt is a closed loft. Its hollow interior is
    // formed separately by the thin return in the pilot view.
    if(internal){
      for(let i=-7;i<=7;i++){
        const a=i*Math.PI/17;
        const [x,y,z]=local(fixed,a,[0,0,0]);
        rod(front,anodized,[x,y,z+.014],[x,y,z+.021],.0048,.0041,12);
        rod(front,p.steel,[x-.0023,y-.001,z+.021],[x+.0023,y+.001,z+.021],.00049);
      }
      return;
    }
    for(const dir of [-1,1]){
      const trim=canopyRows.map(r=>local(r,dir*Math.PI/2,[0,0,0]));
      // Carry the edge of the glazing down onto the pressure shell. The
      // tub is open above the pilot. Its two lips stay fixed as the hood
      // lifts off the rear trunnions.
      const apron=group(sill,"sill skirt");
      const contour=canopyRows.map(([z,w,lo,hi])=>{
        const y=(lo+hi)*.5;
        const half=Math.min(.082,.014+w*.187);
        const depth=lerp(.136,.241,smooth((z+4.191)/.44));
        return [z,half,y-depth,y-.033,dir*(w-.041),.36] as Station;
      });
      loft(apron,p.plain,contour,28);
      for(const [i,[x,y,z]] of trim.entries()){
        if(i%4===0 && i>9 && i<trim.length-2)
          bulb(apron,anodized,[x+dir*.016,y-.047,z],[.004,.006,.006],8);
      }
      // A bead on top of the skirt, with the seal beside it.
      line(sill,aluminum,trim.map(([x,y,z])=>[x,y-.037,z] as V),.010,8,1);
      line(sill,jointSeal,trim.map(([x,y,z])=>[x*.955,y-.028,z] as V),.0075,8,1);
    }
}
