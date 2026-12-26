// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {clamp,deg,lerp,randomSource,type V} from "./geometry";
import type {SkyUniforms} from "./landscape";

const vertexShader=`
varying vec2 st;
void main(){
  st=uv;
  gl_Position=vec4(position.xy,0.,1.);
}
`;
const shared=`
precision highp float;
varying vec2 st;
uniform sampler2D depthMap;
uniform vec2 planes;
uniform vec2 slope;
uniform mat3 viewToWorld;
uniform vec3 sun,sunlight,ambient,horizon,origin;
uniform float haze,time,coverage,bottom,top;
vec3 rayDirection(){return viewToWorld*vec3((st*2.-1.)*slope,-1.);}
float viewDistance(float depth, float rayLength) {
  return planes.x*planes.y*rayLength/(planes.y-depth*(planes.y-planes.x));
}
`;

// Resolve the near and far intersections with a finite cloud layer. The ray
// starts at the eye when inside the layer and stops at opaque terrain.
const cloudShader=shared+`
precision highp sampler3D;
uniform sampler3D noise3;
uniform float quality;
float noiseAt(vec3 p){return texture(noise3,p/64.).r;}
float shape(vec3 p){
  float y=(p.y-bottom)/(top-bottom);
  float e=smoothstep(.005,.212,y)*(1.-smoothstep(.546,1.,y));
  vec3 q=p*vec3(.00052,.00104,.00052);
  float large=noiseAt(q);
  float texture1=noiseAt(q*2.737);
  float d=.611*large+.256*texture1+.133*noiseAt(q*6.113);
  return ((d-.707+.397*coverage)*e-.118*(1.-e));
}
float density(vec3 p) {
  float base=shape(p);
  if(base<-.042)return 0.;
  float small=noiseAt(p*.00814);
  float detail=(small-.5)*.135;
  if(quality>.45)detail+=(noiseAt(p*.02254)-.5)*.045;
  return clamp((base+detail)*6.6,0.,1.);
}
void main(){
  if(coverage<.017){gl_FragColor=vec4(0.);return;}
  vec3 view=rayDirection();
  vec3 ray=normalize(view);
  float dy=abs(ray.y)<.00018?.00018:ray.y;
  float a=(bottom-origin.y)/dy,b=(top-origin.y)/dy;
  float nearT=max(0.,min(a,b));
  float farT=min(max(a,b),min(43000.,viewDistance(texture2D(depthMap,st).x,length(view))));
  if(nearT>=farT){gl_FragColor=vec4(0.);return;}
  float span=farT-nearT;
  float n=mix(11.,29.,quality);
  float stepSize=max(10.,span/n);
  float rand=texture(noise3,vec3(gl_FragCoord.xy/64.,.028)).r;
  float t=nearT+stepSize*(.381+rand*.238);
  float phase=pow(max(0.,dot(sun,ray)),11.);
  float front=pow(max(0.,dot(sun,ray)),5.);
  vec4 acc=vec4(0.);
  vec3 drift=vec3(time*12.,0.,-time*3.);
  for(int i=0;i<33;++i){
    if(t>farT || acc.a>.994)break;
    vec3 p=origin+t*ray+drift;
    float rho=density(p);
    if(rho>.001){
      float shadow=max(0.,shape(p+sun*230.))*5.6;
      if(quality>.24)shadow+=max(0.,shape(p+sun*617.))*4.;
      float direct=exp(-1.73*shadow);
      float h=clamp((p.y-bottom)/(top-bottom),0.,1.);
      vec3 cool=mix(vec3(.275,.346,.439),vec3(.697,.761,.829),h);
      vec3 scatter=cool*ambient*(.838-.17*rho)+sunlight*(.135+.438*direct);
      scatter+=sunlight*(.316*phase+.127*front)*(.274+direct)*(1.12-.39*rho);
      float opacity=1.-exp(-rho*min(460.,stepSize)*.00945);
      float distanceFog=clamp(1.-exp(-haze*t*.47),0.,.94);
      vec3 radiance=clamp(mix(scatter,horizon+sunlight*phase*.1,distanceFog),vec3(0.),vec3(1.));
      acc+=vec4(radiance,1.)*(opacity*(1.-acc.a));
    }
    t+=stepSize;
  }
  gl_FragColor=acc;
}
`;

const compositeShader=shared+`
uniform sampler2D landscapeMap,cloudMap;
uniform vec3 zenith;
uniform vec2 texel;
uniform float dusk;
vec3 sky(vec3 ray){
  float h=max(0.,ray.y+.013);
  vec3 rgb=mix(horizon,zenith,1.-exp(-h*3.69));
  float light=length(ray-sun);
  vec3 solar=mix(vec3(1.,.71,.415),vec3(1.,.917,.778),sun.y);
  rgb+=sunlight*solar*(.371*exp(-light*3.3)+.798*exp(-light*18.2));
  rgb+=clamp(5.*sun.y+.49,0.,1.)*vec3(1.,.895,.67)*(1.-smoothstep(.009,.011,light));
  vec2 v=ray.xz/max(.14,ray.y+.15);
  float w=sin(v.x*14.+v.y*3.1+sin(v.y*27.+time*.004));
  rgb+=sunlight*.012*w*smoothstep(.04,.3,h);
  if(dusk>.61 && h>.06){
    vec2 c=ray.xz/(1.+ray.y)*370.;
    float star=step(.994,fract(sin(dot(floor(c),vec2(91.,41.)))*6721.));
    rgb+=star*dusk*.427*(1.-smoothstep(.03,.22,length(fract(c)-.5)));
  }
  return rgb;
}
void main(){
  vec3 ray=normalize(rayDirection());
  float depth=texture2D(depthMap,st).x;
  vec3 base=depth>.99999985?sky(ray):texture2D(landscapeMap,st).rgb;
  vec4 layer=texture2D(cloudMap,st)*.36;
  vec2 d=texel*.716;
  layer+=.16*(texture2D(cloudMap,st+d)+texture2D(cloudMap,st-d)+
     texture2D(cloudMap,st+vec2(d.x,-d.y))+texture2D(cloudMap,st-vec2(d.x,-d.y)));
  float above=origin.y<=bottom?bottom-origin.y:origin.y>top?origin.y-top:0.;
  if(depth<.99999985 && above>0. && abs(ray.y)*viewDistance(depth,length(rayDirection()))+2.<above)layer=vec4(0.);
  vec3 col=base*(1.-layer.a)+layer.rgb;
  float g=pow(max(0.,dot(sun,ray)),64.)*.173*(1.-.93*layer.a);
  col+=sunlight*g;
  float grain=fract(52.982*fract(dot(gl_FragCoord.xy,vec2(.06711056,.00583715))));
  col+=.006*(grain-.5);
  col*=1.-.192*dot(st-.5,st-.5);
  gl_FragColor=vec4(col,1.);
}
`;

function volume() {
  const noise=new Uint8Array(64**3);
  const next=randomSource(6512668);
  for(let i=0;i<noise.length;i++)noise[i]=Math.floor(next()*256);
  const tex=new T.Data3DTexture(noise,64,64,64);
  tex.wrapS=tex.wrapT=tex.wrapR=T.RepeatWrapping;
  tex.minFilter=tex.magFilter=T.LinearFilter;
  tex.format=T.RedFormat;tex.unpackAlignment=1;tex.needsUpdate=true;
  return tex;
}

export class Atmosphere {
  readonly shared:SkyUniforms={
    sun:{value:new T.Vector3()},ambient:{value:new T.Vector3()},sunlight:{value:new T.Vector3()},
    horizon:{value:new T.Vector3()},time:{value:0},coverage:{value:.6},haze:{value:.000035},
  };
  readonly depth=new T.DepthTexture(1,1,T.UnsignedIntType);
  readonly sceneTarget=new T.WebGLRenderTarget(1,1,{depthTexture:this.depth,depthBuffer:true});
  readonly cloudTarget=new T.WebGLRenderTarget(1,1,{depthBuffer:false});
  readonly camera=new T.OrthographicCamera(-1,1,1,-1,0,1);
  readonly quad:T.Mesh<T.PlaneGeometry,T.ShaderMaterial>;
  private readonly vol=volume();
  private readonly cloud:T.ShaderMaterial;
  private readonly composite:T.ShaderMaterial;
  private readonly scene=new T.Scene();
  private readonly u={
    ...this.shared, depthMap:{value:this.depth}, planes:{value:new T.Vector2()},slope:{value:new T.Vector2()},
    viewToWorld:{value:new T.Matrix3()},origin:{value:new T.Vector3()},bottom:{value:1600},top:{value:3200},
    zenith:{value:new T.Vector3()},texel:{value:new T.Vector2()},quality:{value:1},dusk:{value:0},
  };
  constructor(){
    this.cloud=new T.ShaderMaterial({uniforms:{...this.u,noise3:{value:this.vol}},
      vertexShader,fragmentShader:cloudShader,depthTest:false,depthWrite:false});
    this.composite=new T.ShaderMaterial({uniforms:{...this.u,landscapeMap:{value:this.sceneTarget.texture},
      cloudMap:{value:this.cloudTarget.texture}},vertexShader,fragmentShader:compositeShader,
      depthTest:false,depthWrite:false});
    this.quad=new T.Mesh(new T.PlaneGeometry(2,2),this.cloud);
    this.quad.frustumCulled=false;this.scene.add(this.quad);
    this.depth.minFilter=this.depth.magFilter=T.NearestFilter;
  }
  conditions(hour:number,weather:number) {
    const daylight=clamp(Math.sin((hour-6)*Math.PI/12)*.82,-.37,.91);
    const sun=this.shared.sun.value;
    const yaw=(hour-6)*15+74;
    const el=Math.asin(daylight);
    sun.set(Math.sin(yaw*deg)*Math.cos(el),daylight,-Math.cos(yaw*deg)*Math.cos(el));
    const brightness=clamp((daylight+.17)*3.61,.115,1.);
    const warm=clamp(1.-daylight*1.98);
    const storm=weather===3,overcast=weather===2;
    this.shared.coverage.value=[0,.435,.83,1][weather];
    this.shared.haze.value=[.000022,.000039,.000064,.00012][weather];
    this.u.bottom.value=[0,3280,1150,626][weather];
    this.u.top.value=[1,4860,2600,3350][weather];
    this.u.dusk.value=1-brightness;
    this.shared.sunlight.value.set(1.12,lerp(1.01,.618,warm),lerp(.925,.321,warm))
      .multiplyScalar(clamp(daylight*6+.45,0,1)*(storm?.62:overcast?.78:1));
    this.shared.ambient.value.set(.846,.947,1.113).multiplyScalar(brightness*(storm?.67:overcast?.86:1.));
    this.shared.horizon.value.set(.808+.135*warm,.859-.044*warm,.892-.22*warm).multiplyScalar(brightness*(storm?.65:overcast?.87:1));
    this.u.zenith.value.set(.045,.246,.498).multiplyScalar(brightness*(storm?.635:1));
  }
  resize(width:number,height:number,quality:number){
    this.sceneTarget.setSize(width,height);
    const q=quality===0?.276:quality===1?.44:.622;
    const w=Math.max(2,Math.floor(width*q)),h=Math.max(2,Math.floor(height*q));
    this.cloudTarget.setSize(w,h);
    this.u.quality.value=[0.,.54,1.][quality];this.u.texel.value.set(1/w,1/h);
  }
  draw(renderer:T.WebGLRenderer,camera:T.PerspectiveCamera,earth:T.Scene,eye:V,time:number){
    camera.updateMatrixWorld();
    this.shared.time.value=time;
    this.u.viewToWorld.value.setFromMatrix4(camera.matrixWorld);
    const dy=Math.tan(camera.fov*deg*.5);
    this.u.slope.value.set(dy*camera.aspect,dy);this.u.planes.value.set(camera.near,camera.far);
    this.u.origin.value.set((eye[1]-120)*101000,eye[2],(25-eye[0])*110780);
    renderer.setRenderTarget(this.sceneTarget);
    renderer.clear();
    renderer.render(earth,camera);
    renderer.setRenderTarget(this.cloudTarget);
    this.quad.material=this.cloud;
    renderer.render(this.scene,this.camera);
    renderer.setRenderTarget(null);
    this.quad.material=this.composite;
    renderer.render(this.scene,this.camera);
    renderer.clearDepth();
  }
  dispose(){
    this.quad.geometry.dispose();this.cloud.dispose();this.composite.dispose();
    this.vol.dispose();this.depth.dispose();this.sceneTarget.dispose();this.cloudTarget.dispose();
  }
}
