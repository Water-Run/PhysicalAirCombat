// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>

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

// Distribute dissipated energy locally. A cell reaching its local work
// limit becomes a void. Flood from intact fasteners instead of severing the
// named section at its nominal parent joint.
double Structure::crush_solid(int id,Vec hit,double radius,double work){
    auto& p=parts_[id];
    if(!p.active||p.detached||work<=0.||id>=Pylon0)return 0.;
    auto& grid=volumes_[id];
    constexpr int count=MaterialGrid::size;
    const double material_mass=p.mass+removed_[id];
    const double kg=material_mass*.64/count;
    const auto alloy=section_material(spec_,id);
    const double stock=std::min({p.half.x,p.half.y,p.half.z})/std::max({p.half.x,p.half.y,p.half.z});
    const double joules=std::max(1.,kg*alloy.specific_work()*std::clamp(.21+.96*std::sqrt(stock),.26,.86)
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
    if(total<.000001)return 0.;
    bool rupture=false;
    std::array<bool,count> torn{};
    for(int i=0;i<count;i++){
        if(weights[i]<=0.)continue;
        const double power=.63*work*weights[i]/total;
        const double required=joules*(i/16%3==0?1.16:1.);
        if(power<.001*required)continue;
        const double before=grid.strain[i];
        grid.strain[i]=float(saturate(before+power/required));
        spent+=required*(grid.strain[i]-before);
        grid.changed=true;
        if(grid.strain[i]>=1.f)torn[i]=rupture=true;
    }
    if(!rupture)return spent;
    std::array<bool,count> seen{};
    std::array<int,count> queue{};
    int tail=0;
    const auto seed=[&](int i){
        if(!seen[i]&&grid.strain[i]<1.f){seen[i]=true;queue[tail++]=i;}
    };
    if(id==Keel){
        for(int i=0;i<cell_nodes;i++)if(!nodes_[begin_[id]+i].inv_mass)
            seed(MaterialGrid::at(p,nodes_[begin_[id]+i].base));
    }else{
        for(const auto& c:links_)if(c.part==id && c.joint && !c.broken)
            seed(MaterialGrid::at(p,nodes_[c.a].base));
    }
    for(int head=0;head<tail;head++){
        const int k=queue[head];
        if(k>=16)seed(k-16);
        if(k+16<count)seed(k+16);
        if((k&12)>0)seed(k-4);
        if((k&12)<12)seed(k+4);
        if(k%4>0)seed(k-1);
        if(k%4<3)seed(k+1);
    }
    int lost=0; Vec mean{},square{};
    for(int i=0;i<count;++i){
        if(!torn[i] && (seen[i]||grid.strain[i]>=1.f))continue;
        grid.strain[i]=1.f;
        const auto q=material_point(id,center(i));
        mean+=q;square+=Vec{q.x*q.x,q.y*q.y,q.z*q.z};++lost;
    }
    if(!lost)return spent;
    grid.lost+=lost;
    mean=mean/lost;
    const auto width=[&](double h,double q,double s){return std::sqrt(h*h+3.*std::max(0.,s/lost-q*q));};
    const Vec extent{width(cell_half.x,mean.x,square.x),width(cell_half.y,mean.y,square.y),
                      width(cell_half.z,mean.z,square.z)};
    const double mass=std::min(.97*p.mass,kg*lost);
    removed_[id]+=mass;remass(id,p.mass-mass);
    skin_loss_.push_back({id,mean,extent,mass,std::min(work,spent)});
    for(auto& c:links_)if(!c.broken){
        if(nodes_[c.a].part!=id && nodes_[c.b].part!=id)continue;
        if(c.joint){
            auto index=nodes_[c.a].part==id?c.a:c.b;
            if(grid.strain[MaterialGrid::at(p,nodes_[index].base)]>=1.f)fracture(c);
        }else{
            for(int j=0;j<=12;j++){
                const Vec a=nodes_[c.a].base,b=nodes_[c.b].base;
                if(grid.strain[MaterialGrid::at(p,a+(b-a)*(j/12.))]>=1.f){fracture(c);break;}
            }
        }
    }
    return spent;
}
} // namespace aircombat
