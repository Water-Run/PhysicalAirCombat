// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/shell.hpp>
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
        const double residual=det-1.-t.lag;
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
// Counterpart of Link::held and Link::lag for the volume of an element.
void Structure::keep_volume(double inv_h2){
    for(auto& t:solids_){
        const auto* k=t.indices;
        t.held+=t.lambda*inv_h2;
        t.lag=six_volume(nodes_[k[0]].pos,nodes_[k[1]].pos,nodes_[k[2]].pos,nodes_[k[3]].pos)/t.rest-1.;
    }
}
void Structure::push_volume(double keep,double h){
    for(auto& t:solids_){
        t.held*=keep;t.lag*=keep;
        if(t.held==0. || parts_[t.part].detached)continue;
        const auto* k=t.indices;
        auto& a=nodes_[k[0]];auto& b=nodes_[k[1]];auto& c=nodes_[k[2]];auto& d=nodes_[k[3]];
        if(!a.connected || !b.connected || !c.connected || !d.connected){t.held=0.;continue;}
        const Vec u=b.pos-a.pos,v=c.pos-a.pos,w=d.pos-a.pos;
        const double push=t.held*h/t.rest;
        const Vec g1=v.cross(w)*push,g2=w.cross(u)*push,g3=u.cross(v)*push;
        a.velocity-=(g1+g2+g3)*a.inv_mass;b.velocity+=g1*b.inv_mass;
        c.velocity+=g2*c.inv_mass;d.velocity+=g3*d.inv_mass;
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
void Structure::count_cycle(Link& c,const Link::Stress& now){
    // Turning-point half cycles. The mean tension correction is applied
    // only at reversal, independent of the number of solver substeps.
    // The range is the distance between two load states. Assigning a sign
    // to a combined stress turns a tie in steady shear into a fully
    // reversed cycle each time its small axial force changes direction.
    const double away=now.range(c.reversal);
    if(away>=c.excursion){c.excursion=away;c.extreme=now;return;}
    if(c.excursion-away<.003)return;
    {
        const double range=c.excursion;
        const double mean=.5*(c.reversal.normal+c.extreme.normal);
        const double amplitude=.5*range/std::max(.35,1.-std::max(0.,mean)*.53);
        const auto mat=section_material(spec_,c.part);
        const double effective=std::clamp(amplitude*std::sqrt(72.e9/mat.young),0.,2.);
        if(effective>.082){
            double damage=.5*std::pow(effective,5.)/(c.joint?541.:1900.);
            // Root fittings can spend most of their ductility on a few
            // reversals. The monotonic return map keeps only the largest
            // set, so account for the reversed plastic strain range here.
            // Cyclic yield and strain-life exponent are simulator fits.
            // Require actual yielding and opposite cap loads. Holding the
            // peak or unloading to zero does not consume a second cycle.
            if(c.joint && (c.part==RootL || c.part==RootR) && c.cap_strain>0.
                    && c.reversal.normal*c.extreme.normal<0.){
                const double cyclic_yield=.86;
                const double range_plastic=mat.ductility*std::max(0.,range-2.*cyclic_yield)/.15;
                const double amplitude_plastic=std::min(c.cap_strain,.5*range_plastic);
                damage+=std::pow(amplitude_plastic/std::max(1.e-9,mat.ductility),1.82);
            }
            c.cycles+=damage;
            c.fatigue=std::min(1.,c.fatigue+damage);
        }
    }
    c.reversal=c.extreme;
    c.extreme=now;
    c.excursion=now.range(c.reversal);
}
double Structure::cycle_damage(int id)const{
    double maximum=0.;
    // Every tie of a part lies in the range opened by module().
    for(const auto& r:ranges_)if(r.part==id)
        for(unsigned k=r.first;k<r.end;++k)maximum=std::max(maximum,links_[k].cycles);
    return maximum;
}

// A thin sheet can tear while the adjacent bulkhead is still carrying
// load. Fit the areal mass from the stock on the carrier. The shell
// allowance is part of its original mass, never a second payload.
double Structure::shear_skin(int id,Vec point,Vec impulse,double radius,double work,bool lasting){
    if(pylon(id) || gear_part_id(id) || work<=0.)return 0.;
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
    if(stock<=0.)return 0.;
    Vec rest=point;
    for(int pass=0;pass<2;++pass)rest+=point-material_point(id,rest);
    double owed=elastic;
    if(lasting){
        auto held=std::ranges::find_if(strained_,[&](const Strained& s){return s.part==id && (s.at-rest).squared()<radius*radius;});
        if(held==strained_.end())held=strained_.insert(held,{id,rest});
        held->pressed=true;
        owed=std::max(0.,elastic-held->joules);
        held->joules+=std::min(work,owed);
    }
    if(work<=owed)return 0.;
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
    const double area=std::min({free,(work-owed)/(stock*strength),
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

double Structure::flatten(int id,int cell,Vec& point)const{
    if(id>Tail || !pressed_[id])return 0.;
    const auto& flat=flats_[id][cell];
    const Vec n{flat.normal[0],flat.normal[1],flat.normal[2]};
    const double travel=flat.offset-n.dot(point);
    if(travel<=0. || n.squared()<.5)return 0.;
    point+=n*travel;
    return travel;
}

void Structure::press(int id,int cell,Vec normal,double offset){
    if(id>Tail)return;
    pressed_[id]=true;
    flats_[id][cell]=Flat{{float(normal.x),float(normal.y),float(normal.z)},float(offset)};
    constexpr int slice=MaterialGrid::across*MaterialGrid::across;
    const int row=cell/slice;
    press_slice(id,row,normal,offset,cell);
    // Three parts make one barrel. Where two of them meet both are flat, or
    // the loss of one would uncover a round belly below the ground.
    constexpr std::array<int,3> order{Nose,Keel,Tail};
    for(int k=0;k<3;++k)if(order[k]==id){
        if(row==0 && k>0)press_slice(order[k-1],MaterialGrid::length-1,normal,offset);
        if(row==MaterialGrid::length-1 && k<2)press_slice(order[k+1],0,normal,offset);
    }
}

// The surface is one plane. All stock of this slice of the barrel that it
// has passed is flat too, the layers behind the face among it.
void Structure::press_slice(int id,int row,Vec normal,double offset,int cell){
    constexpr int slice=MaterialGrid::across*MaterialGrid::across;
    const auto& part=parts_[id];
    if(!part.active || part.detached)return;
    const Flat flat{{float(normal.x),float(normal.y),float(normal.z)},float(offset)};
    pressed_[id]=true;
    const auto center=[&](int k){return MaterialGrid::point(part,k/slice+.5,k/4%4+.5,k%4+.5);};
    const int first=row*slice;
    const Vec half=(center(first+slice-1)-center(first))*(.5/(MaterialGrid::across-1));
    for(int k=first;k<first+slice;++k){
        if(k==cell)continue;
        const Vec at=center(k);
        // Half a cell along the barrel does not matter to the height.
        const double reach=std::abs(normal.x*half.x)+std::abs(normal.y*half.y)+std::abs(normal.z*half.z);
        if(offset-normal.dot(at)+reach<=0.)continue;
        auto& other=flats_[id][k];
        const Vec n{other.normal[0],other.normal[1],other.normal[2]};
        if(n.dot(normal)>.5 && other.offset>=flat.offset)continue;
        other=flat;
    }
}

// Distribute dissipated energy locally. A cell reaching its local work
// limit becomes a void. Flood from intact fasteners instead of severing the
// named section at its nominal parent joint.
double Structure::crush_solid(int id,Vec hit,double radius,double work,Vec impulse,double* motion_work,
                              int bearing_cell){
    auto& p=parts_[id];
    if(!p.active||p.detached||work<=0.||pylon(id))return 0.;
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
    if(!rupture){
        double yielded=0.;
        for(auto x:grid.strain)if(x<1.f)yielded+=x;
        p.plastic_loss=yielded*kg/std::max(.001,material_mass);
        return spent;
    }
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
    shed_solid(id,torn,spent,kg,joules);
    return spent;
}

namespace {
using StockMask=std::array<bool,MaterialGrid::size>;

// Bracket each small loft patch in grid coordinates. Sampling only
// the vertices misses thin stock crossing a cell between two samples.
struct PatchCells {
    int x0=MaterialGrid::length,x1=-1,y0=MaterialGrid::across,y1=-1,z0=MaterialGrid::across,z1=-1;
    void grow(int cell){
        x0=std::min(x0,cell/16);x1=std::max(x1,cell/16);
        y0=std::min(y0,cell/4%4);y1=std::max(y1,cell/4%4);
        z0=std::min(z0,cell%4);z1=std::max(z1,cell%4);
    }
    void mark(const MaterialGrid& grid,StockMask& filled)const{
        for(int x=x0;x<=x1;++x)for(int y=y0;y<=y1;++y)for(int z=z0;z<=z1;++z){
            const int cell=MaterialGrid::index(x,y,z);
            if(grid.strain[cell]<1.f)filled[cell]=true;
        }
    }
};

// Tapered and swept plates do not fill the rectangular damage grid.
// An empty corner of that box cannot connect a separated trailing edge
// to its bearings. Test solid stock through the depth of the loft. A
// perforation of just the facing does not remove the bridge underneath.
StockMask loose_plate(const Structure& s,int id){
    StockMask result{};
    const auto& part=s.part(id);
    const auto shell=ShellProfile::lookup(s.spec(),id);
    if(!shell || shell.rows.size()<2 || shell.axis==ShellProfile::Body)return result;
    const auto& parent=s.part(part.parent);
    if(parent.detached)return result;
    const auto& grid=s.volume(id);
    const auto& seat=s.volume(part.parent);
    StockMask filled{},fastened{},surface{};
    const int longitudinal=MaterialGrid::axis(part.half);
    const int chord=longitudinal==2?MaterialGrid::length:MaterialGrid::across;
    const bool upright=shell.axis==ShellProfile::Upright;
    const double dy=(upright?part.half.y:part.half.x)/
        (longitudinal==(upright?1:0)?MaterialGrid::length:MaterialGrid::across);
    const double dz=part.half.z/chord;
    // Resolve both halves of a cell. Use the profile rings of the
    // collision loft to locate both the exposed faces and the root.
    for(size_t i=1;i<shell.rows.size();++i){
        const auto& a=shell.rows[i-1];const auto& b=shell.rows[i];
        const double steps=std::max({(b.station-a.station)/dy,std::abs(b.high-a.high)/dz,
            std::abs(b.low-a.low)/dz});
        const int cuts=std::max(1,int(std::ceil(steps)));
        std::array<Vec,2> prev_a{},prev_b{};
        for(int j=0;j<=2*chord;++j){
            const double u=double(j)/chord-1.;
            const Vec a0=shell.point(a,u,0.),b0=shell.point(b,u,0.);
            const Vec da=shell.point(a,u,1.)-a0,db=shell.point(b,u,1.)-b0;
            if(j)for(int k=0;k<cuts;++k){
                PatchCells patch;
                for(int l=k;l<=k+1;++l){
                    const double t=double(l)/cuts;
                    for(int face=0;face<2;++face){
                        const auto mid=a0+(b0-a0)*t;
                        const auto half=da+(db-da)*t;
                        const auto here=MaterialGrid::at(part,mid+(face?half:-half));
                        const auto prev=MaterialGrid::at(part,prev_a[face]+(prev_b[face]-prev_a[face])*t);
                        patch.grow(here);patch.grow(prev);
                        surface[here]=surface[prev]=true;
                    }
                }
                patch.mark(grid,filled);
            }
            prev_a={a0-da,a0+da};
            prev_b={b0-db,b0+db};
            if(i==1)for(int v=-MaterialGrid::across;v<=MaterialGrid::across;++v){
                const auto point=a0+da*(double(v)/MaterialGrid::across);
                const int cell=MaterialGrid::at(part,point);
                if(grid.strain[cell]>=1.f)continue;
                filled[cell]=true;
                if(seat.strain[MaterialGrid::at(parent,point)]<1.f)fastened[cell]=true;
            }
        }
    }
    const auto group=components<4,4,12>(filled);
    StockMask anchored{},exposed{};
    bool connected=false;
    for(int i=0;i<MaterialGrid::size;++i)if(group[i]>=0){
        if(fastened[i])anchored[group[i]]=connected=true;
        if(surface[i])exposed[group[i]]=true;
    }
    // Loss of the entire attachment is handled by the ordinary fastener
    // solver, retaining the plate as one assembly if its ties let go.
    if(connected)for(int i=0;i<MaterialGrid::size;++i)
        result[i]=group[i]>=0 && exposed[group[i]] && !anchored[group[i]];
    return result;
}
}

void Structure::shed_solid(int id,const std::array<bool,MaterialGrid::size>& torn,
                           double spent,double kg,double joules,Vec axis,double cut){
    auto& p=parts_[id];
    auto& grid=volumes_[id];
    const double material_mass=p.mass+removed_[id];
    constexpr int count=MaterialGrid::size;
    const auto center=[&](int i){return MaterialGrid::point(p,i/16+.5,i/4%4+.5,i%4+.5);};
    const auto cell_half=MaterialGrid::point(p,6.5,2.5,2.5)-p.center;
    // Fasteners can retain multiple pieces of an accessory. The two
    // reference rings inside the central barrel, however, are constraints
    // on a *single* rigid body. They cannot bridge an empty cross-section.
    std::array<bool,count> intact{},supported{};
    for(int i=0;i<count;i++)intact[i]=grid.strain[i]<1.f;
    // An overload separates two adjacent faces. Neither half has
    // to lose a complete row of cells or spend the impact work again.
    const bool split=axis.squared()>0.;
    std::array<bool,count> distal{};
    if(split){
        for(int i=0;i<count;++i)if(intact[i] && center(i).dot(axis)>cut){
            distal[i]=true;
            intact[i]=false;
        }
        for(auto& c:links_)if(!c.broken && c.part==id){
            const auto a=nodes_[c.a].base,b=nodes_[c.b].base;
            if((a.dot(axis)>cut)!=(b.dot(axis)>cut))fracture(c);
        }
    }
    const bool plate=!split && id>=StabL && id<=FinR;
    if(plate){
        distal=loose_plate(*this,id);
        for(int i=0;i<count;++i)if(distal[i])intact[i]=false;
    }
    auto labels=components<4,4,12>(intact);
    if(split || plate){
        const auto other=components<4,4,12>(distal);
        for(int i=0;i<count;++i)if(distal[i])labels[i]=other[i];
    }
    const auto attach=[&](Vec q){
        const int tile=MaterialGrid::at(p,q);
        if(plate && distal[tile])return;
        const int group=labels[tile];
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
    std::array<int,count> backing{};
    backing.fill(-1);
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
        if(group>=0 && (members[group]>1 || (plate && distal[i]))){
            if(group==i)first_loss[group]=int(skin_loss_.size())-1;
            backing[i]=int(skin_loss_.size())-1;
            loss.island=first_loss[group];
            loss.tile=i;
            loss.capacity=joules*(i/16%3==0?1.16:1.)*(1.-grid.strain[i]);
        }else ++crushed;
        grid.strain[i]=1.f;
        ++lost;
    }
    double yielded=0.;
    for(auto x:grid.strain)if(x<1.f)yielded+=x;
    p.plastic_loss=yielded*kg/std::max(.001,material_mass);
    if(!lost)return;
    grid.changed=true;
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
        // A child can leave with this island. Only preserve a tie if
        // the material under its fitting and along its path is one
        // connected body. A crushed cell cannot transfer a fitting.
        const auto anchor=MaterialGrid::at(p,a);
        int stock=c.joint && nodes_[c.b].part==id?backing[anchor]:-1;
        bool severed=false;
        for(int j=0;j<=steps;++j){
            const Vec point=a+d*(double(j)/steps);
            if(c.joint && p.distance(point)>1.e-6)continue;
            const int tile=MaterialGrid::at(p,point);
            if(labels[tile]!=labels[anchor])stock=-1;
            severed|=grid.strain[tile]>=1.f;
            if(severed && stock<0)break;
        }
        if(severed){
            fracture(c);
            c.backing=stock;
        }
    }
    // A long diagonal can touch the last intact frame of a severed
    // barrel while the actual attachment lies outside the box.  Check
    // both sides of the fitting against the surviving material. Clamp
    // to the nearest carrier cell just as for an external truss node.
    for(int child=StabL;child<part_count;++child){
        if(child>FinR && !gear_part_id(child))continue;
        const auto& part=parts_[child];
        if(!part.active || part.detached)continue;
        // Several older trusses resolve the nose leg reaction directly at
        // the keel. The intervening forward wheel bay must still exist at
        // the pivot, even when a few aft frames keep Nose itself attached.
        int carrier=part.parent;
        if(child==NoseGear && part.parent==Keel && id==Nose){
            const auto* leg=gear_leg(spec_.id,0);
            const Vec pivot=leg?leg->pivot:part.center;
            if(pivot.z<=p.center.z+p.half.z)carrier=Nose;
        }
        if(carrier!=id && child!=id)continue;
        const auto& support=parts_[carrier];
        const auto holds=[&](Vec at){
            return volumes_[carrier].strain[MaterialGrid::at(support,at)]<1.f &&
                   volumes_[child].strain[MaterialGrid::at(part,at)]<1.f;
        };
        bool seated=false;
        if(gear_part_id(child)){
            const auto leg=gear_leg(spec_.id,gear_index(child));
            if(!leg || (part.parent>=RootL && part.parent<=WingR))continue;
            for(double u:{-1.,0.,1.})
                seated|=holds(leg->pivot+Vec{.5*u*leg->width,0.,0.});
        }else{
            const auto shell=ShellProfile::lookup(spec_,child);
            if(!shell)continue;
            const auto& foot=shell.rows.front();
            // Sample the root's finite chord and thickness, not the
            // centre of the box which can be several metres aft of it.
            for(int i=0;i<=12;++i)for(double v:{-.8,0.,.8})
                seated|=holds(shell.point(foot,(i-6)*.125,v));
        }
        if(!seated){
            for(auto& c:links_)if(c.joint && c.part==child)fracture(c);
        }else if(id==carrier && child>=StabL && child<=FinR && volumes_[child].lost>0 &&
                volumes_[child].lost<count && part.mass>0.){
            // A root may have lost its backing to a fracture of its
            // carrier after the last local impact on the plate.
            const auto loose=loose_plate(*this,child);
            if(std::any_of(loose.begin(),loose.end(),[](bool b){return b;})){
                const double weight=part.mass/(count-volumes_[child].lost);
                shed_solid(child,{},0.,weight,weight*section_material(spec_,child).specific_work()*
                    compressive_fraction(child));
            }
        }
    }
    if(id==Tail || id==Keel){
        for(int m=0;m<spec_.engine_count;++m){
            const int child=engine_part(m);
            const auto& unit=parts_[child];
            if(!unit.internal_engine || unit.detached || unit.parent!=id)continue;
            bool anchored=false;
            for(double z:{-.75,-.25,.25,.75})for(double x:{-.6,.6})for(double y:{-.6,.6}){
                const Vec lug=unit.center+Vec{x*unit.half.x,y*unit.half.y,z*unit.half.z};
                anchored|=grid.strain[MaterialGrid::at(p,lug)]<1.f;
            }
            if(!anchored)for(auto& c:links_)if(c.joint && c.part==child)fracture(c);
        }
    }
    check_saddle(id);
}

// On a split rear fuselage the bearing can be outboard of the narrow
// centre barrel. The nacelle grid also represents the surrounding saddle.
// A long tie to the centreline cannot bypass a missing transverse web.
// Test only the station occupied by each bearing; a hole at the intake
// must not release a tail, nor a cut on one side release the opposite leg.
void Structure::check_saddle(int id){
    const auto& pod=parts_[id];
    if(id!=MotorL && id!=MotorR && (id<ExtraMotor || id>=Pylon0))return;
    if(MaterialGrid::axis(pod.half)!=2)return;
    const auto profile=ShellProfile::lookup(spec_,id);
    if(!profile)return;
    const auto& grid=volumes_[id];
    if(!pod.internal_engine){
        if(pod.parent<RootL || pod.parent>WingR)return;
        // Upper fan-case and core fittings carry a suspended nacelle.
        // Approximate their stations by the widest fan ring and the
        // wing leading edge above the core. The nominal truss joints
        // sit at box corners; sample the case under the pylon instead.
        const auto& fan=*std::max_element(profile.rows.begin(),profile.rows.end(),
            [](const auto& a,const auto& b){return a.half<b.half;});
        const auto rib=spec_.plan.at(std::abs(pod.center.x));
        const double forward=profile.origin.z+fan.station;
        const double aft=std::clamp(rib.leading,forward,pod.center.z+pod.half.z);
        bool has_lug=false;
        for(double z:{forward,aft})for(double x:{-.25,.25}){
            const auto seat=Vec{pod.center.x+x*pod.half.x,pod.center.y+pod.half.y,z};
            has_lug|=grid.strain[MaterialGrid::at(pod,seat)]<1.f;
        }
        if(!has_lug)for(auto& c:links_)if(c.part==id && c.joint)fracture(c);
        return;
    }
    if(std::abs(pod.center.x)<=pod.half.x)return;
    const int side=pod.center.x>0.;
    const double sign=side?1.:-1.;
    const double dz=2.*pod.half.z/MaterialGrid::length;
    for(int child:{GearL+side,StabL+side,FinL+side}){
        const auto& part=parts_[child];
        if(!part.active || part.detached || (part.parent!=Keel && part.parent!=Tail))continue;
        const auto& carrier=parts_[part.parent];
        if(sign*pod.center.x-pod.half.x>sign*carrier.center.x+carrier.half.x)continue;
        Vec seat{};
        double width=0.;
        if(child==GearL+side){
            const auto leg=gear_leg(spec_.id,side+1);
            if(!leg)continue;
            seat=leg->pivot;
            width=leg->width;
        }else{
            const auto shell=ShellProfile::lookup(spec_,child);
            if(!shell)continue;
            const auto& foot=shell.rows.front();
            seat=shell.point(foot,0.,0.);
            if(shell.axis==ShellProfile::Horizontal && shell.tail_pin.squared()>0.)
                seat={sign*std::abs(shell.tail_pin.x),shell.tail_pin.y,shell.tail_pin.z};
            width=shell.axis==ShellProfile::Upright?.5*(foot.high-foot.low):foot.half;
        }
        if(sign*(seat.x-carrier.center.x)<=carrier.half.x ||
           sign*seat.x<=sign*pod.center.x || std::abs(seat.z-pod.center.z)>pod.half.z+width ||
           std::abs(seat.y-pod.center.y)>pod.half.y+part.half.x)continue;
        std::array<bool,MaterialGrid::size> pad{};
        for(int i=0;i<MaterialGrid::length;++i){
            const double z=pod.center.z-pod.half.z+(i+.5)*dz;
            if(std::abs(z-seat.z)>.5*dz+width)continue;
            for(int j=0;j<16;++j)pad[i*16+j]=grid.strain[i*16+j]<1.f;
        }
        const auto groups=components<4,4,12>(pad);
        std::array<unsigned,MaterialGrid::size> faces{};
        bool bridge=false;
        for(int i=0;i<MaterialGrid::size;++i)if(groups[i]>=0){
            const int lateral=(i/4)%4;
            auto& contact=faces[groups[i]];
            if(lateral==0)contact|=1u;
            if(lateral==3)contact|=2u;
            if(contact==3u){bridge=true;break;}
        }
        if(!bridge)for(auto& c:links_)
            if(c.joint && c.part==child)fracture(c);
    }
}


// Resolve a cut on a damaged shell from the forces already carried by
// its nodes. A tear first removes facing material. The frames and the two
// spar caps have their own remaining stock until the volume is crushed.
std::vector<Structure::Tear> Structure::load_damaged_sections(){
    std::vector<Tear> tears;
    passes_.fill(1.);
    // From the tips inwards. A section that lets go hands on no more than it
    // could bear, so what hangs from it must be settled before its carrier.
    std::array<std::pair<int,int>,Pylon0> order{};
    int damaged=0;
    for(int id=0;id<Pylon0;++id){
        const auto& p=parts_[id];
        // The three barrels are weighed as one beam in bend_hull().
        if(!p.active || p.detached || p.mass<1.e-5 || id<=WingR
            || gear_part_id(id) || (!volumes_[id].changed && openings_[id].empty()))continue;
        int depth=0;
        for(int parent=p.parent;parent>=0;parent=parts_[parent].parent)++depth;
        order[damaged++]={-depth,id};
    }
    std::sort(order.begin(),order.begin()+damaged);
    std::vector<double> passed,handed;
    for(int turn=0;turn<damaged;++turn){
        const int id=order[turn].second;
        auto& p=parts_[id];
        const auto& grid=volumes_[id];
        const bool stab=id==StabL||id==StabR;
        const bool fin=id==FinL||id==FinR;
        const bool plate=stab || fin;
        // A surface nick can expose metal before the internal web is
        // pierced. Intact barrel frames already use the transient solver.
        if(!plate && !grid.lost)continue;
        const int direction=stab?0:fin?1:2;
        const auto axis=MaterialGrid::oriented(direction,1.,0.,0.);
        const auto u=MaterialGrid::oriented(direction,0.,1.,0.);
        const auto v=MaterialGrid::oriented(direction,0.,0.,1.);
        const int bands=MaterialGrid::axis(p.half)==direction?MaterialGrid::length:MaterialGrid::across;
        const auto shell=ShellProfile::lookup(spec_,id);
        const auto mat=section_material(spec_,id);
        const auto support=plate?spec_.plan.wing_support:spec_.plan.hull_support;
        const double span=2.*axis.dot(p.half);
        const double gross=p.mass+removed_[id];
        const double gauge=support.gauge>0.?support.gauge:
            .32*.076*spec_.dry_mass/(mat.density*spec_.area_m2);
        std::array<bool,part_count> carried{};
        for(int k=0;k<part_count;++k)if(parts_[k].active && !parts_[k].detached){
            for(int parent=k;parent>=0;parent=parts_[parent].parent)
                if(parent==id){carried[k]=true;break;}
        }
        // A shed tip contributes neither a section nor an outboard load.
        // Nodes on the coarse truss may still straddle the tip of the
        // remaining grid. Do not repeatedly cut through that empty space.
        double min_live=axis.dot(p.center)+span,max_live=min_live-2.*span;
        for(int i=0;i<MaterialGrid::size;++i)if(grid.strain[i]<1.f){
            const double position=axis.dot(MaterialGrid::point(p,i/16+.5,i/4%4+.5,i%4+.5));
            min_live=std::min(min_live,position);
            max_live=std::max(max_live,position);
        }
        double worst=0.,failed_cut=0.;
        bool no_path=false,parted=false;
        auto& open=band_open_[id];
        if(open.empty())open.resize(MaterialGrid::length);
        const auto limit=[&](Vec outward,double cut,double share){
            if(handed.empty())handed.assign(nodes_.size(),1.);
            for(std::size_t k=0;k<nodes_.size();++k)
                if(carried[nodes_[k].part] && nodes_[k].base.dot(outward)>cut)handed[k]=std::min(handed[k],share);
        };
        Vec failed_direction{};
        for(int plane=1;plane<bands;++plane){
            const double station=axis.dot(p.center)+span*(double(plane)/bands-.5);
            if(station<=min_live || station>=max_live)continue;
            const bool reverse=stab?p.center.x<0.:id==Nose ||
                (!fin && id!=Tail && station<axis.dot(p.center));
            const auto outward=reverse?-axis:axis;
            const double cut=reverse?-station:station;
            ShellProfile::Section profile{};
            if(shell){
                const double y=stab?std::abs(station):station-axis.dot(shell.origin);
                std::size_t k=1;
                while(k+1<shell.rows.size() && shell.rows[k].station<y)++k;
                const auto& a=shell.rows[k-1];const auto& b=shell.rows[k];
                const double t=saturate((y-a.station)/(b.station-a.station));
                profile={y,std::lerp(a.half,b.half,t),std::lerp(a.low,b.low,t),
                    std::lerp(a.high,b.high,t),std::lerp(a.shift,b.shift,t),
                    std::lerp(a.power,b.power,t),std::lerp(a.incline,b.incline,t)};
            }
            struct Fibre {Vec point;double share;};
            std::array<Fibre,24> section{};
            double width=0.,stock=0.;
            int fixed=0;
            const double hinge=fin && shell?shell.hinge(profile.station):1.;
            Vec neutral{};
            for(int j=0;j<24;++j){
                const double x=(j/2+.5)/12.;
                const double horizontal=plate?2.*x-1.:std::cos(std::numbers::pi*x);
                const double sign=j%2?1.:-1.;
                const auto point=shell?shell.point(profile,horizontal,sign):
                    p.center+axis*(station-p.center.dot(axis))+
                    u*(u.dot(p.half)*horizontal)+v*(v.dot(p.half)*sign);
                // The rudder and elevator react through bearings on the
                // fixed structure. A remaining moving edge cannot act as
                // a longitudinal spar. All-moving tails retain their box.
                if(fin && x>hinge)continue;
                if(stab && shell.elevator_sweep!=0. && std::abs(point.x)>=std::abs(shell.tail_pin.x) &&
                   point.z>shell.tail_pin.z+(std::abs(point.x)-std::abs(shell.tail_pin.x))*shell.elevator_sweep)
                    continue;
                ++fixed;
                const auto delta=axis*(.25*span/bands);
                const auto before=MaterialGrid::at(p,point-delta),after=MaterialGrid::at(p,point+delta);
                const double solid=1.-std::max(grid.strain[before],grid.strain[after]);
                double facing=1.;
                for(const auto& patch:openings_[id]){
                    auto d=point-patch.center;
                    const Vec ray{patch.center.x-p.center.x,patch.center.y-p.center.y,0.};
                    if(id<=Tail && ray.dot(point-p.center)>0.)
                        d-=ray*(ray.dot(d)/std::max(.0001,ray.squared()));
                    if(d.squared()<patch.radius*patch.radius){facing=0.;break;}
                }
                // A tapered shell can map its entire nose onto a few
                // central voxels. The internal caps occupy the stock
                // across the full material section, not the projected
                // area of the glazing or skin. A pocket in the outer
                // row cannot remove all the surrounding tie stock.
                const double a=plate?(stab?sign:horizontal):horizontal;
                const double b=plate?(stab?horizontal:sign):sign*std::sin(std::numbers::pi*x);
                const auto core=p.center+axis*(station-p.center.dot(axis))+
                    u*(u.dot(p.half)*a)+v*(v.dot(p.half)*b);
                const auto lo=MaterialGrid::at(p,core-delta),hi=MaterialGrid::at(p,core+delta);
                const double web=1.-std::max(grid.strain[lo],grid.strain[hi]);
                const double frame=plate?((j/2==3 || j/2==7)?3.:0.):support.framed;
                // A closed box can carry shear through both caps. When
                // the facing at a spar is perforated use only the intact
                // web at the real tapered section, not a remote box corner.
                const double web_stock=plate?std::min(web,std::max(0.,solid+web*(1.-solid)*facing)):web;
                const double weight=solid*facing+web_stock*frame;
                width+=1.+frame;
                stock+=weight;
                neutral+=point*weight;
                section[j]={point,weight};
            }
            if(stock>=width)continue;
            const double perimeter=shell?(plate?2.*(profile.high-profile.low):
                std::numbers::pi*(profile.half+.5*(profile.high-profile.low))):
                4.*(u.dot(p.half)+v.dot(p.half));
            // The share of the chord behind the hinge belongs to the moving
            // surface. It must not thicken the box that is left.
            const double full=std::min(gross/(mat.density*span),gauge*perimeter)*(fin?hinge:fixed/24.);
            const double area=full*(stock/width);
            neutral=stock>0.?neutral/stock:p.center;
            Vec shear{},moment{};
            for(std::size_t k=0;k<nodes_.size();++k){
                const auto& n=nodes_[k];
                if(!carried[n.part] || !n.connected || n.base.dot(outward)<=cut)continue;
                const auto force=passed.empty()?n.force:n.force*passed[k];
                shear+=force;
                moment+=(n.base-neutral).cross(force);
            }
            if(plate && stock<width && p.air_force.squared()>0. && p.reference_area>0.){
                // Nodes isolated by a hole no longer get nodal forces.
                // The exposed outboard skin, however, still experiences
                // the measured pressure until its last ligament gives way.
                // Recover only missing traction, no second body impulse.
                const double fraction=saturate((outward.dot(p.center)+.5*span-cut)/span);
                const auto force=p.applied_load*fraction;
                const auto lever=outward*(.5*fraction*span);
                if(force.squared()>shear.squared())shear=force;
                if(lever.cross(force).squared()>moment.squared())moment=lever.cross(force);
            }
            if(shear.squared()+moment.squared()<1.e-8)continue;
            if(stock<=0.){
                limit(outward,cut,0.);
                no_path=true;
                failed_cut=cut;
                failed_direction=outward;
                break;
            }
            double iu=area*gauge*gauge/12.,iv=iu,ru=0.,rv=0.;
            for(const auto& f:section)if(f.share>0.){
                const double du=std::abs(u.dot(f.point-neutral)),dv=std::abs(v.dot(f.point-neutral));
                const double da=f.share*full/width;
                iu+=dv*dv*da;iv+=du*du*da;
                ru=std::max(ru,du);rv=std::max(rv,dv);
            }
            const double axial=std::abs(shear.dot(axis))/std::max(1.e-8,area);
            const double bending=std::hypot(moment.dot(u)/std::max(1.e-9,iu/std::max(gauge,rv)),
                                            moment.dot(v)/std::max(1.e-9,iv/std::max(gauge,ru)));
            const double transverse=shear.cross(axis).length()/std::max(1.e-8,.5*area);
            const double torsion=std::abs(moment.dot(axis))*std::max(ru,rv)/std::max(1.e-10,iu+iv);
            // Elastic concentration near a through-opening rises as
            // the surviving ligament narrows. Bound at the circular-hole
            // plate estimate. Yield of intact sections remains unchanged.
            const double concentration=plate?1.+2.*std::pow(1.-stock/width,4.):1.;
            const double demand=concentration*std::hypot(axial+bending,std::sqrt(3.)*(transverse+torsion));
            const double yield=mat.yield*(1.-.79*p.fire)*(1.-.68*p.fatigue);
            const double over=demand/(rupture_ratio*std::max(1.,yield));
            if(over>1.)limit(outward,cut,1./over);
            if(over>1. || open[plane].moving()){
                // Both sides turn about the cut and slide along it.
                double mass[2]{},turn[2]{};
                for(const auto& n:nodes_)if(n.connected){
                    const int side=carried[n.part] && n.base.dot(outward)>cut;
                    mass[side]+=n.mass;turn[side]+=n.mass*(n.base-neutral).squared();
                }
                const double give=1./std::max(.01,mass[0])+1./std::max(.01,mass[1]);
                const double swing=1./std::max(.0001,turn[0])+1./std::max(.0001,turn[1]);
                const double pull=shear.length()*give+moment.length()*swing*2.*std::max(ru,rv);
                if(open[plane].stretch(over,pull,mat.ductility*span/bands,fixed_dt) && !parted){
                    parted=true;failed_cut=cut;failed_direction=outward;
                }
            }
            if(demand/yield>worst){
                worst=demand/yield;
            }
        }
        p.bending_ratio=std::max(p.bending_ratio,worst);
        // The demand is an elastic trial. The metal itself carries no more
        // than its hardened strength, and then parts.
        p.stress=std::max(p.stress,std::min(worst,rupture_ratio));
        if((no_path || parted) && grid.lost<MaterialGrid::size)
            tears.push_back({id,failed_direction,failed_cut});
        passed=handed;
    }
    if(!passed.empty())for(int id=0;id<Pylon0;++id)if(parts_[id].active && !parts_[id].detached){
        Vec asked{},given{};
        for(int k=0;k<cell_nodes;++k){
            const auto& force=nodes_[begin_[id]+k].force;
            asked+=force;given+=force*passed[begin_[id]+k];
        }
        if(asked.squared()>1.e-9)passes_[id]=std::min(1.,std::sqrt(given.squared()/asked.squared()));
    }
    return tears;
}

// Carry excess plastic work into the material behind the impression.
// Travel is set by the crush plateau speed sqrt(stress / density), not
// the speed of the elastic wave. Stored joules can be spent only once.
void Structure::transfer_work(int id,Vec point,Vec axis,double energy){
    if(propagating_ || energy<1. || axis.squared()<1.e-15 || pylon(id))return;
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
                // Plastic work can travel through bearing material only.
                // Once the whole contact stencil is empty there is no
                // remaining web to load the next frame. The original
                // impact already paid for this local dissipation.
                const double paid=crush_solid(wave.target,next,radius,wave.energy);
                if(paid<=0.){wave.energy=0.;break;}
                wave.energy-=paid;
            }
            if(wave.distance>spec_.length_m+spec_.span_m)wave.energy=0.;
        }
    }
    propagating_=false;
    std::erase_if(fronts_,[](const Front& w){return w.energy<=1.;});
    connectivity();
}
} // namespace aircombat
