// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {Atlas,metreScale} from "../atlas";
import {canvas,clamp,randomSource,type V} from "./geometry";

export function noiseMap() {
  const bytes=new Uint8Array(256*256*4);
  const random=randomSource(13701);
  for(let i=0;i<bytes.length;i++)bytes[i]=random()*256;
  const map=new T.DataTexture(bytes,256,256);
  map.wrapS=map.wrapT=T.RepeatWrapping;
  map.generateMipmaps=true;
  map.minFilter=T.LinearMipmapLinearFilter;
  map.magFilter=T.LinearFilter;
  map.needsUpdate=true;
  return map;
}

function heights(w:number,h:number) {
  const pixels=new Uint16Array(w*h);
  const t=new T.DataTexture(pixels,w,h,T.RedFormat,T.HalfFloatType);
  t.minFilter=t.magFilter=T.LinearFilter;
  t.unpackAlignment=1;
  t.needsUpdate=true;
  return {pixels,t};
}

function radialGrid(divisions:number) {
  const pos=new Float32Array((divisions*2+1)**2*3);
  const indices:number[]=[];
  const warp=(i:number)=>{
    const q=Math.abs(i)/divisions;
    return Math.sign(i)*(.00195*q+.025*q**3+.135*q**6+.83805*q**12)*141000;
  };
  const w=divisions*2+1;
  for(let y=-divisions;y<=divisions;y++)for(let x=-divisions;x<=divisions;x++){
    const i=(y+divisions)*w+x+divisions;
    pos[i*3]=warp(x);
    pos[i*3+2]=warp(y);
    if(x>-divisions && y>-divisions)indices.push(i-w-1,i-1,i,i-w-1,i,i-w);
  }
  const geo=new T.BufferGeometry();
  geo.setAttribute("position",new T.BufferAttribute(pos,3));
  geo.setIndex(indices);
  return geo;
}

const vertexShader=`
precision highp float;
uniform sampler2D overview,detail;
uniform vec2 localOrigin,wideOrigin,spacing;
uniform float heightAboveSea;
uniform vec2 gridOrigin;
varying vec3 relativePoint;
varying float landHeight,gradient;
varying vec3 terrainNormal;
varying vec2 local,reflectanceUV;
float sampleElevation(vec2 metres){
  vec2 q=metres*spacing;
  vec2 texel=localOrigin+q*900.;
  vec2 uv=(texel+.5)/1801.;
  float border=max(abs(uv.x-.5),abs(uv.y-.5));
  float nearValue=texture2D(detail,uv).x;
  if(border<.403)return nearValue;
  vec2 wide=(wideOrigin+q*75.+.5)/vec2(751.,601.);
  if(any(lessThan(wide,vec2(0.))) || any(greaterThan(wide,vec2(1.))))return -6.;
  return mix(nearValue,texture2D(overview,wide).x,smoothstep(.403,.493,border));
}
void main(){
  vec2 raw=position.xz;
  vec2 m=vec2(raw.x,-raw.y);
  reflectanceUV=(localOrigin+m*spacing*900.)/1800.;
  float h=sampleElevation(m);
  landHeight=h;
  float width=clamp(length(raw)*.004,74.,1200.);
  float sx=sampleElevation(m+vec2(width,0.))-sampleElevation(m-vec2(width,0.));
  float sy=sampleElevation(m+vec2(0.,width))-sampleElevation(m-vec2(0.,width));
  terrainNormal=normalize(vec3(-sx,2.*width,sy));
  gradient=1.-terrainNormal.y;
  float drop=dot(raw,raw)/12742000.;
  vec3 offset=vec3(raw.x,max(0.,h)-heightAboveSea-drop,raw.y);
  local=m+gridOrigin;
  relativePoint=offset;
  gl_Position=projectionMatrix*viewMatrix*vec4(offset,1.);
}
`;

const fragmentShader=`
precision highp float;
uniform sampler2D noiseTex, reflectance;
uniform vec3 sun, ambient, horizon, sunlight;
uniform float time,coverage,haze;
uniform vec2 shore;
varying vec3 relativePoint;
varying float landHeight,gradient;
varying vec3 terrainNormal;
varying vec2 local,reflectanceUV;
float noise2D(vec2 p){return texture2D(noiseTex,(p+.5)/256.).x;}
float field(vec2 p){
  return noise2D(p)*.535+noise2D(p*2.143)*.282+noise2D(p*4.152)*.124+noise2D(p*9.68)*.059;
}
float shadeAt(vec2 p) {
  if(coverage<.05)return 1.;
  float n=field((p+vec2(time*14.,-time*3.))*.00038);
  return 1.-.46*smoothstep(.83-coverage*.56,.96-coverage*.54,n);
}
vec3 ocean(vec2 p, vec3 view, float distance, float shade) {
  vec2 uv = p*vec2(.021,.056);
  vec2 shift=vec2(time*.384,-time*.272);
  vec2 chop=texture2D(noiseTex,(uv+shift)/256.).rg-.5;
  chop+=.7*(texture2D(noiseTex,(uv*2.934-shift)/256.).ba-.5);
  chop+=.48*(texture2D(noiseTex,(uv*7.12+shift.yx*2.25)/256.).br-.5);
  chop+=.28*(texture2D(noiseTex,(uv*17.64+shift.xy*3.28)/256.).gb-.5);
  float gust=field(p*.001);
  float flatten=1.-smoothstep(3500.,48000.,distance);
  vec3 normal=normalize(vec3(chop.x*.161,1.,chop.y*.223)*vec3(flatten,1.,flatten));
  float fresnel=pow(1.-max(0.,dot(-view,normal)),4.7);
  float coastal=.36*pow(1.-clamp(-landHeight/6.,0.,1.),3.);
  vec3 water=mix(vec3(.017,.136,.217),vec3(.06,.371,.43),coastal+.28*gust);
  vec3 reflected=reflect(view,normal);
  float spec=max(0.,dot(reflected,sun));
  float ripple=pow(spec,186.)*1.41+pow(spec,1480.)*3.45;
  vec3 c=mix(water*ambient*(.73+.54*gust),horizon*.732,fresnel*.87);
  c*=.54+.46*shade;
  c+=sunlight*shade*(ripple+.131*pow(spec,11.));
  float foam=(1.-smoothstep(.02,.18,abs(landHeight)))*(.16+.42*noise2D(uv+shift));
  return c+vec3(.56,.66,.69)*foam*ambient;
}
vec3 land(vec2 p,float distance,float shade){
  float n=field(p*.0023);
  vec2 detail=texture2D(noiseTex,p*.00016).gb-.5;
  float ridged=abs((field(p*.0046)-.47)*1.7);
  vec3 N=normalize(terrainNormal+vec3(detail.x*.151,0.,detail.y*.153));
  float lambert=max(0.,dot(N,sun));
  vec3 grass=mix(vec3(.17,.218,.121),vec3(.486,.465,.277),smoothstep(.28,.69,n));
  vec3 wood=mix(vec3(.042,.092,.056),vec3(.174,.227,.107),n);
  float forest=smoothstep(45.,220.,landHeight)+smoothstep(.002,.026,gradient);
  vec3 ground=mix(grass,wood,min(1.,forest));
  vec3 rock=vec3(.313,.292,.271)*(.7+ridged);
  float cliff=smoothstep(.069,.272,gradient+ridged*.056);
  ground=mix(ground,rock,cliff);
  ground=mix(ground,vec3(.4,.406,.424),smoothstep(2850.,3860.,landHeight+n*194.));
  vec2 plots=mat2(.866,-.5,.5,.866)*p*vec2(.008,.0037);
  float focus=1.-smoothstep(7700.,21000.,distance);
  float fertile=(1.-smoothstep(15.,146.,landHeight))*(1.-smoothstep(.001,.014,gradient));
  float parcel=texture2D(noiseTex,(floor(plots)+.51)/256.).r;
  vec2 edge=min(fract(plots),1.-fract(plots));
  float road=1.-smoothstep(.004,.025,min(edge.x,edge.y));
  vec3 fields=mix(vec3(.107,.181,.103),vec3(.423,.383,.24),parcel)+.105*road;
  float built=smoothstep(.57,.82,field(p*.00032));
  fields=mix(fields,vec3(.324,.345,.334)+.197*detail.x,built);
  ground=mix(ground,fields,fertile*.39);
  vec3 sampleRGB=texture2D(reflectance,reflectanceUV).rgb;
  float edgeFade=1.-smoothstep(.403,.498,max(abs(reflectanceUV.x-.5),abs(reflectanceUV.y-.5)));
  float available=smoothstep(.006,.14,dot(sampleRGB,vec3(.3,.6,.1)))*edgeFade;
  ground=mix(ground,sampleRGB*vec3(.856,.95,.891),available*.936);
  ground=mix(vec3(.447,.402,.266),ground,smoothstep(.21,3.4,landHeight));
  float surfaceNoise=texture2D(noiseTex,p*.004).b;
  ground*=.836+focus*.25*surfaceNoise+detail.y*.15+ridged*.24;
  // Subtle airport grass transition keeps runway surrounds visually level.
  float airport=1.-smoothstep(137.,358.,length(shore+vec2(p.x,p.y)));
  ground=mix(ground,grass,airport*.62);
  return ground*(ambient*.53+sunlight*lambert*.71*shade)*(.84+.28*n);
}
void main() {
  float d=length(relativePoint);
  vec3 view=relativePoint/max(.1,d);
  float shade=shadeAt(local);
  vec3 c;
  if(landHeight<.06)c=ocean(local,view,d,shade);
  else c=land(local,d,shade);
  float toward=pow(max(0.,dot(view,sun)),8.);
  float fog=1.-exp(-d*haze*(1.04-clamp(landHeight/6800.,0.,.61)));
  vec3 mist=mix(horizon*.78,horizon+.116*sunlight,toward);
  c=mix(c,mist,fog);
  gl_FragColor=vec4(c,1.);
}
`;

export interface SkyUniforms {
  sun:{value:T.Vector3};ambient:{value:T.Vector3};horizon:{value:T.Vector3};
  sunlight:{value:T.Vector3};time:{value:number};coverage:{value:number};haze:{value:number};
}

export class Landscape {
  readonly mesh:T.Mesh<T.BufferGeometry,T.ShaderMaterial>;
  private readonly detail=heights(1801,1801);
  private readonly overview=heights(751,601);
  private readonly sheet=canvas(3000,3000);
  private readonly albedo=new T.CanvasTexture(this.sheet.canvas);
  private revision=0;
  pending:Promise<void>=Promise.resolve();
  private readonly table=new Uint16Array(6020);
  private west=-1;
  private south=-1;
  constructor(private readonly atlas:Atlas,sky:SkyUniforms,low:boolean) {
    for(let i=0;i<this.table.length;++i)this.table[i]=T.DataUtils.toHalfFloat(i-7);
    const pixels=this.overview.pixels,coarse=atlas.overview();
    for(let i=0;i<pixels.length;i++)pixels[i]=this.table[coarse[i]+7];
    const mat=new T.ShaderMaterial({uniforms:{
      ...sky,detail:{value:this.detail.t},overview:{value:this.overview.t},noiseTex:{value:noiseMap()},
      reflectance:{value:this.albedo},
      heightAboveSea:{value:0},gridOrigin:{value:new T.Vector2()},localOrigin:{value:new T.Vector2()},
      wideOrigin:{value:new T.Vector2()},spacing:{value:new T.Vector2()},shore:{value:new T.Vector2()},
    },vertexShader,fragmentShader,side:T.DoubleSide});
    this.mesh=new T.Mesh(radialGrid(low?65:104),mat);
    this.mesh.frustumCulled=false;
  }
  private async surface(west:number,south:number) {
    const stamp=++this.revision;
    this.sheet.fillStyle="#000";this.sheet.fillRect(0,0,3000,3000);
    this.albedo.needsUpdate=true;
    await Promise.all([0,1,2,3].map(async n=>{
      const x=n%2,y=n>>1;
      const key="N"+(south+y)+"E"+(west+x)+".webp";
      if(!this.atlas.available.has(key))return;
      const image=new Image();
      image.src="surface/"+key;
      await image.decode();
      if(this.revision===stamp)this.sheet.drawImage(image,x*1500,(1-y)*1500);
    }));
    if(this.revision===stamp)this.albedo.needsUpdate=true;
  }
  setQuality(low:boolean) {
    this.mesh.geometry.dispose();
    this.mesh.geometry=radialGrid(low?65:104);
  }
  update(eye:V) {
    const [lat,lon,alt]=eye;
    const west=clamp(Math.floor(lon-.5),115,123),south=clamp(Math.floor(lat-.5),21,27);
    if(west!==this.west || south!==this.south){
      this.west=west;this.south=south;
      this.pending=this.surface(west,south).catch(e=>console.warn("Albedo fallback",e));
      const dst=this.detail.pixels;
      for(let x=0;x<2;++x)for(let y=0;y<2;++y){
        const tile=this.atlas.page(x+west,y+south)!;
        for(let j=0;j<=900;++j) {
          const start=(900*y+j)*1801+x*900,src=j*901;
          for(let k=0;k<=900;++k)dst[start+k]=this.table[tile[src+k]+7];
        }
      }
      this.detail.t.needsUpdate=true;
    }
    const u=this.mesh.material.uniforms;
    const [e,n]=metreScale(lat);
    u.spacing.value.set(1/e,1/n);
    u.heightAboveSea.value=alt;
    u.localOrigin.value.set((lon-west)*900,(lat-south)*900);
    u.wideOrigin.value.set((lon-115)*75,(lat-21)*75);
    u.gridOrigin.value.set((lon-120)*101000,(lat-25)*110780);
    u.shore.value.set(0,0);
  }
  dispose(){
    this.mesh.geometry.dispose();this.mesh.material.dispose();
    this.mesh.material.uniforms.noiseTex.value.dispose();
    ++this.revision;this.albedo.dispose();this.sheet.canvas.width=1;
    this.overview.t.dispose(); this.detail.t.dispose();
  }
}
