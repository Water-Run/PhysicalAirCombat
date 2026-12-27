// SPDX-License-Identifier: GPL-3.0-or-later
// Original museum-inspired J-12 exterior. The intake, wing and tail stations
// are fitted to the revised prototype, in the common right/up/aft coordinates.
import * as T from "three";
import {batch,box,bulb,clamp,disc,foil,group,hoop,lerp,line,loft,ring,rod,
        sectionPoint,smooth,station,tau,verticalHinge,type Station,type Rib,type V} from "./geometry";
import {handed,noseWell,openWell,stationBottomY,wingBottomY} from "./bays";
import {equipment} from "./aircraft";
import {ejectionSeat,jetPipe,landingGear,type Animate,type JetPose} from "./mechanics";
import {Paints} from "./livery";
import {smoothLoft} from "./sections";
import profiles from "../../data/fleet.json";
import body from "../../data/shells/J-12.json";

const spec=profiles["J-12"], plan=spec.plan;
const wing=plan.ribs as Rib[];
const outline=body.barrel as Station[], rows=smoothLoft(outline,4);
const limits:[number,number]=[rows[0][0],rows.at(-1)![0]];
const arc:[number,number]=[-Math.PI/2,Math.PI/2];
const names=["centre barrel","forward body","rear cone","left root","right root","left wing",
  "right wing","WP-6B","reserve","left tailplane","right tailplane","fin","reserve fin",
  "nose strut","port strut","starboard strut"];

function underside(x:number,z:number){
  const fuselage=stationBottomY(rows,x,z);
  const panel=wingBottomY(wing,Math.abs(x),z);
  const skin=Math.min(fuselage??1.,panel??1.);
  if(z<0.)return skin;
  const u=Math.abs(x);
  const margin=Math.abs(z-.547);
  const tyre=smooth((.474-Math.hypot(u-.422,margin))/.216);
  const arm=smooth((.433-margin)/.218)*smooth((1.357-u)/.156)*smooth((u-.23)/.161);
  const enclosed=Math.min(skin,-.357+.027*clamp((u-.553)/.611));
  return lerp(skin,enclosed,Math.max(tyre,arm));
}

export class Nanchang {
  readonly root=new T.Group();
  readonly parts=names.map(k=>group(this.root,k));
  readonly eye:V=[0,spec.eye_m[2],spec.eye_m[0]];
  readonly p=new Paints("J-12","strait",{swatch:"nanchang",body:"01",fin:"",sub:""});
  readonly animate:Animate[]=[];

  constructor(){
    this.root.name="J-12";
    this.fuselage();
    this.inlet();
    this.cabin();
    this.tail();
    const [height,nose,main,track]=spec.contact_m;
    this.animate.push(landingGear(this.parts[13],this.p,false,0,[0,0,nose],height,underside));
    for(const [i,s] of [-1,1].entries()){
      this.surface(i,s);
      this.animate.push(landingGear(this.parts[14+i],this.p,false,1+i,[s*track,0,main],height,underside));
    }
    equipment(this.parts,this.p,"J-12");
    batch(this.root);
  }
  pose(state:JetPose){for(const update of this.animate)update(state);}

  fuselage(){
    const [center,fore,aft]=this.parts,p=this.p;
    const [a,b]=body.seams.map(v=>rows.findIndex(row=>row[0]===v));
    const front=loft(fore,p.body,rows.slice(0,a+1),56,undefined,undefined,limits);
    const mid=loft(center,p.body,rows.slice(a,b+1),56,undefined,undefined,limits);
    loft(aft,p.body,rows.slice(b),56,undefined,undefined,limits);
    openWell(front,[[-.181,-.765,-3.973],[.181,-.156,-2.221]],true);
    noseWell(this.parts[13],p,false,[[-.18,-.393,-3.973],[.18,.108,-2.223]],-.361);
    for(const mesh of [front,mid])openWell(mesh,[[-.293,.13,-3.668],[.293,.76,-2.459]]);
    for(const s of [-1,1]){
      openWell(mid,handed(s,[.216,-.711,.109],[1.349,-.207,1.031]),true);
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
    const spine:Station[]=[[-2.164,.224,.419,.826],[-1.651,.237,.428,.8],[-.748,.202,.39,.721],
      [.464,.16,.42,.682],[1.144,.111,.434,.64],[2.468,.074,.347,.568],[3.1,.018,.399,.509]];
    loft(center,p.body,smoothLoft(spine,4),28,undefined,undefined,limits);
    const beacon=group(center,"beacon",[0,.746,-.796]);
    bulb(beacon,p.red,[0,0,0],[.037,.027,.052],12);
    const fin=group(aft,"ventral keel");
    const sections:Station[]=[[2.363,.016,-.429,-.38],[3.332,.044,-.581,-.29],[4.058,.036,-.504,-.25],[4.295,.012,-.305,-.262]];
    loft(fin,p.plain,sections,18);
    const brake=group(this.parts[2],"airbrake",[0,-.424,2.503]);
    loft(brake,p.belly,[[0,.162,-.012,.047],[.064,.203,-.01,.062],
      [.61,.182,.022,.079],[.694,.136,.038,.087]],22);
    for(const s of [-1,1])rod(brake,p.darkMetal,[s*.13,.035,.018],[s*.11,.078,.635],.014);
  }

  inlet(){
    const p=this.p,fore=this.parts[1];
    const lip:Station[]=[outline[0],[-5.686,.338,-.305,.37],[-5.691,.327,-.295,.36],
      [-5.666,.321,-.289,.354],[-5.602,.315,-.282,.348]];
    loft(fore,p.steel,lip,64);
    const wall=group(fore,"intake duct");
    loft(wall,p.darkMetal,[lip.at(-1)!,[-5.087,.309,-.271,.339],
      [-4.604,.277,-.249,.307],[-4.041,.238,-.212,.263]].reverse() as Station[],48);
    disc(wall,p.cavity,[0,.025,-4.041],.245,48).rotation.y=Math.PI;
    const fan=group(wall,"front fan",[0,.025,-4.116]);
    for(let j=0;j<20;++j){
      const a=j*tau/20;
      rod(fan,p.frame,[.036*Math.cos(a),.036*Math.sin(a),0],
          [.223*Math.cos(a+.207),.223*Math.sin(a+.207),.04],.011,.016,8);
    }
    rod(wall,p.radome,[0,.019,-4.102],[0,.027,-5.729],.128,.048,32);
    for(let j=0;j<3;j++){
      const a=tau*j/3;
      rod(wall,p.steel,[.059*Math.sin(a),.032+.059*Math.cos(a),-5.42],
        [.325*Math.sin(a),.033+.325*Math.cos(a),-5.196],.009,.015,9);
    }
    rod(fore,p.steel,[0,.393,-5.426],[0,.396,-5.732],.034,.017);
    rod(fore,p.darkMetal,[0,.39,-5.731],[0,.391,-6.615],.017,.0095);
    rod(fore,p.chrome,[0,.391,-6.615],[0,.391,-7.056],.0095,.004,10);
  }

  cabin(){
    const p=this.p,front=this.parts[1];
    const segments:Station[]=[[-4.08,.047,.509,.596],[-3.863,.198,.415,.719],
      [-3.637,.288,.297,.882],[-3.431,.333,.182,.997],[-3.241,.346,.13,1.055],
      [-3.053,.348,.126,1.073],[-2.786,.321,.182,1.021],
      [-2.424,.273,.264,.93],[-2.16,.225,.398,.843]];
    const pivot:V=[0,.623,-2.16];
    const canopy=group(front,"canopy hinge",pivot);
    for(const move of [false,true]){
      const carrier=group(move?canopy:front,move?"bubble canopy":"windscreen");
      const source=move?segments.slice(3):segments.slice(0,4);
      const shift:V=move?pivot:[0,0,0];
      const glass=p.glass.clone();
      glass.opacity=.47;glass.color.set("#5c675d");
      loft(carrier,glass,smoothLoft(source,5),40,arc,shift);
      for(const rib of [source[0],source.at(-1)!]){
        const path:V[]=[];
        for(let k=0;k<=36;k++){
          const [x,y,z]=sectionPoint(rib,Math.PI*(k/36-.5));
          path.push([x,y-shift[1],z-shift[2]]);
        }
        line(carrier,p.black,path,.027,8,1);
        line(carrier,p.plain,path.map(([x,y,z])=>[1.018*x,y+.009,z] as V),.022,8,1);
      }
    }
    for(const s of [-1,1]){
      const path=segments.map(([z,w,lo,hi])=>[s*w,(lo+hi)*.5,z] as V);
      line(front,p.steel,path,.031,10,3);
      line(front,p.plain,path.map(([x,y,z])=>[x,y-.022,z] as V),.033,10,3);
      box(front,p.seat,[s*.295,.411,-3.086],[.052,.374,1.269],.016);
    }
    box(front,p.black,[0,.469,-3.618],[.553,.181,.221],.022);
    box(front,p.frame,[0,.417,-2.466],[.504,.362,.172],.035);
    ejectionSeat(front,p,this.eye,false,true);
  }

  surface(index:number,s:number){
    const p=this.p,root=this.parts[3+index],tip=this.parts[5+index];
    const mat=p.wings[index],seam=plan.division;
    const point=(rib:Rib,u:number):V=>[s*rib[0],rib[3],lerp(rib[1],rib[2],u)];
    const fairing:Station[]=[[-.477,.087,-.237,-.088,s*.463],[-.013,.246,-.356,-.02,s*.611,.72],
      [.416,.309,-.388,-.032,s*.61,.712],[.989,.287,-.376,-.064,s*.575,.71],
      [1.17,.202,-.318,-.096,s*.569],[1.422,.053,-.221,-.126,s*.508]];
    const fair=loft(root,p.plain,smoothLoft(fairing,3),32);
    openWell(fair,handed(s,[.216,-.71,.109],[1.349,-.206,1.031]),true);
    for(const k of [0,1]){
      const part=k?tip:root,ribs=k?wing.slice(seam):wing.slice(0,seam+1);
      const main=foil(part,mat,ribs,s,{front:0,rear:plan.hinge-.002,uvScale:3.596,depthUV:5.2});
      if(!k)openWell(main,handed(s,[.216,-.711,.109],[1.349,-.171,1.031]),true);
      const start=point(ribs[0],plan.hinge);
      const joint=group(part,k?"aileron":"flap",start);
      joint.userData.axis=new T.Vector3(...point(ribs.at(-1)!,plan.hinge)).sub(new T.Vector3(...start)).normalize().toArray();
      joint.userData.hinge=plan.hinge;
      foil(joint,mat,ribs,s,{front:plan.hinge+.001,rear:1.,pivot:start,uvScale:3.596,depthUV:5.2});
      const structure=group(part,"airframe frames");
      structure.userData.internals=true;
      for(let i=0;i<ribs.length-1;i++){
        const a=ribs[i],b=ribs[i+1];
        for(const u of [.227,.633])rod(structure,p.steel,point(a,u),point(b,u),.08*a[4],.075*b[4],8);
        rod(structure,p.frame,point(a,.123),point(a,.743),a[4]*.067,a[4]*.059,8);
      }
    }
    const cap=group(tip,"tip",point(wing.at(-1)!,.37));
    cap.userData.followsWing=true;
    const lamp=group(cap,"lamp");
    bulb(lamp,index?p.starboard:p.port,[0,0,0],[.022,.025,.053],12);
    const bearing=body.tailPin;
    const at:V=[s*bearing[0],bearing[1],bearing[2]];
    const joint=group(this.parts[9+index],"stabilator",at);
    joint.userData.axis=new T.Vector3(1,s*body.tailSlope,0).normalize().toArray();
    foil(joint,p.tail,body.tailplane as Rib[],s,{pivot:at,uvScale:1.96});
    rod(this.parts[2],p.steel,[s*.32,.022,at[2]],[s*.539,.016,at[2]],.059,.05,24);
  }

  tail(){
    const p=this.p,base=this.parts[11],motor=this.parts[7];
    const [fraction,low,high]=body.rudder;
    verticalHinge(base,p.fins[0],p.steel,body.fin as Rib[],1,fraction,low,high,[3.363,4.754]);
    const fairing:Station[]=[[1.177,.066,.521,.639],[1.769,.123,.456,.677],
      [3.262,.132,.324,.638],[4.032,.14,.272,.579],[4.392,.091,.306,.486],
      [4.451,.003,.37,.378]];
    loft(base,p.plain,smoothLoft(fairing,3),24);
    const duct=group(motor,"turbine");
    duct.userData.internals=true;
    for(const [z,r] of [[1.638,.274],[2.23,.346],[2.868,.354],[3.535,.301]])
      rod(duct,p.heat,[0,.062,z-.28],[0,.062,z+.26],r*.94,r,24);
    for(let k=0;k<6;k++)ring(duct,p.steel,[0,.062,2.44+k*.148],.352,.014,32);
    const sleeve=group(motor,"tailpipe socket");
    rod(sleeve,p.darkMetal,[0,.062,4.225],[0,.062,4.388],.362,.335,56,true);
    rod(sleeve,p.steel,[0,.062,4.388],[0,.062,4.401],.335,.308,56,true);
    this.animate.push(jetPipe(motor,p,false,-1,[0,.062,4.343]));
  }
}
