// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/motion.hpp>
#include <algorithm>
#include <cmath>

namespace aircombat {
namespace {
Vec divide(Vec a,Vec b){return {a.x/b.x,a.y/b.y,a.z/b.z};}
Vec multiply(Vec a,Vec b){return {a.x*b.x,a.y*b.y,a.z*b.z};}
Vec local_projection(Vec ext,Vec dir) {
    return {std::clamp(dir.x,-ext.x,ext.x),std::clamp(dir.y,-ext.y,ext.y),
            std::clamp(dir.z,-ext.z,ext.z)};
}
double radius(const Frame& b,Vec half,Vec n){
    const Vec u=b.body(n);
    return std::abs(u.x)*half.x+std::abs(u.y)*half.y+std::abs(u.z)*half.z;
}
}
Motion Motion::flight(const FlightState& f){
    const auto& j=f.inertia_kg_m2;
    return {{f.latitude_deg,f.longitude_deg,f.altitude_m},{f.heading_deg,f.pitch_deg,f.roll_deg},
            {f.east_mps,f.climb_mps,-f.north_mps},{f.q_rad_s,-f.r_rad_s,-f.p_rad_s},
            {std::max(1.,j[1]),std::max(1.,j[2]),std::max(1.,j[0])},std::max(1.,f.mass_kg),f.mass_center};
}
Vec Motion::box_tensor(double m,Vec h){
    const Vec j=multiply(h,h);
    return Vec{j.y+j.z,j.x+j.z,j.x+j.y}*(m/3.);
}
Vec Motion::point_velocity(Vec r) const{return velocity+basis.world(omega.cross(r-mass_center));}

void Motion::remove_mass(double kg,Vec local,Vec half){
    if(kg<=0. || mass<=kg+.001)return;
    const Vec r=local-mass_center;
    const double remaining=mass-kg;
    const Vec shift=r*(-kg/remaining);
    velocity+=basis.world(omega.cross(shift));
    mass_center+=shift;
    // Remove both the object's own moment and the parallel-axis term.
    // Preserve a finite core if a bounding box overestimates tip mass.
    const Vec removed=box_tensor(kg,half)+box_tensor(3.*kg*mass/remaining,r);
    const double floor=.15*remaining/mass;
    inertia={std::max(inertia.x*floor,inertia.x-removed.x),
             std::max(inertia.y*floor,inertia.y-removed.y),
             std::max(inertia.z*floor,inertia.z-removed.z)};
    mass=remaining;
}

void MassSum::add(double mass,Vec c,Vec half,bool known){
    if(!(mass>0.))return;
    kg+=mass;
    if(known)placed+=mass;
    first+=c*mass;
    second+=multiply(c,c)*mass;
    own+=Motion::box_tensor(mass,half);
}
Vec MassSum::tensor()const{
    const Vec c=center();
    const Vec s=second-multiply(c,c)*kg;
    return own+Vec{s.y+s.z,s.x+s.z,s.x+s.y};
}

Vec MassSum::reach()const{
    const Vec c=center(),s=second-multiply(c,c)*kg,t=own;
    // Of a uniform box with these second moments. own holds tensors, of
    // which half the trace less the own axis is the moment along it.
    const double half=.5*(t.x+t.y+t.z);
    const auto side=[&](double along,double axis){return std::sqrt(std::max(0.,3.*(along+half-axis)/kg));};
    return {side(s.x,t.x),side(s.y,t.y),side(s.z,t.z)};
}

Vec Motion::reduce(const MassSum& whole,const MassSum& rest){
    // The boxes give the measured centre and moments only roughly. Taking
    // one part after another off the measured values collects that error:
    // the last section ended with its centre outside the metal and hardly
    // any inertia, and a small recoil spun it at 18 rad/s. Carry the offset
    // and the ratio of the moments over to what remains.
    // Only the metal is uncertain. Fuel and stores are where they are.
    const double metal=whole.kg-whole.placed;
    const Vec bias=metal>1.e-9?(mass_center-whole.center())*(whole.kg/metal):Vec{};
    const double left=mass-(whole.kg-rest.kg);
    if(rest.kg<=0. || left<=.001)return bias;
    // The centre of what remains lies within it.
    const Vec most=rest.reach(),share=bias*((rest.kg-rest.placed)/rest.kg);
    const Vec center=rest.center()+Vec{std::clamp(share.x,-most.x,most.x),
        std::clamp(share.y,-most.y,most.y),std::clamp(share.z,-most.z,most.z)};
    velocity+=basis.world(omega.cross(center-mass_center));
    mass_center=center;
    const Vec before=whole.tensor(),after=rest.tensor();
    inertia={inertia.x*after.x/before.x,inertia.y*after.y/before.y,inertia.z*after.z/before.z};
    mass=left;
    return bias;
}

void Motion::write_mass(FlightState& f)const{
    f.mass_center=mass_center;
    f.inertia_kg_m2={inertia.z,inertia.x,inertia.y};
    f.east_mps=velocity.x;f.climb_mps=velocity.y;f.north_mps=-velocity.z;
    f.q_rad_s=omega.x;f.r_rad_s=-omega.y;f.p_rad_s=-omega.z;
}
double Motion::kinetic_energy()const{
    return .5*(mass*velocity.squared()+inertia.dot(multiply(omega,omega)));
}
double Motion::inverse_mass(Vec r,Vec axis) const{
    const auto torque=(r-mass_center).cross(basis.body(axis));
    return 1./mass+torque.dot(divide(torque,inertia));
}
void Motion::apply(Vec r,Vec impulse){
    velocity+=impulse/mass;
    omega+=divide((r-mass_center).cross(basis.body(impulse)),inertia);
}
Vec Motion::attitude() const{
    const double pitch=std::asin(std::clamp(-basis.back.y,-1.,1.));
    const double yaw=std::atan2(basis.back.x,basis.back.z);
    const double bank=std::atan2(basis.right.y,basis.up.y);
    return {pitch,yaw,bank};
}
void Motion::integrate(double h) {
    pos=(velocity*h).added_to(pos);
    const Vec centre=basis.world(mass_center);
    if(turn(h) && centre.squared()>1.e-18)pos=(centre-basis.world(mass_center)).added_to(pos);
}
bool Motion::turn(double h) {
    const Vec momentum=basis.world(multiply(inertia,omega));
    const double w=omega.length();
    if(w<1.e-11)return false;
    // Exponential map, with an implicit midpoint for the gyroscopic term.
    // Conserve world angular momentum as the principal axes turn.
    Vec turn=basis.world(omega)*h;
    const auto rotated=[](Vec v,Vec phi) {
        const double angle=phi.length();
        if(angle<1.e-9)return v+phi.cross(v);
        const Vec axis=phi/angle;
        const double c=std::cos(angle),s=std::sin(angle);
        return v*c+axis.cross(v)*s+axis*(axis.dot(v)*(1.-c));
    };
    for(int i=0;i<3;++i){
        const auto mid=rotated(momentum,-turn*.5);
        turn=rotated(basis.world(divide(basis.body(mid),inertia)),turn*.5)*h;
    }
    basis.back=rotated(basis.back,turn).normalized();
    basis.right=rotated(basis.right,turn).normalized();
    basis.up=basis.back.cross(basis.right).normalized();
    basis.right=basis.up.cross(basis.back);
    omega=divide(basis.body(momentum),inertia);
    return true;
}
Floor Floor::sample(Terrain& ground,Geo p){
    const auto z=ground.surface(p.lat,p.lon);
    if(z<=0.)return {0.,{0,1,0},true};
    if(ground.river(p.lat,p.lon))return {z,{0,1,0},true};
    const auto height=[&](Vec r){
        const auto q=r.added_to(p);
        return ground.surface(q.lat,q.lon);
    };
    constexpr double d=4.;
    const Vec normal{height({-d,0,0})-height({d,0,0}),2*d,
                     height({0,0,-d})-height({0,0,d})};
    return {z,normal.normalized(),false};
}

void airflow(Motion& body,Vec point,Vec area,Vec wind,double rho,double h){
    const auto rel=body.point_velocity(point)-wind;
    if(rel.squared()<1.e-9)return;
    const Vec u=body.basis.body(rel);
    Vec pressure=multiply({-u.x*std::abs(u.x),-u.y*std::abs(u.y),-u.z*std::abs(u.z)},area);
    const Vec impulse=body.basis.world(pressure)*(.5*rho*h);
    if(impulse.squared()<1.e-18)return;
    const double magnitude=impulse.length();
    if(magnitude<=1.e-8)return; // Vec::normalized returns zero at this scale.
    const Vec along=impulse/magnitude;
    // A very light shard cannot exchange more momentum than is required
    // to stop its local motion along the pressure direction in one substep.
    // For a unit direction the rotational term of inverse mass is at
    // most |arm|² / min(I) in the orthonormal body frame. Only skip the
    // divisions if the bound is below half the stopping impulse. Keep
    // the same normalized direction and multiply for identical rounding.
    const double closing=std::max(0.,-rel.dot(along));
    const double least=std::min({body.inertia.x,body.inertia.y,body.inertia.z});
    const double arm2=(point-body.mass_center).squared();
    double applied=magnitude;
    if(!(magnitude*(least+body.mass*arm2)<.5*closing*body.mass*least))
        applied=std::min(magnitude,closing/body.inverse_mass(point,along));
    body.apply(point,along*applied);
}

void Patch::measure(Vec before,Vec after,Vec normal,Compaction law,double depth,double h){
    const Vec mean=(before+after)*.5;
    const Vec tangent=mean-normal*mean.dot(normal);
    dissipated=std::max(0.,-impulse.dot(mean));
    slide_j=std::clamp(-impulse.dot(tangent),0.,dissipated);
    slide_mps=tangent.length();
    friction_heat_j=0.;
    const double support=impulse.dot(normal);
    if(wet || slide_j<=0. || support<=0. || law.plateau_pa<=0.)return;
    // Sliding over a nearly tangent skin heats the two faces. Archard
    // wear V=k F_n s/H spends V times the plastic work density. Use
    // H=3*yield, F_n s=J_n*mean slip speed, k a dry-contact game fit.
    const double wear=std::min(slide_j,.001*support*slide_mps*law.stroke_fraction/3.);
    // As the contact indents, more of the shear path ploughs through
    // bulk stock. Use the actual normal work per force for the closure
    // during the fraction of the step that was in contact.
    const double closure=(dissipated-slide_j)*h*(1.-fraction)/support;
    const double stroke=std::max(.001,law.stroke_fraction*depth);
    const double gouging=saturate((penetration+closure)/stroke);
    friction_heat_j=(slide_j-wear)*(1.-gouging);
}

Patch strike_floor(Motion& body,const Floor& floor,Vec local,double area,double depth,double h,Compaction law,double crushed){
    const Vec n=floor.normal;
    const Vec r=body.basis.world(local);
    const Vec v=body.point_velocity(local);
    const double gap=(body.pos.alt-floor.elevation)*n.y+n.dot(r);
    const double vn=v.dot(n);
    Patch patch{local,{},std::max(0.,-vn),crushed+std::max(0.,-gap),floor.water};
    if(gap+std::min(0.,vn*h)>0.)return patch;
    if(gap>0. && vn<0. && h>0.)patch.fraction=saturate(gap/(-vn*h));
    const double inverse=body.inverse_mass(local,n);
    if(floor.water) {
        constexpr double density=1024.;
        const double immersion=std::clamp(-gap-.5*vn*h,0.,depth);
        const double lift=area*immersion*density*gravity*h;
        const auto dir=v.normalized();
        const double drag=std::min(.5*density*area*std::min(1.,immersion/.18)*v.squared()*h,
                                   v.length()/body.inverse_mass(local,dir));
        patch.impulse=n*lift-dir*drag;
    }else{
        // Plastic contact cannot repay accumulated penetration as a
        // launch velocity. Only an approaching face can transfer momentum.
        if(vn>=0.)return patch;
        const double bounce=law.plateau_pa<=0. && vn<-.65?-.075*vn:0.;
        const double bias=gap>0. ? -gap/h : 0.;
        const double demand=std::max(0.,bounce+bias-vn);
        const Vec tangent=v-n*vn;
        const double mu=tangent.squared()<.5?.638:.426;
        const double speed=tangent.length();
        const Vec axis=tangent.normalized();
        // The normal and sliding impulses share one off-centre lever.
        // Solve the 2x2 point response for sticking or sliding before
        // imposing a material limit. Friction must never reverse slip.
        const auto arm=local-body.mass_center;
        const Vec normal_arm=arm.cross(body.basis.body(n));
        const Vec tangent_arm=arm.cross(body.basis.body(axis));
        const double cross=normal_arm.dot(divide(tangent_arm,body.inertia));
        const double across=body.inverse_mass(local,axis);
        const double slip=inverse-std::copysign(mu,speed+cross*demand/inverse)*cross;
        const auto friction=[&](double j){return std::clamp((speed+cross*j)/across,-mu*j,mu*j);};
        const auto change=[&](double j){return inverse*j-cross*friction(j);};
        double j=demand/inverse;
        if(speed>0.){
            const double coupled=std::max(1.e-12,inverse-cross*cross/across);
            const double stick=(demand+cross*speed/across)/coupled;
            if(stick>0. && std::abs(friction(stick))<mu*stick)j=stick;
            else if(slip>0.)j=demand/slip;
        }
        if(law.plateau_pa>0.){
            // Pressure acts only after first contact. Available stroke
            // shrinks as this patch is crushed. Its pressure cannot exceed
            // the softened alloy's yield even once its voids have closed.
            const double active=std::clamp(h-std::max(0.,gap)/-vn,0.,h);
            const double limit=law.plateau_pa*area*active;
            if(j>limit){
                const double solid=std::clamp(law.plateau_pa/std::max(law.plateau_pa,law.dense_pa),1.e-8,1.);
                const double stroke=std::max(.001,law.stroke_fraction*depth);
                const auto capacity=[&](double trial){
                    const double closing=std::max(0.,-vn-.5*change(trial));
                    const double compression=crushed+std::max(0.,-gap)+.5*closing*active;
                    return limit/std::clamp(1.-compression/stroke,solid,1.);
                };
                if(j>capacity(j)){
                    double low=limit,high=j;
                    for(int step=0;step<18;++step){
                        const double trial=.5*(low+high);
                        if(trial<capacity(trial))low=trial;
                        else high=trial;
                    }
                    j=low;
                }
            }
        }
        if(j<=0.)return patch;
        patch.impulse=n*j-axis*friction(j);
    }
    body.apply(local,patch.impulse);
    patch.measure(v,body.point_velocity(local),n,law,depth,h);
    return patch;
}

Patch ground_contact(Motion& body,const Floor& floor,Structure& structure,const SkinCell& cell,
                     Vec local,double h,MountReactions& reactions,FlightState* state,int corner){
    const int id=cell.bounds.part;
    if(state && cell.rotor>=0 && !floor.water){
        const auto patch=structure.blade_ground(body,floor,cell,local,h,*state);
        structure.reaction(id,local,body.basis.body(patch.impulse));
        return patch;
    }
    // A face between two intact slices is no surface.
    if(corner>=0 && !cell.outside(corner))return {};
    // The first corner may already have destroyed the shared support.
    if(cell.bearing_cell>=0 && structure.volume(id).strain.at(cell.bearing_cell)>=1.f)return {};
    const auto law=structure.compaction(id,local,body.basis.body(floor.normal));
    if(!(pylon(id) || engine(id)) || floor.water){
        double crushed=0.;
        if(corner>=0 && !floor.water && cell.stock[corner]<MaterialGrid::size){
            crushed=cell.crushed[corner];
            // What lies below the surface now was pressed in on the way here.
            // Once the voids have closed the rest remains an overlap.
            const Vec n=body.basis.body(floor.normal);
            const double rise=(body.pos.alt-floor.elevation)*floor.normal.y,into=-rise-n.dot(local);
            const double left=law.stroke_fraction*cell.depth-crushed;
            if(into>0. && left>0.)structure.press(id,cell.stock[corner],n,n.dot(local)+std::min(into,left));
        }
        const auto patch=strike_floor(body,floor,local,cell.area,cell.depth,h,law,crushed);
        structure.reaction(id,local,body.basis.body(patch.impulse));
        return patch;
    }
    // The unconstrained response is a demand only. Apply the bounded
    // impulse exactly once, and recompute work from actual point speeds.
    auto candidate=body;
    auto patch=strike_floor(candidate,floor,local,cell.area,cell.depth,h,law);
    if(patch.impulse.squared()<1.e-16)return patch;
    const auto v=body.point_velocity(local);
    const Vec demand=body.basis.body(patch.impulse)/h;
    patch.impulse*=engine(id)?
        structure.mount_limit(id,local,demand,reactions.at(id),std::max(0.,-v.dot(floor.normal)),h):
        structure.contact_limit(id,local,demand,reactions.at(id),
                                body.inverse_mass(local,patch.impulse.normalized()),h);
    body.apply(local,patch.impulse);
    structure.reaction(id,local,body.basis.body(patch.impulse));
    patch.measure(v,body.point_velocity(local),floor.normal,law,cell.depth,h);
    return patch;
}

Vec Shape::corner(int i) const {
    return center+Vec{(i&1)?half.x:-half.x,(i&2)?half.y:-half.y,(i&4)?half.z:-half.z};
}
Shape Shape::deformed(const Structure& s,int id) {
    const auto& p=s.part(id);
    Shape nominal{p.center,p.half,id};
    if(!p.bent)return nominal;
    Vec lo=p.center+p.half;
    Vec hi=p.center-p.half;
    for(int i=0;i<8;++i) {
        const Vec v=nominal.corner(i)+p.delta[i];
        lo={std::min(lo.x,v.x),std::min(lo.y,v.y),std::min(lo.z,v.z)};
        hi={std::max(hi.x,v.x),std::max(hi.y,v.y),std::max(hi.z,v.z)};
    }
    return {(hi+lo)*.5,(hi-lo)*.5,id};
}

std::optional<Crossing> intersect(const Motion& a,const Shape& x,const Motion& b,const Shape& y,double dt){
    // Swept separating-axis test. Use contact point velocities to include
    // angular motion to first order over this 1/120 second interval.
    const Vec delta=Vec::between(a.pos,b.pos)+b.basis.world(y.center)-a.basis.world(x.center);
    const Vec velocity=b.point_velocity(y.center)-a.point_velocity(x.center);
    const double bound=x.half.length()+y.half.length()+velocity.length()*dt;
    if(delta.squared()>bound*bound)return {};
    const std::array<Vec,3> aa{a.basis.right,a.basis.up,a.basis.back};
    const std::array<Vec,3> bb{b.basis.right,b.basis.up,b.basis.back};
    double begin=0.,end=dt,depth=1.e16;
    Vec normal{},enter{};
    auto separate=[&](Vec axis){
        if(axis.squared()<1.e-12)return false;
        axis=axis.normalized();
        const double width=radius(a.basis,x.half,axis)+radius(b.basis,y.half,axis);
        const double gap=delta.dot(axis),rate=velocity.dot(axis);
        const double overlap=width-std::abs(gap);
        if(overlap<depth){depth=overlap;normal=gap>=0?axis:-axis;}
        if(std::abs(rate)<1.e-8)return overlap<0.;
        double t0=(-width-gap)/rate,t1=(width-gap)/rate;
        if(t0>t1)std::swap(t0,t1);
        if(t0>begin){begin=t0;enter=rate<0.?axis:-axis;}
        end=std::min(end,t1);
        return end<begin;
    };
    for(auto u:aa)if(separate(u))return {};
    for(auto v:bb)if(separate(v))return {};
    for(auto u:aa)for(auto v:bb)if(separate(u.cross(v)))return {};
    if(begin>0.)normal=enter;
    const Vec diff=delta+velocity*begin;
    // Bring both surface supports into a shared tangent plane.
    Vec p=a.basis.world(local_projection(x.half,a.basis.body(diff)));
    Vec q=diff+b.basis.world(local_projection(y.half,b.basis.body(-diff)));
    const Vec mid=(p+q)*.5;
    Crossing result{begin/std::max(1.e-8,dt),std::max(0.,depth),normal,
        x.center+a.basis.body(mid),y.center+b.basis.body(mid-diff),x.part,y.part};
    result.duration_s=std::max(0.,end-begin);
    return result;
}

Vec exchange_impulse(Motion& a,Motion& b,const Crossing& pair,double restitution,double friction,double limit) {
    const auto n=pair.normal;
    const auto rel=b.point_velocity(pair.arm_b)-a.point_velocity(pair.arm_a);
    const double vn=rel.dot(n);
    if(vn>=0.)return {};
    const double inverse=a.inverse_mass(pair.arm_a,n)+b.inverse_mass(pair.arm_b,n);
    const double j=std::min(limit,-(1.+restitution)*vn/inverse);
    const Vec slide=rel-n*vn;
    const Vec t=slide.normalized();
    const double tangent=std::min(j*friction,slide.length()/
                            (a.inverse_mass(pair.arm_a,t)+b.inverse_mass(pair.arm_b,t)));
    // Coulomb friction is evaluated after the normal impulse. Coupling via
    // off-axis inertia can otherwise make a glancing contact add energy.
    const Vec jn=n*j;
    const auto ra=pair.arm_a-a.mass_center,rb=pair.arm_b-b.mass_center;
    const auto sliding_after_normal=rel+a.basis.world(divide(ra.cross(a.basis.body(jn)),a.inertia).cross(ra))+
                                b.basis.world(divide(rb.cross(b.basis.body(jn)),b.inertia).cross(rb));
    const double allowed=std::max(0.,sliding_after_normal.dot(t))/
                              (a.inverse_mass(pair.arm_a,t)+b.inverse_mass(pair.arm_b,t));
    const Vec impulse=jn-t*std::min(tangent,allowed);
    a.apply(pair.arm_a,-impulse);
    b.apply(pair.arm_b,impulse);
    return impulse;
}
} // namespace aircombat
