// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/store_body.hpp>
#include <algorithm>
#include <cmath>
#include <initializer_list>
#include <mutex>
#include <numbers>

namespace aircombat {
namespace {
constexpr double pi=std::numbers::pi;
struct Outline {double z,r;};
std::vector<SkinCell> make_skin(Weapon model){
    std::vector<SkinCell> cells;
    // Inscribed loft sectors limit the error at the waist, including
    // the gap between the fins. The end caps of neighbouring sectors
    // are merged by skin_spans before any work is charged.
    auto shell=[&](std::initializer_list<Outline> contour){
        constexpr int sides=24;
        std::array<Vec,sides> spoke{};
        for(int k=0;k<sides;++k)spoke[k]={std::cos(2.*pi*k/sides),std::sin(2.*pi*k/sides),0.};
        cells.reserve(contour.size()*sides+80);
        for(auto p=contour.begin()+1;p!=contour.end();++p){
            if(p->z-p[-1].z<1.e-7)continue;
            const Vec a{0.,0.,p[-1].z},b{0.,0.,p->z};
            for(int k=0;k<sides;++k){
                const auto u=spoke[k],v=spoke[(k+1)%sides];
                auto& cell=cells.emplace_back();
                cell.point={a,a+u*p[-1].r,a,a+v*p[-1].r,b,b+u*p->r,b,b+v*p->r};
                cell.interval=0;
                cell.fit(0);
            }
        }
    };
    int plate=0;
    auto fins=[&](double clock,double thickness,std::initializer_list<Outline> contour){
        Outline center{};
        for(auto q:contour){center.z+=q.z/contour.size();center.r+=q.r/contour.size();}
        for(int k=0;k<4;++k){
            const double phase=pi*(clock+.5*k);
            const Vec u{std::cos(phase),std::sin(phase),0.},v{-u.y,u.x,0.};
            auto point=[&](Outline q){return u*q.r+Vec{0.,0.,q.z};};
            const auto c=point(center)+v*thickness,d=point(center)-v*thickness;
            auto a=point(contour.end()[-1]);
            ++plate;
            for(auto q:contour){
                const auto b=point(q);
                // Collapse the last edge of each wedge to obtain the
                // same two bevels as the triangle fan in the renderer.
                auto& cell=cells.emplace_back();
                cell.point={a,b,c,c,d,d,d,d};
                cell.interval=plate;
                cell.fit(0);
                a=b;
            }
        }
    };
    switch(model){
#include "aircraft/store-surfaces.inc"
    default:break;
    }
    return cells;
}
}

const std::vector<SkinCell>& store_skin(Weapon type){
    struct Entry {std::once_flag flag;std::vector<SkinCell> cells;};
    static std::array<Entry,static_cast<size_t>(Weapon::count)> library;
    auto& item=library.at(static_cast<size_t>(type));
    std::call_once(item.flag,[&]{item.cells=make_skin(type);});
    return item.cells;
}

Frame store_frame(const Effector& o){
    Frame basis{0.,0.,0.};
    const auto forward=o.forward();
    if(forward.squared()<.5)return basis;
    basis.back=-forward;
    auto vertical=o.up;
    if(vertical.cross(basis.back).squared()<1.e-9)
        vertical=std::abs(basis.back.y)<.95?Vec{0.,1.,0.}:Vec{1.,0.,0.};
    basis.right=vertical.cross(basis.back).normalized();
    basis.up=basis.back.cross(basis.right).normalized();
    return basis;
}

Motion store_motion(const Effector& o){
    const double mass=o.mass_kg();
    const auto extent=Avionics::envelope(o.type);
    return {o.pos,store_frame(o),o.vel,o.spin,Motion::box_tensor(mass,extent),mass};
}

void integrate_store_spin(Effector& o,double dt){
    if(o.free_axis.squared()<.5)return;
    auto body=store_motion(o);
    body.integrate(dt);
    o.up=body.basis.up;o.free_axis=-body.basis.back;o.spin=body.omega;
}

double module_station(Weapon model){
    const auto& unit=store_units[StoreDamage::load];
    return Avionics::envelope(model).z*(unit.start+unit.stop)-Avionics::nose(model);
}

BurstMedium burst_medium(Weapon model,double density){
    const auto& unit=store_units[StoreDamage::load];
    const double r=unit.radius*Avionics::body_radius(model);
    const double length=(unit.stop-unit.start)*2.*Avionics::envelope(model).z;
    return {burst_fit(model).inventory_kg,2.*pi*r*(length+r),std::max(0.,density)};
}

std::array<StoreSlice,2> cut_store(Weapon model,double mass,double cut,double centroid_z){
    const Vec h=Avionics::envelope(model);
    const auto mid=Avionics::axial_offset(model);
    // The flight datum carries the original point load. Choose the mass
    // split so that the first moment is unchanged even on offset lofts.
    const double front=mass*(mid+h.z+cut-2.*centroid_z)/(2.*h.z);
    std::array<StoreSlice,2> halves{};
    for(int k:{0,1}){
        const double lo=k?cut:mid-h.z,hi=k?mid+h.z:cut;
        halves[k]={{0.,0.,(lo+hi)*.5},{h.x,h.y,(hi-lo)*.5},k?mass-front:front,lo,hi};
    }
    return halves;
}

void split_store(World& w,const Motion& body,int owner,int rail,Weapon type,const StoreDamage& damage,
                 double fraction,double remaining_s){
    const auto halves=cut_store(type,body.mass,damage.split_z,body.mass_center.z);
    MassSum joined;
    for(const auto& h:halves)joined.add(h.mass,h.offset,h.half);
    const auto j=joined.tensor();
    const auto momentum=Vec{body.inertia.x*body.omega.x,body.inertia.y*body.omega.y,body.inertia.z*body.omega.z};
    const auto spin=Vec{momentum.x/j.x,momentum.y/j.y,momentum.z/j.z};
    // Keeping the same angular momentum across an asymmetric cut changes
    // the rotational work. Only the remaining elastic work may separate it.
    const double extra=.5*momentum.dot(body.omega-spin);
    const auto impulse=std::sqrt(2.*std::max(0.,damage.separation_j+extra)*
                                 halves[0].mass*halves[1].mass/body.mass);
    for(int k:{0,1}){
        const auto& h=halves[k];
        const auto site=body.basis.world(h.offset).added_to(body.pos);
        const auto kick=Vec{0.,0.,(k?impulse:-impulse)/h.mass};
        const auto departure=body.velocity+body.basis.world(spin.cross(h.offset-body.mass_center)+kick);
        Motion slice{site,body.basis,departure,spin,Motion::box_tensor(h.mass,h.half),h.mass};
        if(remaining_s>0.){
            slice.velocity.y-=.5*remaining_s*gravity;
            slice.integrate(remaining_s);
            slice.velocity.y-=.5*remaining_s*gravity;
        }
        Debris shard{owner,-1,slice.pos,slice.velocity,slice.attitude(),slice.omega};
        shard.age=remaining_s;shard.serial=++w.serial;
        shard.mass=h.mass;shard.store=type;shard.station=rail;
        shard.half=h.half;shard.source_center=h.offset;
        shard.store_lo=h.lo;shard.store_hi=h.hi;
        w.debris.push_back(std::move(shard));
    }
    const auto site=body.basis.world({0.,0.,damage.split_z}).added_to(body.pos);
    w.record("store_break",w.at(owner),-1,rail>=0?Pylon0+rail:-1,damage.split_z,type,site,fraction);
}
namespace {
double cut_length(Vec start,Vec dir,double length,double z0,double z1,double radius){
    // Clip a material chord to the occupied, finite cylinder. A pass along
    // an empty annulus cannot disable the component behind it.
    double t0=0.,t1=length;
    if(std::abs(dir.z)<1.e-10){
        if(start.z<z0 || start.z>z1)return 0.;
    }else{
        const double a=(z0-start.z)/dir.z,b=(z1-start.z)/dir.z;
        t0=std::max(t0,std::min(a,b));
        t1=std::min(t1,std::max(a,b));
    }
    if(t0>=t1)return 0.;
    const double a=dir.x*dir.x+dir.y*dir.y,b=start.x*dir.x+start.y*dir.y;
    const double c=start.x*start.x+start.y*start.y-radius*radius;
    if(a<1.e-12)return c<=0.?t1-t0:0.;
    const double discriminant=b*b-a*c;
    if(discriminant<=0.)return 0.;
    const double q=std::sqrt(discriminant);
    return std::max(0.,std::min(t1,(-b+q)/a)-std::max(t0,(-b-q)/a));
}

int collar(Weapon model,double z){
    const double h=Avionics::envelope(model).z;
    const double u=(z-Avionics::axial_offset(model))/h;
    return u<store_stations[1]?0:u<store_stations[2]?1:2;
}

void mark_store(Effector& article,const SectionMaterial& material,Vec start,Vec dir,double travel,
                double work,bool fin){
    auto& damage=article.damage;
    if(fin){
        damage.work_j+=work;
        damage.fin_j+=work;
        return;
    }
    const auto model=article.type;
    const auto width=Avionics::body_radius(model);
    const double length=2.*Avionics::envelope(model).z,nose=Avionics::nose(model);
    double inside=0.;
    for(int i=0;i<StoreDamage::count;++i){
        const auto& group=store_units[i];
        const double z0=length*group.start-nose,z1=length*group.stop-nose,r=group.radius*width;
        const double chord=cut_length(start,dir,travel,z0,z1,r);
        if(!(chord>0.))continue;
        // Share this column's finite debit between the outer collar and
        // a carrier inside it. The small supports visible on the cutaway
        // are represented by an equivalent web across the working radius.
        const double paid=std::min(work-inside,work*(chord/travel)*group.radius*group.radius);
        const double volume=pi*std::pow(.12*r,2)*std::min(z1-z0,2.*r);
        const double full=volume*material.density*material.specific_work();
        damage.loss[i]=saturate(damage.loss[i]+paid/full);
        inside+=paid;
    }
    damage.work_j+=inside;
    if(damage.broken())damage.work_j+=work-inside;
    else damage.deform(model,material,start,work-inside,collar(model,start.z));
}
}

StoreImpact cross_store(Effector& round,Effector& article,const SectionMaterial& material,
                        const FlightSurface& site,double radius){
    StoreImpact result;
    if(site.part<0 || round.type!=Weapon::gun || !(radius>0.) || !payload(article.type))return result;
    auto body=store_motion(article);
    const auto arm=site.local;
    const auto relative=round.vel-body.point_velocity(arm);
    const double speed=relative.length();
    if(speed<1.e-7)return result;
    const auto incoming=relative/speed,dir=body.basis.body(incoming);
    if(dir.dot(site.normal)>1.e-8)return result;
    const double small=round.mass_kg();
    const double reduced=1./(1./small+body.inverse_mass(arm,incoming));
    result.incident_j=.5*reduced*speed*speed;
    result.plate=std::max(0,site.interval);
    const auto model=article.type;
    const auto shell=Avionics::body_radius(model);
    const auto h=Avionics::envelope(model);
    const double volume=pi*shell*shell*2.*h.z;
    const double density=saturate(body.mass/(volume*material.density));
    const auto u=dir.cross(std::abs(dir.y)<.9?Vec{0.,1.,0.}:Vec{1.,0.,0.}).normalized();
    const auto v=dir.cross(u);
    const auto& surface=store_skin(model);
    const double area=pi*radius*radius;
    // Quadrature across the footprint, not seven full-energy projectiles.
    // A narrow bevel pays only for the columns it actually intersects.
    for(int i=0;i<7;++i){
        const double share=i?.125:.25;
        const double angle=(i-1)*pi/3.;
        const auto offset=(u*std::cos(angle)+v*std::sin(angle))*(i?radius*std::sqrt(2./3.):0.);
        const auto from=arm+offset-dir*(2.*radius);
        double budget=result.incident_j*share;
        const auto spans=skin_spans(surface,from,from+dir*(2.*h.length()+6.*radius));
        for(const auto& span:spans){
            const double length=span.end_m-span.start_m;
            const bool plate=span.interval>0;
            const double force=area*share*material.yield*(plate?1.:density);
            const double paid=std::min(budget,force*length);
            if(!(paid>0.))continue;
            const auto start=from+dir*span.start_m;
            const double travel=paid/force;
            mark_store(article,material,start,dir,travel,paid,plate);
            result.depth_m+=travel*share;
            result.work_j+=paid;
            budget-=paid;
            if(budget<=0.)break;
        }
    }
    if(!(result.work_j>0.))return {};
    result.work_j=std::min(result.incident_j,result.work_j);
    result.residual_j=result.incident_j-result.work_j;
    if(result.residual_j<result.incident_j*1.e-12)result.residual_j=0.;
    const double tail=std::sqrt(2.*result.residual_j/reduced);
    // Work is the difference in kinetic energy measured at the common
    // point. Account for translation and rotation on the struck side.
    result.impulse=incoming*(2.*result.work_j/(speed+tail));
    round.vel-=result.impulse/small;
    body.apply(arm,result.impulse);
    article.vel=body.velocity;article.spin=body.omega;
    article.free_axis=-body.basis.back;article.up=body.basis.up;
    result.stopped=result.residual_j<=0.;
    return result;
}
} // namespace aircombat
