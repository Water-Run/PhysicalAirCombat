// SPDX-License-Identifier: GPL-3.0-or-later
// A stationary observer over fictional islands. The only per-frame work is
// camera rotation, atmospheric lighting, water and filtering the two panoramas.

const vertexSource = `#version 300 es
out vec2 uv;
void main() {
    uv = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    gl_Position = vec4(2.0*uv - 1.0, 0.0, 1.0);
}`;

const common = `#version 300 es
precision highp float;
precision highp sampler3D;
in vec2 uv;
out vec4 color;
const float tau = 6.2831853;
const vec3 sun = vec3(0.417,0.211,0.884);
`;

// Integrate opacity and approximate direct lighting through a 3-D density field.
// The panorama stores premultiplied radiance so highlights stay behind the clouds.
const clouds = common + `
uniform sampler3D volume;
float density(vec3 p, vec4 weight) {
    vec3 q = p * vec3(0.014,0.016,0.014);
    float n = .5 + .51*(texture(volume,q).r-.5);
    n += dot(weight,vec4(
          texture(volume,q*2.16).r,
          texture(volume,q*4.53).r,
          texture(volume,q*10.2).r,
          texture(volume,q*19.5).r)-.5);
    float h = (p.y - 1.0) * 0.59;
    return clamp((n - 0.541 - 0.88*(h-0.48)*(h-0.48))*9.,0.0,1.0);
}
void main() {
    float a = (uv.x-0.5)*tau;
    float e = uv.y*uv.y*0.25*tau;
    vec3 d = vec3(sin(a)*cos(e),sin(e),cos(a)*cos(e));
    float stepSize = (min(40.,2.7/d.y)-1./d.y)/40.;
    color = vec4(0.);
    if (stepSize < 0.) return;
    // Fade noise frequencies that are finer than the ray's sampling interval.
    vec4 weight = vec4(.27,.13,.065,.025) *
        (1.-smoothstep(.57,1.65,stepSize*vec4(2.,4.,9.,18.)));
    float jitter=texelFetch(volume,ivec3(ivec2(gl_FragCoord.xy)&63,0),0).r;
    vec3 p = d*(1./d.y+jitter*stepSize);
    float glare = pow(max(dot(sun,d),0.),8.);
    for(int i=0;i<40;i++) {
        float rho = density(p,weight);
        if (rho>0.) {
            float light = exp(-2.8*density(p+0.28*sun,weight)-1.6*density(p+0.68*sun,weight));
            vec3 shade = mix(vec3(.50,.59,.69),vec3(.92,.92,.96),(p.y-1.)*.59);
            vec3 lit = mix(shade,vec3(1.,.99,.92),light);
            lit += glare*vec3(.23,.13,.04)*(.5+light);
            float alpha = 1.0-exp(-1.6*rho*stepSize);
            color += vec4(lit,1.)*(alpha*(1.-color.a));
            if(color.a>.995) break;
        }
        p += d*stepSize;
    }
    color *= smoothstep(.02,.16,d.y)*smoothstep(.018,.17,length(d-sun));
}`;

const view = common + `
uniform sampler2D cloudMap;
uniform sampler2D mountains;
uniform sampler2D waves;
uniform mat3 camera;
uniform float aspect;
uniform float time;

vec4 filtered(sampler2D image, vec2 coord, float radius) {
    vec2 stepUV = radius/vec2(textureSize(image,0));
    vec2 opposite = vec2(-stepUV.x,stepUV.y);
    return .25*(texture(image,coord+stepUV)+texture(image,coord-stepUV)
             + texture(image,coord+opposite)+texture(image,coord-opposite));
}
void main() {
    // tan(60° / 2) = 1 / sqrt(3). The same projection is used for the HUD.
    vec2 screen=(2.*uv-1.)*vec2(aspect,1.);
    vec3 d=camera*normalize(vec3(screen,1.7320508));
    float az=atan(d.x,d.z)/tau+.5;
    float elevation=asin(clamp(d.y,-1.,1.));
    float solar=length(d-sun);
    vec3 horizon = mix(vec3(.68,.79,.86),vec3(1.,.84,.64),exp(-3.5*solar));
    vec3 glow = vec3(1.,.69,.33)*(.56*exp(-solar*4.6)+.75*exp(-solar*20.));
    vec3 c;
    if (d.y>=0.) {
        c = mix(horizon,vec3(.06,.30,.55),1.-exp(-d.y*3.9));
        c += glow;
        c += vec3(1.)*(1.-smoothstep(.012,.016,solar));
        vec2 cloudUV = vec2(az,sqrt(4.*elevation/tau));
        vec4 cl = filtered(cloudMap, cloudUV, .77);
        c = c*(1.-cl.a)+cl.rgb;
    } else {
        vec2 p = d.xz / max(-d.y,.007);
        vec2 q = p*vec2(.085,.31);
        float ripple = texture(waves,q+time*.003).r-.5;
        ripple += .62*(texture(waves,q*2.38-time*.0043).r-.5);
        ripple += .38*(texture(waves,q*5.08+time*.007).r-.5);
        vec2 delta = normalize(d.xz)-normalize(sun.xz);
        float reflection = exp(-41.*dot(delta,delta)-5.5*abs(d.y+sun.y));
        float flash = smoothstep(.26,.64,ripple+.24*reflection);
        c = mix(vec3(.018,.148,.234), vec3(.27,.54,.69),exp(4.*d.y));
        c += .108*ripple+ .058*texture(waves,p*.007).r;
        c += vec3(1.,.74,.41)*reflection*(.55+1.55*flash);
        c = mix(c,horizon+glow,exp(32.*d.y));
    }
    if (elevation>-.65 && elevation<.19) {
        vec2 coord = vec2(az,(elevation+.65)/.84);
        vec4 land = filtered(mountains, coord, .65);
        c = c*(1.-land.a)+land.rgb;
    }
    c += vec3(1.,.69,.28)*.17*exp(-solar*8.);
    c *= 1.-.105*dot(uv-.5,uv-.5);
    color=vec4(c,1.);
}`;

// Project a seeded height field front-to-back into cylindrical strips. Position
// and camera height are in km. Every covered pixel is written at most once.
function makeCoast(random, width) {
    const height = 640;
    const pixels = new Uint8ClampedArray(width * height * 4);
    const at = (x, z) => random[(x & 255) + ((z & 255) << 8)] / 255 - 0.5;
    function noise(x, z) {
        const i = Math.floor(x), j = Math.floor(z);
        const a = x-i, b = z-j;
        return (at(i,j)*(1-a)+at(i+1,j)*a)*(1-b)
              +(at(i,j+1)*(1-a)+at(i+1,j+1)*a)*b;
    }
    const sq = x => x*x;
    function ground(x, z) {
        const ridge = Math.max(
            1.05 - sq((x+5)/3.8) - sq((z-6)/3.5),
            .68 - sq((x-5.8)/3.2) - sq((z-8)/3.6),
            .28 - sq((x-.3)/2.3) - sq((z-13)/2.1),
            2.1 - sq((x+11)/11) - sq((z-28)/6),
            1.9 - sq((x-8)/10) - sq((z-31)/7),
            1.4 - sq((x-17)/6) - sq((z+1)/10),
            1.8 - sq((x+1)/13) - sq((z+17)/4));
        if (ridge < -1) return -1;
        return ridge*.66 + .78*noise(x*.58,z*.58)+.41*noise(x*1.42,z*1.42)
             + .17*noise(x*3.4,z*3.4)+.095*noise(x*8.46,z*8.46)+.04*noise(x*25,z*25);
    }
    for(let i=0;i<width;i++) {
        const a = ((i+.5)/width-.5)*2*Math.PI;
        const dx = Math.sin(a), dz = Math.cos(a);
        let end = 0, offshore = true;
        for(let r=2;r<42;r*=1.006) {
            const x = r*dx, z = r*dz;
            const h = ground(x,z);
            const top = Math.round((Math.atan((Math.max(0,h)-1.18)/r)+.65)*height/.84);
            if(h<=0) {
                if (top > end) {
                    offshore = true;
                    end = top;
                }
                continue;
            }
            if (top <= end) continue;
            if (offshore) {
                const depth = Math.ceil(15/r);
                for(let j=1; j<=depth && j<=end; j++) {
                    const k = (i+width*(end-j))*4;
                    if (pixels[k+3]) break;
                    const alpha = 1 - j/(depth+1);
                    pixels[k]=alpha*33;
                    pixels[k+1]=alpha*94;
                    pixels[k+2]=alpha*90;
                    pixels[k+3]=alpha*139;
                }
                offshore = false;
            }
            const step = .014 + .003*r;
            const slope = (ground(x-.43*step,z-.90*step)-h)/step;
            const light = Math.min(1,Math.max(.04,.28+.58*slope));
            const fog = 1-Math.exp(-r*.050);
            const shore = 1-Math.min(h*28,1);
            const red = (1-fog)*(4+81*light+101*shore)+fog*162;
            const green = (1-fog)*(24+76*light+93*shore)+fog*188;
            const blue = (1-fog)*(31+20*light+72*shore)+fog*208;
            for(let y=end;y<top;y++) {
                const k = (i+width*y)*4;
                pixels[k]=red;
                pixels[k+1]=green;
                pixels[k+2]=blue;
                pixels[k+3]=255;
            }
            end=top;
        }
    }
    return {width,height,pixels};
}

/** Create once per full-screen canvas. Returns a draw function or null for the CSS fallback. */
export function createSky(canvas) {
    let gl;
    function program(source) {
        const result = gl.createProgram();
        for (const [kind, text] of [[gl.VERTEX_SHADER,vertexSource],[gl.FRAGMENT_SHADER,source]]) {
            const shader = gl.createShader(kind);
            gl.shaderSource(shader,text);
            gl.compileShader(shader);
            if (!gl.getShaderParameter(shader,gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(shader));
            gl.attachShader(result,shader);
            gl.deleteShader(shader);
        }
        gl.linkProgram(result);
        if (!gl.getProgramParameter(result,gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(result));
        gl.useProgram(result);
        return result;
    }

    function texture(unit, target, repeatY) {
        const tex = gl.createTexture();
        gl.activeTexture(gl.TEXTURE0+unit);
        gl.bindTexture(target,tex);
        gl.texParameteri(target,gl.TEXTURE_MIN_FILTER,gl.LINEAR);
        gl.texParameteri(target,gl.TEXTURE_MAG_FILTER,gl.LINEAR);
        gl.texParameteri(target,gl.TEXTURE_WRAP_T,repeatY ? gl.REPEAT : gl.CLAMP_TO_EDGE);
        return tex;
    }

    try {
        gl = canvas.getContext("webgl2", { alpha:false, antialias:false, depth:false });
        if (!gl) return null;
        let seed = 537;
        const bytes = new Uint8Array(64**3);
        for(let i=0;i<bytes.length;i++) {
            seed = (Math.imul(1664525,seed)+1013904223) >>> 0;
            bytes[i] = seed >>> 24;
        }
        const target = gl.TEXTURE_2D;
        const bake = program(clouds);
        const field = texture(0,gl.TEXTURE_3D,true);
        gl.texImage3D(gl.TEXTURE_3D,0,gl.R8,64,64,64,0,gl.RED,gl.UNSIGNED_BYTE,bytes);
        gl.uniform1i(gl.getUniformLocation(bake,"volume"),0);
        const sky = texture(1,target,false);
        gl.texImage2D(target,0,gl.RGBA8,2048,512,0,gl.RGBA,gl.UNSIGNED_BYTE,null);
        const fb = gl.createFramebuffer();
        gl.bindFramebuffer(gl.FRAMEBUFFER,fb);
        gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,target,sky,0);
        if (gl.checkFramebufferStatus(gl.FRAMEBUFFER)!==gl.FRAMEBUFFER_COMPLETE) throw Error("Cloud buffer unavailable");
        gl.viewport(0,0,2048,512);
        gl.drawArrays(gl.TRIANGLES,0,3);
        gl.bindFramebuffer(gl.FRAMEBUFFER,null);
        gl.deleteFramebuffer(fb);
        gl.deleteProgram(bake);
        gl.deleteTexture(field);
        // Overlap the one-off GPU cloud pass with the CPU terrain pass.
        gl.flush();

        const scene = program(view);
        const loc = name => gl.getUniformLocation(scene,name);
        const coast = makeCoast(bytes,Math.min(4096,gl.getParameter(gl.MAX_TEXTURE_SIZE)));
        texture(2,target,false);
        gl.texImage2D(target,0,gl.RGBA8,coast.width,coast.height,0,gl.RGBA,gl.UNSIGNED_BYTE,coast.pixels);
        texture(3,target,true);
        gl.texImage2D(target,0,gl.R8,256,256,0,gl.RED,gl.UNSIGNED_BYTE,bytes);
        gl.texParameteri(target,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR);
        gl.generateMipmap(target);
        gl.uniform1i(loc("cloudMap"),1);
        gl.uniform1i(loc("mountains"),2);
        gl.uniform1i(loc("waves"),3);
        if (gl.getError() !== gl.NO_ERROR) throw Error("Sky texture allocation failed");
        const camera=loc("camera"), aspect=loc("aspect"), time=loc("time");
        const radians = Math.PI/180;
        return function draw(rollDeg=0,pitchDeg=0,headingDeg=90,tSeconds=0) {
            const w=canvas.clientWidth || 1, h=canvas.clientHeight || 1;
            const scale=Math.min(window.devicePixelRatio || 1,Math.sqrt(1500000/(w*h)));
            const width=Math.max(1,Math.round(w*scale)), height=Math.max(1,Math.round(h*scale));
            if(canvas.width!==width || canvas.height!==height) {
                canvas.width=width;
                canvas.height=height;
            }
            const r=rollDeg*radians, p=pitchDeg*radians, a=(headingDeg-90)*radians;
            const cr=Math.cos(r), sr=Math.sin(r), cp=Math.cos(p), sp=Math.sin(p);
            const ca=Math.cos(a), sa=Math.sin(a);
            // Camera right, up, forward in world space. A right bank lowers
            // the right wing, so the horizon rises on the right side.
            gl.uniformMatrix3fv(camera,false,[
                ca*cr+sa*sp*sr, -cp*sr, -sa*cr+ca*sp*sr,
                ca*sr-sa*sp*cr, cp*cr, -sa*sr-ca*sp*cr,
                sa*cp, sp, ca*cp,
            ]);
            gl.uniform1f(aspect,w/h);
            gl.uniform1f(time,tSeconds);
            gl.viewport(0,0,width,height);
            gl.drawArrays(gl.TRIANGLES,0,3);
        };
    } catch (error) {
        console.warn("PhysicalAirCombat sky unavailable",error);
        return null;
    }
}
