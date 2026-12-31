// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
Vec center(Vec h,int i) {
    PartState box;
    box.half=h;
    return MaterialGrid::point(box,i/16+.5,i/4%4+.5,i%4+.5);
}
Vec cell_half(Vec half){
    PartState box;
    box.half=half;
    return MaterialGrid::point(box,6.5,2.5,2.5);
}
}

void Debris::FreeRotor::advance(double axial,double density,double rubbing,double dt){
    if(inertia<=0. || radius<=0. || dt<=0.)return;
    // Effective blade-element drag at 70% radius. Axial wind can supply
    // power, but side flow and reverse flow cannot sustain forward spin.
    // The enclosed fan has much less swept area and a different inflow fit.
    const double arm=.70*radius;
    const double pitch_rad=paired?std::clamp(pitch*radians,.14,1.45):.92;
    const double free_speed=std::max(0.,axial)/std::tan(pitch_rad);
    const double slip=free_speed-speed*arm;
    const double area=std::numbers::pi*radius*radius*(paired?.085:.18);
    const double damping=.5*density*area*arm*std::hypot(slip,.18*axial);
    const double bearing=inertia*(.018+1.45*saturate(rubbing));
    const double next=(inertia*speed+dt*damping*free_speed)/
        (inertia+dt*(bearing+damping*arm));
    phase=std::remainder(phase+.5*dt*sense*(speed+next),2.*std::numbers::pi);
    speed=next;
}

Vec Debris::inertia() const{
    if(!cluster.empty())return cluster_inertia;
    if((part!=RootL && part!=RootR) || fuel<=0. || mass<=fuel)return Motion::box_tensor(mass,half);
    // Match the parent's point fuel and dry frame. Measuring the liquid
    // arm from the combined CG accounts for both parallel-axis terms.
    const double dry=mass-fuel;
    return Motion::box_tensor(dry,half)+Motion::box_tensor(3.*mass*fuel/dry,tank_center-removed_center);
}

void Debris::balance_discharge(Motion& body){
    if(body.mass==mass || mass<=0.)return;
    if(part==RootL || part==RootR){
        const auto delta=(tank_center-removed_center)*((mass-body.mass)/mass);
        body.velocity=body.point_velocity(delta);
        body.pos=body.basis.world(delta).added_to(body.pos);
        removed_center+=delta;
        body.inertia=inertia();
        pos=body.pos;
        vel=body.velocity;
    }else body.inertia*=mass/body.mass;
    body.mass=mass;
}

JointPulse Debris::constrain(Debris& support,double h){
    joint_load=0.;
    if(!carrier || carrier!=support.serial || owner!=support.owner || h<=0.)return {};
    if(mass<=0. || support.mass<=0. || fasteners.empty()){
        carrier=0;
        fasteners.clear();
        return {};
    }
    const auto motion=[](const Debris& d){
        const Frame frame(-d.attitude.y/radians,d.attitude.x/radians,-d.attitude.z/radians);
        return Motion{d.pos,frame,d.vel,d.spin,d.inertia(),d.mass};
    };
    auto a=motion(*this),b=motion(support);
    const double reduced=mass*support.mass/(mass+support.mass);
    const Vec base=Vec::between(pos,support.pos);
    struct Row {Vec r,s,stretch,bias,impulse{}; double soft=0.;};
    // Up to five independent locations on a joint. An implicit damped
    // spring acts at a common world point, with equal opposite impulses.
    // Use the current mass centres, including shifts from local erosion.
    std::array<Row,5> rows{};
    const auto lost=[](const Debris& body,Vec local){
        if(!body.material.lost)return false;
        PartState box;
        box.half=body.half;
        return body.material.strain[MaterialGrid::at(box,local)]>=1.f;
    };
    std::size_t n=0;
    for(auto& link:fasteners){
        const Vec r=link.anchor-source_center,s=link.anchor-support.source_center;
        const bool eroded=link.tile>=0 &&
            std::none_of(support.cluster.begin(),support.cluster.end(),
                [&](const auto& cell){return cell.tile==link.tile && cell.capacity>0.;});
        if(n==rows.size() || eroded || lost(*this,r) || lost(support,s) || link.stiffness<=0.){
            link.limit=0.;
            continue;
        }
        const Vec p=a.basis.world(r-removed_center);
        const Vec q=base+b.basis.world(s-support.removed_center);
        // The ground can shear a joint between two solutions of it. What goes
        // past the elastic stretch there is slip as well, not a drawn spring.
        const Vec drawn=p-q-b.basis.world(link.set);
        const double slip=drawn.length()-link.limit/link.stiffness;
        if(slip>0.){
            link.set+=b.basis.body(drawn.normalized()*slip);
            link.stroke-=slip;
        }
        const Vec common=(p+q)*.5;
        auto& row=rows[n++];
        row.r=a.basis.body(common);
        row.s=b.basis.body(common-base);
        const double damping=std::sqrt(link.stiffness*reduced);
        row.soft=1./(h*(damping+h*link.stiffness));
        row.stretch=p-q-b.basis.world(link.set);
        row.bias=row.stretch*(h*link.stiffness*row.soft);
    }
    const auto relative=[&](const Row& r){return a.point_velocity(r.r)-b.point_velocity(r.s);};
    for(int pass=0;pass<8;++pass){
        std::size_t i=0;
        for(const auto& pad:fasteners)if(pad.limit>0.){
            auto& row=rows[i++];
            for(const Vec axis:{a.basis.up,a.basis.right,a.basis.back}){
                const auto inv=a.inverse_mass(row.r,axis)+b.inverse_mass(row.s,axis);
                const auto error=relative(row)+row.bias+row.impulse*row.soft;
                Vec next=row.impulse-axis*(axis.dot(error)/(inv+row.soft));
                if(next.squared()>pad.limit*pad.limit*h*h)next=next.normalized()*(pad.limit*h);
                const auto impulse=next-row.impulse;
                a.apply(row.r,impulse);
                b.apply(row.s,-impulse);
                row.impulse=next;
            }
        }
    }
    vel=a.velocity;spin=a.omega;
    support.vel=b.velocity;support.spin=b.omega;
    JointPulse released;
    std::size_t i=0;
    for(auto& pad:fasteners)if(pad.limit>0.){
        const auto& row=rows[i++];
        const double force=row.impulse.length()/h;
        joint_load+=force;
        // A bolt that has yielded gives back what it stores up to its limit
        // and no more. Without a permanent set it pulled at full load over
        // the whole stretch and threw a hanging wing into the air.
        const Vec stretch=row.stretch+relative(row)*h;
        const double excess=stretch.length()-pad.limit/pad.stiffness;
        if(excess>0.)pad.set+=b.basis.body(stretch.normalized()*excess);
        if(pad.stroke>0. && force<pad.limit*(1.-1.e-7))continue;
        // Beyond yield, irreversible slip consumes the remaining
        // ductile stroke. Solver passes themselves cause no fatigue.
        pad.stroke-=h*std::max(0.,-row.impulse.normalized().dot(relative(row)));
        if(pad.stroke>0.)continue;
        auto pulse=JointPulse::measure(pad.stiffness,reduced,force,.065);
        if(pulse.joules>released.joules)released=pulse;
        pad.limit=0.;
    }
    std::erase_if(fasteners,[](const Fastener& p){return p.limit<=0.;});
    if(fasteners.empty())carrier=0;
    return released;
}

void Debris::advance_spray(double air,double density,double speed,bool submerged){
    leak_kg_s=0.;
    if(submerged){
        spray.immerse(1.,fixed_dt);
        return;
    }
    const double area=4.*(half.x*half.y+half.z*(half.x+half.y));
    // The loose compartment has no pressure pump. Rotational acceleration
    // and airflow at the open coupling still expel carried liquid.
    if(const auto* fit=external_tank(store)){
        const auto [lost,mist]=wall.discharge(*fit,fuel,.5*density*speed*speed);
        fuel-=lost;
        mass-=lost;
        leak_kg_s=lost/fixed_dt;
        spray.mist_kg+=mist;
        spray.vented_kg+=lost-mist;
    }else if(fuel>0. && spray.vent_area>0.){
        constexpr double rho=fuel_density_kg_m3;
        const double head=std::min(half.y*2.,std::cbrt(fuel/rho));
        const double acceleration=gravity+spin.cross(spin.cross(leak_point-removed_center)).length();
        const double jet=std::sqrt(2.*head*acceleration+density*speed*speed/rho);
        const double paid=std::min({fuel,std::max(0.,mass-.001),rho*jet*spray.vent_area*.61*fixed_dt});
        fuel-=paid;
        mass-=paid;
        leak_kg_s=paid/fixed_dt;
        const double fine=-std::expm1(-(.042+.014*jet+.000019*density*speed*speed));
        spray.mist_kg+=paid*fine;
        spray.vented_kg+=paid*(1.-fine);
    }
    spray.react(air,density,speed,0.,area);
}

void Debris::measure_cluster(){
    half={};cluster_inertia={};
    mass=work_capacity=0.;
    for(const auto& cell:cluster){
        const Vec q=cell.center-removed_center;
        const auto h=cell.half;
        half.x=std::max(half.x,std::abs(q.x)+h.x);
        half.y=std::max(half.y,std::abs(q.y)+h.y);
        half.z=std::max(half.z,std::abs(q.z)+h.z);
        cluster_inertia+=Motion::box_tensor(cell.mass,h)+
            Vec{q.y*q.y+q.z*q.z,q.z*q.z+q.x*q.x,q.x*q.x+q.y*q.y}*cell.mass;
        mass+=cell.mass;
        work_capacity+=cell.capacity;
    }
}

FragmentSet Debris::erode_cluster(Motion& body,Vec point,Vec normal,double work,bool water){
    FragmentSet chips;
    chips.origin=body.pos;chips.owner=owner;chips.wet=water;
    const auto contact=point+removed_center;
    std::array<double,patch_count> weight{};
    double total=0.;
    for(const auto& cell:cluster){
        const Vec gap=cell.center-contact;
        const double depth=gap.dot(normal);
        const double d2=(gap.squared()+depth*depth)/std::max(.0001,cell.half.squared());
        if(d2>9.)continue;
        weight[cell.tile]=std::exp(-.72*d2);
        total+=weight[cell.tile];
    }
    if(total<=0.)return chips;
    bool torn=false;
    std::array<bool,patch_count> present{};
    for(size_t pass=0;pass<cluster.size() && total>1.e-10 && work>chips.work;++pass){
        const double share=(work-chips.work)/total;
        bool saturated=false;
        for(auto& cell:cluster){
            auto& w=weight[cell.tile];
            const double paid=std::min(cell.capacity,share*w);
            cell.capacity-=paid;
            chips.work+=paid;
            present[cell.tile]=cell.capacity>0.;
            if(!present[cell.tile] && w>0.){
                total-=w; w=0.;
                torn=saturated=true;
            }
        }
        if(!saturated)break;
    }
    work_capacity=std::max(0.,work_capacity-chips.work);
    if(!torn)return chips;

    std::array<int,patch_count> labels{};
    if(part>=RootL && part<=WingR)labels=components<depth_cells,span_cells>(present);
    else{
        std::array<bool,MaterialGrid::size> solid{};
        std::copy_n(present.begin(),solid.size(),solid.begin());
        auto cells=components<4,4,12>(solid);
        std::copy(cells.begin(),cells.end(),labels.begin());
    }
    std::array<double,patch_count> kg{};
    int largest=-1;
    for(const auto& cell:cluster){
        const int group=labels[cell.tile];
        if(group<0)continue;
        kg[group]+=cell.mass;
        if(largest<0 || kg[group]>kg[largest])largest=group;
    }
    // Keep the largest connected set under the same tracking number.
    // On secondary separation, carry each loose cell's actual share of
    // momentum. Do not generate another launch impulse on fracture.
    Vec first{};
    std::erase_if(cluster,[&](const LooseCell& cell){
        const auto arm=cell.center-removed_center;
        if(largest>=0 && labels[cell.tile]==largest){
            first+=arm*cell.mass;
            return false;
        }
        auto& chip=chips.shards.emplace_back();
        chip.part=part;
        if(part>=RootL && part<=WingR)chip.part=(cell.tile<patch_count/2?RootL:WingL)+(part-RootL)%2;
        chip.mass=cell.mass;chip.half=cell.half;
        chip.center=body.basis.world(arm);
        chip.velocity=body.point_velocity(arm);
        chip.omega=body.basis.world(body.omega);
        chip.axes=body.basis;
        chip.seed=double((cell.tile*137+serial*19u)%997u)/997.;
        return true;
    });
    if(largest>=0){
        const auto delta=first/kg[largest];
        body.velocity=body.point_velocity(delta);
        body.pos=body.basis.world(delta).added_to(body.pos);
        removed_center+=delta;
    }
    measure_cluster();
    body.mass=mass;body.inertia=cluster_inertia;
    return chips;
}

Vec Debris::contact_corner(int corner) const {
    const Vec extreme=Shape{{},half,part}.corner(corner);
    if(!cluster.empty()){
        Vec result{};
        double best=1.e30;
        // A missing tip cannot act as a long rigid strut on landing.
        for(const auto& cell:cluster){
            const Vec q=cell.center-removed_center+Shape{{},cell.half,part}.corner(corner);
            const double distance=(q-extreme).squared();
            if(distance<best){result=q;best=distance;}
        }
        return result;
    }
    if(!material.lost)return extreme-removed_center;
    const auto step=cell_half(half);
    const auto offset=Shape{{},step,part}.corner(corner);
    Vec result{};
    double best=1.e30;
    for(int i=0;i<MaterialGrid::size;++i)if(material.strain[i]<1.f){
        const Vec q=center(half,i)+offset;
        const auto d=extreme-q;
        const auto distance=d.squared();
        if(distance<best){result=q;best=distance;}
    }
    return result-removed_center;
}

FragmentSet Debris::erode(Motion& body,Vec point,Vec normal,double work,bool water){
    FragmentSet chips;
    if(!(work>0.) || !(work_capacity>0.) || body.mass<=0.)return chips;
    if(!cluster.empty())return erode_cluster(body,point,normal,work,water);
    constexpr int count=MaterialGrid::size;
    const int available=count-material.lost;
    if(available<=0)return chips;
    const double kg=body.mass/available;
    const double cost=work_capacity/available;
    // The cells put the centre of mass near the measured one, not on it. Only
    // the step from one estimate to the next is a shift of the piece. Taking
    // the measured centre as the start threw the whole difference on the few
    // cells that left: 19 kg at 295 m/s from an engine that fell at 60 m/s.
    Vec metal{};
    for(int i=0;i<count;++i)if(material.strain[i]<1.f)metal+=center(half,i);
    const Vec estimate=(metal*((body.mass-fuel)/available)+tank_center*fuel)/body.mass;
    const Vec cell=cell_half(half);
    const Vec contact=point+removed_center;
    const double scale=std::max(.0025,cell.squared());
    // Split the dissipated work among exposed neighbours. A sliding
    // contact leaves a permanent groove even between separate bounces.
    std::array<double,count> weights{};
    double total=0.;
    for(int i=0;i<count;++i){
        if(material.strain[i]>=1.f)continue;
        const auto r=center(half,i)-contact;
        const auto inward=r.dot(normal);
        const auto d2=r.squared()+inward*inward;
        if(d2>9.*scale)continue;
        weights[i]=std::exp(-.72*d2/scale);
        total+=weights[i];
    }
    if(total<=0.)return chips;
    std::array<bool,count> torn{};
    int broken=0;
    for(int pass=0;pass<available && total>1.e-10 && work>chips.work;++pass){
        const double share=(work-chips.work)/total;
        const int prior=broken;
        for(int i=0;i<count;++i)if(weights[i]>0.){
            auto& strain=material.strain[i];
            const double paid=std::min(share*weights[i],cost*(1.-strain));
            strain=float(saturate(strain+paid/cost));
            chips.work+=paid;
            material.changed=true;
            if(strain>=1.f){
                total-=weights[i];weights[i]=0.;
                torn[i]=true;++broken;
            }
        }
        if(prior==broken)break;
    }
    if(!broken)return chips;
    // A severed bridge must not leave floating islands in one rigid body.
    // Flood the remaining six-neighbour paths, preserving the largest.
    std::array<int,count> label{},queue{};
    int largest=0,kept=0;
    for(int i=0;i<count;++i)if(material.strain[i]<1.f&&!label[i]){
        int tail=0;
        auto visit=[&](int j){
            if(!label[j]&&material.strain[j]<1.f){label[j]=i+1;queue[tail++]=j;}
        };
        visit(i);
        for(int j=0;j<tail;++j){
            int q=queue[j];
            if(q>=16)visit(q-16);
            if(q+16<count)visit(q+16);
            if(q%16>=4)visit(q-4);
            if(q%16<12)visit(q+4);
            if(q%4)visit(q-1);
            if(q%4<3)visit(q+1);
        }
        if(tail>kept){kept=tail;largest=i+1;}
    }
    chips.owner=owner;
    chips.origin=body.pos;
    chips.wet=water;
    const double fraction=double(available-kept)/available;
    chips.fuel=fuel*fraction;
    fuel-=chips.fuel;
    chips.spray=spray.take(fraction);
    if(external_tank(store)){
        wall.area_m2=spray.vent_area;
        wall.remaining=double(kept)/count;
    }
    chips.ground_contact=true;
    chips.disperse(chips.spray.heat,chips.work,4.*cell.x*cell.z);
    Vec displaced{},solid{};
    const auto first=chips.shards.size();
    for(int i=0;i<count;++i){
        if(!torn[i]&&(!label[i]||label[i]==largest)){
            if(label[i])solid+=center(half,i);
            continue;
        }
        material.strain[i]=1.f;
        ++material.lost;
        const auto arm=center(half,i)-removed_center;
        auto& chip=chips.shards.emplace_back();
        chip.part=part;chip.mass=kg;chip.center=body.basis.world(arm);
        chip.heat=water?0.:chips.spray.fire;
        chip.half=cell;chip.axes=body.basis;
        chip.velocity=body.point_velocity(arm);
        chip.omega=body.basis.world(body.omega);
        chip.seed=double((i*137+serial*19u)%997u)/997.;
        displaced+=arm;
    }
    // The contact impulse has already been integrated. Do not give the
    // shed material an additional explosion velocity. The liquid stays at
    // its tank and the metal in its remaining cells. Find the new centre
    // from both. Taking the liquid off evenly with the cells pushed the
    // implied centre of the metal hundreds of metres out, and the moment of
    // inertia of a broken wing rose as it lost weight.
    Vec left{};
    if(kept){
        const double after=kg*kept;
        const auto delta=(solid*((after-fuel)/kept)+tank_center*fuel)/after-estimate;
        left=delta*after;
        body.velocity=body.point_velocity(delta);
        body.pos=body.basis.world(delta).added_to(body.pos);
        removed_center+=delta;
    }
    // What left carries the rest of the momentum.
    const auto shift=(left+displaced*kg)*(-1./(kg*(available-kept)));
    const auto drift=body.basis.world(body.omega.cross(shift));
    for(auto k=first;k<chips.shards.size();++k)chips.shards[k].velocity+=drift;
    mass=body.mass=kg*kept;
    work_capacity=cost*kept;
    body.inertia=inertia();
    return chips;
}
} // namespace aircombat
