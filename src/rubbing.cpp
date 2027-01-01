// SPDX-License-Identifier: GPL-3.0-or-later
// Tangential motion across already compressed skin, in body material
// coordinates. Ordinary arriving contacts still use the swept manifold.
#include <aircombat/motion.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
struct Bounds {
    Vec lo{1.e20,1.e20,1.e20},hi{-1.e20,-1.e20,-1.e20};
    void include(Vec p){
        lo={std::min(lo.x,p.x),std::min(lo.y,p.y),std::min(lo.z,p.z)};
        hi={std::max(hi.x,p.x),std::max(hi.y,p.y),std::max(hi.z,p.z)};
    }
    bool meets(const Bounds& b) const{
        return hi.x>b.lo.x && hi.y>b.lo.y && hi.z>b.lo.z &&
               b.hi.x>lo.x && b.hi.y>lo.y && b.hi.z>lo.z;
    }
};
Bounds box(const Motion& m,const SkinCell& cell,Vec shift){
    const auto& b=cell.bounds;
    const auto& q=m.basis;
    const auto center=shift+q.world(b.center);
    const auto extent=[](Vec v){return Vec{std::abs(v.x),std::abs(v.y),std::abs(v.z)};};
    const auto half=extent(q.right)*b.half.x+extent(q.up)*b.half.y+extent(q.back)*b.half.z;
    return {center-half,center+half};
}
// At a common geodetic point, velocity components which cancel analytically
// can differ by a few ulps. Match the static-axis tolerance of intersect().
constexpr double stationary=1.e-8;
std::optional<Crossing> bearing(const Motion& a,const std::vector<SkinCell>& first,
                                const Motion& b,const std::vector<SkinCell>& second,double dt,
                                bool include_opening,bool& overlap){
    if(first.empty() || second.empty() || dt<=0.)return {};
    const auto offset=Vec::between(a.pos,b.pos);
    // Group contiguous material tiles to reject clear slopes before any
    // edge/edge tests. Keep the overlapping tiles in the material frame.
    constexpr unsigned batch=16;
    const std::size_t n=second.size();
    std::vector<Bounds> groups((n+batch-1)/batch),cells;
    cells.reserve(n);
    Bounds all;
    for(std::size_t i=0;i<n;++i){
        auto bounds=box(b,second[i],offset);
        all.include(bounds.lo);all.include(bounds.hi);
        auto& group=groups[i/batch];
        group.include(bounds.lo);group.include(bounds.hi);
        cells.push_back(bounds);
    }
    std::optional<Crossing> best;
    double score=0.;
    for(const auto& x:first){
        const auto bounds=box(a,x,{});
        if(!bounds.meets(all))continue;
        for(std::size_t j=0;j<groups.size();++j)if(groups[j].meets(bounds)){
            for(std::size_t i=j*batch;i<std::min(n,(j+1)*batch);++i){
                if(!bounds.meets(cells[i]))continue;
                const auto hit=intersect(a,x,b,second[i],dt);
                if(!hit || hit->fraction>0. || hit->depth<=1.e-7 || hit->duration_s<=0.)continue;
                overlap=true;
                const auto v=a.point_velocity(hit->arm_a)-b.point_velocity(hit->arm_b);
                const double closing=v.dot(hit->normal);
                if((!include_opening && closing< -stationary) || std::abs(closing)>.004)continue;
                const double slip=(v-hit->normal*closing).length();
                // With equal penetration, an edge bears in proportion to
                // its projected thickness. Picking the first equal-depth
                // triangle instead would change its force on reflection.
                const double transverse=contact_band(*hit,v,1.,dt).width;
                const double load=slip*hit->depth*transverse*hit->duration_s;
                // One pressure maximum for a connected sliding pair avoids
                // counting neighbouring facets of the same sheet twice.
                if(load>score){score=load;best=*hit;}
            }
        }
    }
    return best;
}

double support(const std::vector<SkinCell>& cells,int id,Vec normal){
    double best=-1.e20;
    for(const auto& cell:cells)if(cell.bounds.part==id)
        for(auto v:cell.point)best=std::max(best,v.dot(normal));
    return best;
}
}

std::optional<Crossing> sliding_patch(const Motion& a,const std::vector<SkinCell>& first,
                                      const Motion& b,const std::vector<SkinCell>& second,double dt){
    bool overlap=false;
    return bearing(a,first,b,second,dt,false,overlap);
}

bool resolve_sliding(std::vector<Crossing>& hits,const Motion& a,const std::vector<SkinCell>& first,
                     const Motion& b,const std::vector<SkinCell>& second,double dt){
    bool overlap=false;
    if(hits.empty()){
        if(auto patch=bearing(a,first,b,second,dt,false,overlap))hits.push_back(*patch);
        return overlap;
    }
    // A swept tessellation edge can report an impact at a point outside
    // one of the two sheets, although their opposing faces are already
    // sliding. Reject only such impossible arms, only on the same two
    // members. Do not discard a real lip or a different arriving surface.
    const auto patch=bearing(a,first,b,second,dt,true,overlap);
    if(!patch)return overlap;
    const auto n=patch->normal;
    const auto na=a.basis.body(n),nb=b.basis.body(-n);
    const double sa=support(first,patch->id_a,na),sb=support(second,patch->id_b,nb);
    std::erase_if(hits,[&](const Crossing& hit){
        if(hit.id_a!=patch->id_a || hit.id_b!=patch->id_b)return false;
        return hit.arm_a.dot(na)>sa+1.e-7 || hit.arm_b.dot(nb)>sb+1.e-7;
    });
    if(hits.empty() && (a.point_velocity(patch->arm_a)-b.point_velocity(patch->arm_b)).dot(n)>=-stationary)
        hits.push_back(*patch);
    return overlap;
}

Vec slide_impulse(Motion& a,Motion& b,const Crossing& hit,double friction,double radius,
                  Compaction first,Compaction second,double dt){
    if(hit.depth<=0. || radius<=0. || dt<=0. || friction<=0. ||
       first.plateau_pa<=0. || second.plateau_pa<=0.)return {};
    const auto relative=a.point_velocity(hit.arm_a)-b.point_velocity(hit.arm_b);
    const auto n=hit.normal;
    const double closing=relative.dot(n);
    const auto slide=relative-n*closing;
    const double speed=slide.length();
    if(closing< -stationary || speed<1.e-9)return {};
    // At shallow indentation only a narrow arc is carrying load. Series
    // compliance of the two supports limits pressure before local collapse.
    const auto band=contact_band(hit,relative,radius,dt);
    const double area=std::min(std::numbers::pi*band.radius*band.radius,
                               2.*std::numbers::pi*band.width*hit.depth);
    const double compliance=radius*(first.stroke_fraction/first.plateau_pa+
                                     second.stroke_fraction/second.plateau_pa);
    const double pressure=std::min({first.plateau_pa,second.plateau_pa,
        hit.depth/std::max(1.e-15,compliance)});
    // A friction cone can deflect relative motion away from the tangent
    // plane. Clamp the combined impulse at the minimum of its kinetic
    // energy quadratic, including both angular inertias at the contact.
    // This cannot inject separation energy, even on an off-centre wing.
    const Vec direction=n+slide*(friction/speed);
    const Vec axis=direction.normalized();
    const double inverse=a.inverse_mass(hit.arm_a,axis)+b.inverse_mass(hit.arm_b,axis);
    const double limit=relative.dot(axis)/inverse;
    const double magnitude=std::min(limit,area*pressure*std::min(dt,hit.duration_s)*direction.length());
    if(!(magnitude>0.))return {};
    const Vec impulse=axis*magnitude;
    a.apply(hit.arm_a,-impulse);b.apply(hit.arm_b,impulse);
    return impulse;
}

void Structure::abrade(int id,Vec hit,double radius,double work,double heat){
    if(id<0 || id>=part_count || !(radius>0.) || !(work>=0. && heat>=0.))return;
    auto& part=parts_[id];
    if(part.detached || !part.active)return;
    part.rub_heat_j+=heat;
    if(work<=0.)return;
    part.rub_work_j+=work;
    const auto material=section_material(spec_,id);
    const double flow=material.specific_work()*material.density;
    part.wear_m3+=work/flow;
    // A single substep can remove less than the resolution of a skin
    // opening. Accumulate that irreversible work on its own material
    // tile. Only already-paid work may eject a flake, at the local arm.
    Vec rest=hit;
    for(int pass=0;pass<2;++pass)rest+=hit-material_point(id,rest);
    const int tile=MaterialGrid::at(part,rest);
    auto at=std::ranges::find_if(scuffs_,[&](const Scuff& s){return s.part==id && s.cell==tile;});
    if(at==scuffs_.end()){
        scuffs_.push_back({id,tile,rest,0.});
        at=scuffs_.end()-1;
    }
    at->point+=(rest-at->point)*(work/(at->joules+work));
    at->joules+=work;
    const double paid=shear_skin(id,material_point(id,at->point),{},radius,at->joules);
    at->joules=std::max(0.,at->joules-paid);
    if(!(heat>0.))return;
    // Deposit at most this step's measured flash heat in the 9 mm
    // strip at a torn rim. The existing mist model cools this strip.
    // A dry scratch never makes a source of fuel or a remote hot spot.
    const auto h=part.half;
    const double sheet=std::min((part.mass+removed_[id])*.12/
        std::max(.01,8.*(h.x*h.y+h.y*h.z+h.z*h.x)),material.density*.0024);
    const double specific=material.density>5000.?480.:890.;
    double available=heat;
    for(auto& cut:openings_[id]){
        const double distance=(cut.center-rest).length();
        const double width=std::max(0.,radius+.0045-std::abs(distance-cut.radius));
        if(width<=0.)continue;
        const double mass=std::max(.001,2.*std::numbers::pi*cut.radius*.009*sheet);
        const double deposit=std::min(available,heat*std::min(1.,.018*width/(std::numbers::pi*radius*radius)));
        cut.rim_heat=saturate(cut.rim_heat+deposit/(mass*specific*480.));
        available-=deposit;
        if(available<=0.)break;
    }
}
} // namespace aircombat
