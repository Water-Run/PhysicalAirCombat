// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {forwardSkin,noseOpening,openWell} from "./bays";
import {box,bulb,color,group,hoop,line,loft,quad,rod,sectionPoint,station,surface,type Station,type V} from "./geometry";
import installations from "../../data/installations.json";
import {glazing,fairing,hull,smoothLoft} from "./sections";
import {crownGlazing,crownProfile} from "./crown";
import {seatTub} from "./flight_crew";
import type {Paints} from "./livery";
import {ejectionSeat,type Animate} from "./mechanics";

const toArc=([z,w,sill,top]:Station):Station=>[z,w,2*sill-top,top,0,.927];

// Sweep a rail from a closed frame through the sill into the shoulder of
// each fuselage station. This avoids a void behind the glass in oblique views.
function joinSill(parent:T.Group,paint:Paints,side:number,glass:Station[]) {
  const rows=hull[paint.id], points:number[]=[],uv:number[]=[],indices:number[]=[];
  // Behind the closing frame the sill flares back into the spine. End
  // both rails inside the host shell, never on a visible vertical cut.
  const blend=paint.id==="MiG-29A";
  const limit=glass.at(-1)![0];
  const rails=blend?[...glass,...smoothLoft([glass.at(-1)!,[-4.03,.381,.928,1.17],
    [-3.748,.389,.843,1.075],[-3.449,.354,.756,.942],[-3.188,.325,.694,.895]],4).slice(1)]:
    paint.id==="F-20"?[...glass,...smoothLoft([glass.at(-1)!,[-1.98,.423,.422,.841],
      [-1.781,.407,.415,.805],[-1.572,.395,.391,.751]],4).slice(1)]:glass;
  for (const [i,row] of rails.entries()) {
    const [z,w,b]=row;
    const body=station(rows,z);
    const base=sectionPoint(body,side*1.355);
    const center=sectionPoint(body,side*1.173);
    const outside=body[1];
    const ledge:V[]=[
      [side*(w-.022),b,z],[side*(w+.017),b-.014,z],
      [side*(.71*w+.29*outside),b-.063,z],
      [side*(.36*w+.64*outside),b-.139,z],
      [side*(Math.abs(center[0])+.004),center[1],z],
      [side*(Math.abs(base[0])-.019),base[1],z],
    ];
    for(let j=0;j<ledge.length;++j) {
      if(blend||paint.id==="F-20"){
        const f=Math.min(1,Math.max(0,(z-limit)/(blend?.83:.517)));
        const r=Math.min(1,Math.max(0,((blend?-6.25:-4.47)-z)/(blend?.378:.26)));
        // Blend the pressure sill into the host contour, leaving a
        // recessed lip rather than an overhanging longitudinal shelf.
        if(blend&&j>=2){
          const bodyPt=sectionPoint(body,side*(.655+.132*(j-2)));
          const amount=[0,0,.22,.53,.67,.36][j];
          ledge[j][0]+=(bodyPt[0]*.987-ledge[j][0])*amount;
          ledge[j][1]+=(bodyPt[1]-.015-ledge[j][1])*amount;
        }
        const k=Math.max(f*f*(3-2*f),r*r*(3-2*r));
        const end=sectionPoint(body,side*(.458+j*.169));
        ledge[j][0]+=(end[0]*.978-ledge[j][0])*k;
        ledge[j][1]+=(end[1]-.018-ledge[j][1])*k;
      }
      points.push(...ledge[j]);
      uv.push((z-rows[0][0])/(rows.at(-1)![0]-rows[0][0]),.5-side*(.101+.083*j/(ledge.length-1)));
      if (j && i) {
        const n=i*ledge.length+j,k=n-ledge.length;
        if(side>0)indices.push(n,k,k-1,n,k-1,n-1);
        else indices.push(n,k-1,k,n,n-1,k-1);
      }
    }
  }
  const geo=surface(points,uv,indices);
  const wall=new T.Mesh(geo,paint.body);
  wall.castShadow=wall.receiveShadow=true;parent.add(wall);
}

export function canopy(parent:T.Group,paint:Paints,eye:V,
                       centre:T.Group,tail:T.Group,frontPlane:number,rearPlane:number):Animate {
  const mig=paint.id==="MiG-29A", shark=paint.id==="F-20";
  const rows=glazing[paint.id];
  const arcs=rows.map(toArc),end=arcs.length-1;
  const arc:[number,number]=[-1.549,1.549];
  const crown=mig||shark?crownProfile(rows):null;
  const hinge:V=crown?.hinge??[0,rows[end][2],rows[end][0]];
  const moving=group(parent,"canopy hinge",hinge);
  const frame=group(moving,"sliding canopy",[0,-hinge[1],-hinge[2]]);
  const clear=new T.MeshPhysicalMaterial({
    color:mig?"#43616d":"#17303c",roughness:.11,metalness:.47,clearcoat:1,clearcoatRoughness:.049,
    transparent:true,opacity:.41,envMapIntensity:1.03,depthWrite:false,side:T.FrontSide,
  });
  clear.onBeforeCompile=shader=>{
    shader.fragmentShader=shader.fragmentShader.replace("#include <opaque_fragment>",`
      vec3 incident=normalize(vViewPosition);
      float fresnel=pow(1.-abs(dot(normal,incident)),3.);
      vec3 ray=inverseTransformDirection(reflect(-incident,normal),viewMatrix);
      vec3 sky=mix(vec3(.018,.029,.032),vec3(.375,.537,.729),smoothstep(-.06,.38,ray.y));
      float band=1.-smoothstep(.003,.025,abs(ray.y-.06));
      outgoingLight=mix(outgoingLight,sky,.29+.49*fresnel)+band*.08;
      diffuseColor.a+=.5*fresnel;
      #include <opaque_fragment>
    `);
  };
  const seal=color("#1a1d1e",.89,.05);
  if(crown)crownGlazing(parent,frame,crown,clear,mig?paint.plain:paint.strut,paint.steel);
  else{
    const wind=loft(parent,clear,smoothLoft(arcs.slice(0,6),4),42,arc);
    wind.renderOrder=5;
    // Start the moving canopy slightly aft of the fixed windshield seal so
    // the hinge never clips the forward bow during opening/closing.
    const aftArcs=arcs.slice(5).map((r,i)=>i===0?[r[0]+.018,r[1],r[2],r[3],r[4],r[5]] as Station:r);
    const canopy=loft(frame,clear,smoothLoft(aftArcs,4),48,arc);
    canopy.renderOrder=6;
    const rim=paint.strut;
    // Double perimeter seals. The front frame remains on the fuselage when opened.
    for(const [anchor,index,frontExt,backExt] of [[parent,5,.068,.006],[frame,end,.048,.052]] as const) {
      const row=arcs[index];
      const [z,w,b,t]=row;
      const cover:Station[]=[
        [z-frontExt,w,b,t],[z-frontExt+.009,w+.008,b-.008,t+.008],
        [z+backExt-.004,w+.009,b-.009,t+.009],[z+backExt,w,b,t],
      ];
      loft(anchor,rim,cover,40,arc);
      hoop(anchor,seal,cover[0],.011,...arc);
      hoop(anchor,seal,cover[3],.008,...arc);
      for(let k=-7;k<=7;++k) {
        const point=sectionPoint([z,w+.01,b-.01,t+.01],k*.208);
        bulb(anchor,paint.steel,point,[.005,.005,.006],6);
      }
    }
  }
  const all=smoothLoft(rows);
  for(const side of [-1,1]){
    joinSill(parent,paint,side,all);
    const rail=(a:Station,extra:number,y:number):V=>[side*(a[1]+extra),a[2]+y,a[0]];
    if(!crown){
      const rim=paint.strut;
      const sill=all.map(row=>rail(row,-.003,-.002));
      line(parent,paint.plain,sill,.028,8,1);
      line(parent,seal,all.map(row=>rail(row,.019,.006)),.009,6,1);
      line(frame,seal,smoothLoft(rows.slice(5)).map(row=>rail(row,-.004,.021)),.011,6,1);
      for(let i=5;i<end;i++){
        const a=rows[i],b=rows[i+1];
        const rimFace:[V,V,V,V]=[rail(a,.014,.004),rail(b,.014,.004),rail(b,.013,.046),rail(a,.013,.046)];
        if(side>0)rimFace.reverse();
        quad(frame,rim,rimFace);
        bulb(frame,paint.steel,rail(a,.017,.021),[.005,.006,.006],6);
      }
      line(parent,paint.frame,arcs.slice(0,6).map(row=>sectionPoint(row,side*.63)),.016);
    }
    const latch=station(rows,eye[2]-.17);
    const p=rail(latch,.048,-.064);
    box(parent,paint.frame,p,[.028,.036,.201],.009);
    box(parent,paint.steel,[p[0]+side*.016,p[1],p[2]],[.011,.017,.159],.004);
    // Inner sidewalls, raised seal channels and warning handles.
    const wall=group(parent,"cockpit sill",[side*.345,eye[1]-.354,eye[2]]);
    box(wall,paint.black,[0,0,0],[.052,.146,1.28],.015);
    rod(wall,paint.darkMetal,[0,.061,-.626],[0,.061,.68],.013);
    box(wall,paint.red,[side*.007,.08,.363],[.041,.044,.183],.012);
  }
  const spine=loft(group(tail,"dorsal fairing"),paint.body,smoothLoft(fairing[paint.id],5),36,undefined,undefined,
    [hull[paint.id][0][0],hull[paint.id].at(-1)![0]]);
  if(crown){
    // Continue the pressure frame to the upper spine, across the seam
    // in the fuselage. Keep the turtledeck on the stationary member.
    const row=crown.hood.at(-1)!;
    const start=row[0]+.028;
    const finish=mig?-3.964:-2.032;
    const target=station(smoothLoft(fairing[paint.id],5),finish);
    const support:Station[]=[
      [start,row[1]*.97,row[2]-.131,row[3]-.014,0,.95],
      [start+(finish-start)*.41,row[1]*.966,row[2]-.131,
        row[3]*.73+target[3]*.27-.018,0,.95],
      [finish,target[1]*.915,target[2]+.066,target[3]-.026,0,.98]
    ];
    loft(parent,paint.plain,smoothLoft(support,5),44);
  }
  if(mig) {
    openWell(spine,noseOpening(true));
    const aft=rows.at(-1)!;
    for(const side of [-1,1]){
      const z=aft[0],x=side*(aft[1]+.008),y=aft[2]-.017;
      rod(parent,paint.darkMetal,[x,y,z-.056],[x,y,z+.097],.021,.018,16);
      rod(parent,paint.steel,[x,y,z-.018],[x,y,z+.024],.025,.025,16);
      line(parent,paint.frame,[[x,y-.026,z-.24],[x,y-.026,z],[side*.384,y-.048,z+.135],
        [side*.39,y-.102,z+.36]],.009,8,3);
    }
  }
  const forward=group(parent,"dorsal fairing");
  forwardSkin(spine,frontPlane,forward);
  if(spine.parent!==forward)forwardSkin(spine,rearPlane,group(centre,"dorsal fairing"));
  const glassBase=rows[0][0], noseStart=mig?-7.762:shark?-6.94:-6.83;
  const screen:Station[]=smoothLoft(hull[paint.id]).filter(r=>r[0]>=noseStart && r[0]<=glassBase+.268)
    .map(r=>[r[0],r[1]+.003,r[2],r[3]+.005,r[4],r[5]]);
  loft(parent,paint.black,screen,22,[-.799,.799]);
  if(mig){
    // Offset spherical infrared search window and teardrop base.
    const [x,y,z]=installations["MiG-29A"].find(item=>item[0]==="irst")![2] as V;
    bulb(parent,paint.plain,[x,y-.038,z+.049],[.159,.156,.279]);
    bulb(parent,paint.darkMetal,[x,y-.006,z-.014],[.146,.139,.174]);
    bulb(parent,paint.glass,[x,y+.012,z-.081],[.144,.132,.147]);
  }
  const layout=group(parent,"exterior cockpit",eye);
  if(crown)seatTub(layout,mig?-.232:-.294);
  else box(layout,paint.cavity,[0,-.326,-.123],[.69,.041,1.543],.018);
  box(layout,paint.black,[0,-.247,-.68],[.667,.176,.324],.05);
  box(layout,paint.frame,[0,-.149,-.637],[.247,.094,.236],.031);
  for(const s of [-1,1]) {
    rod(layout,paint.frame,[s*.116,-.125,-.642],[s*.139,.061,-.682],.009);
    rod(layout,paint.black,[s*.139,.058,-.68],[s*.116,-.142,-.75],.008);
    if(!crown)for(let i=0;i<8;++i) {
      box(layout,i===1?paint.red:paint.steel,[s*.24,-.291,-.399+i*.056],[.041,.036,.028],.004);
    }
  }
  // Rear shelf, initiator cable, and the pair of pressure-bottle straps.
  box(layout,paint.black,[0,-.267,.628],[.667,.154,.454],.047);
  for (const side of [-1,1]){
    const x=side*.244;
    rod(layout,paint.seat,[x,-.143,.472],[x,-.124,.808],.057);
    for(const z of [.54,.69])rod(layout,paint.steel,[x,-.14,z],[x,-.137,z+.024],.062);
    line(layout,paint.rubber,[[x,-.147,.518],[x,-.103,.448],[x,-.104,.357],[x,-.23,.261]],.012);
    line(layout,paint.harness,[[x*.68,-.133,.933],[x*.667,-.135,.649],[x*.61,-.145,.33]],.007);
  }
  box(layout,paint.glass,[0,-.024,-.666],[.266,.168,.005]).rotation.x=-.27;
  ejectionSeat(parent,paint,eye,mig,true);
  return s=>{moving.rotation.x=s.canopy*.72;};
}
