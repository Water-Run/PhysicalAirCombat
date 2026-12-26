// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>

#include <algorithm>
#include <array>
#include <cmath>
#include <stdexcept>

namespace aircombat {
namespace {
constexpr bool wing(int part){return part>=RootL && part<=WingR;}
constexpr bool gear(int part){return part>=NoseGear && part<=GearR;}
constexpr bool engine(int part){return part==MotorL || part==MotorR || part>=ExtraMotor;}

int principal(Vec h) {
    return h.x>h.y && h.x>h.z ? 0 : h.y>h.z ? 1 : 2;
}

int corner(int axis,int end,int u,int v) {
    return (end<<axis) | (u<<((axis+1)%3)) | (v<<((axis+2)%3));
}
Vec box_offset(Vec h,int axis,double t,int u,int v) {
    std::array<double,3> a{};
    a[axis]=t;
    a[(axis+1)%3]=u ? 1 : -1;
    a[(axis+2)%3]=v ? 1 : -1;
    return {h.x*a[0],h.y*a[1],h.z*a[2]};
}
} // namespace

double PartState::distance(Vec point) const {
    const Vec p=point-center;
    return Vec{std::max(0.,std::abs(p.x)-half.x),std::max(0.,std::abs(p.y)-half.y),
               std::max(0.,std::abs(p.z)-half.z)}.length();
}

void Physiology::update(double nz) {
    // A game model of accumulated exposure. Blackout develops more slowly
    // than grey-out and vision recovers progressively after unloading.
    const double high=std::max(0.,nz-4.3);
    const double low=std::max(0.,-nz-1.35);
    reserve=saturate(reserve+fixed_dt*(high+low<.3 ? .155 : -.0175*high*high-.093*low));
    const double dark=saturate((1.-reserve)*1.18+high*.057-.19);
    const double red=saturate(low*.21+(low>0 ? .24*(1.-reserve) : 0.));
    blackout+=fixed_dt*(dark-blackout)*(dark>blackout?2.7:1.42);
    redout+=fixed_dt*(red-redout)*(red>redout?3.2:1.6);
    if(reserve<.012 && blackout>.88)incapacitated=true;
    if(reserve>.32 && blackout<.71)incapacitated=false;
}

Structure::Structure(const Airframe& a):spec_(a) {
    nodes_.reserve(part_count*cell_nodes);
    links_.reserve(part_count*112);
    const double l=a.length_m, b=a.span_m*.5;
    const bool mig=a.id=="MiG-29A";
    const double h=a.gear_height_m;
    const double cy=mig?.718:0;
    module(Keel,-1, {0,cy*.55,-l*.047},{b*.162,h*.291,l*.218});
    module(Nose,Keel,{0,cy,-l*.427},{b*.115,h*.223,l*.16});
    module(Tail,Keel,{0,-cy*.23,l*.248},{b*.141,h*.202,l*.128});
    for(int i=0;i<2;++i){
        const int d=i?1:-1;
        const double fy=mig?.126:-.21;
        module(RootL+i,Keel,{d*b*.37,fy,l*.019},{b*.207,.127,l*.129});
        module(WingL+i,RootL+i,{d*b*.785,fy-.178,l*.093},{b*.209,.073,l*.067});
        module(StabL+i,Tail,{d*b*.439,mig?-.332:.04,l*.307},{b*.232,.083,l*.058});
        if(mig || i==0)
            module(FinL+i,Tail,{mig?d*1.745:0.,h*.732,l*.261},{.108,h*.523,l*.07});
        module(GearL+i,Keel,{d*a.main_y_m,-h*.65,a.main_x_m},{.152,h*.341,.265});
    }
    module(NoseGear,Keel,{0,-h*.52,a.nose_x_m},{.125,h*.469,.22});
    for (int i=0;i<a.engine_count;++i) {
        const double x=a.engine_count==1 ? 0 : (i%2 ? 1 : -1)*b*(mig?.154:.087);
        module(engine_part(i),Keel,{x,mig?-.45:0.,l*.171},
               {a.engine_count==1?.456:std::min(.516,b*.092),.405,l*.136});
    }
    double allocated=0;
    for(int i=1;i<part_count;++i)if(parts_[i].active)allocated+=parts_[i].mass;
    auto& keel=parts_[Keel];
    keel.mass=std::max(.19*a.dry_mass,a.dry_mass-allocated);
    for(int i=0;i<cell_nodes;++i) {
        auto& n=nodes_[i];
        n.mass=keel.mass/cell_nodes;
        if(n.inv_mass!=0)n.inv_mass=1./n.mass;
    }
}

void Structure::module(int id,int parent,Vec center,Vec half) {
    begin_[id]=static_cast<int>(nodes_.size());
    PartState& state=parts_[id];
    state.active=true; state.center=center; state.half=half; state.parent=parent;
    // The material mesh is lumped into frames with actual mass in kg.
    const double fraction=id==Keel?.38:id==Nose?.075:id==Tail?.049:
        (id==RootL||id==RootR)?.053:wing(id)?.023:gear(id)?(id==NoseGear?.011:.018):
        engine(id)?.176/spec_.engine_count:(id==FinL||id==FinR)?.013:.014;
    state.mass=spec_.dry_mass*fraction;
    const int axis=principal(half);
    for(int ring=0;ring<rings;++ring){
        for(int n=0;n<4;++n) {
            const Vec p=center+box_offset(half,axis,2.*ring/(rings-1.)-1.,n&1,n&2);
            const double mass=state.mass/cell_nodes;
            const double inverse=id==Keel && (ring==rings/2-1 || ring==rings/2) ? 0. : 1./mass;
            const int index=static_cast<int>(nodes_.size());
            nodes_.push_back({p,p,p,{},{},id,mass,inverse});
            for(int k=0;k<n;++k)join(index,index-n+k,id,false);
            if(ring) for(int k=0;k<4;++k)join(index,index-n-4+k,id,false);
            if(ring>1){
                // Longitudinal longerons and alternating diagonal tension
                // members transfer shear beyond a single frame interval.
                join(index,begin_[id]+n,id,false);
                join(index,begin_[id]+(n^3),id,false);
                join(index,index-n-8+(n^1),id,false);
                join(index,index-n-8+(n^2),id,false);
            }
        }
    }
    if(parent<0)return;
    // At each inboard attachment, connect three non-collinear neighbours.
    // Their independent plastic elongation permits twisting before release.
    std::array<std::pair<double,int>,cell_nodes> candidates{};
    for(int k=0;k<cell_nodes;++k){
        const int index=begin_[id]+k;
        candidates[k]={(nodes_[index].base-parts_[parent].center).squared(),index};
    }
    std::sort(candidates.begin(),candidates.end());
    for(int k=0;k<5;++k){
        const int node=candidates[k].second;
        std::array<std::pair<double,int>,cell_nodes> near{};
        for(int j=0;j<cell_nodes;++j) {
            const int other=begin_[parent]+j;
            near[j]={(nodes_[node].base-nodes_[other].base).squared(),other};
        }
        std::sort(near.begin(),near.end());
        // Mix a local skin tie with two spanwise separated anchors. A row
        // of parallel links alone leaves a free rotation about the seam.
        for(int j:{0,4,10,16})join(node,near[j].second,id,true);
    }
}
void Structure::join(int a,int b,int part,bool joint) {
    const double len=(nodes_[a].base-nodes_[b].base).length();
    if(len<.0001)return;
    const double material=wing(part)?1.24:gear(part)?.842:engine(part)?1.7:2.32;
    // Section area follows design gross load. A square-root scale made
    // transport spars collapse at steady cruise as the catalogue grew.
    const double design=spec_.dry_mass+.75*spec_.fuel_capacity_kg;
    const double size=std::clamp(design/7490.,.49,72.);
    const double limit=std::clamp(spec_.limit_g/9.,.38,1.22);
    const double stiffness=4.2e7*size*material*(joint?1.086:1.);
    const double compliance=std::max(.22,len)/stiffness;
    // Slight deterministic variation models differing tie angles and section areas.
    const double strength=material*size*48300.*(wing(part)?1.43*limit:gear(part)?1.:.94)*(.84+.023*((a*7+b*11)%15))*(joint?.66:1.);
    links_.push_back({a,b,part,len,len,compliance,strength,0,0,0,joint,false});
    auto& c=links_.back();
    c.tangent=(nodes_[a].base-nodes_[b].base)/len;
    // Web shear and bending stiffness in addition to the axial flange.
    c.transverse=c.compliance*(joint?15.:22.);
    if(joint)++joints_[part];
}
void Structure::fracture(Link& bond) {
    if(bond.broken)return;
    bond.broken=true;
    bond.accumulated=0.;
    topology_dirty_=true;
}

void Structure::connectivity() {
    if(!topology_dirty_)return;
    topology_dirty_=false;
    std::vector<unsigned char> reached(nodes_.size());
    for(std::size_t i=0;i<nodes_.size();++i)reached[i]=nodes_[i].inv_mass==0.;
    bool changed=true;
    while(changed){
        changed=false;
        for(const auto& c:links_){
            if(c.broken || reached[c.a]==reached[c.b])continue;
            reached[c.a]=reached[c.b]=true;
            changed=true;
        }
    }
    for(int id=1;id<part_count;++id) {
        const auto& s=parts_[id];
        if (!s.active || s.detached) continue;
        int linked=0;
        for(int i=0;i<cell_nodes;++i) linked+=reached[begin_[id]+i];
        if(!linked)detach(id);
    }
}

void Structure::detach(int part) {
    PartState& section=parts_[part];
    if (!section.active || section.detached || part==Keel)return;
    section.detached=true;
    section.mount=0;
    Vec center,velocity,spin;
    for(int i=0;i<cell_nodes;++i) {
        const auto& n=nodes_[begin_[part]+i];
        velocity+=n.velocity*n.mass;
        center+=n.pos*n.mass;
    }
    velocity=velocity/section.mass;
    center=center/section.mass;
    Vec j{};
    for(int i=0;i<cell_nodes;++i){
        const auto& n=nodes_[begin_[part]+i];
        const auto r=n.pos-center;
        spin+=r.cross(n.velocity-velocity)*n.mass;
        j+=Vec{r.y*r.y+r.z*r.z,r.x*r.x+r.z*r.z,r.x*r.x+r.y*r.y}*n.mass;
    }
    spin={spin.x/std::max(.01,j.x),spin.y/std::max(.01,j.y),spin.z/std::max(.01,j.z)};
    debris_.push_back({part,center,velocity,spin,section.mass});
}

void Structure::strike(int part,Vec point,Vec impulse,double radius) {
    if(part<0 || part>=part_count || !point.finite() || !impulse.finite() ||
       !std::isfinite(radius) || radius<=0.)throw std::invalid_argument("Invalid impact");
    auto& section=parts_[part];
    if (!section.active || section.detached)return;
    std::array<double,cell_nodes> weights{};
    double sum=0.;
    for(int i=0;i<cell_nodes;++i){
        const auto& n=nodes_[begin_[part]+i];
        if(n.inv_mass==0)continue;
        const double t=1.+(n.pos-point).squared()/(radius*radius);
        sum+=weights[i]=1./(t*t);
    }
    if(sum==0.)return;
    for(int i=0;i<cell_nodes;++i) {
        auto& n=nodes_[begin_[part]+i];
        n.velocity+=impulse*(n.inv_mass*weights[i]/sum);
    }
    awake_=std::max(awake_,84);
}

void Structure::hit(int part,Impact impact) {
    if(part<0 || part>=part_count || !impact.point.finite() || !impact.direction.finite() ||
       !std::isfinite(impact.severity)) throw std::invalid_argument("Invalid structural impulse");
    auto& p=parts_[part];
    if(!p.active || p.detached || impact.severity<=0)return;
    // Normalized exercise impulses map to momentum. Separation is determined
    // by actual surviving load paths in the truss, never by the input value.
    const double intensity=std::clamp(impact.severity,0.,2.);
    const double speed=32.*intensity*intensity;
    const auto direction=impact.direction.normalized();
    strike(part,impact.point,direction*(speed*p.mass),std::max(.35,p.half.length()*.635));
    if(impact.fire)p.fire=std::max(p.fire,saturate(intensity*.88));
}

int Structure::closest(Vec point) const {
    int result=Keel;
    double min=1.e20;
    for (int j=0;j<part_count;++j) {
        const auto& p=parts_[j];
        if(!p.active || p.detached || gear(j))continue;
        const double distance=p.distance(point)+.022*(p.center-point).length();
        if(distance<min){result=j; min=distance;}
    }
    return result;
}

void Structure::nearby(Vec point,double severity) {
    // Effects are evaluated on the game's coarse visible cells. The central
    // fuselage blocks exposure of the far side. No full-aircraft HP pool.
    for(int i=0;i<part_count;++i) {
        auto& p=parts_[i];
        if(!p.active || p.detached || gear(i))continue;
        const Vec offset=p.center-point;
        const double extent=std::max(1.,spec_.span_m*.266);
        const double proximity=saturate(1.-p.distance(point)/extent);
        if(proximity<=0)continue;
        double exposure=1.;
        if(i!=Keel) for(int k=1;k<8;++k) {
            if(parts_[Keel].distance(point+offset*(k/8.))==0){exposure=.245;break;}
        }
        const double amount=severity*proximity*exposure;
        if(amount>.025)hit(i,{point,offset,amount,engine(i)&&amount>.53});
    }
}
void Structure::load(const FlightState& f,const ElasticState& flex) {
    std::array<Vec,part_count> loads{};
    const double g=std::clamp(f.nz,-40.,58.)*gravity;
    const double overload=std::max(0.,std::max(f.nz/spec_.limit_g,-f.nz/(spec_.limit_g*.44))-1.);
    for(int i=0;i<part_count;++i) {
        auto& part=parts_[i];
        part.stress*=.94;
        if(!part.active || part.detached)continue;
        const double accel=f.wow ? 0. : g;
        loads[i]={0,-part.mass*accel,0};
        fatigue_load_[i]=overload*(i==Keel?.36:engine(i)?.53:i==Tail?.77:.3);
    }
    for(int i=0;i<2;++i) {
        const double normal=flex.wing[i].load_n;
        // Modal wing reactions already have store and structural inertia
        // subtracted. Applying the inertial relief twice distorts root strain.
        loads[RootL+i].y=normal*.59;
        loads[WingL+i].y=normal*.41;
        const double denominator=std::max(1.,f.mass_kg*gravity*spec_.limit_g*.074*spec_.span_m);
        const double overMoment=std::max(0.,std::abs(flex.wing[i].root_moment_nm)/denominator-1.);
        fatigue_load_[WingL+i]=std::max(overMoment,overload);
        fatigue_load_[RootL+i]=std::max(overMoment,.814*overload);
        loads[StabL+i].y+=f.aero_pitch_nm/(.85*spec_.length_m);
    }
    for(int i=0;i<spec_.engine_count;++i)loads[engine_part(i)].z=-f.engines[i].thrust_n;
    for(int i=0;i<3;++i)loads[NoseGear+i].y=f.wheels[i].load_n;
    for(auto& n:nodes_) {
        n.force=loads[n.part]/cell_nodes;
        if(gear(n.part)) {
            const auto& part=parts_[n.part];
            n.force*=std::clamp(1.-(n.base.y-part.center.y)/part.half.y,0.,2.);
        }
    }
}

void Structure::solve() {
    // Units are kg, metres, seconds. In contact use a finer substep to
    // resolve force peaks. When unloaded solve the same network at 120 Hz.
    const int substeps=awake_>0?4:1;
    const int iterations=awake_>0?8:4;
    const double h=fixed_dt/substeps,inv_h2=1./(h*h);
    const double damping=std::exp(-h*(awake_>0?8.5:16.));
    for(int sub=0;sub<substeps;++sub){
        for(auto& n:nodes_){
            if(!n.inv_mass || parts_[n.part].detached)continue;
            n.previous=n.pos;
            n.velocity+=n.force*(n.inv_mass*h);
            n.pos+=n.velocity*h;
        }
        for(auto& c:links_){c.accumulated=0;c.shear={};}
        for(int pass=0;pass<iterations;++pass) {
            // Alternate order to avoid a permanent directional solver bias.
            const bool reverse=pass%2!=0;
            for(int index=0;index<int(links_.size());++index) {
                auto& c=links_[reverse?int(links_.size())-index-1:index];
                if(c.broken || parts_[c.part].detached)continue;
                auto& a=nodes_[c.a];auto& b=nodes_[c.b];
                const double w=a.inv_mass+b.inv_mass;
                if(w<=0.)continue;
                const Vec d=a.pos-b.pos;
                const double length=d.length();
                if(length<1.e-9)continue;
                const double softening=1.+c.plastic*8.+c.fatigue*3.;
                const double alpha=c.compliance*inv_h2*softening;
                const double dl=(c.rest-length-alpha*c.accumulated)/(w+alpha);
                c.accumulated+=dl;
                const double shear_alpha=c.transverse*inv_h2*softening;
                const Vec relative=d-c.set;
                const Vec transverse=relative-c.tangent*c.tangent.dot(relative);
                const Vec shear=-(transverse+c.shear*shear_alpha)/(w+shear_alpha);
                c.shear+=shear;
                const Vec correction=d*(dl/length)+shear;
                a.pos+=correction*a.inv_mass;
                b.pos-=correction*b.inv_mass;
            }
        }
        for(auto& c:links_) {
            if(c.broken || parts_[c.part].detached)continue;
            auto& cell=parts_[c.part];
            const double force=std::sqrt(c.accumulated*c.accumulated+1.4*c.shear.squared())*inv_h2;
            const double thermal=1.-.79*cell.fire;
            const double capacity=c.strength*thermal*std::max(.13,1.-.68*c.fatigue-1.16*c.plastic);
            const double compression=c.accumulated>0?.81:1.;
            const double level=force/(capacity*compression);
            cell.stress=std::max(cell.stress,level);
            const double overload=fatigue_load_[c.part];
            c.fatigue+=h*(overload*overload*(c.joint?1.57:.98)+cell.fire*.098+
                         std::max(0.,level-.624)*.036);
            if(level>1.){
                const auto d=nodes_[c.a].pos-nodes_[c.b].pos;
                const double strain=d.length()-c.rest;
                const Vec relative=d-c.set;
                const Vec transverse=relative-c.tangent*c.tangent.dot(relative);
                const Vec shift=transverse*((1.-1./level)*.812);
                c.set+=shift;
                const double change=std::clamp(strain*(1.-1./level)*.833,-.29*c.nominal,.29*c.nominal);
                c.rest=std::clamp(c.rest+change,.37*c.nominal,1.61*c.nominal);
                c.plastic+=(std::abs(change)+.87*shift.length())/std::max(.09,c.nominal);
                c.fatigue+=std::min(.48,.045*(level-1.)*(level-1.));
                if(c.plastic>.001)cell.bent=true;
            }
            if(level>3.62 || c.fatigue>=1. || c.plastic>.304 ||
               (c.joint && c.fatigue+c.plastic*3.56>=1.))fracture(c);
        }
        for(auto& n:nodes_) {
            if(n.inv_mass==0 || parts_[n.part].detached)continue;
            n.velocity=(n.pos-n.previous)*(damping/h);
            // Unconnected shards no longer supply a restoring force. Keep
            // these out of the section skin once they leave the cell.
            const Vec d=n.pos-n.base;
            const double bound=std::max(1.,parts_[n.part].half.length());
            if(d.squared()>bound*bound){n.pos=n.base+d.normalized()*bound;n.velocity={};}
        }
        connectivity();
    }
    if(awake_>0)--awake_;
    recover_shape();
}

void Structure::recover_shape() {
    std::array<double,part_count> damage{},mounted{},weight{};
    for(const auto& c:links_){
        const double reduction=c.broken?1.:std::min(1.,c.fatigue+3.56*c.plastic);
        if(c.joint) mounted[c.part]+=1.-reduction;
        else {damage[c.part]+=reduction;weight[c.part]+=1.;}
    }
    for(int id=0;id<part_count;++id){
        auto& p=parts_[id];
        if(!p.active || p.detached)continue;
        if(joints_[id])p.mount=mounted[id]/joints_[id];
        if(weight[id])p.fatigue=damage[id]/weight[id];
        const int axis=principal(p.half);
        for(int end=0;end<2;++end) for(int k=0;k<4;++k){
            const int first=begin_[id]+4*end*(rings-1)+k, stride=end?-4:4;
            const auto& n=nodes_[first];const auto& m=nodes_[first+stride];
            const auto delta=(n.pos-n.base)*.81+(m.pos-m.base)*.19;
            p.delta[corner(axis,end,k&1,k>>1)]=delta;
        }
    }
}

void Structure::update(const FlightState& f,const SystemsState& sys,const ElasticState& flex) {
    pilot_.update(f.nz);
    const double g_ratio=f.wow?0.:std::max(f.nz/spec_.limit_g,-f.nz/(spec_.limit_g*.436));
    const double over=std::max(0.,g_ratio-1.);
    g_wear_=saturate(g_wear_+fixed_dt*over*over*.77);
    negative_time_=f.nz< -1.2?negative_time_+fixed_dt:std::max(0.,negative_time_-fixed_dt*.77);
    for(int i=0;i<spec_.engine_count;++i) {
        auto& motor=parts_[engine_part(i)];
        if(!motor.active || motor.detached)continue;
        if(motor.fire>0.) {
            const bool supplied=!sys.controls.engines[i].cutoff && f.fuel_kg>0;
            const double cooling=std::min(.08,f.tas_mps*.00018);
            motor.fire=saturate(motor.fire+fixed_dt*(supplied?.102-cooling:-.209-cooling));
        }
    }
    load(f,flex);
    solve();
    refresh();
}

void Structure::residual(const FlightState& f,const SystemsState& sys){
    // Panel pressures and local ground loads are supplied as impulses by
    // the free-body solver. Avoid another application of the intact wing.
    FlightState unloaded=f;
    unloaded.nz=0.;unloaded.aero_pitch_nm=0.;unloaded.wow=false;
    unloaded.wheels={};
    for(auto& e:unloaded.engines)e.thrust_n=0.;
    update(unloaded,sys,{});
}

void Structure::refresh() {
    auto health=[this](int i) {return parts_[i].integrity();};
    const auto wings=wing_integrity();
    const double tail=health(Tail)*(.5*health(StabL)+.5*health(StabR));
    const double fin=health(Tail)*(parts_[FinR].active?.5*(health(FinL)+health(FinR)):health(FinL));
    effects_={};
    auto& a=effects_.aero;
    a.lift=.231+.3845*(wings[0]+wings[1]);
    a.roll=.5*(health(WingL)+health(WingR));
    a.tail=tail;
    a.fin=fin;
    a.drag=.081*(2.-wings[0]-wings[1])+.097*(1.-health(Nose))+.036*(1.-tail);
    a.roll_bias=.139*(wings[0]-wings[1]);
    a.yaw_bias=.022*(wings[0]-wings[1]);
    a.pitch_bias=-.069*(1.-tail)+.012*(1.-health(Nose));
    for(int i=0;i<spec_.engine_count;++i) {
        effects_.engine_health[i]=saturate(health(engine_part(i))-.38*g_wear_);
        if(negative_time_>6.)effects_.engine_health[i]=0;
    }
    for(int i=0;i<2;++i) {
        effects_.hydro_health[i]=saturate(1.33*health(RootL+i)-.33-.71*g_wear_);
        effects_.leak_kg_s[i]=3.2*saturate((.812-health(RootL+i))*1.23)+.6*g_wear_;
    }
    effects_.leak_kg_s[2]=5.8*saturate(.79-health(Keel));
    effects_.bus_short=health(Keel)<.32 || health(Nose)<.11;
    effects_.gear_fault=health(NoseGear)<.42 || health(GearL)<.42 || health(GearR)<.42;
    effects_.roll_jam=.32*(1.-health(WingL))-.32*(1.-health(WingR));
    effects_.pitch_jam=-.26*(1.-tail);
}

void Structure::suppress(int engine_id) {
    if(engine_id>=0 && engine_id<spec_.engine_count)parts_[engine_part(engine_id)].fire=0;
}
unsigned Structure::broken_links() const {
    return static_cast<unsigned>(std::count_if(links_.begin(),links_.end(),[](const Link& l){return l.broken;}));
}
std::vector<Separation> Structure::take_detached() {
    std::vector<Separation> out;
    out.swap(debris_);
    return out;
}
bool Structure::lost() const {
    return parts_[Keel].integrity()<.102 || parts_[Tail].detached ||
           (parts_[RootL].detached && parts_[RootR].detached);
}
std::array<double,2> Structure::wing_integrity() const {
    return {parts_[RootL].integrity()*(.526+.474*parts_[WingL].integrity()),
            parts_[RootR].integrity()*(.526+.474*parts_[WingR].integrity())};
}
} // namespace aircombat
