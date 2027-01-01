// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/breakup.hpp>
#include <aircombat/scenery.hpp>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <numeric>
#include <utility>

namespace aircombat {
namespace {
struct Random {
    uint32_t value=1;
    double next() {
        value=1664525U*value+1013904223U;
        return (value>>8)*(1./16777216.);
    }
    Vec unit(){
        const double t=2.*std::numbers::pi*next(),z=2.*next()-1.;
        const double w=std::sqrt(std::max(0.,1.-z*z));
        return {w*std::cos(t),z,w*std::sin(t)};
    }
};
Vec interp(Vec a,Vec b,double t){return a+(b-a)*t;}
Vec material(const SkinCell& cell,double x,double y,double z){
    const auto& q=cell.point;
    auto layer=[&](int j){return interp(interp(q[j],q[j+1],x),interp(q[j+2],q[j+3],x),y);};
    return interp(layer(0),layer(4),z);
}
struct Voxel {
    int parent;
    Vec p,half;
    double density,stress;
};
int find(std::vector<Voxel>& v,int a){
    while(v[a].parent!=a){
        v[a].parent=v[v[a].parent].parent;
        a=v[a].parent;
    }
    return a;
}
struct Component {
    Vec center{},lo{1.e9,1.e9,1.e9},hi{-1.e9,-1.e9,-1.e9};
    double mass=0.;
    void add(const Voxel& v){
        center+=v.p*v.density;mass+=v.density;
        const auto a=v.p-v.half,b=v.p+v.half;
        lo={std::min(a.x,lo.x),std::min(a.y,lo.y),std::min(a.z,lo.z)};
        hi={std::max(b.x,hi.x),std::max(b.y,hi.y),std::max(b.z,hi.z)};
    }
};
struct Tensor {
    Vec x{},y{},z{};
    void add(const Shard& s) {
        const auto r=s.center;
        const double d=s.inertia()+s.mass*r.squared();
        x+=Vec{d,0.,0.}-r*(r.x*s.mass);
        y+=Vec{0.,d,0.}-r*(r.y*s.mass);
        z+=Vec{0.,0.,d}-r*(r.z*s.mass);
    }
    Vec solve(Vec l)const{
        const auto det=x.dot(y.cross(z));
        if(std::abs(det)<1.e-15)return {};
        return Vec{l.dot(y.cross(z)),l.dot(z.cross(x)),l.dot(x.cross(y))}/det;
    }
};
struct Fracture {
    FragmentSet out;
    Random random;
    Vec site,normal;
    double pitch=0.,severity=0.,scale=0.;
    std::array<double,part_count> weights{};
    std::vector<Voxel> voxels;
    std::vector<Component> components;
    void divide(const SkinCell& cell,double integrity,double fire) {
        const int part=cell.bounds.part;
        const double length=std::max(.014,(material(cell,1.,.5,.5)-material(cell,0.,.5,.5)).length());
        const double height=std::max(.012,(material(cell,.5,1.,.5)-material(cell,.5,0.,.5)).length());
        const double depth=std::max(.015,(material(cell,.5,.5,1.)-material(cell,.5,.5,0.)).length());
        const bool sheet=(part>=RootL&&part<=WingR)||(part>=StabL&&part<=FinR);
        const double step=pitch*(sheet?.81:1.);
        const auto count=[&](double d){return std::clamp(int(std::ceil(d/step)),1,18);};
        const int nx=count(length),ny=count(height),nz=count(depth),size=nx*ny*nz;
        const bool reinforced=part==Keel || (gear_part_id(part)&&part!=NoseGear) || part==MotorL || part==MotorR ||
                              (part>=ExtraMotor && part<Pylon0);
        const double toughness=(reinforced?1.25:sheet?.83:.92)*(.23+.77*integrity)*(1.-.47*fire);
        const Vec half{length/(2.*nx),height/(2.*ny),depth/(2.*nz)};
        voxels.clear();voxels.reserve(size);
        for(int k=0;k<nz;++k)for(int j=0;j<ny;++j)for(int i=0;i<nx;++i){
            const auto p=material(cell,(i+.5)/nx,(j+.5)/ny,(k+.5)/nz);
            const Vec arm=p-site;
            const double propagation=std::exp(-arm.length()/scale);
            const double oblique=std::abs(arm.normalized().dot(normal));
            const double strain=severity*(.239+propagation*(1.09+.74*oblique));
            const bool shell=!i||i==nx-1||!j||j==ny-1||!k||k==nz-1;
            const double amount=half.x*half.y*half.z*(shell?1.:reinforced?.764:.332);
            const auto index=static_cast<int>(voxels.size());
            voxels.push_back({index,p,half,amount,strain});
            weights[part]+=amount;
            auto connect=[&](int adjacent,double strength){
                const double stress=.5*(strain+voxels[adjacent].stress);
                const double limit=toughness*strength*(.23+random.next()*.91);
                if(stress<limit){
                    int left=find(voxels,adjacent),right=find(voxels,index);
                    if(left!=right)voxels[right].parent=left;
                }
            };
            // Material fibres have stronger ties along the spars and
            // longerons than across a thin web or skin.
            if(i)connect(index-1,sheet?1.41:.72);
            if(j)connect(index-nx,.683);
            if(k)connect(index-nx*ny,sheet?.774:1.32);
        }
        components.assign(size,{});
        for(int i=0;i<size;++i)components[find(voxels,i)].add(voxels[i]);
        for(const auto& c:components)if(c.mass>0.) {
            Shard s;
            s.part=part;s.center=c.center/c.mass;s.mass=c.mass;
            s.half=(c.hi-c.lo)*.5;
            s.seed=random.next();s.heat=fire;
            out.shards.push_back(s);
        }
    }
    FragmentSet release(const Motion& motion,std::array<double,part_count> mass){
        // Positions below are relative to the surviving centre of mass.
        // The model datum can be metres away after an asymmetric loss.
        out.origin=motion.basis.world(motion.mass_center).added_to(motion.pos);
        auto& pieces=out.shards;
        if(pieces.empty())return std::move(out);
        // Allocate each panel's dry mass and remaining tank contents once.
        // Recenter on the actual body CG before evaluating orbital momentum.
        Vec centroid;
        double total=0.;
        for(auto& s:pieces){
            s.mass*=mass[s.part]/std::max(1.e-18,weights[s.part]);
            total+=s.mass;centroid+=s.center*s.mass;
        }
        centroid=centroid/std::max(.001,total);
        const double ratio=motion.mass/std::max(.001,total);
        Tensor tensor;
        // Fragment velocities come from fracture work alone. Liquid
        // inventory by itself is neither an ignition nor a second impulse.
        for(auto& s:pieces){
            s.mass*=ratio;
            const auto arm=s.center-site;
            const auto direction=(arm.normalized()*.67+random.unit()*.87+normal*.35).normalized();
            const double scatter=(.65+random.next()*.64)*(.53+std::exp(-arm.length()/scale));
            s.velocity=motion.basis.world(direction*scatter);
            s.omega=random.unit()*(scatter/std::max(.09,s.half.length())*.52);
            s.center=motion.basis.world(s.center-centroid);
            s.axes=motion.basis;
            if(out.wet)s.heat=0.;
            tensor.add(s);
        }
        const Vec extra_v=out.momentum()/motion.mass;
        const Vec extra_spin=tensor.solve(out.angular_momentum());
        for(auto& s:pieces){
            s.velocity-=extra_v+extra_spin.cross(s.center);
            s.omega-=extra_spin;
        }
        const auto spin=tensor.solve(motion.basis.world({motion.inertia.x*motion.omega.x,
                     motion.inertia.y*motion.omega.y,motion.inertia.z*motion.omega.z}));
        const double raw=out.energy();
        const double available=out.work*(out.wet?.023:.104);
        const double multiplier=std::sqrt(available/std::max(1.e-9,raw));
        for(auto& s:pieces){
            s.velocity=motion.velocity+spin.cross(s.center)+s.velocity*multiplier;
            s.omega=spin+s.omega*multiplier;
        }
        return std::move(out);
    }
};
Vec turn(Vec p,Vec v,double c,double s){
    return p*c+v.cross(p)*s+v*(v.dot(p)*(1.-c));
}
}

FragmentSet disintegrate(const Structure& structure,const FlightState& f,double gear,Vec site,
                         Vec normal,double work,bool wet,unsigned seed) {
    const auto motion=Motion::flight(f);
    Fracture fracture;
    fracture.random.value=seed;
    fracture.site=site;fracture.normal=normal;
    fracture.out.work=std::max(0.,work);
    fracture.out.fuel=f.fuel_kg;fracture.out.wet=wet;
    fracture.severity=std::sqrt(work/std::max(1.,structure.collapse_work()));
    fracture.scale=structure.spec().length_m*.487;
    auto skin=collision_skin(structure,f,gear);
    double hottest=0.;
    for(int i:{Keel,RootL,RootR,WingL,WingR}){
        const auto& p=structure.part(i);
        if(!p.detached)hottest=std::max(hottest,std::max(p.fire,p.heat));
    }
    fracture.out.ground_contact=f.wow;
    fracture.out.disperse(hottest,work,structure.spec().area_m2);
    double volume=0.;
    for(const auto& c:skin)volume+=16.*c.area*c.depth/c.layers;
    fracture.pitch=std::clamp(std::cbrt(volume/1040.)/(.76+std::min(2.7,fracture.severity)*.166),.18,2.46);
    std::array<double,part_count> mass{};
    for(int i=0;i<part_count;++i) {
        const auto& p=structure.part(i);
        if(p.active && !p.detached)mass[i]=p.mass;
    }
    mass[RootL]+=f.tanks_kg[0];mass[RootR]+=f.tanks_kg[1];mass[Keel]+=f.tanks_kg[2];
    for(const auto& cell:skin) {
        const auto& part=structure.part(cell.bounds.part);
        fracture.divide(cell,part.integrity(),part.fire);
    }
    for(int id=0;id<part_count;++id)if(mass[id]>0. && fracture.weights[id]==0.)mass[Keel]+=mass[id];
    return fracture.release(motion,mass);
}

FragmentSet splinter(const Motion& body,Vec half,int part,double work,bool wet,unsigned seed,double fuel) {
    Fracture fracture;
    fracture.random.value=seed;
    fracture.scale=std::max(.28,half.length());
    fracture.severity=std::sqrt(work/(body.mass*1650.));
    fracture.site=body.basis.body({0,-half.y,0});
    fracture.normal=body.basis.body({0,1,0});
    fracture.out.work=work;fracture.out.wet=wet;
    fracture.out.fuel=fuel;
    fracture.pitch=std::clamp(std::cbrt(8.*half.x*half.y*half.z/71.),.075,1.6);
    const auto id=part>=0&&part<part_count?part:Keel;
    const Shape box{{},half,id};
    SkinCell cell;
    for(int bit=0;bit<8;++bit)cell.point[bit]=box.corner(bit);
    cell.fit(id);
    fracture.divide(cell,.45,0.);
    std::array<double,part_count> mass{};mass[id]=body.mass;
    return fracture.release(body,mass);
}

void FragmentSet::disperse(double heat,double work_j,double area){
    // Fuel is a tracer in the fragment control volume. Transferring a
    // portion to droplets cannot allocate that mass to a second body.
    if(wet){
        spray.immerse(1.,1.);
        return;
    }
    spray.heat=std::max(spray.heat,saturate(heat));
    if(fuel<=0. || work_j<=0. || area<=0.)return;
    const double share=-std::expm1(-work_j/std::max(1.,fuel*24500.));
    const double fine=fuel*share;
    spray.mist_kg+=fine;
    fuel-=fine;
    spray.mist=saturate(spray.mist_kg);
    spray.vent_area+=area*share;
}

double FragmentSet::mass()const{
    double result=0.;
    for(const auto& s:shards)result+=s.mass;
    return result;
}
Vec FragmentSet::momentum()const{
    Vec result;
    for(const auto& s:shards)result+=s.velocity*s.mass;
    return result;
}
Vec FragmentSet::angular_momentum()const{
    Vec result;
    for(const auto& s:shards)result+=s.center.cross(s.velocity*s.mass)+s.omega*s.inertia();
    return result;
}
double FragmentSet::energy()const{
    double result=0.;
    for(const auto& s:shards)result+=.5*(s.mass*s.velocity.squared()+s.inertia()*s.omega.squared());
    return result;
}

double GroundMark::radius() const {
    return std::clamp(.445+.728*std::cbrt(work*.000054+hot_mass*.584),.33,15.);
}
double GroundMark::burning(double age) const {
    const double time=std::max(.0,age-last);
    const double strength=saturate(std::sqrt(hot_mass/38.));
    const double fade=std::max(.0,1.-time/(9.4+51.*strength));
    return strength*fade*fade;
}

void FragmentSet::advance(Terrain& ground,Vec wind,Scenery* world){
    age+=fixed_dt;
    const double rho=1.225*std::exp(-std::max(0.,origin.alt)/9200.);
    if(!wet && (spray.mist_kg>0. || spray.fire>0. || spray.hot_products_kg>.00001)){
        const double speed=(wind-(shards.empty()?Vec{}:shards.front().velocity)).length();
        spray.react(std::exp(-std::max(0.,origin.alt)/8500.),rho,speed,0.,spray.vent_area);
    }
    for(auto& s:shards){
        if(s.sleeping)continue;
        const Vec v=s.velocity-wind;
        const auto relative=s.axes.body(v);
        const Vec h=s.half;
        const double pressure=2.*rho*fixed_dt/s.mass;
        // Implicit quadratic resistance remains dissipative for a light
        // sheet broadside at high speed.
        const auto damp=[&](double u,double area){return u/(1.+pressure*area*std::abs(u));};
        const Vec local{damp(relative.x,h.y*h.z),damp(relative.y,h.x*h.z),damp(relative.z,h.x*h.y)};
        s.velocity=wind+s.axes.world(local);
        s.velocity.y-=gravity*fixed_dt;
        s.omega*=1./(1.+fixed_dt*(.081+.009*v.length()+.008*s.omega.length()));
        const double w=s.omega.length();
        if(w>1.e-4){
            const Vec n=s.omega/w;
            const double c=std::cos(w*fixed_dt),sn=std::sin(w*fixed_dt);
            s.axes.right=turn(s.axes.right,n,c,sn);
            s.axes.up=turn(s.axes.up,n,c,sn);
            s.axes.back=s.axes.right.cross(s.axes.up);
        }
        double remaining=fixed_dt;
        // Sweep the small fragment across the *whole* interval. Advance
        // to the first crossing, then use the residual time for sliding.
        if(world && origin.alt+s.center.y<1400.){
            const double envelope=std::cbrt(h.x*h.y*h.z);
            for(int bounce=0;bounce<3 && remaining>1.e-8;++bounce){
                const auto travel=s.velocity*remaining;
                const auto hit=world->sweep(s.center.added_to(origin),travel,envelope);
                if(hit.part<0)break;
                const double speed=-s.velocity.dot(hit.normal);
                if(speed<=1.e-6)break;
                s.center+=hit.surface+hit.normal*(envelope+.0002);
                remaining*=1.-hit.fraction;
                const auto tangent=s.velocity+hit.normal*speed;
                const double normal=(1.+.12)*speed;
                s.velocity+=hit.normal*normal-tangent.normalized()*std::min(tangent.length(),.41*normal);
            }
        }
        s.center+=s.velocity*remaining;
        const auto pos=s.center.added_to(origin);
        const double elevation=ground.surface(pos.lat,pos.lon);
        const double radius=std::abs(s.axes.right.y)*h.x+std::abs(s.axes.up.y)*h.y+std::abs(s.axes.back.y)*h.z;
        const double floor=std::max(0.,elevation)-origin.alt;
        if(s.center.y<floor+radius){
            if(elevation<=0. || ground.river(pos.lat,pos.lon)){
                s.heat=0.;
                s.velocity*=1./(1.+fixed_dt*(9.+.34*s.velocity.length()));
                if(s.center.y<floor-3.)s.sleeping=true;
            }else{
                s.center.y=floor+radius;
                const auto kinetic=[&]{return .5*(s.mass*s.velocity.squared()+s.inertia()*s.omega.squared());};
                const double before=kinetic();
                const double rebound=.121+.16*s.seed;
                const double dv=std::max(0.,-s.velocity.y)*(1.+rebound);
                // Share the friction impulse between slip and spin.
                // An unloaded corner cannot damp spin once per tick.
                const double slip=std::sqrt(s.velocity.x*s.velocity.x+s.velocity.z*s.velocity.z+
                    s.inertia()*s.omega.squared()/s.mass);
                const double grip=std::max(0.,1.-dv*(.428+.19*s.seed)/std::max(.001,slip));
                s.velocity.x*=grip;s.velocity.z*=grip;s.velocity.y+=dv;
                s.omega*=grip;
                if(!s.struck && dv>0.){
                    s.struck=true;
                    const auto patch=Vec{s.center.x,floor,s.center.z};
                    // Keep energy still carried away by a glancing or
                    // bouncing fragment out of the ground scar.
                    const double energy=std::max(0.,before-kinetic());
                    if(energy>670.||s.heat>.16){
                        const auto site=std::find_if(marks.begin(),marks.end(),[&](const auto& previous){
                            return (patch-previous.point).squared()<31.36;
                        });
                        GroundMark* mark=nullptr;
                        if(site!=marks.end())mark=&*site;
                        else if(marks.size()<48)mark=&marks.emplace_back();
                        if(mark){
                            mark->point=interp(mark->point,patch,energy/std::max(.001,mark->work+energy));
                            mark->work+=energy;
                            mark->hot_mass+=s.mass*s.heat*std::exp(-age*.23);
                            mark->last=age;
                        }
                    }
                }
                if(s.velocity.squared()+s.omega.squared()*s.half.squared()<.086)s.dwell+=fixed_dt;
                else s.dwell=0.;
                s.sleeping=s.dwell>.162;
            }
        }
    }
}

// Godot MultiMesh transform rows and a custom vec4. One upload per cloud.
void FragmentSet::write(float* buffer,Vec translation,int count) const {
    const int n=std::min(count,static_cast<int>(shards.size()));
    const double cooling=std::exp(-age*.94);
    for(int i=0;i<n;++i){
        const auto& s=shards[i];
        const auto pos=translation+s.center;
        const auto x=s.axes.right*s.half.x,y=s.axes.up*s.half.y,z=s.axes.back*s.half.z;
        float* p=buffer+16*i;
        p[0]=float(x.x);p[1]=float(y.x);p[2]=float(z.x);p[3]=float(pos.x);
        p[4]=float(x.y);p[5]=float(y.y);p[6]=float(z.y);p[7]=float(pos.y);
        p[8]=float(x.z);p[9]=float(y.z);p[10]=float(z.z);p[11]=float(pos.z);
        p[12]=float(s.seed);p[13]=float(s.heat*cooling);p[14]=float(s.part);p[15]=float(s.mass);
    }
}
} // namespace aircombat
