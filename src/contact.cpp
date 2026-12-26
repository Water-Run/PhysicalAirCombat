// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/gear.hpp>
#include <aircombat/motion.hpp>
#include <algorithm>
#include <cmath>

namespace aircombat {
namespace {
constexpr bool wing(int i){return i>=RootL && i<=WingR;}
using Corners=std::array<Vec,8>;
constexpr int edges[12][2]={{0,1},{2,3},{4,5},{6,7},{0,2},{1,3},{4,6},{5,7},{0,4},{1,5},{2,6},{3,7}};
constexpr int faces[6][4]={{0,1,3,2},{4,5,7,6},{0,4,6,2},{1,5,7,3},{0,4,5,1},{2,6,7,3}};
Vec rotate(Vec p,Vec axis,double angle){
    return p*std::cos(angle)+axis.cross(p)*std::sin(angle)+axis*(axis.dot(p)*(1.-std::cos(angle)));
}
Vec support(const Corners& hull,Vec direction) {
    double maximum=-1.e30;
    for(const auto& p:hull)maximum=std::max(maximum,p.dot(direction));
    Vec center;
    int n=0;
    for(const auto& p:hull)if(maximum-p.dot(direction)<.0002){center+=p;++n;}
    return center/double(n);
}
}

void SkinCell::fit(int id){
    Vec lo=point[0],hi=lo;
    for(const auto& p:point){
        lo={std::min(lo.x,p.x),std::min(lo.y,p.y),std::min(lo.z,p.z)};
        hi={std::max(hi.x,p.x),std::max(hi.y,p.y),std::max(hi.z,p.z)};
    }
    bounds={(lo+hi)*.5,(hi-lo)*.5,id};
    const auto e=point[1]-point[0],f=point[4]-point[0];
    area=std::max(.0001,e.cross(f).length()*.125);
    depth=std::max(.012,(point[2]-point[0]).length()*.5);
}

std::vector<SkinCell> collision_skin(const Structure& structure,const FlightState& f,double gear){
    const auto& spec=structure.spec();
    const auto& plan=spec.plan;
    std::vector<SkinCell> result;
    result.reserve(96);
    for(int id=0;id<part_count;++id) {
        const auto& p=structure.part(id);
        if(!p.active || p.detached)continue;
        if(wing(id)){
            const int side=(id-RootL)%2;
            const bool outer=id>=WingL;
            const auto& skin=structure.wing_state(side);
            const double xl=plan.ribs[outer?plan.division:0].span;
            const double xr=plan.ribs[outer?plan.count-1:plan.division].span;
            for(int k=0;k<ring_count-1;++k){
                const int strip_index=k+(outer?ring_count-1:0);
                const bool pierced=skin.area_loss[strip_index]>0.;
                const int divisions=pierced?5:1;
                const int slices=pierced?depth_cells:3;
                for(int row=0;row<divisions;++row)for(int strip=0;strip<slices;++strip){
                    if(pierced && skin.hole(strip_index*5+row,strip))continue;
                    auto& cell=result.emplace_back();
                    const double cuts[]={0.,.115,plan.hinge,1.};
                    const double lo=pierced?double(strip)/depth_cells:cuts[strip];
                    const double hi=pierced?double(strip+1)/depth_cells:cuts[strip+1];
                    const int panel=(lo+hi)*.5<.115?0:(lo+hi)*.5<plan.hinge?1:2;
                    const double cut=panel==0?.115:plan.hinge;
                    const double rot=panel==0?skin.slat.angle:panel==1?0.:outer?skin.aileron.angle:skin.flap.angle;
                    cell.interval=strip_index;cell.panel=panel;
                    for(int bit=0;bit<8;++bit){
                        const double index=k+double(row+(bit&1))/divisions;
                        const double x=std::lerp(xl,xr,index/(ring_count-1.));
                        const auto rib=plan.at(x);
                        const double t=(bit&4)?hi:lo;
                        const double depth=panel==0?.57:panel==1?1.:.398;
                        auto chord=rib.point(side,t,(bit&2)?depth:-depth);
                        cell.point[bit]=structure.surface_point(side,chord,cut,rot);
                    }
                    cell.fit(id);
                }
            }
            continue;
        }
        const bool wheel=id>=NoseGear && id<=GearR;
        const auto leg=wheel?id-NoseGear:0;
        const double travel=wheel&&f.leg_fraction[leg]>=0.?f.leg_fraction[leg]:gear;
        if(wheel && travel<.105)continue;
        const auto hinge=wheel?gear_pose(spec,leg,travel):GearPose{};
        const bool fuselage=id==Nose||id==Keel||id==Tail;
        const int count=fuselage?4:1;
        Vec load{};
        if(wing(p.parent)){
            const int side=(p.parent-RootL)%2;
            load=structure.wing_state(side).offset(plan,p.center);
        }
        const auto& grid=structure.volume(id);
        if(grid.lost>0){
            // Greedy parallelepiped covering of the surviving voxels. The
            // narrow phase sees the actual gap, not a full parent AABB.
            std::array<bool,MaterialGrid::size> used{};
            auto intact=[&](int i,int j,int k){
                const auto n=MaterialGrid::index(i,j,k);
                return !used[n] && grid.strain[n]<1.f;
            };
            for(int i=0;i<12;i++)for(int j=0;j<4;j++)for(int k=0;k<4;k++){
                if(!intact(i,j,k))continue;
                int x=i+1,y=j+1,z=k+1;
                while(z<4 && intact(i,j,z))++z;
                auto strip=[&](int u,int v){
                    for(int a=k;a<z;a++)if(!intact(u,v,a))return false;
                    return true;
                };
                while(y<4 && strip(i,y))++y;
                auto plane=[&](int u){
                    for(int a=j;a<y;a++)if(!strip(u,a))return false;
                    return true;
                };
                while(x<12 && plane(x))++x;
                for(int a=i;a<x;a++)for(int b=j;b<y;b++)for(int c=k;c<z;c++)
                    used[MaterialGrid::index(a,b,c)]=true;
                auto& cell=result.emplace_back();
                const int axis=MaterialGrid::axis(p.half);
                for(int bit=0;bit<8;bit++){
                    Vec q=MaterialGrid::point(p,bit&(1<<axis)?x:i,bit&(1<<((axis+1)%3))?y:j,
                                              bit&(1<<((axis+2)%3))?z:k);
                    auto location=structure.material_point(id,q)+load;
                    if(fuselage){
                        const double t=saturate(.5+.5*(q.z-p.center.z)/p.half.z);
                        const double scale=id==Nose?.114+.886*std::pow(t,.661):id==Tail?1.-.38*t:1.-.14*std::abs(2.*t-1.);
                        location.x*=scale;
                        location.y=p.center.y+(location.y-p.center.y)*scale;
                    }
                    if(wheel)location=hinge.point(location,f.wheels[leg].compression_m*saturate(-q.y/spec.gear_height_m));
                    if(id==StabL||id==StabR)location=p.center+rotate(location-p.center,{1.,0.,0.},structure.wing_state(id-StabL).elevator.angle);
                    if(id==FinL||id==FinR){
                        const Vec pin=p.center+Vec{0.,0.,.38*p.half.z};
                        if(q.z>pin.z)location=pin+rotate(location-pin,{0.,1.,0.},structure.wing_state(id-FinL).rudder.angle);
                    }
                    cell.point[bit]=location;
                }
                cell.fit(id);
            }
            continue;
        }
        const Shape nominal{p.center,p.half,id};
        for(int j=0;j<count;++j){
            auto& cell=result.emplace_back();
            for(int bit=0;bit<8;++bit){
                const double t=(j+(bit>>2))/double(count);
                const int pair=bit&3;
                const auto start=nominal.corner(pair),end=nominal.corner(pair+4);
                auto point=structure.material_point(id,start+(end-start)*t)+load;
                if(fuselage) {
                    const double scale=id==Nose?.114+.886*std::pow(t,.661):id==Tail?1.-.38*t:1.-.14*std::abs(2.*t-1.);
                    point.x*=scale;
                    point.y=p.center.y+(point.y-p.center.y)*scale;
                }
                if(wheel)point=hinge.point(point,f.wheels[leg].compression_m*saturate(-point.y/spec.gear_height_m));
                if(id==StabL || id==StabR){
                    const auto& surface=structure.wing_state(id-StabL);
                    point=p.center+rotate(point-p.center,{1.,0.,0.},surface.elevator.angle);
                }
                if(id==FinL||id==FinR){
                    const double hinge=p.center.z+p.half.z*.38;
                    if(point.z>hinge){
                        const Vec joint{p.center.x,p.center.y,hinge};
                        point=joint+rotate(point-joint,{0.,1.,0.},structure.wing_state(id-FinL).rudder.angle);
                    }
                }
                cell.point[bit]=point;
            }
            cell.fit(id);
        }
    }
    for(int i=0;i<spec.engine_count;++i){
        const auto& motor=spec.units[i];
        const auto& mount=structure.part(engine_part(i));
        if(mount.detached || motor.blades<1 || motor.diameter<.1)continue;
        const double r=motor.diameter*.5;
        Vec origin=motor.point;
        if(wing(mount.parent))origin+=structure.wing_state((mount.parent-RootL)%2).offset(plan,origin);
        for(int blade=0;blade<motor.blades;++blade){
            auto& cell=result.emplace_back();
            const auto angle=f.engines[i].prop_angle+2.*std::numbers::pi*blade/motor.blades;
            for(int bit=0;bit<8;++bit){
                const double half=(bit&1)?.034:.061;
                const Vec offset{(bit&1)?r:.136*r,((bit&2)?half:-half)*r,(bit&4)?.032:-.032};
                cell.point[bit]=origin+rotate(offset,{0.,0.,1.},angle);
            }
            cell.fit(engine_part(i));
        }
    }
    return result;
}

std::optional<Crossing> intersect(const Motion& a,const SkinCell& x,const Motion& b,const SkinCell& y,double dt) {
    const auto& ax=x.bounds;const auto& by=y.bounds;
    const auto offset=Vec::between(a.pos,b.pos);
    const auto delta=offset+b.basis.world(by.center)-a.basis.world(ax.center);
    const auto velocity=b.point_velocity(by.center)-a.point_velocity(ax.center);
    const double reach=ax.half.length()+by.half.length()+velocity.length()*dt;
    if(delta.squared()>reach*reach)return {};
    Corners lhs{},rhs{};
    for(int i=0;i<8;++i){
        lhs[i]=a.basis.world(x.point[i]);
        rhs[i]=offset+b.basis.world(y.point[i]);
    }
    double begin=0.,end=dt,depth=1.e20;
    Vec normal{},enter{};
    auto separates=[&](Vec axis){
        if(axis.squared()<1.e-14)return false;
        axis=axis.normalized();
        double lo_a=1.e20,lo_b=1.e20,hi_a=-1.e20,hi_b=-1.e20;
        for(int i=0;i<8;++i) {
            const auto u=axis.dot(lhs[i]),v=axis.dot(rhs[i]);
            lo_a=std::min(lo_a,u);hi_a=std::max(hi_a,u);
            lo_b=std::min(lo_b,v);hi_b=std::max(hi_b,v);
        }
        const auto rate=axis.dot(velocity);
        const double d0=lo_a-hi_b,d1=hi_a-lo_b;
        if(std::min(-d0,d1)<depth){
            depth=std::min(-d0,d1);
            normal=d1<-d0?axis:-axis;
        }
        if(std::abs(rate)<1.e-8)return d0>0.||d1<0.;
        double start=d0/rate,stop=d1/rate;
        if(start>stop)std::swap(start,stop);
        if(start>begin){begin=start;enter=rate<0.?axis:-axis;}
        end=std::min(end,stop);
        return end<begin;
    };
    // The cells are tapered and may be twisted. Evaluate both triangles
    // on each non-planar face, then every edge/edge candidate normal.
    for(const auto *h:{&lhs,&rhs})for(const auto& face:faces){
        const auto pt=(*h)[face[0]];
        const auto u=(*h)[face[1]]-pt,v=(*h)[face[2]]-pt,w=(*h)[face[3]]-pt;
        if(separates(u.cross(v)) || separates(v.cross(w)))return {};
    }
    for(const auto& ei:edges){
        const auto xdir=lhs[ei[1]]-lhs[ei[0]];
        for(const auto& ej:edges)if(separates(xdir.cross(rhs[ej[1]]-rhs[ej[0]])))return {};
    }
    if(begin>0.)normal=enter;
    const auto shift=velocity*begin;
    const auto xhit=support(lhs,normal),yhit=support(rhs,-normal)+shift;
    // Project the smaller support into the common patch. Refining the
    // tangent coordinates avoids placing the impulse at the centre of a
    // large flat target when a narrow winglet touches one end of it.
    Vec common=(xhit+yhit)*.5;
    for(int n=0;n<3;++n){
        const auto project=[](Vec p,const Motion& m,const Shape& box){
            const auto q=m.basis.body(p)-box.center;
            return m.basis.world(box.center+Vec{std::clamp(q.x,-box.half.x,box.half.x),
                std::clamp(q.y,-box.half.y,box.half.y),std::clamp(q.z,-box.half.z,box.half.z)});
        };
        const auto p=project(common,a,ax);
        const auto q=project(common-offset-shift,b,by)+offset+shift;
        const auto direction=(p+q)*.5-common;
        common+=direction-normal*normal.dot(direction);
    }
    return Crossing{begin/std::max(1.e-9,dt),std::max(0.,depth),normal,a.basis.body(common),
                    b.basis.body(common-offset-shift),ax.part,by.part,x.interval,y.interval,x.panel,y.panel};
}

std::vector<Crossing> manifold(const Motion& a,const std::vector<SkinCell>& x,
                              const Motion& b,const std::vector<SkinCell>& y,double dt){
    std::vector<Crossing> contacts;
    const auto gap=Vec::between(a.pos,b.pos);
    for(const auto& pa:x){
        const auto delta=gap-a.basis.world(pa.bounds.center);
        const auto reach=pa.bounds.half.length()+a.point_velocity(pa.bounds.center).length()*dt;
        for(const auto& pb:y){
            const auto distance=reach+pb.bounds.half.length()+b.point_velocity(pb.bounds.center).length()*dt;
            if((delta+b.basis.world(pb.bounds.center)).squared()>distance*distance)continue;
            const auto hit=intersect(a,pa,b,pb,dt);
            if(!hit)continue;
            const auto closing=a.point_velocity(hit->arm_a)-b.point_velocity(hit->arm_b);
            if(closing.dot(hit->normal)>.004)contacts.push_back(*hit);
        }
    }
    std::stable_sort(contacts.begin(),contacts.end(),[](const Crossing& a,const Crossing& b){
        if(a.fraction==b.fraction)return a.depth>b.depth;
        return a.fraction<b.fraction;
    });
    std::vector<Crossing> reduced;
    // Only the first layer shares load at this instant. Keep spatially
    // distinct contacts on the same module, discard duplicated seam faces.
    for(const auto& hit:contacts){
        if(hit.fraction>contacts.front().fraction+.12)break;
        bool duplicate=false;
        for(const auto& previous:reduced){
            if((previous.arm_a-hit.arm_a).squared()<.16 &&
               previous.normal.dot(hit.normal)>.89){duplicate=true;break;}
        }
        if(!duplicate)reduced.push_back(hit);
        if(reduced.size()==8)break;
    }
    return reduced;
}
} // namespace aircombat
