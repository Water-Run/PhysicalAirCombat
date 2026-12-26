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
    const double cy=mig?.523:0;
    module(Keel,-1, {0,cy*.49,-l*.047},{b*.177,h*.296,l*.218});
    module(Nose,Keel,{0,cy,-l*.427},{b*.118,h*.249,l*.163});
    module(Tail,Keel,{0,-cy*.32,l*.255},{b*.142,h*.208,l*.124});
    for(int i=0;i<2;++i){
        const int d=i?1:-1;
        const double fy=mig?.1:-.186;
        module(RootL+i,Keel,{d*b*.354,fy,l*.022},{b*.196,.119,l*.115});
        module(WingL+i,RootL+i,{d*b*.764,fy-.053,l*.091},{b*.238,.079,l*.056});
        module(StabL+i,Tail,{d*b*.426,mig?-.332:.04,l*.314},{b*.238,.083,l*.061});
        if(mig || i==0)
            module(FinL+i,Tail,{mig?d*1.745:0.,h*.743,l*.274},{.108,h*.54,l*.073});
        module(GearL+i,Keel,{d*a.main_y_m,-h*.65,a.main_x_m},{.155,h*.351,.279});
    }
    module(NoseGear,Keel,{0,-h*.52,a.nose_x_m},{.125,h*.479,.22});
    for (int i=0;i<a.engine_count;++i) {
        const double x=a.engine_count==1 ? 0 : (i%2 ? 1 : -1)*b*(mig?.154:.087);
        module(engine_part(i),Keel,{x,mig?-.45:0.,l*.171},
               {a.engine_count==1?.456:std::min(.516,b*.092),.405,l*.136});
    }
}

void Structure::module(int id,int parent,Vec center,Vec half) {
    begin_[id]=static_cast<int>(nodes_.size());
    PartState& state=parts_[id];
    state.active=true; state.center=center; state.half=half; state.parent=parent;
    const int axis=principal(half);
    for(int ring=0;ring<rings;++ring){
        for(int n=0;n<4;++n) {
            const Vec p=center+box_offset(half,axis,2.*ring/(rings-1.)-1.,n&1,n&2);
            const double inverse = id==Keel && (ring==1 || ring==2) ? 0 :
                                   engine(id) ? .39 : wing(id) ? 1. : .63;
            const int index=static_cast<int>(nodes_.size());
            nodes_.push_back({p,p,p,{},id,inverse});
            for(int k=0;k<n;++k)join(index,index-n+k,id,false);
            if(ring) for(int k=0;k<4;++k)join(index,index-n-4+k,id,false);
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
    for(int k=0;k<6;++k){
        const int node=candidates[k].second;
        std::array<std::pair<double,int>,cell_nodes> near{};
        for(int j=0;j<cell_nodes;++j) {
            const int other=begin_[parent]+j;
            near[j]={(nodes_[node].base-nodes_[other].base).squared(),other};
        }
        std::sort(near.begin(),near.end());
        for(int j=0;j<3;++j)join(node,near[j].second,id,true);
    }
}
void Structure::join(int a,int b,int part,bool joint) {
    const double len=(nodes_[a].base-nodes_[b].base).length();
    if(len<.0001)return;
    const double compliance=(joint?1.25e-6:4.e-7)*(wing(part)?1.7:1.)*std::max(.4,len);
    links_.push_back({a,b,part,len,len,compliance,0,0,joint,false});
    if(joint)++joints_[part];
}

void Structure::accumulate(int part,double damage){
    auto& p=parts_[part];
    if (!p.active || p.detached)return;
    p.fatigue=saturate(p.fatigue+damage);
    if(part!=Keel && (p.fatigue>=.98 || p.integrity()<.066 || p.mount<.24))detach(part);
}

void Structure::detach(int part,Vec velocity) {
    PartState& node=parts_[part];
    if (!node.active || node.detached || part==Keel)return;
    node.detached=true;
    node.mount=0;
    for(auto& l:links_) {
        if(l.part==part && l.joint)l.broken=true;
    }
    Vec push=velocity+node.center.normalized()*2.5;
    debris_.push_back({part,node.center,push,
                      Vec{.91+std::abs(push.z)*.037,.75+part*.168,part%2?-2.6:2.6}});
    for(int n=1;n<part_count;++n)
        if(parts_[n].parent==part) detach(n,velocity*.75);
}

void Structure::hit(int part,Impact impact) {
    if(part<0 || part>=part_count || !impact.point.finite() || !impact.direction.finite() ||
       !std::isfinite(impact.severity)) throw std::invalid_argument("Invalid structural impulse");
    auto& p=parts_[part];
    if(!p.active || p.detached || impact.severity<=0)return;
    const double magnitude=std::min(2.,impact.severity);
    const Vec dir=impact.direction.normalized();
    const double radius=std::max(.25,p.half.length()*.45);
    int nearest=begin_[part];
    double shortest=1.e20;
    for(int j=0;j<cell_nodes;++j) {
        const int id=begin_[part]+j;
        auto& n=nodes_[id];
        const double dist=(n.pos-impact.point).length();
        if(dist<shortest && n.inv_mass>0){nearest=id;shortest=dist;}
        if (n.inv_mass>0)
            n.velocity+=dir*(magnitude*11.*std::exp(-dist*dist/(radius*radius)));
    }
    auto& strike=nodes_[nearest];
    if(strike.inv_mass>0){
        strike.velocity+=dir*(magnitude*17.);
        strike.pos+=dir*(magnitude*.058);
    }
    p.stress=std::max(p.stress,magnitude);
    if(impact.fire) p.fire=std::max(p.fire,saturate(magnitude*.9));
    awake_=std::max(awake_,108);
    if (magnitude>=1.16 && part!=Keel)detach(part,dir*(magnitude*8.));
    else accumulate(part,magnitude*(wing(part)?.673:part==Keel?.342:.727));
    refresh();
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
void Structure::solve() {
    // XPBD distance constraints on a coarse internal lattice. The multiplier
    // is reset per substep and retained across iterations in that substep.
    constexpr double h=fixed_dt*.5;
    for(int sub=0;sub<2;++sub) {
        for(auto& n:nodes_) {
            if(n.inv_mass==0 || parts_[n.part].detached)continue;
            n.previous=n.pos;
            n.pos+=n.velocity*h;
        }
        for(auto& c:links_) {
            c.accumulated=0;
            if(c.broken || parts_[c.part].detached)continue;
            const double d=(nodes_[c.a].pos-nodes_[c.b].pos).length();
            const double strain=(d-c.rest)/std::max(.15,c.rest);
            const double excess=std::abs(strain);
            const double yield=c.joint?.042:.027;
            if (excess>yield){
                const double delta=std::copysign((excess-yield)*.49*c.rest,strain);
                c.rest=std::clamp(c.rest+delta,.4*c.nominal,1.67*c.nominal);
                c.plastic+=std::abs(delta)/c.nominal;
                auto& part=parts_[c.part];
                part.bent=true;
                if(excess>(c.joint?.283:.35) || c.plastic>.47) {
                    c.broken=true;
                    if(c.joint)joint_loss_[c.part]+=1.;
                    else accumulate(c.part,.018);
                }
            }
        }
        for(int it=0;it<5;++it)for(auto& c:links_){
            if(c.broken || parts_[c.part].detached)continue;
            auto& p=nodes_[c.a]; auto& q=nodes_[c.b];
            const Vec axis=p.pos-q.pos;
            const double len=axis.length(), w=p.inv_mass+q.inv_mass;
            if(len<1.e-8 || w<=0)continue;
            const double alpha=c.compliance/(h*h);
            const double dl=(c.rest-len-alpha*c.accumulated)/(w+alpha);
            c.accumulated+=dl;
            p.pos+=axis*(p.inv_mass*dl/len);
            q.pos-=axis*(q.inv_mass*dl/len);
        }
        for (auto& n:nodes_){
            if(n.inv_mass==0 || parts_[n.part].detached)continue;
            const Vec offset=n.pos-n.base;
            if(offset.length()>1.78)n.pos=n.base+offset.normalized()*1.78;
            n.velocity=(n.pos-n.previous)*(.934/h);
        }
    }
    for(int j=0;j<part_count;++j) {
        auto& p=parts_[j];
        if(!p.active || p.detached)continue;
        if(joints_[j])p.mount=saturate(1.-joint_loss_[j]/joints_[j]);
        const int axis=principal(p.half);
        for(int end=0;end<2;++end)for(int k=0;k<4;++k){
            const Node& n=nodes_[begin_[j]+4*end*(rings-1)+k];
            const Node& mid=nodes_[begin_[j]+4*(1+end)+k];
            Vec delta=(n.pos-n.base)*.81+(mid.pos-mid.base)*.19;
            p.delta[corner(axis,end,k&1,k>>1)]=delta;
            if(delta.squared()>.000036)p.bent=true;
        }
        accumulate(j,0);
    }
}

void Structure::update(const FlightState& f,const SystemsState& sys,const ElasticState& flex) {
    pilot_.update(f.nz);
    for(auto& p:parts_)p.stress*=.96;
    if(awake_>0){solve();--awake_;}
    // G exposure and wing-root moments are integrated independently. A brief
    // wheel strike is handled by ground contact, not as a sustained turn.
    const double load=f.wow ? 0. : std::max(f.nz/spec_.limit_g,-f.nz/(spec_.limit_g*.436));
    const double over=std::max(0.,load-1.);
    g_wear_=saturate(g_wear_+fixed_dt*over*over*.77);
    negative_time_=f.nz< -1.2 ? negative_time_+fixed_dt : std::max(0.,negative_time_-fixed_dt*.77);
    if(over>0) {
        accumulate(Keel,over*over*.156*fixed_dt);
        accumulate(Tail,over*over*.461*fixed_dt);
    }
    for(int i=0;i<2;++i) {
        const double baseline=std::max(1.,f.mass_kg*gravity*spec_.limit_g*.072*spec_.span_m);
        const double moment=std::abs(flex.wing[i].root_moment_nm)/baseline;
        const double stress=std::max(load,moment);
        auto& root=parts_[RootL+i];
        root.stress=std::max(root.stress,stress);
        const double strain=std::max(0.,stress-.985);
        if(strain>0.){
            const double loss=strain*strain*fixed_dt;
            accumulate(RootL+i,loss*.533);
            accumulate(WingL+i,loss*.81);
            accumulate(StabL+i,loss*.265);
        }
    }
    for(int i=0;i<spec_.engine_count;++i) {
        auto& motor=parts_[engine_part(i)];
        if(!motor.active || motor.detached)continue;
        if(over>.13)accumulate(engine_part(i),over*over*fixed_dt*.194);
        if(negative_time_>4.5 && sys.engines[i].stage==EngineStage::running)
            accumulate(engine_part(i),fixed_dt*.029);
        if(motor.fire>0) {
            const bool supplied=sys.controls.engines[i].cutoff==false && f.fuel_kg>0;
            motor.fire=saturate(motor.fire+fixed_dt*(supplied?.072:-.22));
            accumulate(engine_part(i),motor.fire*fixed_dt*.036);
            accumulate(Tail,motor.fire*fixed_dt*.009);
        }
    }
    refresh();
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
