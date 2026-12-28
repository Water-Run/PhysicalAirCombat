// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/motion.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>
#include <limits>

namespace aircombat {
namespace {
// Test the plane interior and the rounded edges separately. Padding an
// axis-aligned box would report a corner strike in empty space.
struct Sweep {
    Vec start,delta;
    double radius;
    FlightSurface first;
    bool overlaps(const Shape& box)const{
        const auto origin=start-box.center;
        double lo=0.,hi=std::min(1.,first.fraction);
        auto clip=[&](double x,double d,double half){
            const double extent=half+radius;
            if(std::abs(d)<1.e-12)return std::abs(x)<=extent;
            double a=(-extent-x)/d,b=(extent-x)/d;
            if(a>b)std::swap(a,b);
            lo=std::max(lo,a);hi=std::min(hi,b);
            return lo<=hi+1.e-10;
        };
        return clip(origin.x,delta.x,box.half.x) &&
               clip(origin.y,delta.y,box.half.y) &&
               clip(origin.z,delta.z,box.half.z);
    }
    void accept(const SkinCell& cell,double t,Vec q,Vec normal){
        if(t<0. || t>1. || t>=first.fraction)return;
        first={cell.bounds.part,t,start+delta*t,q,normal,cell.interval,cell.panel};
    }
    static double entry(Vec q,Vec v,double r){
        const double c=q.squared()-r*r;
        if(c<=0.)return 0.;
        const double b=q.dot(v),a=v.squared();
        if(b>=0. || a<1.e-22)return 2.;
        const auto disc=b*b-a*c;
        return disc>=0.?c/(-b+std::sqrt(disc)):2.;
    }
    void edge(const SkinCell& cell,Vec a,Vec b){
        const Vec axis=b-a;
        const double length2=axis.squared();
        if(length2<1.e-20)return;
        const Vec q=start-a;
        const double u=q.dot(axis)/length2,du=delta.dot(axis)/length2;
        const double t=entry(q-axis*u,delta-axis*du,radius);
        const double along=u+t*du;
        if(along>=0. && along<=1. && t<=1.){
            const Vec point=a+axis*along;
            accept(cell,t,point,(start+delta*t-point).normalized());
        }
    }
    void face(const SkinCell& cell,Vec a,Vec b,Vec c){
        const Vec cross=(b-a).cross(c-a);
        if(cross.squared()<1.e-20)return;
        Vec n=cross.normalized();
        double d=(start-a).dot(n);
        if(d<0.){d=-d;n=-n;}
        const double speed=-delta.dot(n);
        if(d>radius && speed<=1.e-12)return;
        const double t=d<=radius?0.:(d-radius)/speed;
        if(t>1. || t>=first.fraction)return;
        const auto p=start+delta*t-n*(d-speed*t);
        if((b-a).cross(p-a).dot(cross)<-1.e-11 ||
           (c-b).cross(p-b).dot(cross)<-1.e-11 ||
           (a-c).cross(p-c).dot(cross)<-1.e-11)return;
        accept(cell,t,p,n);
    }
};
}
FlightSurface sweep_skin(const std::vector<SkinCell>& skin,Vec start,Vec end,double clearance){
    Sweep test{start,end-start,std::max(0.,clearance),{}};
    for(const auto& cell:skin){
        if(!test.overlaps(cell.bounds))continue;
        const auto& v=cell.point;
        for(int axis=0;axis<3;++axis){
            const int u=1<<((axis+1)%3),w=1<<((axis+2)%3);
            for(int j:{0,1<<axis}){
                test.face(cell,v[j],v[j|u],v[j|u|w]);
                test.face(cell,v[j],v[j|u|w],v[j|w]);
                if(clearance>0.)test.edge(cell,v[j],v[j|u|w]);
            }
        }
        if(clearance>0.)for(int i=0;i<8;++i){
            for(int bit:{1,2,4})if(!(i&bit))test.edge(cell,v[i],v[i|bit]);
            const auto t=Sweep::entry(start-v[i],test.delta,clearance);
            if(t<=1.)test.accept(cell,t,v[i],(start+test.delta*t-v[i]).normalized());
        }
    }
    return test.first;
}

namespace {
// A finite set of connected arc samples and a spherical pressure sample.
// Each fraction of the simulated effect can do work at most once. Sectors
// escaping through open air and pre-existing holes do not redistribute it.
BurstWork transfer(Structure& structure,const std::vector<SkinCell>& skin,Vec origin,
                   Vec axis,double reach,double energy,double ring,int exclude,Vec nearest={}){
    BurstWork out;
    if(!(energy>0.) || !(reach>0.) || !origin.finite() || !axis.finite())return out;
    const auto forward=axis.squared()>1.e-12?axis.normalized():Vec{0,0,1};
    const auto x=forward.cross(std::abs(forward.y)<.9?Vec{0,1,0}:Vec{1,0,0}).normalized();
    const auto y=forward.cross(x);
    constexpr unsigned segments=32;
    constexpr int samples=384;
    if(ring>0.){out.first_axis=x;out.arc.fill(reach);}
    auto trace=[&](Vec dir,double allocation,double width,int sector){
        if(allocation<=0.)return;
        const auto hit=sweep_skin(skin,origin,origin+dir*reach);
        if(hit.part<0 || hit.part==exclude)return;
        const auto& part=structure.part(hit.part);
        if(part.detached)return;
        const auto cosine=std::abs(dir.dot(hit.normal));
        if(sector<0)width=std::max(width,2.*hit.fraction*reach/std::sqrt(double(samples)));
        const double work=allocation*saturate(1.-.68*hit.fraction)*(.35+.65*cosine);
        const double area_mass=part.mass*std::min(1.,width*width/std::max(.01,part.half.squared()));
        // Most incident work goes into local tearing and heat, not bulk
        // acceleration of the entire carrier.
        const auto impulse=dir*std::sqrt(2.*work*.08*area_mass);
        const double before=part.opened_m2;
        structure.crush(hit.part,hit.surface,impulse,width,work,hit.interval,hit.panel);
        out.samples.push_back({hit.part,hit.surface,impulse,work,std::max(0.,part.opened_m2-before)});
        if(sector>=0){out.contacts|=1u<<sector;out.arc[sector]=hit.fraction*reach;}
        out.work+=work;
        out.impulse+=impulse;out.moment+=hit.surface.cross(impulse);
    };
    for(unsigned j=0;j<segments;++j){
        const double angle=2.*std::numbers::pi*j/segments;
        trace(x*std::cos(angle)+y*std::sin(angle),energy*ring/segments,.116,int(j));
    }
    // Rotate the equal-area sphere so the first patch covers the known
    // closest point. A narrow nose can fall between fixed global rays.
    const Vec pole=nearest.squared()>1.e-10?nearest.normalized():forward;
    const Vec tangent=pole.cross(std::abs(pole.y)<.9?Vec{0,1,0}:Vec{1,0,0}).normalized();
    const Vec bitangent=pole.cross(tangent);
    for(int j=0;j<samples;++j){
        const double u=1.-2.*j/(samples-1.);
        const double angle=std::numbers::pi*(3.-std::sqrt(5.))*j;
        const Vec radial=tangent*std::cos(angle)+bitangent*std::sin(angle);
        trace(pole*u+radial*std::sqrt(1.-u*u),energy*(1.-ring)/samples,.156,-1);
    }
    return out;
}
}
BurstWork Structure::rod_slice(Vec origin,Vec axis,double radius,double energy_j,int skip_part){
    return transfer(*this,collision_skin(*this,{},0.),origin,axis,radius,energy_j,1.,skip_part);
}
BurstWork Structure::burst(Vec origin,Vec axis,double radius,double energy_j,double ring_fraction,Vec nearest){
    auto result=transfer(*this,collision_skin(*this,{},0.),origin,axis,radius,energy_j,saturate(ring_fraction),-1,nearest);
    // A hot pulse leaves a heated strip on a newly torn edge. Track a
    // fitted share of the dissipated work there, not a second impulse.
    // The cold mechanical slice above never supplies this heat.
    for(const auto& sample:result.samples){
        if(sample.opening<=0. || sample.part>=Pylon0)continue;
        const auto& part=parts_[sample.part];
        const auto h=part.half;
        const auto material=section_material(spec_,sample.part);
        const double sheet=std::min((part.mass+removed_[sample.part])*.12/
            std::max(.01,8.*(h.x*h.y+h.y*h.z+h.z*h.x)),material.density*.0024);
        auto& cuts=openings_[sample.part];
        double gap=std::numeric_limits<double>::max();
        Opening* edge=nullptr;
        for(auto& cut:cuts){
            const double d=(material_point(sample.part,cut.center)-sample.point).length();
            if(d<gap){edge=&cut;gap=d;}
        }
        if(!edge || gap>edge->radius+.04)continue;
        const double rim_kg=std::max(.001,2.*std::numbers::pi*edge->radius*.009*sheet);
        const double capacity=material.density>5000.?480.:890.;
        edge->rim_heat=saturate(edge->rim_heat+.055*sample.work/(rim_kg*capacity*480.));
    }
    return result;
}
} // namespace aircombat
