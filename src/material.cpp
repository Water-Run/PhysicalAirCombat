// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
Vec MaterialGrid::point(const PartState& p,double a,double b,double c){
    Vec t=oriented(axis(p.half),a/6.-1.,b*.5-1.,c*.5-1.);
    return p.center+Vec{t.x*p.half.x,t.y*p.half.y,t.z*p.half.z};
}
int MaterialGrid::at(const PartState& p,Vec v){
    Vec d=v-p.center;
    double q[3]={.5+.5*d.x/p.half.x,.5+.5*d.y/p.half.y,.5+.5*d.z/p.half.z};
    const int k=axis(p.half);
    return index(std::clamp(int(q[k]*12),0,11),std::clamp(int(q[(k+1)%3]*4),0,3),
                 std::clamp(int(q[(k+2)%3]*4),0,3));
}

namespace {
double six_volume(Vec a,Vec b,Vec c,Vec d){
    return (b-a).dot((c-a).cross(d-a));
}
}

// Decompose each ring interval around its body diagonal. Axial fibres and
// webs still carry shear/bending. Each linear tetrahedron adds a volumetric
// energy K*V0*(J-1)^2/2 with J=det(F). Effective K includes void fraction.
// Do not transmit stiffness across a surface that has lost connectivity.
void Structure::solid_elements(int id) {
    const auto& p=parts_[id];
    const auto m=section_material(spec_,id);
    constexpr int corners[6][4]={{0,1,3,7},{0,3,2,7},{0,2,6,7},{0,6,4,7},{0,4,5,7},{0,5,1,7}};
    const double fill=std::clamp(p.mass/(8.*p.half.x*p.half.y*p.half.z*m.density),.001,.48);
    const double bulk=m.young*fill*.19;
    for(int j=0;j<rings-1;j++)for(const auto& q:corners){
        int k=begin_[id]+4*j;
        const double six=six_volume(nodes_[k+q[0]].base,nodes_[k+q[1]].base,nodes_[k+q[2]].base,nodes_[k+q[3]].base);
        if(std::abs(six)<1.e-9)continue;
        solids_.push_back({{k+q[0],k+q[1],k+q[2],k+q[3]},six,6./(std::abs(six)*bulk),0.,id});
    }
}
void Structure::volume_projection(double inv_h2,bool collapse){
    for(auto& t:solids_){
        const auto& p=parts_[t.part];
        if(p.detached)continue;
        const auto* k=t.indices;
        auto& a=nodes_[k[0]];auto& b=nodes_[k[1]];auto& c=nodes_[k[2]];auto& d=nodes_[k[3]];
        if(!a.connected || !b.connected || !c.connected || !d.connected){t.lambda=0.;continue;}
        const auto& material=volumes_[t.part];
        if(material.lost && material.strain[MaterialGrid::at(p,(a.base+b.base+c.base+d.base)*.25)]>=1.f){
            t.lambda=0.;continue;
        }
        if(t.part>=RootL&&t.part<=WingR){
            const int start=begin_[t.part];
            const auto& path=continuity_[t.part];
            if(std::min({path[k[0]-start],path[k[1]-start],path[k[2]-start],path[k[3]-start]})<.075){
                t.lambda=0.;continue;
            }
        }
        const Vec u=b.pos-a.pos,v=c.pos-a.pos,w=d.pos-a.pos;
        const auto g1=v.cross(w)/t.rest;
        const double det=g1.dot(u);
        // Only skip inverted elements (orientation lost); intact stretched
        // and compressed tetrahedra still transmit load to their joints.
        // If a cell physically crushes past inversion, fail its local edges
        // rather than exploding corners outward with a reversed gradient.
        if(det<=.001){
            t.lambda=0.;
            if(collapse && det<-.05){
                auto in_tet=[&](int idx){return idx==k[0]||idx==k[1]||idx==k[2]||idx==k[3];};
                for(auto& link:links_)if(!link.broken && link.part==t.part && in_tet(link.a) && in_tet(link.b))
                    fracture(link);
            }
            continue;
        }
        const double residual=det-1.;
        if(std::abs(residual)<.0001 && t.lambda==0.)continue;
        const auto g2=w.cross(u)/t.rest,g3=u.cross(v)/t.rest,g0=-(g1+g2+g3);
        const double weighted=a.inv_mass*g0.squared()+b.inv_mass*g1.squared()+c.inv_mass*g2.squared()+d.inv_mass*g3.squared();
        const double compliance=inv_h2*t.compliance/std::max(.018,(1.-p.fatigue)*(1.-.81*p.fire));
        const double increment=(-residual-compliance*t.lambda)/(weighted+compliance);
        t.lambda+=increment;
        a.pos+=g0*(increment*a.inv_mass);b.pos+=g1*(increment*b.inv_mass);
        c.pos+=g2*(increment*c.inv_mass);d.pos+=g3*(increment*d.inv_mass);
    }
}
double Structure::max_strain(int id)const{
    double peak=0.;
    for(const auto& t:solids_)if(t.part==id){
        auto& k=t.indices;
        peak=std::max(peak,std::abs(six_volume(nodes_[k[0]].pos,nodes_[k[1]].pos,
                                                nodes_[k[2]].pos,nodes_[k[3]].pos)/t.rest-1.));
    }
    return peak;
}
void Structure::count_cycle(Link& c,double stress){
    // Turning-point half cycles. The mean tension correction is applied
    // only at reversal, independent of the number of solver substeps.
    double delta=stress-c.extreme;
    if(std::abs(delta)<.003)return;
    int sign=delta>0?1:-1;
    if(c.trend!=0 && sign!=c.trend){
        const double range=std::abs(c.extreme-c.reversal);
        const double mean=.5*(c.reversal+c.extreme);
        const double amplitude=.5*range/std::max(.35,1.-std::max(0.,mean)*.53);
        const auto mat=section_material(spec_,c.part);
        const double effective=std::clamp(amplitude*std::sqrt(72.e9/mat.young),0.,2.);
        if(effective>.082){
            const double damage=.5*std::pow(effective,5.)/(c.joint?541.:1900.);
            c.cycles+=damage;
            c.fatigue=std::min(1.,c.fatigue+damage);
        }
        c.reversal=c.extreme;
    }
    c.trend=sign;c.extreme=stress;
}
double Structure::cycle_damage(int id)const{
    double maximum=0.;
    for(const auto& c:links_)if(c.part==id)maximum=std::max(maximum,c.cycles);
    return maximum;
}

// A thin sheet can tear while the adjacent bulkhead is still carrying
// load. Fit the areal mass from the stock on the carrier. The shell
// allowance is part of its original mass, never a second payload.
double Structure::shear_skin(int id,Vec point,Vec impulse,double radius,double work){
    if(id>=Pylon0 || (id>=NoseGear && id<=GearR) || work<=0.)return 0.;
    auto& p=parts_[id];
    if(p.detached || !p.active || p.mass<=0.)return 0.;
    const auto h=p.half;
    const double surface=8.*(h.x*h.y+h.y*h.z+h.z*h.x);
    const double original=p.mass+removed_[id];
    const auto mat=section_material(spec_,id);
    const double stock=std::min(original*.12/surface,mat.density*.0024);
    const double strength=mat.specific_work()*std::max(.12,1.-.68*p.fire-.78*p.fatigue);
    const double footprint=std::numbers::pi*radius*radius;
    // Only deformation past elastic recovery opens the facing. The
    // residual work is resolved by the webs / links underneath.
    const double elastic=stock*footprint*.5*mat.yield*mat.yield/(mat.young*mat.density);
    if(work<=elastic || stock<=0.)return 0.;
    Vec rest=point;
    for(int pass=0;pass<2;++pass)rest+=point-material_point(id,rest);
    auto& cuts=openings_[id];
    Opening* patch=nullptr;
    double range=radius;
    for(auto& prior:cuts){
        const auto distance=(rest-prior.center).length();
        if(distance<prior.radius){
            if(patch)return 0.;
            patch=&prior;
        }else range=std::min(range,distance-prior.radius);
    }
    if(!patch && cuts.size()>=openings_per_part)return 0.;
    const Vec center=patch?patch->center:rest;
    const double previous=patch?patch->radius:0.;
    if(patch){
        range=radius-(rest-center).length();
        for(auto& other:cuts)if(&other!=patch)
            range=std::min(range,(center-other.center).length()-other.radius);
    }
    if(range<=previous)return 0.;
    const double free=std::numbers::pi*(range*range-previous*previous);
    const double area=std::min({free,(work-elastic)/(stock*strength),
        std::max(0.,surface-p.opened_m2),.12*p.mass/stock});
    if(area<=1.e-6)return 0.;
    const double r=std::sqrt(previous*previous+area/std::numbers::pi);
    if(patch)patch->radius=r;
    else cuts.push_back({rest,r});
    const double kg=area*stock;
    const double spent=kg*strength;
    const double width=.5*std::sqrt(area);
    const auto axis=MaterialGrid::axis({1./h.x,1./h.y,1./h.z});
    auto half=MaterialGrid::oriented(axis,.5*stock/mat.density,width,width);
    // Reserve part of the local work for motion relative to the sheet.
    // The same impulse is returned to the carrier at the same lever arm.
    const double relative=std::min({.08*spent,work-spent,.5*impulse.squared()/kg});
    const Vec eject=impulse.normalized()*std::sqrt(std::max(0.,2.*kg*relative));
    skin_loss_.push_back({id,point,half,kg,spent,eject});
    p.opened_m2+=area;
    if(id==Keel || id==Tail)for(int k=0;k<spec_.engine_count;++k)
        if(parts_[engine_part(k)].contained)topology_dirty_=true;
    removed_[id]+=kg;
    remass(id,p.mass-kg);
    return spent+std::max(0.,relative);
}

// Distribute dissipated energy locally. A cell reaching its local work
// limit becomes a void. Flood from intact fasteners instead of severing the
// named section at its nominal parent joint.
double Structure::crush_solid(int id,Vec hit,double radius,double work,Vec impulse,double* motion_work,
                              int bearing_cell){
    auto& p=parts_[id];
    if(!p.active||p.detached||work<=0.||id>=Pylon0)return 0.;
    auto& grid=volumes_[id];
    constexpr int count=MaterialGrid::size;
    const double material_mass=p.mass+removed_[id];
    if(grid.lost==count)return 0.;
    const double kg=p.mass/(count-grid.lost);
    const auto alloy=section_material(spec_,id);
    const double stock=std::min({p.half.x,p.half.y,p.half.z})/std::max({p.half.x,p.half.y,p.half.z});
    const double joules=std::max(1.,kg*alloy.specific_work()*compressive_fraction(id)*std::clamp(.12+.52*std::sqrt(stock),.16,.61)
                                     *std::max(.065,1.-.78*p.fatigue-.68*p.fire));
    std::array<double,count> weights{};
    const auto center=[&](int i){return MaterialGrid::point(p,i/16+.5,i/4%4+.5,i%4+.5);};
    const Vec cell_half=MaterialGrid::point(p,6.5,2.5,2.5)-p.center;
    const double r2=std::max(.0025,radius*radius);
    double total=0.,spent=0.;
    for(int i=0;i<count;i++){
        if(grid.strain[i]>=1.f)continue;
        const auto d=hit-material_point(id,center(i));
        const Vec gap{std::max(0.,std::abs(d.x)-cell_half.x),std::max(0.,std::abs(d.y)-cell_half.y),
                      std::max(0.,std::abs(d.z)-cell_half.z)};
        if(gap.squared()>6.25*r2)continue;
        weights[i]=std::exp(-2.18*gap.squared()/r2);
        total+=weights[i];
    }
    // A corner of a curved face can lie over an adjacent hole. In
    // that case the backing cell that admitted this very face to the
    // contact mesh must pay for its reaction, or an unsupported corner
    // would keep taking sliding work without ever wearing away.
    if(total<.000001){
        if(bearing_cell<0 || bearing_cell>=count || grid.strain[bearing_cell]>=1.f)return 0.;
        weights.fill(0.);
        weights[bearing_cell]=total=1.;
    }
    bool rupture=false;
    std::array<bool,count> torn{};
    constexpr int width=MaterialGrid::across*MaterialGrid::across;
    const auto cell_work=[&](int i){return joules*(i/width%3==0?1.16:1.);};
    // Reallocate the unspent part of the contact among adjacent surviving
    // cells. A saturated skin pixel cannot swallow the work of a deep hit.
    double remaining=work;
    for(int pass=0;pass<count && remaining>.001 && total>1.e-8;++pass){
        const double share=remaining/total;
        bool saturated=false;
        for(int i=0;i<count;++i){
            if(weights[i]<=0.)continue;
            const double required=cell_work(i);
            const double before=grid.strain[i];
            const double power=std::min(share*weights[i],required*(1.-before));
            grid.strain[i]=float(saturate(before+power/required));
            spent+=power;
            grid.changed=true;
            if(grid.strain[i]>=1.f){
                total-=weights[i];weights[i]=0.;
                torn[i]=rupture=saturated=true;
            }
        }
        remaining=work-spent;
        if(!saturated)break;
    }
    auto update_stock=[&]{
        double yielded=0.;
        for(auto x:grid.strain)if(x<1.f)yielded+=x;
        p.plastic_loss=yielded*kg/std::max(.001,material_mass);
    };
    if(!rupture){update_stock();return spent;}
    // Only the closed fuselage has transverse frames. Fins, gear and
    // nacelles are carried by their own spars and fittings. The transverse
    // impulse must pass through the remaining ligaments of a pierced
    // bulkhead. Its additional local kinetic demand relative to an intact
    // section is J²/2 (1/m_live - 1/m_full).
    // Only newly cut sections are eligible. A single pulse acts through
    // the weakest one, then passes the unused budget to the beam lattice.
    if((id==Nose || id==Keel || id==Tail) && motion_work && *motion_work>0. && kg>0.){
        const Vec axis=MaterialGrid::oriented(MaterialGrid::axis(p.half),1.,0.,0.);
        const double transverse=impulse.cross(axis).squared();
        int weakest=-1;
        double ratio=0.,capacity=0.;
        for(int section=1;section<MaterialGrid::length-1;++section){
            const int first=width*section;
            bool changed=false;
            int live=0;
            double limit=0.;
            for(int i=first;i<first+width;++i){
                changed|=torn[i];
                if(grid.strain[i]<1.f)++live;
                limit+=cell_work(i)*(1.-grid.strain[i]);
            }
            if(!changed || !live || limit<=0.)continue;
            const double local=.5*transverse*(1./live-1./width)/kg;
            const double demand=std::min(local,*motion_work)/limit;
            if(demand>ratio){ratio=demand;weakest=first;capacity=limit;}
        }
        if(weakest>=0){
            const double share=saturate(ratio);
            const double paid=std::min(*motion_work,capacity*share);
            *motion_work-=paid;
            p.frame_shear_j+=paid;
            for(int i=weakest;i<weakest+width;++i)if(grid.strain[i]<1.f){
                grid.strain[i]=float(std::lerp(double(grid.strain[i]),1.,share));
                torn[i]=grid.strain[i]>=1.f;
            }
        }
    }
    // Fasteners can retain multiple pieces of an accessory. The two
    // reference rings inside the central barrel, however, are constraints
    // on a *single* rigid body. They cannot bridge an empty cross-section.
    std::array<bool,count> intact{},supported{};
    for(int i=0;i<count;i++)intact[i]=grid.strain[i]<1.f;
    const auto labels=components<4,4,12>(intact);
    const auto attach=[&](Vec q){
        const int group=labels[MaterialGrid::at(p,q)];
        if(group>=0)supported[group]=true;
    };
    if(id==Keel){
        for(int i=0;i<cell_nodes;i++)if(!nodes_[begin_[id]+i].inv_mass)
            attach(nodes_[begin_[id]+i].base);
    }else{
        for(const auto& c:links_)if(c.part==id && c.joint && !c.broken)
            attach(nodes_[c.a].base);
    }
    std::array<int,count> members{},first_loss{};
    for(int label:labels)if(label>=0)++members[label];
    if(id==Keel){
        // All remaining cells carry equal mass. Keep the largest anchored
        // piece and release the others with their original local momentum.
        int carrier=-1;
        for(int i=0;i<count;++i)if(supported[i] && (carrier<0 || members[i]>members[carrier]))
            carrier=i;
        supported.fill(false);
        if(carrier>=0)supported[carrier]=true;
    }
    const auto first=skin_loss_.size();
    int lost=0;
    unsigned crushed=0;
    for(int i=0;i<count;++i){
        const int group=labels[i];
        if(!torn[i] && (group<0 || supported[group]))continue;
        auto& loss=skin_loss_.emplace_back(SkinLoss{id,material_point(id,center(i)),cell_half,kg,0.});
        if(group>=0 && members[group]>1){
            if(group==i)first_loss[group]=int(skin_loss_.size())-1;
            loss.island=first_loss[group];
            loss.tile=i;
            loss.capacity=cell_work(i)*(1.-grid.strain[i]);
        }else ++crushed;
        grid.strain[i]=1.f;
        ++lost;
    }
    update_stock();
    if(!lost)return spent;
    grid.lost+=lost;
    topology_dirty_=true;
    if(crushed)for(auto i=first;i<skin_loss_.size();++i)
        if(skin_loss_[i].island<0)skin_loss_[i].work=spent/crushed;
    const double mass=grid.lost==count?p.mass:std::min(p.mass,kg*lost);
    removed_[id]+=mass;
    remass(id,std::max(0.,p.mass-mass));
    for(auto& c:links_)if(!c.broken){
        if(nodes_[c.a].part!=id && nodes_[c.b].part!=id)continue;
        // Check the complete path through this member. A long joint
        // diagonal used to bridge a missing fuselage bay if both end
        // nodes survived. Ignore portions outside this member's box.
        const Vec a=nodes_[c.a].base,b=nodes_[c.b].base;
        const Vec d=b-a;
        const int steps=std::clamp(int(std::ceil(std::max({std::abs(d.x)/cell_half.x,
            std::abs(d.y)/cell_half.y,std::abs(d.z)/cell_half.z}))),1,128);
        for(int j=0;j<=steps;++j){
            const Vec point=a+d*(double(j)/steps);
            if(c.joint && p.distance(point)>1.e-6)continue;
            if(grid.strain[MaterialGrid::at(p,point)]>=1.f){fracture(c);break;}
        }
    }
    return spent;
}
// Carry excess plastic work into the material behind the impression.
// Travel is set by the crush plateau speed sqrt(stress / density), not
// the speed of the elastic wave. Stored joules can be spent only once.
void Structure::transfer_work(int id,Vec point,Vec axis,double energy){
    if(propagating_ || energy<1. || axis.squared()<1.e-15 || id>=Pylon0)return;
    axis=axis.normalized();
    const auto& part=parts_[id];
    const double radius=std::max(.06,std::min({part.half.x,part.half.y,part.half.z}));
    const double cost=section_material(spec_,id).specific_work()*(part.mass+removed_[id])/MaterialGrid::size;
    if(energy<.08*cost)return; // remainder into local heat
    for(auto& wave:fronts_)if(wave.target==id && wave.axis.dot(axis)>.85 &&
                (wave.point-point).squared()<radius*radius*.25){
        const double share=energy/(energy+wave.energy);
        wave.point+=(point-wave.point)*share;
        wave.axis=(wave.axis*(1.-share)+axis*share).normalized();
        wave.energy+=energy;
        return;
    }
    fronts_.push_back({id,id,point,axis,energy,0.});
}

void Structure::progress_crush(){
    if(fronts_.empty())return;
    propagating_=true;
    for(auto& wave:fronts_){
        if(parts_[wave.target].detached){wave.energy=0.;continue;}
        const auto mat=section_material(spec_,wave.target);
        double travel=fixed_dt*std::sqrt(mat.yield/mat.density);
        while(travel>1.e-6 && wave.energy>1.){
            const auto& p=parts_[wave.target];
            const double radius=std::clamp(.48*std::min({p.half.x,p.half.y,p.half.z}),.09,.41);
            const double step=std::min(travel,radius);
            const Vec next=wave.point+wave.axis*step;
            if(p.distance(next)>radius){
                // Continue only into a neighbouring frame in the path.
                int neighbour=-1;
                double nearest=radius;
                for(int j=0;j<part_count;++j){
                    const auto& q=parts_[j];
                    if(j==wave.source || j==wave.target || q.detached || !q.active)continue;
                    if(q.parent!=wave.target && p.parent!=j)continue;
                    const double d=q.distance(next);
                    if(d<nearest){nearest=d;neighbour=j;}
                }
                if(neighbour<0){wave.energy=0.;break;}
                wave.source=wave.target;wave.target=neighbour;
            }
            wave.point=next;wave.distance+=step;travel-=step;
            // The work left in compressed material spreads over the local
            // cross section. Attenuation models heat and inelastic losses.
            wave.energy*=std::exp(-step/std::max(.01,2.*p.half.length()));
            if(wave.target>=RootL && wave.target<=WingR){
                crush(wave.target,next,{},radius,wave.energy);
                wave.energy=0.;
            }else{
                wave.energy-=crush_solid(wave.target,next,radius,wave.energy);
            }
            if(wave.distance>spec_.length_m+spec_.span_m)wave.energy=0.;
        }
    }
    propagating_=false;
    std::erase_if(fronts_,[](const Front& w){return w.energy<=1.;});
    connectivity();
}
} // namespace aircombat
