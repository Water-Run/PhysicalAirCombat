// SPDX-License-Identifier: GPL-3.0-or-later
// Independent visual components. Coordinates are local to the suspension
// datum, just like a fuselage, with the nose facing -Z. No flight parameters.
import * as T from "three";
import {prime,joint,hatch,painted} from "./finish";
import {dropTank,tankIds} from "./external_stores";
import {batch,box,bulb,canvas,color,group,loft,mesh,rod,type Station,type V} from "./geometry";

const body=color(0xdbddda,.46,.24),porcelain=color(0xe9e4d9,.34,.12);
const pewter=color(0x949a9d,.42,.69),steel=color(0x62696d,.37,.75);
const alloy=color(0xadb6b7,.43,.69),graphite=color(0x303638,.46,.54);
const black=color(0x15191d,.47,.25),red=color(0xa23527,.63),amber=color(0xd5a132,.7);
const sand=color(0x976130,.732),lens=color(0x253834,.19,.66);
const paint=color(0xb8c2c8,.5,.19),blue=color(0x386c98,.51,.26);
const ids=["","", "AIM-9L","AIM-9M","R-60M","R-73","AIM-7M","R-27R","UB","PRACTICE","AIM-9B","R-3S","PL-2","PL-5E","PL-8","R-27T",
  "AIM-120A"];
ids[26]="PL-12";
ids[32]="HQ-9";ids[33]="PAC-2";ids[34]="48N6E";
ids[35]="MICA EM";
ids[36]="RED TOP";
ids[37]="AIM-120B";ids[38]="AIM-120C-5";ids[39]="MICA IR";ids[40]="MAGIC 2";ids[41]="AIM-9X";
ids[42]="AIM-7F";ids[43]="PL-2B";
ids[29]="TC-1";ids[30]="TC-2";ids[31]="AIM-9P4";
for(const id of tankIds){
  if(ids[id]!==undefined)throw Error("Duplicate store id "+id);
  ids[id]="EXT "+id;
}
for(let id=2;id<ids.length;id++)if(!ids[id])throw Error("Missing store id "+id);
export const storeCount=ids.length;

type XY=[number,number];

// Optional offline record of the same lofts and double-bevelled faces.
// The shipped scene and its draw batches do not carry the sampling log.
export interface SurfaceLog {
  sections:XY[][];
  fins:{points:XY[];clock:number;t:number}[];
}

export function component(id:number,log?:SurfaceLog) {
  if(tankIds.includes(id))return dropTank(id);
  const p=new T.Group();
  p.name=ids[id];
  // Body radii in metres. The fins are dimensioned across opposing tips,
  // not across the axis-aligned box of the installed, clocked item.
  const radii:Record<number,number>={
    2:.0635,3:.0635,4:.06,5:.085,6:.101,7:.115,8:.154,9:.149,10:.0635,11:.0635,12:.0635,13:.0635,14:.080,15:.115,
    16:.089,26:.1015,29:.0635,30:.095,31:.0635,32:.235,33:.205,34:.25,35:.08,36:.109,37:.089,38:.089,39:.08,40:.0785,41:.0635,42:.1015,43:.0635
  };
  const r=radii[id];
  if(!r)throw Error("Unknown store "+id);
  const radius=(z:number,w:number):Station=>[z,w,-w,w];
  const tube=(m:T.Material,a:number,b:number,w=r)=>{
    log?.sections.push([[a,w],[b,w]]);
    return rod(p,m,[0,0,a],[0,0,b],w,w,32);
  };
  const shell=(m:T.Material,points:XY[],solid=true)=>{
    if(solid)log?.sections.push(points);
    return loft(p,m,points.map(a=>radius(...a)),40);
  };
  function strip(z:number,width=.008,m=pewter,w=r){
    // A service band is an open sleeve. Two adjacent solid cylinders
    // otherwise put opposite, coincident end caps across the whole body.
    rod(p,m,[0,0,z],[0,0,z+width],w+.0009,w+.0009,32,true);
  }
  function seams(at:number[]) {
    for(const z of at){
      strip(z,.004,steel);
      strip(z+.004,.007,alloy);
      for(let i=0;i<10;i++){
        const a=i*Math.PI*.2;
        const X=Math.cos(a),Y=Math.sin(a);
        rod(p,graphite,[X*r,Y*r,z+.01],[X*(r+.0018),Y*(r+.0018),z+.01],.0025,.0025,5);
      }
    }
  }
  // A closed, double-bevelled plate with a tapered leading edge. All fins
  // share the shell's draw batches, including fillets and hinge covers.
  function cruciform(points:XY[],m:T.Material,clock=.25,t=.006) {
    log?.fins.push({points,clock,t});
    const geometry=new T.BufferGeometry(),vertices:number[]=[];
    for(let i=0;i<4;i++) {
      const a=(clock+i*.5)*Math.PI,c=Math.cos(a),s=Math.sin(a);
      const point=([z,h]:XY,w:number):V=>[h*c-w*s,h*s+w*c,z];
      const center=points.reduce<XY>((q,v)=>[q[0]+v[0]/points.length,q[1]+v[1]/points.length],[0,0]);
      for(let k=0;k<points.length;k++) {
        const x=points[k],y=points[(k+1)%points.length];
        vertices.push(...point(x,0),...point(y,0),...point(center,t),
                      ...point(y,0),...point(x,0),...point(center,-t));
      }
    }
    geometry.setAttribute("position",new T.Float32BufferAttribute(vertices,3));
    geometry.computeVertexNormals();
    geometry.setAttribute("uv",new T.Float32BufferAttribute(new Float32Array(vertices.length*2/3),2));
    mesh(p,geometry,m);
  }
  function exhaust(z:number,w=r) {
    tube(steel,z-.049,z-.023,w+.001);
    tube(graphite,z-.023,z,w*.986);
    tube(black,z,z+.001,w*.76);
    tube(alloy,z+.001,z+.003,w*.61);
    tube(black,z+.003,z+.004,w*.57);
    for(let j=0;j<4;j++){
      const a=j*Math.PI*.5+Math.PI*.25;
      box(p,steel,[Math.cos(a)*w*.97,Math.sin(a)*w*.97,z-.044],[.022,.022,.079],.003).rotation.z=a;
    }
  }
  function spine(from:number,to:number,angle:number,size=.17){
    const q=box(p,alloy,[r*Math.cos(angle),r*Math.sin(angle),(from+to)*.5],[.009,r*size,to-from],.002);
    q.rotation.z=angle;
  }
  function window(z:number,w:number){
    // A separate bezel and a dark recessed lens keep a grazing highlight
    // on the glass rather than on the entire nose cap.
    const shield=new T.MeshStandardMaterial({color:"#2d4849",roughness:.128,metalness:.344,
      transparent:true,opacity:.62,depthWrite:false});
    const axis=w*.953;
    if(log)log.sections.push(Array.from({length:7},(_,i):XY=>{
      const a=i*Math.PI/12;
      return [z-.004-axis*Math.cos(a),w*1.013*Math.sin(a)];
    }));
    bulb(p,shield,[0,0,z-.004],[w*1.013,w*1.013,axis],24);
    strip(z+.008,.004,graphite,w*1.034);
    const v=bulb(p,lens,[0,0,z],[w,w,w*.91],24);
    v.material=lens;
    strip(z-.009,.022,alloy,w);
  }
  function stencils(z:number,length:number,finish?:string){
    const c=canvas(1024,512);
    prime(c);
    c.fillStyle=finish??(id===2||id===3||id===6?"#b8c2c8":"#dbddda");
    c.fillRect(0,0,1024,512);
    for(const x of [18,212,747,981]){
      joint(c,x,0,0,512,false);
      c.fillStyle="#131e252a";c.fillRect(x,0,1.24,512);
    }
    for(let i=0;i<4;i++){
      const y=44+128*i;
      hatch(c,366,y,112,40);
      c.strokeStyle="#14233052";c.lineWidth=1.6;
      c.beginPath();c.roundRect(366,y,112,40,7);c.stroke();
      for(const u of [373,471])for(const v of [y+7,y+33]){
        c.fillStyle="#37444a9e";c.fillRect(u,v,3,3);
      }
    }
    for(const o of [121,377]){
      c.save();c.translate(512,o);
      // Loft UVs run nose to tail. The port side looks at increasing
      // longitudinal coordinates, the starboard side at decreasing ones.
      if(o>200)c.scale(-1,1);else c.scale(1,-1);
      c.fillStyle="#545956";c.font="bold 24px monospace";
      c.fillText(ids[id]+"   019  28",55,6);
      for(let i=0;i<4;i++)c.fillRect(56,14+i*5,96+((i*17)%41),2);
      c.fillStyle="#a1332a";c.beginPath();
      c.moveTo(-386,0);c.lineTo(-300,0);c.lineTo(-333,13);c.lineTo(-300,0);c.lineTo(-333,-13);
      c.lineWidth=4;c.strokeStyle="#a1332a";c.stroke();
      c.font="bold 20px monospace";c.fillText(id===5||id===7||id===15?"УЧЕБНАЯ":"INERT",-275,8);
      c.restore();
    }
    const material=painted(c,.503,.097);
    // Printed bands have no load-bearing thickness.
    shell(material,[[z,r+.00075],[z+length,r+.00075]],false);
  }
  if(id===36){
    // Inert display shape on XR728. Scale and colour are photographic
    // fits. Use the common training hanger, with no functional interior.
    shell(lens,[[-1.605,.002],[-1.593,.049],[-1.568,.083],[-1.535,.102],[-1.508,.106]]);
    shell(pewter,[[-1.508,.106],[-1.464,r],[-1.391,r]]);
    tube(body,-1.391,1.482);
    shell(pewter,[[1.482,r],[1.54,.102],[1.602,.095]]);
    tube(graphite,1.602,1.605,.095);
    stencils(-1.289,.537);
    strip(-1.367,.051,blue);
    strip(.973,.034,blue);
    seams([-1.436,-.71,-.274,.069,.973,1.412]);
    cruciform([[-.249,r-.003],[.261,.401],[.646,.401],[.738,r-.003]],body,.25,.014);
    cruciform([[1.109,r-.004],[1.326,.241],[1.507,.241],[1.581,r-.004]],alloy,.25,.009);
    for(const a of [0,Math.PI])spine(-.617,1.206,a,.12);
  }else if(id>=32&&id<=34){
    // Three non-functional silhouettes for the trial editor. These are
    // separate from aircraft fittings and carry no guidance internals.
    const i=id-32, aft=[3.30,2.65,3.70][i],finish=[sand,paint,alloy][i];
    const tip=-aft,join=tip+[1.27,1.03,1.52][i];
    shell(i===1?graphite:porcelain,[[tip,.003],[tip+.18,.052],[join-.41,r*.82],[join,r]]);
    tube(finish,join,aft-.05);
    strip(join,.035,steel);strip(join+.18,.061,blue);strip(aft-.93,.043,amber);
    seams([join+.105,-.44,.26,aft-1.12,aft-.121]);
    if(i===1)cruciform([[aft-1.01,r],[aft-.27,.64],[aft-.08,.64],[aft-.07,r]],paint,.25,.02);
    else if(i===0)cruciform([[aft-1.34,r],[aft-.48,.57],[aft-.14,.57],[aft-.061,r]],alloy,.25,.019);
    else cruciform([[aft-.84,r],[aft-.33,.54],[aft-.08,.51],[aft-.08,r]],steel,.25,.021);
    for(let k=0;k<2;k++)spine(join+.24,aft-1.13,Math.PI*k,.21);
    exhaust(aft);
  }else if(id===16||id===37||id===38){
    // USAF F-15C photographs and the Causa83 captive B. A and B have
    // the same planform; don't invent a different wing for new electronics.
    const clipped=id===38, wing=clipped?.2235:.2665, tail=clipped?.2235:.3175;
    shell(porcelain,[[-1.83,.002],[-1.799,.013],[-1.739,.032],[-1.64,.057],
      [-1.543,.073],[-1.415,.085],[-1.333,r],[-1.294,r]]);
    tube(paint,-1.294,1.783);
    strip(-1.294,.009,steel);
    strip(-1.272,.014,alloy);
    stencils(-1.222,.527,"#b8c2c8");
    strip(-.609,.037,blue);strip(.802,.037,blue);
    if(id===16)strip(-.528,.025,graphite);
    // Truncated tips follow the original leading and trailing sweeps.
    cruciform([[-.453,r-.003],[clipped?-.275:-.218,wing],[clipped?-.154:-.185,wing],[-.048,r-.003]],pewter,.25,.007);
    cruciform([[1.222,r-.003],[clipped?1.427:1.568,tail],[clipped?1.682:1.654,tail],[1.728,r-.003]],pewter,.25,.009);
    for(let k=0;k<4;k++){
      const a=(k*.5+.25)*Math.PI,x=r*Math.cos(a),y=r*Math.sin(a);
      rod(p,steel,[x,y,1.335],[x,y,1.75],.009,.012,12);
      box(p,pewter,[x,y,-.311],[.013,.023,.381],.003).rotation.z=a;
    }
    for(const side of [0,Math.PI])spine(-.648,1.366,side,.135);
    seams([-.693,-.396,.194,.861,1.207,1.745]);
    exhaust(1.826);
  }else if(id===35||id===39){
    // MBDA 2022 dimensions. Nose silhouettes and stepped tail from
    // David Monniaux's EM and P1220881 / P1220883 photographs.
    if(id===35){
      shell(porcelain,[[-1.55,.003],[-1.536,.019],[-1.501,.043],[-1.453,.062],
        [-1.394,.075],[-1.34,r],[-1.31,r]]);
      strip(-1.31,.017,graphite);
    }else{
      shell(lens,[[-1.55,.002],[-1.542,.029],[-1.529,.043],[-1.506,.055],[-1.488,.058]]);
      shell(alloy,[[-1.488,.058],[-1.413,.064],[-1.25,.077],[-1.15,r]]);
      tube(body,-1.15,-1.005);
      strip(-1.005,.013,graphite);
    }
    tube(body,id===35?-1.293:-.992,1.49);
    shell(pewter,[[1.49,r],[1.51,r],[1.546,.062]]);
    for(let k=0;k<4;k++)spine(id===35?-1.287:-1.238,-1.042,k*.5*Math.PI,.09);
    if(id===35)seams([-1.194,-.984]);
    seams([-.681,-.513,.107,.713,.94,1.431]);
    strip(-.623,.015,red);strip(-.587,.007,steel);strip(-.558,.018,red);
    stencils(-.415,.51);
    // Long, shallow vanes with a rounded front corner. The notch at
    // the trailing edge is made from two plates, not an overlapping fan.
    cruciform([[-.424,r-.003],[-.406,.1],[-.373,.122],[-.329,.134],
      [.893,.134],[.927,r-.003]],body,.25,.004);
    cruciform([[1.028,r-.003],[1.073,.175],[1.357,.175],[1.405,r-.003]],body,.25,.008);
    cruciform([[1.073,.175],[1.126,.28],[1.277,.28],[1.302,.175]],body,.25,.006);
    for(let k=0;k<4;k++){
      const a=(k*.5+.25)*Math.PI,x=r*Math.cos(a),y=r*Math.sin(a);
      rod(p,pewter,[x,y,1.017],[x,y,1.405],.01,.012,12);
    }
    exhaust(1.546,.063);
  }else if(id===40){
    // Mirage 2000-5EI 2046 at Hsinchu. Separate foreplanes, swept
    // rear stabilisers, optical cap and the orange display-article bands.
    shell(lens,[[-1.375,.002],[-1.37,.023],[-1.353,.048],[-1.329,.063]]);
    shell(alloy,[[-1.329,.063],[-1.28,.077],[-1.24,r],[-1.061,r]]);
    tube(body,-1.061,1.328);
    strip(-1.066,.016,pewter);
    cruciform([[-1.057,r-.004],[-.886,.218],[-.824,.218],[-.86,r-.004]],alloy,.25,.006);
    cruciform([[-.804,r-.003],[-.768,.161],[-.598,.161],[-.616,r-.003]],steel,.25,.006);
    cruciform([[-.68,.161],[-.585,.21],[-.565,.21],[-.598,.161]],steel,.25,.004);
    cruciform([[1.044,r-.005],[1.233,.33],[1.374,.33],[1.311,r-.005]],paint,.25,.008);
    for(const z of [-.201,-.151,.151])strip(z,.035,color(0xd45921,.57));
    seams([-1.062,-.698,-.29,-.164,.593,1.138,1.228]);
    stencils(.206,.366);
    spine(-.628,1.023,Math.PI*.5,.19);
    exhaust(1.371);
  }else if(id===26){
    // Blue airshow article on Alert5's J-10B photograph. Section lengths
    // are a silhouette fit. Dimensions use the SD-10 family reference.
    const coat=color(0x5d9fb6,.51,.22);
    shell(porcelain,[[-1.925,.002],[-1.88,.021],[-1.794,.048],[-1.67,.075],
      [-1.532,.093],[-1.424,r],[-1.37,r]]);
    tube(coat,-1.37,1.879);
    strip(-1.37,.011,alloy);
    stencils(-1.205,.428,"#5d9fb6");
    seams([-1.346,-.731,-.421,.253,1.107,1.765]);
    cruciform([[-.473,r-.003],[-.147,.337],[.046,.337],[.141,r-.003]],porcelain,.25,.009);
    cruciform([[1.161,r-.003],[1.461,.311],[1.634,.311],[1.835,r-.003]],porcelain,.25,.009);
    for(let k=0;k<4;k++){
      const a=(.25+k*.5)*Math.PI,x=r*Math.cos(a),y=r*Math.sin(a);
      rod(p,alloy,[x,y,1.415],[x,y,1.82],.012,.018,10);
    }
    for(const a of [0,Math.PI])spine(-.413,1.443,a,.15);
    exhaust(1.921);
  }else if(id===30){
    // TC-2, under the centreline of the single-seat Ching-kuo. The small
    // trapezoids and aft paddles have different sweeps. See RudolphChen's
    // air and ground views, plus the Aviation Education Exhibition Hall.
    shell(porcelain,[[-1.7965,.002],[-1.76,.019],[-1.7,.044],[-1.582,.075],
      [-1.441,.091],[-1.321,r],[-1.24,r]]);
    tube(body,-1.24,1.7515);
    stencils(-1.136,.504);
    strip(-.538,.043,amber);strip(-.102,.031,sand);
    seams([-1.246,-1.078,-.634,-.189,.377,1.012,1.61]);
    cruciform([[-.402,r-.002],[-.224,.25],[-.128,.25],[-.085,r-.002]],body,.25,.008);
    cruciform([[1.222,r-.002],[1.457,.262],[1.581,.262],[1.694,r-.002]],alloy,.25,.008);
    for(const a of [0,Math.PI])spine(-.237,1.352,a,.115);
    for(let k=0;k<4;k++){
      const a=(.25+k*.5)*Math.PI,x=r*Math.cos(a),y=r*Math.sin(a);
      rod(p,pewter,[x,y,1.264],[x,y,1.712],.01,.014,12);
    }
    exhaust(1.7925);
  }else if(id===29){
    // TC-1: single swept nose triangle and clipped rear panel. The rear
    // corners and small housings are fitted to the Chengkungling exhibit.
    shell(lens,[[-1.435,.002],[-1.432,.015],[-1.42,.028],[-1.408,.033]]);
    shell(pewter,[[-1.408,.033],[-1.366,.052],[-1.32,r],[-1.273,r]]);
    tube(body,-1.273,1.386);
    strip(-1.272,.012,graphite);
    cruciform([[-1.181,r-.003],[-.922,.194],[-.945,r-.003]],alloy,.25,.005);
    cruciform([[.891,r-.003],[1.118,.335],[1.334,.335],[1.372,r-.003]],body,.25,.009);
    for(let k=0;k<4;k++){
      const a=(.25+k*.5)*Math.PI,x=.317*Math.cos(a),y=.317*Math.sin(a);
      rod(p,pewter,[x,y,1.262],[x,y,1.348],.018,.02,12);
    }
    strip(-.734,.032,amber);strip(-.631,.032,amber);strip(-.509,.035,red);
    seams([-1.233,-.877,-.441,.344,.864,1.288]);
    spine(-.392,1.125,-Math.PI*.5,.17);
    stencils(-.303,.596);
    exhaust(1.431);
  }else if(id===7||id===15){
    // R-27T1 and R-27R1 photographed together at the Kyiv exhibition.
    // The short optical head is rounded. The longer RF radome tapers.
    if(id===15){
      window(-1.681,.085);
      shell(pewter,[[-1.681,.085],[-1.638,.096],[-1.605,.103]]);
      shell(porcelain,[[-1.605,.103],[-1.51,.112],[-1.42,r],[-1.383,r]]);
    }else shell(porcelain,[[-2.051,.002],[-1.981,.027],[-1.825,.067],[-1.649,.103],[-1.536,.114],[-1.383,r]]);
    tube(body,-1.383,1.98);
    strip(-1.39,.021,pewter);
    strip(-1.368,.007,graphite);
    // Small nose strakes, the characteristic reverse-taper paddles and
    // long swept tail planes make three different planforms.
    cruciform([[-1.28,.112],[-1.102,.193],[-.838,.193],[-.704,.112]],body);
    cruciform([[-.43,.103],[-.611,.479],[-.306,.486],[-.279,.112]],steel,.25,.012);
    cruciform([[-.413,.105],[-.562,.453],[-.327,.454],[-.302,.108]],alloy,.25,.014);
    cruciform([[1.118,.112],[1.444,.386],[1.821,.386],[1.919,.114]],pewter,.25,.012);
    cruciform([[1.754,.128],[1.747,.367],[1.804,.367],[1.888,.126]],steel,.25,.013);
    for(let i=0;i<4;i++){
      const a=(.25+i*.5)*Math.PI;
      const x=Math.cos(a),y=Math.sin(a);
      rod(p,steel,[x*.115,y*.115,-.493],[x*.115,y*.115,-.211],.026,.023,10);
      rod(p,alloy,[x*.115,y*.115,1.25],[x*.115,y*.115,1.877],.015,.02,10);
    }
    seams([-1.053,-.638,-.473,-.243,.519,.72,1.179,1.863]);
    for(const a of [0,Math.PI])spine(-.994,-.527,a,.51);
    stencils(-.209,.698);exhaust(2.025);
  }else if(id===4||id===5){
    const archer=id===5,z=archer?-1.451:-1.043,tail=archer?1.445:1.047;
    const f=z+.059;
    window(f,r*.69);
    shell(pewter,[[f,r*.68],[f+.025,r*.82],[f+.088,r*.968],[f+.145,r]]);
    tube(body,f+.141,tail-.044);
    strip(f+.093,.019,steel,r*.98);
    if(archer){
      for(let j=0;j<4;j++){
        const a=j*Math.PI*.5;
        const x=Math.cos(a),y=Math.sin(a);
        rod(p,steel,[x*r,y*r,f+.188],[x*.136,y*.136,f+.188],.007,.004,8);
        rod(p,graphite,[x*.136,y*.136,f+.145],[x*.136,y*.136,f+.214],.003,.004,8);
      }
      cruciform([[-1.214,.083],[-1.158,.148],[-.981,.148],[-.995,.083]],body);
      cruciform([[-.953,.082],[-.80,.19],[-.784,.19],[-.708,.082]],body);
      cruciform([[.737,.082],[.920,.254],[1.302,.254],[1.326,.082]],body,.25,.009);
      cruciform([[1.218,.090],[1.207,.246],[1.222,.246],[1.233,.090]],pewter,.25,.01);
      for(const a of [0,Math.PI]){spine(-1.083,-.651,a,.17);spine(.466,1.23,a);}
      seams([-1.115,-.696,-.507,.291,.361,.61,1.324]);
      stencils(-.478,.735);
    }else{
      cruciform([[-.841,.058],[-.812,.11],[-.737,.11],[-.679,.058]],body);
      cruciform([[-.694,.055],[-.533,.156],[-.515,.156],[-.462,.055]],alloy);
      cruciform([[.414,.059],[.64,.193],[.956,.193],[.964,.059]],body);
      cruciform([[.819,.154],[.849,.20],[.96,.20],[.955,.143]],graphite);
      seams([-.822,-.448,.233,.834]);stencils(-.416,.57);
    }
    if(archer){
      // The exhibit, carrier and replay share this original exterior.
      // The dark recess, lip highlight and four silhouettes must remain
      // readable from both a parked rear view and the flight camera.
      const rim=group(p,"exit collar");
      const soot=color("#27252a",.74,.34);
      log?.sections.push([[tail-.063,r+.0006],[tail-.031,r],[tail-.006,r*.91],[tail,r*.765]]);
      loft(rim,steel,[[tail-.063,r+.0006,-r-.0006,r+.0006],[tail-.031,r,-r,r],
        [tail-.006,r*.91,-r*.91,r*.91],[tail,r*.765,-r*.765,r*.765]],48);
      loft(rim,soot,[[tail,r*.765,-r*.765,r*.765],[tail-.01,r*.703,-r*.703,r*.703],
        [tail-.042,r*.57,-r*.57,r*.57]],48);
      tube(black,tail-.044,tail-.042,r*.571);
      strip(tail-.062,.005,alloy,r+.0005);
      for(let j=0;j<4;j++){
        const angle=j*Math.PI*.5,u=Math.cos(angle),v=Math.sin(angle);
        const housing=group(rim,"exit fairing",[u*r*.845,v*r*.845,tail-.011]);
        housing.rotation.z=angle;
        box(housing,pewter,[.005,0,-.015],[.019,.033,.049],.004);
        rod(housing,alloy,[0,-.018,0],[0,.018,0],.007,.007,16);
        for(const side of [-1,1])rod(housing,graphite,[0,side*.018,0],[0,side*.019,0],.004,.004,12);
        const vane=group(housing,"plume vane");
        box(vane,soot,[-.017,0,.009],[.038,.021,.006],.002);
      }
    }else exhaust(tail);
  }else if(id===13||id===14){
    // PL-5E (2.893 m x 0.127 m, span 0.617 m) and PL-8 (2.95 m x 0.160 m, span 0.805 m).
    const pl8=id===14;
    const fwd=pl8?-1.475:-1.446,aft=pl8?1.475:1.446;
    window(fwd+.045,r*.68);
    shell(graphite,[[fwd+.045,r*.68],[fwd+.09,r*.88],[fwd+.16,r],[fwd+.32,r]]);
    tube(porcelain,fwd+.32,aft-.05);
    strip(fwd+.35,.032,blue);strip(fwd+.98,.025,amber);strip(aft-.36,.028,red);
    if(pl8){
      // Python-3 / PL-8 double-cropped delta canards and wide swept aft fins.
      cruciform([[-1.18,.08],[-1.01,.127],[-.88,.20],[-.72,.20],[-.655,.08]],porcelain,.25,.006);
      cruciform([[.63,.08],[1.055,.40],[1.315,.40],[1.433,.346],[1.445,.08]],alloy,.25,.009);
      seams([-1.14,-.62,.02,.65,1.38]);
    }else{
      // PL-5E slim swept forward canards and rollerons at rear tailplane.
      cruciform([[-1.16,.063],[-1.032,.095],[-.949,.157],[-.842,.157],[-.78,.063]],porcelain,.25,.005);
      cruciform([[.76,.063],[1.08,.308],[1.39,.308],[1.41,.063]],alloy,.25,.007);
      cruciform([[1.297,.271],[1.324,.308],[1.396,.308],[1.398,.264]],pewter,.25,.009);
      seams([-1.12,-.76,-.18,.74,1.35]);
    }
    stencils(-.35,.68);
    exhaust(aft);
  }else if(id===43){
    // PL-2B museum exhibit in Qingdao. The visible red protective cap is
    // not part of the flying model. The aft outline is a family-level fit.
    window(-1.469,.023);
    shell(pewter,[[-1.47,.023],[-1.416,.032],[-1.29,.05],[-1.182,r],[-1.124,r]]);
    tube(porcelain,-1.124,1.448);
    cruciform([[-1.079,.061],[-.891,.156],[-.858,.156],[-.875,.061]],porcelain,.25,.005);
    cruciform([[.716,.061],[1.044,.262],[1.422,.262],[1.46,.061]],porcelain,.25,.007);
    cruciform([[1.271,.207],[1.323,.264],[1.429,.264],[1.436,.198]],pewter,.25,.008);
    seams([-1.126,-.805,-.46,.437,.697,1.376]);
    strip(-.622,.036,graphite);strip(.403,.012,steel);
    spine(-.316,1.205,Math.PI*.5,.22);
    stencils(-.267,.432,"#e9e4d9");
    exhaust(1.491);
  }else if(id>=10&&id<=12){
    // The early Sidewinder, R-3S and PL-2 each have a broad dome.
    // Philippine, Russian and Chinese museum fittings differ in paint,
    // roller housings and fin outlines. The protective caps are omitted.
    const variant=id-10;
    const finish=[porcelain,body,body][variant];
    const aft=[1.411,1.415,1.416][variant];
    const cap=[.054,.058,.052][variant];
    const front=-aft+.953*cap;
    const tip=[.28,.264,.3045][variant];
    window(front,cap);
    shell(finish,[[front,cap],[front+.019,r-.002],[front+.043,r],[-1.183,r]]);
    tube(finish,-1.183,aft-.042);
    strip(front+.034,.006,pewter);
    if(id===10){
      strip(-.929,.031,amber);strip(.656,.022,sand);
      cruciform([[-1.143,r-.002],[-.905,.161],[-.892,.162],[-.844,r-.002]],finish);
      cruciform([[.763,r-.002],[1.074,tip],[aft-.054,tip],[aft-.015,r-.002]],finish,.25,.008);
    }else if(id===11){
      strip(-.933,.007,alloy);
      cruciform([[-1.122,r-.002],[-.921,.162],[-.889,.158],[-.841,r-.002]],finish);
      cruciform([[.741,r-.002],[1.078,tip],[aft-.062,tip],[aft-.018,r-.002]],finish,.25,.008);
    }else{
      strip(-.419,.059,graphite);strip(-.432,.012,pewter);
      cruciform([[-1.103,r-.002],[-.902,.173],[-.858,.163],[-.812,r-.002]],finish);
      cruciform([[.697,r-.002],[1.055,tip],[aft-.049,tip],[aft-.016,r-.002]],finish,.25,.008);
    }
    cruciform([[aft-.169,tip-.041],[aft-.134,tip-.002],[aft-.036,tip-.001],[aft-.022,tip-.081]],steel,.25,.009);
    for(let n=0;n<4;n++){
      const a=(.25+n*.5)*Math.PI,c=Math.cos(a),s=Math.sin(a);
      const z=aft-.08,h=tip-.025;
      rod(p,pewter,[h*c-.009*s,h*s+.009*c,z],[h*c+.009*s,h*s-.009*c,z],.024,.024,12);
    }
    seams([-1.171,-.968,-.755,-.391,.682,aft-.108]);
    spine(-.644,.957,-Math.PI*.5);
    stencils(-.267,.714,id===10?"#e9e4d9":"#dbddda");
    exhaust(aft);
  }else if(id===41){
    // F-15C 2002 evaluation article. Short bevels on the fixed nose
    // planes and a much smaller tail without the older rollerons.
    shell(lens,[[-1.51,.002],[-1.507,.016],[-1.497,.029],[-1.482,.037]]);
    shell(steel,[[-1.482,.037],[-1.431,.044],[-1.355,.057],[-1.303,r],[-1.049,r]]);
    tube(paint,-1.049,1.463);
    strip(-1.422,.013,pewter,.048);
    strip(-1.343,.009,alloy,.06);
    seams([-1.053,-.696,-.208,.381,1.095,1.349]);
    stencils(-.978,.276,"#b8c2c8");
    strip(-.588,.036,red);strip(-.378,.026,sand);
    cruciform([[-1.249,r-.002],[-1.135,.133],[-1.043,.133],[-1.047,r-.002]],alloy,.25,.004);
    cruciform([[1.013,r-.002],[1.132,.225],[1.251,.225],[1.382,r-.002]],pewter,.25,.005);
    for(const a of [0,Math.PI])spine(-.985,1.279,a,.135);
    for(let k=0;k<4;k++){
      const a=(.25+k*.5)*Math.PI,c=Math.cos(a),s=Math.sin(a);
      rod(p,steel,[c*r,s*r,1.031],[c*r,s*r,1.388],.011,.01,10);
      box(p,graphite,[.044*c,.044*s,1.473],[.022,.009,.066],.002).rotation.z=a;
    }
    exhaust(1.506);
  }else if(id===31){
    // USAF DF-SC-90-00302. Outline fit to the in-flight article.
    // Length and span are J/N family references, not P-4 measurements.
    shell(lens,[[-1.525,.002],[-1.522,.014],[-1.508,.025],[-1.486,.031]]);
    shell(steel,[[-1.486,.031],[-1.386,.046],[-1.283,.059],[-1.189,r]]);
    tube(body,-1.189,1.476);
    cruciform([[-1.183,r-.003],[-1.016,.175],[-.957,.175],[-.964,r-.003]],pewter,.25,.006);
    cruciform([[.854,r-.003],[1.118,.29],[1.426,.29],[1.454,r-.003]],body,.25,.007);
    for(let k=0;k<4;k++){
      const a=(.25+k*.5)*Math.PI,c=Math.cos(a),s=Math.sin(a);
      rod(p,alloy,[.271*c,.271*s,1.318],[.271*c,.271*s,1.427],.019,.016,12);
    }
    seams([-1.226,-.97,-.736,-.467,.621,1.403]);
    stencils(-.39,.579);
    strip(-.818,.043,graphite);strip(.435,.031,sand);
    spine(-.753,1.173,-Math.PI*.5,.153);
    exhaust(1.521);
  }else if(id===2||id===3){
    window(-1.3886,.034);
    const surface=paint;
    shell(color(0x494642,.346,.53),[[-1.385,.035],[-1.341,.049],[-1.287,r],[-.842,r]]);
    tube(surface,-.843,1.377);
    // Retain the shared L/M aerodynamic envelope. The aperture rims and
    // inert bands follow the separately labelled museum articles.
    strip(-.898,.019,pewter);
    if(id===3){
      for(let j=0;j<4;j++){
        const a=j*Math.PI*.5;
        for(const z of [-.807,-.75]){
          const point=(d:number):V=>[Math.cos(a)*d,Math.sin(a)*d,z];
          rod(p,pewter,point(r-.002),point(r+.0017),.013,.013,16);
          rod(p,lens,point(r+.0017),point(r+.002),.009,.009,16);
        }
      }
      strip(-.639,.044,blue);
    }else{
      strip(-.611,.032,blue);
      strip(-.674,.007,graphite);
    }
    cruciform([[-1.222,.061],[-1.067,.102],[-.994,.178],[-.951,.178],[-.894,.061]],steel);
    cruciform([[.762,.062],[1.062,.315],[1.367,.315],[1.385,.062]],surface,.25,.009);
    cruciform([[1.26,.249],[1.279,.315],[1.37,.315],[1.376,.225]],steel,.25,.01);
    for(let j=0;j<4;j++){
      const a=(.25+j*.5)*Math.PI;
      rod(p,alloy,[.29*Math.cos(a),.29*Math.sin(a),1.286],[.29*Math.cos(a),.29*Math.sin(a),1.376],.017,.014,9);
    }
    seams([-1.28,-.844,-.31,.491,.743,1.362]);
    strip(-.983,.036,id===3?blue:sand);strip(.044,.039,pewter);
    spine(-.606,.985,-Math.PI*.49);
    stencils(.097,.376);exhaust(1.421);
  }else if(id===42){
    // White Sparrow F, 1975 F-15 launch photograph. Retain the two
    // different spans. Fin chords and the stations of the seams are fits.
    shell(porcelain,[[-1.83,.001],[-1.762,.027],[-1.612,.065],[-1.444,.094],[-1.354,r],[-1.261,r]]);
    tube(body,-1.261,1.78);
    cruciform([[-.626,.098],[-.217,.510],[.057,.510],[.168,.098]],body,.25,.012);
    cruciform([[1.017,.098],[1.46,.405],[1.723,.405],[1.762,.098]],body,.25,.011);
    seams([-1.258,-.704,-.527,.342,1.111,1.694]);
    strip(-.763,.029,graphite);strip(.552,.032,sand);
    spine(-.87,1.407,Math.PI*.5);
    stencils(-1.176,.349,"#dbddda");
    exhaust(1.826);
  }else if(id===6){
    shell(porcelain,[[-1.838,.001],[-1.724,.04],[-1.564,.081],[-1.422,r],[-1.305,r]]);
    tube(paint,-1.305,1.785);
    cruciform([[-.598,.098],[-.208,.503],[.043,.503],[.155,.098]],paint,.25,.014);
    cruciform([[1.024,.098],[1.452,.406],[1.707,.406],[1.739,.098]],paint,.25,.012);
    strip(-1.095,.052,amber);strip(.568,.051,sand);
    seams([-1.302,-.707,-.483,.323,1.129,1.672]);
    spine(-.808,1.248,Math.PI*.5);stencils(-1.036,.302);exhaust(1.83);
  }else if(id===8){
    shell(alloy,[[-.989,.132],[-.809,r],[.741,r],[.921,.145]]);
    tube(graphite,-.988,.924,.132);
    for(const side of [-1,1])for(const scale of [0,.49,.81]){
      const count=scale===0?1:scale<.6?6:12;
      for(let j=0;j<count;j++){
        const a=j*Math.PI*2/count;
        const x=scale*r*Math.cos(a),y=scale*r*Math.sin(a),z=side===1?.926:-.99;
        rod(p,alloy,[x,y,z],[x,y,z+.008*side],.019,.019,10);
        rod(p,black,[x,y,z+.008*side],[x,y,z+.009*side],.016,.016,10);
      }
    }
    seams([-.79,-.522,.55,.716]);strip(.323,.024,red);
  }else{
    shell(blue,[[-1.002,.002],[-.967,.044],[-.88,.101],[-.732,r],[.304,r],[.789,.065],[1.053,.024]]);
    cruciform([[.231,.143],[.724,.257],[1.028,.257],[1.043,.024]],blue,.25,.012);
    strip(-.665,.057,porcelain);strip(.03,.023,porcelain);
    tube(steel,1.01,1.061,.031);
  }
  // The training stores use a common mechanical attachment datum.
  for(const z of [-.12,.119]){
    const pin=r*.188;
    box(p,pewter,[0,r-.002,z],[pin*1.86,.014,.068],.003);
    rod(p,graphite,[-pin,r+.009,z],[pin,r+.009,z],.0085,.0085,12);
    for(const side of [-1,1])rod(p,alloy,[side*pin,r+.009,z],[side*(pin+.003),r+.009,z],.006,.006,8);
  }
  batch(p);
  return p;
}
