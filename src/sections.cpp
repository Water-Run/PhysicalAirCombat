// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/motion.hpp>
#include <aircombat/shell.hpp>
#include <aircombat/gear.hpp>
#include <algorithm>
#include <cmath>
#include <limits>
#include <numbers>
#include <stdexcept>

namespace aircombat {
namespace {
constexpr int split=ring_count-1;
constexpr double sheet_share=.634;

Horizontal horizontal(const Structure& structure,int side){
    const auto& part=structure.part(StabL+side);
    return horizontal(structure.spec(),side,{part.center,part.half});
}

// Far-wake induced incidence from the finite-wing lift slope. Fade its
// influence as the attached-flow branch gives way to broadside pressure.
double downwash(const Airframe& spec,double cl){
    return 2.*cl*spec.area_m2/(std::numbers::pi*spec.span_m*spec.span_m);
}

double smooth(double lo,double hi,double value) {
    const double t=saturate((value-lo)/(hi-lo));
    return t*t*(3.-2.*t);
}
Vec mix(Vec a,Vec b,double v){return a+(b-a)*v;}

// Annular swirl is assumed to cancel behind a healthy coaxial gearbox.
// The actuator disk passes a single mass flux through both rows. Evaluate
// only its added axial speed in the downstream part of this material strip.
double paired_wash(Vec hub,double diameter,double thrust,Vec center,double span_width,
                   double speed,double density) {
    const double dx=center.z-hub.z;
    if(dx<=0. || thrust<=0. || span_width<=0.)return 0.;
    const double radius=.5*diameter;
    const double area=std::numbers::pi*radius*radius;
    const double induced=.5*(std::sqrt(speed*speed+2.*thrust/(density*area))-speed);
    const double gain=induced*(1.+dx/std::hypot(dx,radius));
    const double wake_sq=radius*radius*(speed+induced)/(speed+gain);
    const double dy=center.y-hub.y;
    if(wake_sq<=dy*dy)return 0.;
    const double half=std::sqrt(wake_sq-dy*dy);
    const double width=std::min(center.x+.5*span_width,hub.x+half)-
                       std::max(center.x-.5*span_width,hub.x-half);
    return gain*saturate(width/span_width);
}

// Each physical module has six material rings. The ring at the common
// seam is shared. Neither a hinge nor an outboard store owns a bending curve.
double span_at(const Planform& plan,int index) {return strip_edge(plan,index);}
// The wing box and its facing cells draw from the same part mass.
// Recompute the available density after thin skin losses. Otherwise
// the last cut can export metal already transferred as small chips.
double panel_density(const Planform& plan,const LiftingSurface& w,int panel,double mass){
    constexpr int rows=span_cells/2;
    const double start=span_at(plan,panel*split);
    const double dx=(span_at(plan,(panel+1)*split)-start)/rows;
    double volume=0.;
    for(int i=0;i<rows;++i){
        const int row=panel*rows+i;
        const auto rib=plan.at(start+dx*(i+.5));
        int intact=0;
        for(int j=0;j<depth_cells;++j)intact+=!w.hole(row,j);
        const double frame=w.frame_lost[row]?0.:1.-sheet_share;
        volume+=rib.depth*rib.chord()*dx*(frame+sheet_share*intact/depth_cells);
    }
    return volume>0.?mass/volume:0.;
}

double index_at(const Planform& plan,double x) {
    const double start=plan.ribs[0].span;
    const double seam=plan.ribs[plan.division].span;
    const double tip=plan.ribs[plan.count-1].span;
    return split*(x<seam?saturate((x-start)/(seam-start)):
                   1.+saturate((x-seam)/(tip-seam)));
}
}

Rib Planform::at(double x) const {
    int i=1;
    while(i<count-1 && x>ribs[i].span)++i;
    const auto& a=ribs[i-1];const auto& b=ribs[i];
    const double u=saturate((x-a.span)/(b.span-a.span));
    return {std::lerp(a.span,b.span,u),std::lerp(a.leading,b.leading,u),
            std::lerp(a.trailing,b.trailing,u),std::lerp(a.height,b.height,u),
            std::lerp(a.depth,b.depth,u)};
}

double Planform::lift(double alpha) const {
    int hi=1;
    while(hi<samples-1 && alpha>polar[hi].alpha)++hi;
    const auto& a=polar[hi-1];const auto& b=polar[hi];
    return std::lerp(a.cl,b.cl,saturate((alpha-a.alpha)/(b.alpha-a.alpha)));
}

namespace {
// A material strip has the same geometry, pressure recovery and force
// application point on either side of the change of rigid-body integrator.
struct SurfaceStrip {
    Vec rest,center,axis,normal;
    double chord,loss,connected,chord_shift;
};
SurfaceStrip surface_strip(const Structure& structure,int side,int k,double span,double area) {
    const auto& plan=structure.spec().plan;
    const auto& wing=structure.wing_state(side);
    const auto& lo=wing.edge[k];const auto& hi=wing.edge[k+1];
    const int id=(k>=split?WingL:RootL)+side;
    const auto& part=structure.part(id);
    const auto rib=plan.at(span);
    const double chord=rib.chord();
    const auto rest=rib.point(side,.285);
    const auto front=(lo.front+hi.front)*.5;
    const auto rear=(lo.rear+hi.rear)*.5;
    const Vec center=rest+mix(front,rear,.285);
    const auto axis=Vec{0.,0.,chord}+rear-front;
    const auto run=plan.at(span_at(plan,k+1)).point(side,.285)+mix(hi.front,hi.rear,.285)-
                   plan.at(span_at(plan,k)).point(side,.285)-mix(lo.front,lo.rear,.285);
    const auto normal=(axis.cross(run)*(side?1.:-1.)).normalized();
    // Adjacent holes vent pressure on the surviving chord.
    double pressure_area=1.,centre_shift=0.;
    if(wing.pierced){
        double sum=0.,moment=0.,reference_sum=0.,reference_moment=0.;
        for(int i=k*5;i<(k+1)*5;i++)for(int j=0;j<depth_cells;j++){
            const double x=(j+.5)/depth_cells;
            const double weight=std::sqrt((1.-x)/x);
            reference_sum+=weight;reference_moment+=x*weight;
            if(wing.hole(i,j))continue;
            // Partial buckling degrades pressure recovery on the
            // loaded strip before a through-hole forms.
            const double dent=wing.damage[i*depth_cells+j];
            double seal=1.-.47*dent*dent;
            if(j>0 && wing.hole(i,j-1))seal*=.55;
            if(j+1<depth_cells && wing.hole(i,j+1))seal*=.55;
            if(i>0 && wing.hole(i-1,j))seal*=.68;
            if(i+1<span_cells && wing.hole(i+1,j))seal*=.68;
            sum+=seal*weight;moment+=x*seal*weight;
        }
        pressure_area=sum/reference_sum;
        if(sum>0.)centre_shift=(moment/sum-reference_moment/reference_sum)*chord;
    }
    // A perforated sheet vents pressure before the web has failed.
    // Intersect each disk with the strip so that a cut straddling a
    // rib is counted once. Through-cells have already been removed.
    for(const auto& cut:structure.openings(id)){
        const double x=std::abs(cut.center.x),r=cut.radius;
        const double lo_x=span_at(plan,k)-x,hi_x=span_at(plan,k+1)-x;
        if(lo_x>=r || hi_x<=-r)continue;
        const auto station=plan.at(x);
        const int row=std::clamp(int(index_at(plan,x)*5),0,span_cells-1);
        const int col=std::clamp(int(depth_cells*(cut.center.z-station.leading)/station.chord()),0,depth_cells-1);
        if(wing.hole(row,col))continue;
        auto segment=[r](double t){
            const double u=std::clamp(t/r,-1.,1.);
            return r*r*(u*std::sqrt(1.-u*u)+std::asin(u));
        };
        pressure_area=std::max(0.,pressure_area-(segment(hi_x)-segment(lo_x))/area);
    }
    // Without a through-cell the deformed frame is the pressure seal
    // estimate. A dent can deform the frame before the skin tears.
    const bool through=wing.pierced && std::any_of(wing.area_loss.begin(),wing.area_loss.end(),
        [](double missing){return missing>0.;});
    if(!through){
        const double loss=1.-.5*(lo.skin+hi.skin);
        const double surviving=part.detached?0.:std::clamp(1.-1.12*loss,0.,1.)*
            std::sqrt((1.-wing.area_loss[k])*pressure_area);
        return {rest,center,axis,normal,chord,loss,surviving,centre_shift};
    }
    // The perforated grid and its neighbours already describe the
    // leaking face. prune_span() removed disconnected cells as well.
    // Keep the local bearing of the panel's own joints, but do not
    // reduce pressure again for diagonal ties ending in absent cells.
    const bool supported=part.active && !part.detached && (lo.skin>0. || hi.skin>0.);
    const double seal=std::clamp(1.-1.12*(1.-saturate(part.mount/structure.soundness())),0.,1.);
    const double surviving=supported?seal*std::sqrt((1.-wing.area_loss[k])*pressure_area):0.;
    return {rest,center,axis,normal,chord,1.-surviving,surviving,centre_shift};
}
}

// Once the normal flight model relinquishes the body, the broadside
// pressure model still accounts for cross-flow drag. At small incidence it
// gives essentially zero lift, even when one intact wing is still moving
// forward. Retain the circulating part of the load on the surviving ribs.
// Integrate the component perpendicular to the local wind only here, and
// charge its induced drag to the same impulse as the lift.
void surviving_airfoils(Motion& body,const Structure& structure,Structure::AirLoads& flow,
                        Vec wind,double density,double dt,const FlightState* datum) {
    const auto& spec=structure.spec();
    const auto& plan=spec.plan;
    if(density<=0. || dt<=0. || plan.count<2 || plan.samples<2)return;
    // Evaluate the pressure field in one pose. In-place updates inside
    // the loop let the first wing alter the inflow seen by its mirror.
    struct Pulse {int part;Vec location,impulse;};
    std::array<Pulse,2*section_count+4> pulses{};
    int count=0;
    Vec total{},moment{};
    double work=0.;
    auto panel=[&](int id,Vec origin,Vec normal,double surface,double aspect,bool wing,double rigging=0.) {
        if(surface<=0.)return;
        const auto& part=structure.part(id);
        if(!part.active || part.detached)return;
        const Vec arm=origin-body.mass_center;
        const auto velocity=body.basis.body(body.velocity-wind)+body.omega.cross(arm)-flow.gradient.at(arm);
        const double speed2=velocity.squared();
        if(velocity.z>=0. || speed2<1.e-6)return;
        const auto stream=velocity/std::sqrt(speed2);
        const double incidence=-stream.dot(normal);
        const double alpha=std::atan2(incidence,-stream.z)+rigging;
        const double limit=spec.critical_aoa_deg*radians;
        // Let separated or spanwise flow transition to the pressure model.
        const double attached=1.-smooth(limit*.7,limit*1.7,std::abs(alpha));
        if(attached<=0.)return;
        const double induced=wing?plan.induced:1./(std::numbers::pi*std::max(.1,aspect));
        const double cl=wing?plan.lift(alpha/radians):
            2.*std::numbers::pi*aspect/(2.+std::hypot(2.,aspect))*alpha;
        const double lift=cl*attached*stream.z*stream.z;
        if(std::abs(lift)<1.e-10)return;
        const auto perpendicular=(normal+stream*incidence).normalized();
        Vec impulse=(perpendicular*lift-stream*(induced*lift*lift))*(.5*density*speed2*surface*dt);
        pulses[count++]={id,origin,impulse};
        total+=impulse;
        moment+=arm.cross(impulse);
        work-=velocity.dot(impulse);
    };

    double reference=0.,first=0.;
    for(int k=0;k<section_count;++k){
        const double a=span_at(plan,k),b=span_at(plan,k+1);
        const auto rib=plan.at(.5*(a+b));
        const double patch=(b-a)*rib.chord();
        reference+=patch;
        first+=patch*rib.point(0,.285).z;
    }
    const double scale=.5*spec.area_m2*ElasticAirframe::wing_fraction(spec)/std::max(1.e-7,reference);
    const Vec velocity=body.basis.body(body.velocity-wind);
    const double angle=std::atan2(-velocity.y,-velocity.z);
    const double limit=spec.critical_aoa_deg*radians;
    const double wake=downwash(spec,plan.lift(angle/radians))*
                      (1.-smooth(limit*.7,limit*1.7,std::abs(angle)));
    for(int side=0;side<2;++side){
        for(int k=0;k<section_count;++k){
            const int id=(k<split?RootL:WingL)+side;
            const auto& part=structure.part(id);
            if(!part.active || part.detached)continue;
            const double a=span_at(plan,k),b=span_at(plan,k+1);
            const double span=.5*(a+b);
            const double area=(b-a)*plan.at(span).chord();
            const auto strip=surface_strip(structure,side,k,span,area);
            const auto point=strip.center+Vec{0.,0.,strip.chord_shift};
            panel(id,point,strip.normal,scale*area*strip.connected,0.,true);
        }
        for(const int id:{StabL+side,FinL+side}){
            const auto& p=structure.part(id);
            if(!p.active || p.detached)continue;
            if(id>=FinL){
                const double area=std::max(0.,4.*p.half.y*p.half.z*(1.-structure.missing(id))-p.opened_m2);
                panel(id,p.center,{1.,0.,0.},area*p.integrity(),p.half.y/std::max(.01,p.half.z),false);
                continue;
            }
            const auto tail=horizontal(structure,side);
            const double area=std::max(0.,tail.area*(1.-structure.missing(id))-p.opened_m2);
            double incidence=structure.tail_incidence()+structure.wing_state(side).elevator.angle;
            if(tail.center.z>0.){
                if(datum && datum->qbar_pa>1. && datum->tas_mps>1. && tail.area>0.){
                    // The intact polar combines wing, body and tail. Resolve
                    // its last pitch moment at the fixed model datum into
                    // an equivalent tail setting, once per frozen reference.
                    // Never trim about the new CG: the surviving forces must
                    // be free to act with their new moment arms.
                    const double pitch=(datum->aero_pitch_nm+datum->mass_center.cross(datum->aero_force).x)/datum->qbar_pa;
                    const double cl=plan.lift(datum->alpha_deg);
                    const double required=(-2.*scale*first*cl-pitch)/(2.*tail.area*tail.center.z);
                    const double local=datum->alpha_deg*radians-datum->q_rad_s*
                        (datum->mass_center.z-tail.center.z)/datum->tas_mps-downwash(spec,cl);
                    incidence=std::clamp(required/tail.slope()-local,-limit,limit);
                }
                incidence-=wake;
            }
            panel(id,tail.center,{0.,1.,0.},area*p.integrity(),tail.aspect,false,incidence);
        }
    }
    // Limit the finite-step kinetic-energy increment using the combined
    // wrench. Preserve both angular and translational momentum transfer
    // and apply exactly the same bound to the load seen by the structure.
    const auto& inertia=body.inertia;
    const Vec rotation{moment.x/inertia.x,moment.y/inertia.y,moment.z/inertia.z};
    const double quadratic=total.squared()/body.mass+moment.dot(rotation);
    const double limiter=quadratic>work?saturate(work/quadratic):1.;
    body.velocity+=body.basis.world(total)*(limiter/body.mass);
    body.omega+=rotation*limiter;
    for(int k=0;k<count;++k){
        const auto& p=pulses[k];
        flow.add(p.part,p.location-structure.part(p.part).center,p.impulse*limiter);
    }
}

namespace {
constexpr double elevator_stop=.406;
// The tailless -5 has two independently loaded elevons per side. Split
// available travel between symmetric pitch and differential roll. The
// fractions describe this simulated set of hinges only.
constexpr double delta_inner_pitch=.788,delta_outer_pitch=.585;
constexpr double delta_inner_roll=.282,delta_outer_roll=.826;
constexpr double delta_outer_stop=.391;
}

void Structure::initialize_trim(double pitch,double stabilizer_rad,double flaps){
    flap_incidence_=tail_trim_.follow(saturate(flaps));
    tail_incidence_rad_=stabilizer_rad+flap_incidence_;
    // At air-start the FDM and control system have already balanced the
    // aircraft with its actual stores. Start both hinges at that incidence,
    // otherwise the first servo stroke injects an artificial pitch pulse.
    const double incidence=(spec_.canard?1.:-1.)*std::clamp(pitch,-1.,1.)*elevator_stop;
    for(auto& wing:lifting_){
        if(spec_.elevons()){
            wing.flap.angle=-pitch*spec_.plan.flap_angle*radians*delta_inner_pitch;
            wing.aileron.angle=-pitch*delta_outer_stop*delta_outer_pitch;
        }else{
            wing.elevator.angle=incidence;
            if(devices_.flapped())wing.flap.angle=saturate(flaps)*spec_.plan.flap_angle*radians;
            if(devices_.drooped())wing.slat.angle=-devices_.nose_stop()*std::sqrt(saturate(flaps));
        }
    }
}

void Hinge::drive(double demand,double stop,double max_rate,double inertia,double capacity,
                  double supply,double integrity,double restoring,double flow_angle) {
    pressure=saturate(supply);
    // Broken bearing paths can jam under a load. A pressure loss alone
    // instead lets the aerodynamic moment drive the unpowered servo.
    jammed|=integrity<.21;
    const double goal=std::clamp(demand,-stop,stop),from=driven?asked:std::clamp(angle,-stop,stop);
    asked=goal;driven=true;
    const double available=capacity*pressure*integrity;
    const double max_speed=max_rate*std::sqrt(pressure);
    const double damping=2.*inertia*53.;
    const double h=fixed_dt*.25;
    for(int i=0;i<4;++i){
        // The demand moves through the step like everything else here, which
        // starts each part from its first instant.
        const double command=std::lerp(from,goal,i*.25);
        const double speed=std::clamp(51.*(command-angle),-max_speed,max_speed);
        const double resist=restoring*std::sin(angle-flow_angle);
        const double valve=damping*(speed-rate)+resist;
        torque=std::clamp(valve,-available,available);
        moment=-resist;
        if(jammed){rate=0.;power=0.;continue;}
        const double leak=inertia*(8.+(1.-pressure)*25.);
        rate=(rate+h*(moment+torque)/inertia)/(1.+h*leak/inertia);
        rate=std::clamp(rate,-max_rate*1.7,max_rate*1.7);
        angle=std::clamp(angle+rate*h,-stop,stop);
        if((angle==stop && rate>0.) || (angle==-stop && rate<0.))rate=0.;
        power=std::abs(rate*torque);
    }
}

Vec LiftingSurface::offset(const Planform& plan,Vec p) const {
    const auto displacement=[&](double x,double z){
        const auto rib=plan.at(x);
        const auto slot=index_at(plan,x);
        const int i=std::min(section_count-1,int(slot));
        const double chord=std::clamp((z-rib.leading)/rib.chord(),-.28,1.28);
        const auto& a=edge[i];const auto& b=edge[i+1];
        return mix(mix(a.front,a.rear,chord),mix(b.front,b.rear,chord),slot-i);
    };
    const double x=std::abs(p.x);
    const auto& bay=plan.reinforced;
    const double d=std::abs(x-bay.span);
    if(bay.half>0. && d<bay.half+bay.blend){
        // The reinforced bay, hinge and strut translate together.
        // Across the neighbouring rib interval the rest of the wing
        // transitions back to the local bending and twist solution.
        return mix(displacement(bay.span,bay.aft),displacement(x,p.z),
                   smooth(bay.half,bay.half+bay.blend,d));
    }
    return displacement(x,p.z);
}

Vec Structure::surface_point(int side,Vec p,double fraction,double angle,double flap_section) const {
    const auto& plan=spec_.plan;
    const auto& wing=lifting_.at(side);
    const double x=std::abs(p.x);
    const auto warped=[&](Vec v){return v+wing.offset(plan,v);};
    const auto pivot=[&](double r){return warped(plan.at(r).point(side,fraction));};
    const Vec position=warped(p);
    if(std::abs(angle)<1.e-9)return position;
    const auto center=pivot(x);
    const double h=.006*spec_.span_m;
    const auto axis=(pivot(x+h)-pivot(x-h)).normalized()*(side?1.:-1.);
    const Vec arm=position-center;
    double travel=0.;
    if(plan.slot.split>0. && flap_section>=plan.hinge){
        const bool vane=flap_section<plan.slot.split;
        travel=std::sin(angle)*plan.at(x).chord()*(vane?plan.slot.vane_track:plan.slot.main_track);
        if(vane)angle*=plan.slot.vane_ratio;
    }
    const double c=std::cos(angle),s=std::sin(angle);
    return center+arm*c+axis.cross(arm)*s+axis*(axis.dot(arm)*(1.-c))+Vec{0.,0.,travel};
}

void Structure::pod_loads(AeroCondition& aero) const {
    const auto& plan=spec_.plan;
    const double start=plan.ribs[0].span,tip=plan.ribs[plan.count-1].span;
    aero.pod_first_kg_m={};
    aero.pod_modal_kg={};
    for(int side=0;side<2;++side){
        const auto& tail=parts_[StabL+side];
        aero.tail_kg[side]=tail.active && !tail.detached?tail.mass:0.;
    }
    for(int i=0;i<spec_.engine_count;++i){
        const auto& pod=parts_[engine_part(i)];
        if(!pod.active || pod.detached || pod.parent<RootL || pod.parent>WingR ||
           parts_[pod.parent].detached)continue;
        const int side=pod.center.x>0.;
        const double arm=std::max(0.,std::abs(pod.center.x)-start);
        const double u=saturate(arm/(tip-start));
        const double phi=.5*u*u*(3.-u);
        aero.pod_first_kg_m[side]+=arm*pod.mass;
        aero.pod_modal_kg[side]+=phi*phi*pod.mass;
    }
}

void Structure::settle_wings(const FlightState& flight,Actuators controls,ElasticAirframe& elastic,double sweep){
    // Initial static equilibrium has the same hanging masses as the
    // subsequent steps. Publish the rails before recording frame zero.
    // No servo, wear, fuel or aerodynamic-history update is performed.
    pod_loads(controls.aero);
    elastic.equilibrate(flight,controls,wing_integrity());
    for(int side=0;side<2;++side)frame_rails(side,elastic.state(),sweep);
}

void Structure::frame_rails(int side,const ElasticState& response,double sweep) {
    const Planform& plan=spec_.plan;
    auto& rail=lifting_[side].edge;
    const auto& mode=response.wing[side];
    const double start=plan.ribs[0].span,tip=plan.ribs[plan.count-1].span;
    const double sweep_angle=spec_.sweep_range*radians*saturate(sweep);
    const double sine=std::sin(sweep_angle),cosine=std::cos(sweep_angle);
    const auto pivot=plan.ribs[0].point(side,.304);
    const double sign=side?1.:-1.;
    for(int j=0;j<=section_count;++j){
        const double x=span_at(plan,j);
        const auto rib=plan.at(x);
        const double u=saturate((x-start)/(tip-start)),u2=u*u;
        const double rise=.5*u2*(3.-u)*mode.bend_m+u2*(5.6-6.6*u)*mode.second_m;
        const double angle=u2*mode.twist_rad;
        auto& edge=rail[j];
        auto section=[&](int id,int k){
            WingEdge value;
            const auto& part=parts_[id];
            if(part.detached){value.skin=value.hinge=0.;return value;}
            const auto& paths=continuity_[id];
            const auto turn=[&](Vec p,int index){
                const auto& n0=nodes_[begin_[id]+4*k+index];
                const auto& n1=nodes_[begin_[id]+4*k+index+1];
                Vec residual{};
                int live=0;
                if(n0.connected){residual+=n0.pos-n0.base;++live;}
                if(n1.connected){residual+=n1.pos-n1.base;++live;}
                if(live)residual=residual/double(live);
                const double arm=p.z-(rib.leading+.383*rib.chord());
                auto point=p+residual+Vec{0.,rise-arm*std::sin(angle),arm*(std::cos(angle)-1.)};
                const auto r=point-pivot;
                return pivot+Vec{cosine*r.x-sign*sine*r.z,r.y,sign*sine*r.x+cosine*r.z}-p;
            };
            value.front=turn(rib.point(side,0),0);
            value.rear=turn(rib.point(side,1),2);
            const double front=.5*(paths[4*k]+paths[4*k+1]);
            const double rear=.5*(paths[4*k+2]+paths[4*k+3]);
            value.skin=saturate((.573*front+.427*rear)*part.mount/(sound_*sound_));
            value.hinge=saturate(rear*part.mount/(sound_*sound_));
            return value;
        };
        if(j<split)edge=section(RootL+side,j);
        else if(j>split)edge=section(WingL+side,j-split);
        else{
            edge=section(RootL+side,split);
            if(!parts_[WingL+side].detached){
                const auto tip_base=section(WingL+side,0);
                edge.front=(edge.front+tip_base.front)*.5;
                edge.rear=(edge.rear+tip_base.rear)*.5;
                edge.skin=.5*(edge.skin+tip_base.skin);
                edge.hinge=.5*(edge.hinge+tip_base.hinge);
            }
        }
    }
}

double Structure::aileron_rate(int side)const{
    double rate=0.,total=0.;
    for(int i=0;i<ailerons_.count();++i)total+=ailerons_.segment(i).volume;
    for(int i=0;i<ailerons_.count();++i)rate+=ailerons_.segment(i).volume/total*std::abs(aileron(side,i).rate);
    return rate;
}

double Structure::leading_angle(int side,double span)const{
    return devices_.nose_at(span)?lifting_[side].slat.angle:0.;
}

double Structure::trailing_angle(int side,double span)const{
    const int surface=ailerons_.at(span);
    return surface>=0?aileron(side,surface).angle:spec_.plan.flap_at(span)?lifting_[side].flap.angle:0.;
}

// Outer ailerons are taken out of use at speed, where they would twist the
// wing instead of rolling it.
void Structure::lock_ailerons(const FlightState& f,const Actuators& a){
    for(int i=0;i<ailerons_.count();++i){
        const auto& s=ailerons_.data().segment[i];
        if(!s.locks())continue;
        for(int way=0;way<2;++way){
            auto& lock=locks_[i][way];
            const double limit=way?s.lock_down:s.lock_up,below=way?s.free_down:s.free_up;
            lock.held=!(s.flaps_free && a.flaps>.01) && (limit<=0. || f.cas_mps>(lock.held?below:limit));
            const double step=locks_set_?fixed_dt/s.lock_s:1.;
            lock.shut=std::clamp(lock.held?lock.shut+step:lock.shut-step,0.,1.);
        }
    }
    locks_set_=true;
}

// Drives the upper surface panels of one wing and returns whether any is up.
// The same loaded angle moves the skin, the air over the wing, the contact
// shape and the oil in the lines.
bool Structure::raise_panels(int side,const Actuators& a,const FlightState& f,const SystemsState& sys,double sweep,
                             const std::array<double,2>& bearing,HighLiftWing::Losses& losses){
    auto& wing=lifting_[side];
    const auto& set=spoilers_.data();
    const double q=std::clamp(f.qbar_pa,0.,425000.),tas=std::max(12.,f.tas_mps);
    const double drop=side?a.roll:-a.roll; // right roll lowers the right wing
    const auto line=[&](int feed){
        const double pressure=feed==SpoilerPanel::electric?(sys.powered?1.:0.):
            feed==SpoilerPanel::either?std::max(sys.hydraulic[0],sys.hydraulic[1]):sys.hydraulic[feed];
        return saturate((pressure-.08)/.85);
    };
    std::array<double,SpoilerSet::most> angles{};
    wing.panel_torque={};
    wing.panel_drag.fill(0.);
    bool any=false;
    for(int i=0;i<set.count;++i){
        auto& hinge=wing.spoiler[i];
        const double goal=set.demand(i,drop,a.speed_brake,f.wow,sweep,a.roll_direct);
        if(goal<=0. && hinge.angle<=0. && hinge.rate<=0. && hinge.asked<=0.)continue;
        const auto& panel=spoilers_.panel(i);
        double flow=0.;
        for(int k=0;k<section_count;++k){
            const auto& strip=wing.strip[k];
            flow+=panel.part[k]*(strip.valid?std::min(32.,strip.airflow.z*strip.airflow.z/(tas*tas)):1.);
        }
        const double load=SpoilerWake::spring*panel.normal2*panel.area*panel.chord;
        hinge.drive(goal,set.panel[i].most(),set.rate,panel.inertia,panel.torque,line(set.panel[i].feed),
                    bearing[panel.outboard],q*flow*load,0.);
        if(hinge.angle<0.){hinge.angle=0.;hinge.rate=std::max(0.,hinge.rate);}
        angles[i]=hinge.angle;
        wing.panel_torque[panel.outboard]+=hinge.torque;
        if(hinge.angle<=0.)continue;
        any=true;
        const double push=SpoilerWake::pressure(hinge.angle)*panel.area*std::sin(hinge.angle)*
                          panel.normal2*std::sqrt(panel.normal2);
        for(int k=0;k<section_count;++k)wing.panel_drag[k]+=push*panel.part[k]*(1.-wing.trailing_loss[k]);
    }
    if(!any)return false;
    losses=spoilers_.losses(angles);
    for(int k=0;k<section_count;++k){
        const double left=1.-wing.trailing_loss[k];
        losses[k].cut*=left;losses[k].flap*=left;
    }
    return true;
}

void Structure::aerodynamics(const FlightState& f,const SystemsState& sys,const ElasticState& flex,
                            Actuators& a,const AirGradient& gradient,double sweep) {
    wind_gradient_=gradient;
    const auto& plan=spec_.plan;
    const double width=spec_.span_m;
    const double q=std::clamp(f.qbar_pa,0.,425000.);
    const double area=spec_.area_m2;
    const double tas=std::max(12.,f.tas_mps);
    const double base=f.alpha_deg;
    const double cl=plan.lift(base);
    const double sweep_rad=sweep*spec_.sweep_range*radians;
    const double projection=std::cos(sweep_rad);
    const double lever=std::clamp(1.-.325*(1.-projection),.44,1.);
    const double lift_fraction=ElasticAirframe::wing_fraction(spec_);
    const double flap_stop=plan.flap_angle*radians;
    const bool elevons=spec_.elevons();
    // Segments that turn further than the lever says, weighted by chord.
    const double turned=devices_.flapped()?devices_.data().flap.angle/flap_stop:1.;
    const bool flagon=spec_.id=="Su-15TM";
    // The F-5E spring stop follows the gear linkage. More force on the stick
    // overrides the stop (T.O. 1F-5E-1, aileron limiter).
    const double gear_stop=ailerons_.data().gear_stop;
    const double linkage=a.overrule?1.:gear_stop*(1.+saturate(a.gear)*(1./gear_stop-1.));
    lock_ailerons(f,a);
    const auto& raised=spoilers_.data();
    const double rudder_stop=.417;
    // The nose device moves with the flap lever, most of its way with the
    // first part of it. An automatic one also follows the incidence.
    const double scheduled=devices_.schedule(base,q,f.mach);
    const double leading=devices_.drooped()?std::max(std::sqrt(saturate(a.flaps)),scheduled):0.;
    const double alpha=base*radians,beta=f.beta_deg*radians;
    // Numerical guards on reduced rates must never create a headwind.
    const Vec air=Vec{std::sin(beta),-std::sin(alpha)*std::cos(beta),
                     -std::cos(alpha)*std::cos(beta)}*f.tas_mps;
    const Vec angular{f.q_rad_s,-f.r_rad_s,-f.p_rad_s};
    auto& aero=a.aero;
    const double system_drag=std::max(0.,aero.drag-.081*(2.-wing_integrity()[0]-wing_integrity()[1]));
    const double system_yaw=aero.yaw_bias-.022*(wing_integrity()[0]-wing_integrity()[1]);
    // The centrebody continues to generate lift after an outer panel
    // departs. Venting the pressure shell reduces only its own contribution.
    double body=0.,whole=0.;
    for(int i:{Keel,Nose,Tail}){
        const auto& part=parts_[i];
        const double projected=4.*part.half.x*part.half.z;
        whole+=projected;
        if(!part.detached)body+=std::max(0.,projected*(1.-missing(i))-part.opened_m2);
    }
    aero.lift=(1.-lift_fraction)*body/std::max(.01,whole);
    aero.roll_bias=aero.lift_delta=aero.roll_delta=aero.side_delta=0.;
    aero.drag=system_drag;
    aero.yaw_bias=system_yaw;
    const double carrier=surface_share(Tail);
    const double support[2]={carrier*surface_share(StabL),carrier*surface_share(StabR)};
    if(!elevons)aero.tail=.5*(support[0]+support[1]);
    aero.pitch_damping=.243+.757*aero.tail;
    flap_incidence_=elevons || !devices_.flapped()?0.:tail_trim_.follow(saturate(
        .5*(lifting_[0].flap.angle+lifting_[1].flap.angle)/(plan.flap_angle*radians)));
    tail_incidence_rad_=sys.trim_incidence+flap_incidence_;
    double effective_pitch=0.,effective_yaw=0.,roll=0.,weight=0.;
    double live_roll=0.,area_loss=0.,pitch_shift=0.,weighted_flap=0.;
    double flap_pitch=0.,tail_flow=0.; // moment and tail downwash of the high-lift devices
    double root_load[2]{};
    const double start=plan.ribs[0].span,tip=plan.ribs[plan.count-1].span;
    // Baseline lift, static incidence and angular-rate derivatives are
    // already in the aircraft polar. Add only the local change from the
    // centre wind. Retain the same load at its own material station.
    gust_normal_.fill(0.);
    for(int id:{Nose,Keel,Tail,StabL,StabR}){
        const auto& piece=parts_[id];
        if(!piece.active || piece.detached)continue;
        const auto arm=piece.center-f.mass_center;
        const auto change=gradient.at(arm);
        if(change.squared()<1.e-18)continue;
        const double stock=std::max(0.,4.*piece.half.x*piece.half.z*(1.-missing(id))-piece.opened_m2);
        const bool tail=id==StabL || id==StabR;
        const double share=tail?.097*surface_share(id):(1.-lift_fraction)*stock/std::max(.01,whole);
        const Vec baseline=air+angular.cross(arm);
        auto loading=[&](Vec v){
            const double angle=std::atan2(-v.y,-v.z);
            const double cn=tail?2.*std::numbers::pi*std::sin(angle)/
                (1.+2.*piece.half.z/std::max(.05,piece.half.x)):plan.lift(angle/radians);
            return cn*std::clamp(v.squared()/(tas*tas),0.,3.);
        };
        const double delta=share*(loading(baseline-change)-loading(baseline));
        aero.lift_delta+=delta;
        aero.roll_delta-=delta*arm.x/width;
        pitch_shift-=delta*arm.z/plan.mean_chord;
        gust_normal_[id]=delta*q*area;
    }
    pod_loads(aero);
    aero.twist_torque_nm={};
    aero.sectional=true;
    const auto circuit=[&](int side){
        return saturate((std::max(sys.hydraulic[side],sys.hydraulic[1-side]*.791)-.08)/.85);
    };
    const double ram_pressure[2]={circuit(0),circuit(1)};
    const bool stabilators=spec_.twin_fin || flagon || raised.tail_roll>0.;
    const auto stabilator_lift=[&](int side){
        const auto& p=parts_[StabL+side];
        if(!p.active || p.detached)return 0.;
        if(raised.tail_roll>0.){
            const auto tail=horizontal(*this,side);
            return tail.area/area*tail.slope()*std::sin(lifting_[side].elevator.angle);
        }
        const double slope=2.*std::numbers::pi/(1.+2.*p.half.z/std::max(.05,p.half.x));
        return .097*slope*std::sin(lifting_[side].elevator.angle);
    };
    // Support of the moving surfaces on both sides of the seam of each wing.
    std::array<std::array<double,2>,2> bearing{};
    const auto supported=[&](int side){
        const auto& wing=lifting_[side];
        double inner=0.,outer=0.;
        for(int j=0;j<=section_count;++j){
            const double ribs=wing.edge[j].hinge;
            if(j<=split)inner+=ribs/ring_count;
            if(j>=split)outer+=ribs/ring_count;
        }
        for(int i=0;i<section_count;++i)(i<split?inner:outer)-=wing.trailing_loss[i]/split;
        inner=saturate(inner);outer=saturate(outer);
        if(parts_[WingL+side].detached)outer=0.;
        bearing[side]={inner,outer};
    };
    // Both wings raise their panels before either is integrated, since a
    // panel on one wing also changes the flow over the other.
    std::array<HighLiftWing::Losses,2> spoiled{};
    bool spoiling=false;
    for(int side=0;side<2;++side){
        frame_rails(side,flex,sweep);
        supported(side);
        if(spoilers_.count())spoiling|=raise_panels(side,a,f,sys,sweep,bearing[side],spoiled[side]);
    }
    for(int side=0;side<2;++side){
        auto& wing=lifting_[side];
        const double sign=side?1.:-1.;
        const double port=-sign;
        const double supply=ram_pressure[side];
        const auto [inner,outer]=bearing[side];
        const double root=parts_[RootL+side].integrity();
        double leading_support=0.;
        for(int i=0;i<section_count;++i)leading_support+=(1.-wing.leading_loss[i])/section_count;
        const double mass=spec_.dry_mass;
        // Equivalent area, chord and mass moment of each moving surface.
        // The actuator can be overpowered by aerodynamic hinge moment.
        const auto drive=[&](Hinge& device,double value,double stop,double speed,double support,
                             double share,double chord,double pressure,double wind){
            const double local_area=area*share;
            const double length=plan.mean_chord*chord;
            const double inertia=std::max(.069,mass*share*.104*length*length*.326);
            const double hinge=local_area*length;
            const double torque=hinge*(spec_.limit_g<4.?2510.:5120.);
            device.drive(std::clamp(value,-1.,1.)*stop,stop,speed,inertia,torque,
                         pressure,support,q*hinge*.116,wind);
        };
        // Integrate the moving chord about its hinge. The hydraulic ram
        // is sized for the nominal installation, while aerodynamic hinge
        // moment depends on surviving surface, pressure and actual angle.
        std::array<double,AileronSet::most> aileron_volume{},aileron_inertia{};
        for(int i=0;i<ailerons_.count();++i)for(int k=0;k<section_count;++k){
            const double cover=ailerons_.segment(i).cover[k];
            if(cover<=0.)continue;
            const double x=span_at(plan,k),y=span_at(plan,k+1);
            const double chord=(1.-ailerons_.data().segment[i].hinge)*plan.at(.5*(x+y)).chord();
            const double stock=(y-x)*cover*chord*(1.-wing.trailing_loss[k]);
            aileron_volume[i]+=stock*chord;
            aileron_inertia[i]+=stock*chord*chord*(mass/area)*.104/3.;
        }
        // The A-series IDF has a drooping outboard roll surface. The
        // inner ram provides the camber reference. The outer ram remains
        // subject to its own support, rate, pressure and moment limits.
        const double inner_command=elevons?port*delta_inner_roll*a.roll-delta_inner_pitch*a.pitch:a.flaps;
        if(elevons || !devices_.flapped())
            drive(wing.flap,elevons?inner_command:0.,flap_stop,elevons?1.65:.189,inner,.059,
                  elevons?1.-plan.hinge:.292,supply,.041*alpha);
        else{
            // The air on the flap itself works against the drive. A drive
            // that is overpowered gives way and the flap blows back.
            const double at=std::max(.02,wing.flap.angle);
            double load=0.;
            for(int k=0;k<section_count;++k){
                const auto& strip=wing.strip[k];
                const double ratio=strip.valid?std::min(32.,strip.airflow.z*strip.airflow.z/(tas*tas)):1.;
                load+=devices_.load(k,at*turned,strip.valid?strip.incidence:base).hinge*ratio*(1.-wing.trailing_loss[k]);
            }
            wing.flap.drive(saturate(a.flaps)*flap_stop,flap_stop,.189,devices_.flap_inertia(),devices_.flap_torque(),
                            supply,inner,q*load/std::sin(at),0.);
        }
        const double droop=spec_.id=="F-CK-1A"?.58*std::clamp(wing.flap.angle,0.,flap_stop):0.;
        const double drop=ailerons_.travel(port*a.roll);
        wing.aileron_torque={};
        double roll_watts=0.;
        std::array<double,AileronSet::most> turn{}; // angle of each surface as a share of its travel
        for(int i=0;i<ailerons_.count();++i){
            const auto& s=ailerons_.data().segment[i];
            const auto& p=ailerons_.segment(i);
            auto& hinge=i==ailerons_.last()?wing.aileron:wing.inner_aileron[i];
            const double up=linkage*s.up,down=linkage*s.down;
            const double stop=drop<0.?up:down;
            const double free=1.-locks_[i][drop>=0.].shut;
            const double demand=elevons?(port*delta_outer_roll*a.roll-delta_outer_pitch*a.pitch)*delta_outer_stop:
                std::clamp(drop*stop*free+droop,-up,down);
            hinge.drive(demand,std::max(up,down),demand<hinge.angle?s.rate_up:s.rate_down,
                std::max(.069,aileron_inertia[i]),p.torque,supply,p.outboard?outer:inner,
                q*aileron_volume[i]*.84,.078*alpha);
            turn[i]=(hinge.angle-droop)/stop;
            wing.aileron_torque[p.outboard]+=hinge.torque;
            roll_watts+=hinge.power;
        }
        // The full stroke takes the same time on every type, a fit.
        drive(wing.slat,-leading,devices_.nose_stop(),.75*devices_.nose_stop(),root*leading_support,.043,.113,supply,-.069*alpha);
        const int fin=spec_.twin_fin?FinL+side:FinL;
        const double differential=raised.tail_roll>0.?raised.tail_roll/elevator_stop:
            flagon?.158:spec_.twin_fin && spec_.role!=Role::transport?.207:0.;
        // A forward all-moving surface develops a nose-up couple at the
        // opposite incidence to an aft stabilator. Keep its hinge state
        // physical and apply the arm sign when returning pilot authority.
        const double arm_sign=spec_.canard?1.:-1.;
        if(!elevons)drive(wing.elevator,arm_sign*a.pitch+port*differential*a.roll,elevator_stop,1.57,
              parts_[StabL+side].integrity(),.097,.443,supply,.028*alpha);
        // A single fin has one shaft. Two equal-area rams share its torque
        // even when supply pressures differ. Mirror the solved state to
        // both telemetry rails, which each account for half of its work.
        if(spec_.twin_fin || side==0){
            const double feed=spec_.twin_fin?supply:.5*(ram_pressure[0]+ram_pressure[1]);
            drive(wing.rudder,a.yaw,rudder_stop,1.46,parts_[fin].integrity(),.039,.241,feed,.074*beta);
        }else wing.rudder=lifting_[0].rudder;
        wing.actuator_watts=roll_watts+wing.flap.power+wing.slat.power+
                            wing.elevator.power+wing.rudder.power*(spec_.twin_fin?1.:.5);
        for(int i=0;i<spoilers_.count();++i)wing.actuator_watts+=wing.spoiler[i].power;
        const auto flap=elevons?0.:std::clamp(wing.flap.angle/flap_stop,0.,1.);
        if(elevons){
            const double fore=wing.flap.angle/flap_stop;
            const double aft=wing.aileron.angle/delta_outer_stop;
            effective_pitch-=.5*(fore*inner+aft*outer)/(delta_inner_pitch+delta_outer_pitch);
        }else effective_pitch+=.5*support[side]*arm_sign*wing.elevator.angle/elevator_stop;
        // Differential stabilators also contribute a roll couple. The
        // symmetric component is already included in the pitch derivative.
        if(stabilators && aero.tail>=1.)
            aero.roll_delta-=stabilator_lift(side)*parts_[StabL+side].center.x/width;
        // Account for each remaining fin independently. The FDM table
        // describes the intact aircraft, including the destabilizing
        // forebody. Subtract only the absent fin's force and moment.
        // Use the local transverse airspeed, including roll and yaw rates.
        const auto& vertical=parts_[fin];
        const Vec arm=vertical.center;
        const double live=fin_support(fin);
        const double removed=.5*(1.-live);
        effective_yaw+=.5*live*wing.rudder.angle/rudder_stop;
        const Vec free_stream=air+angular.cross(arm-f.mass_center);
        const Vec variation=gradient.at(arm-f.mass_center);
        if(live>0. && variation.squared()>1.e-18){
            auto force=[&](Vec v){
                const double angle=std::atan2(v.x,std::max(1.,std::hypot(v.y,v.z)));
                const double ratio=std::clamp(v.squared()/(tas*tas),0.,3.);
                return -.201*ratio*std::tanh((.62*angle+.147*wing.rudder.angle/rudder_stop)/.201);
            };
            const double delta=.5*live*(force(free_stream-variation)-force(free_stream));
            aero.side_delta+=delta;
            aero.roll_delta+=delta*(arm.y-f.mass_center.y)/width;
            aero.yaw_bias-=delta*(arm.z-f.mass_center.z)/width;
        }
        if(removed>0.){
            const auto local=free_stream;
            const double local_beta=std::atan2(local.x,std::max(1.,std::hypot(local.y,local.z)));
            const double ratio=std::clamp(local.squared()/(tas*tas),0.,3.);
            const double side_force=.201*std::tanh(.62*local_beta/.201);
            const double relief=removed*ratio*side_force;
            // The torn edge adds form drag at the original span station.
            // Subtract the induced component of the absent surface.
            const double base_area=4.*vertical.half.x*vertical.half.z;
            const double count=spec_.twin_fin?2.:1.;
            const double drag=removed*ratio*(.52*count*base_area/area-
                side_force*std::sin(local_beta));
            aero.side_delta+=relief;
            aero.roll_delta+=relief*arm.y/width;
            aero.yaw_bias+=(drag*arm.x-relief*arm.z)/width;
            aero.pitch_bias-=drag*arm.y/std::max(.05,plan.mean_chord);
            aero.drag+=std::max(0.,drag);
        }
        weighted_flap+=.5*flap*inner;
        wing.normal=wing.drag=wing.fraction=wing.moment=wing.control=0.;
        double total=0.,outer_arm=0.,rolled=0.;
        for(int k=0;k<section_count;++k){
            auto& strip=wing.strip[k];
            const double x=span_at(plan,k),y=span_at(plan,k+1),mid=.5*(x+y);
            const auto rib=plan.at(mid);
            strip.span=mid;
            strip.area=(y-x)*rib.chord();
            total+=strip.area;
            double cover=0.;
            for(int i=0;i<ailerons_.count();++i)cover+=ailerons_.segment(i).cover[k];
            outer_arm+=strip.area*mid*(plan.fixed_tip?spoilers_.roll_cover(k):cover);
        }
        // Jet momentum over this side's flap, debited from its own engine.
        double jet=0.;
        if(flagon){
            const auto& line=sys.intake[side];
            jet=line.bleed_kg_s*line.jet_speed_mps/(.5*area*std::max(185.,q));
        }
        // A thin jet reattaches the flap before it adds circulation. The
        // momentum that does so is a fit to trailing edge blowing at 45 deg.
        constexpr double reattaching=.015;
        const double nose_angle=-wing.slat.angle;
        const double nose_held=scheduled*devices_.nose_stop();
        std::array<HighLiftWing::Setting,section_count> settings;
        for(int k=0;k<section_count;++k){
            const auto& strip=wing.strip[k];
            const double left=strip.valid?strip.fraction:1.,nose=1.-wing.leading_loss[k];
            settings[k]={elevons?0.:left*std::max(0.,wing.flap.angle)*turned*(1.-wing.trailing_loss[k]),
                         left*nose*nose_angle,left*nose_held,jet/reattaching};
        }
        const auto bent=devices_.camber(settings,spoiling?&spoiled[side]:nullptr,spoiling?&spoiled[1-side]:nullptr);
        for(int k=0;k<section_count;++k){
            auto& strip=wing.strip[k];
            const bool outboard=k>=split;
            const auto [rest,center,axis,normal,chord,loss,surviving,centre_shift]=
                surface_strip(*this,side,k,strip.span,strip.area);
            const double dz=std::hypot(axis.x,axis.z);
            const double twist=std::atan2(-axis.y,std::max(.05,dz));
            const double eta=strip.span/(width*.5);
            // The shape is the one at the end of this step.
            const double local_up=strip.valid?std::clamp((center.y-strip.previous)/fixed_dt,-19.,19.):0.;
            strip.previous=center.y;
            strip.point=center;
            strip.velocity=std::lerp(strip.velocity,local_up,-std::expm1(-fixed_dt/.042));
            strip.airflow=air+angular.cross(center-f.mass_center)+Vec{0.,strip.velocity,0.}
                         -gradient.at(center-f.mass_center);
            double wash=0.;
            const double local_speed=std::max(0.,-strip.airflow.z);
            if(spec_.units[0].paired){
                const double rho=f.static_pressure_pa/(287.05*std::max(150.,273.15+f.static_air_c));
                const double width=span_at(plan,k+1)-span_at(plan,k);
                for(int i=side;i<spec_.engine_count;i+=2){
                    const auto& motor=spec_.units[i];
                    if(!motor.paired || parts_[engine_part(i)].detached)continue;
                    const auto hub=motor.point+wing.offset(plan,motor.point);
                    wash+=paired_wash(hub,motor.diameter,f.engines[i].thrust_n,
                                     center,width,local_speed,rho);
                }
                strip.airflow.z-=wash;
            }
            const double through=-strip.airflow.dot(normal);
            // The lift table is for a chord-normal section. Spanwise
            // flow is already handled by the body/fin sideslip model;
            // it cannot count a second time as headwind or dynamic head.
            // Keep the sign in reverse flow and the local twist under load.
            const double forward=-strip.airflow.dot(axis.normalized());
            const double section_speed2=through*through+forward*forward;
            const double local_angle=section_speed2>.0001?std::atan2(through,forward)/radians:0.;
            const double static_dihedral=std::atan2(
                plan.at(span_at(plan,k+1)).height-plan.at(span_at(plan,k)).height,
                span_at(plan,k+1)-span_at(plan,k));
            // Use the velocity of *this* strip, including body roll. Leave
            // the reference pitch-rate and dihedral terms in the rigid FDM.
            const double reference=f.q_rad_s*rest.z/(tas*radians)
                +sign*std::sin(static_dihedral)*f.beta_deg;
            const double incidence=base+std::remainder(local_angle-base-reference,360.);
            // The flow leaves the nose at the angle it meets there, which
            // flaps raise and a drooped or slotted nose lowers.
            const auto& shape=bent[k];
            const double stall=spec_.critical_aoa_deg-6.7*loss-eta*eta*1.43-7.4*wing.leading_loss[k];
            const double separation=smooth(stall-5.,stall+6.,std::abs(local_angle+shape.shift));
            const double attached=1.-separation;
            const double convective=chord/std::max(1.,std::sqrt(section_speed2))*(attached<strip.attached?3.1:5.4);
            if(!strip.valid)strip.attached=attached;
            strip.attached+=(-std::expm1(-fixed_dt/std::max(.009,convective)))*(attached-strip.attached);
            strip.valid=true;
            strip.twist=twist;
            strip.incidence=local_angle;
            strip.fraction=surviving;
            const double slope=std::clamp(normal.y,.0,1.);
            const double flow=std::min(wash>0.?32.:1.74,
                section_speed2/std::max(.0001,f.tas_mps*f.tas_mps));
            const double scale=surviving*slope*lever;
            const double w=strip.area/total;
            const double lift_weight=lift_fraction*.5*w;
            const double ratio=center.x/width;
            const double missing=1.-surviving;
            const double clean_cl=plan.lift(incidence);
            const double inboard_edge=span_at(plan,k),outboard_edge=span_at(plan,k+1);
            // Equivalent incidence of the trailing edge that moves for roll, the
            // share of the strip it takes up and where its lift acts.
            double turned_rad=0.,moving=0.,hinge_line=plan.hinge;
            if(outboard || !elevons){
                double line=0.;
                for(int i=0;i<ailerons_.count();++i){
                    const auto& p=ailerons_.segment(i);
                    if(p.cover[k]<=0.)continue;
                    const double actual=i==ailerons_.last()?wing.aileron.angle:wing.inner_aileron[i].angle;
                    turned_rad+=p.effect*(actual*(1.-wing.trailing_loss[k])*p.cover[k]);
                    moving+=p.cover[k];
                    line+=p.cover[k]*ailerons_.data().segment[i].hinge;
                    rolled+=strip.area*strip.span*p.cover[k]*turn[i];
                }
                if(moving>0.)hinge_line=ailerons_.count()==1?ailerons_.data().segment[0].hinge:line/moving;
            }else{
                moving=saturate((outboard_edge-std::max(inboard_edge,plan.flap_start_m))/(outboard_edge-inboard_edge));
                turned_rad=ailerons_.segment(0).effect*(wing.flap.angle*(1.-wing.trailing_loss[k])*moving);
            }
            // Lift that the flap and the nose device add to this section.
            const double device_cl=devices_.lift(shape,incidence,stall)-clean_cl;
            const double couple=devices_.moment(shape,clean_cl+device_cl);
            const double control_cl=(1.+shape.growth)*(plan.lift(incidence+shape.shift+turned_rad/radians)-
                                                       plan.lift(incidence+shape.shift))*strip.attached;
            const double dynamic=.28*std::clamp(strip.attached-attached,-.6,.6)*cl;
            // Circulation beyond the attached flap from the same jet, after
            // Spence. Theory gives 3.54 in place of 3.31.
            double blowing=0.;
            if(jet>0. && !outboard && plan.flap_at(strip.span)){
                const double turning=std::sin(std::clamp(wing.flap.angle,0.,flap_stop));
                blowing=3.31*std::sqrt(jet)*turning*strip.attached*flow*(1.-wing.trailing_loss[k]);
            }
            const double local_delta=flow*(clean_cl+control_cl+device_cl)-cl+dynamic-.238*missing*cl+blowing;
            // Generalized torque on the same quadratic mode used by frame_rails.
            // Upward force aft of the shear centre twists the leading edge down.
            const double u=(strip.span-start)/(tip-start);
            const double pressure_chord=hinge_line+(1.-hinge_line)/3.;
            const double arm=(pressure_chord-.383)*chord;
            aero.twist_torque_nm[side]-=u*u*arm*q*area*lift_weight*scale*(flow*control_cl+blowing);
            // The devices load the quarter chord and turn the section about it.
            aero.twist_torque_nm[side]-=u*u*((.25-.383)*device_cl-couple)*chord*q*area*lift_weight*scale*flow;
            const double lift=scale*(cl+local_delta);
            const double loss_drag=missing*(.142+.074*std::abs(cl))+
                surviving*(.083*(1.-slope)+.38*twist*twist+.014*separation*loss);
            const auto flap_air=devices_.load(k,settings[k].flap,incidence,settings[k].blown);
            double flap_drag=flap_air.drag*flow/area*surviving;
            if(spoiling){
                flap_drag*=1.-std::min(1.,spoiled[side][k].flap);
                flap_drag+=wing.panel_drag[k]*flow/area*surviving;
            }
            const double drag=loss_drag*lift_weight+flap_drag;
            aero.lift+=lift_weight*scale;
            aero.lift_delta+=lift_weight*scale*local_delta;
            aero.roll_bias-=lift_weight*(scale*ratio-rest.x/width);
            aero.roll_delta-=lift_weight*scale*ratio*local_delta;
            aero.side_delta+=lift_weight*lift*normal.x;
            aero.yaw_bias+=drag*ratio;
            aero.drag+=drag;
            const double device_load=scale*flow*device_cl;
            pitch_shift-=lift_weight*((lift-device_load)*(center.z+centre_shift)-cl*rest.z)/plan.mean_chord;
            // The strip centre lies at .285 of the chord, the devices load .25.
            flap_pitch+=(lift_weight*(scale*flow*couple*chord-
                         device_load*(center.z-.035*chord+centre_shift-devices_.balance()))
                         +flap_drag*center.y)/plan.mean_chord;
            root_load[side]=k?root_load[side]:device_load;
            tail_flow+=.5*devices_.tail_wash(k)*device_load;
            // The incremental force acts on the deflected trailing edge.
            // The strip's original quarter-chord arm was already included
            // above. Apply only the distance between those pressure centres.
            if(elevons)pitch_shift-=lift_weight*scale*flow*control_cl*(pressure_chord-.285)*chord/plan.mean_chord;
            if(blowing>0.)pitch_shift-=lift_weight*scale*blowing*(.469-.285)*chord/plan.mean_chord;
            area_loss+=lift_weight*missing;
            wing.fraction+=w*surviving;
            const double local_lift=lift_weight*q*area*lift;
            strip.normal=local_lift;
            strip.drag=q*area*(drag+lift_weight*scale*(.014+plan.induced*lift*lift));
            strip.moment=local_lift*std::abs(center.x);
            wing.normal+=local_lift;wing.drag+=strip.drag;wing.moment+=strip.moment;
            if(outboard || !elevons){
                const double ratio_arm=strip.area*strip.span*(plan.fixed_tip?spoilers_.roll_cover(k):moving)/std::max(1.e-9,outer_arm);
                wing.control+=ratio_arm*scale*(.72+.28*strip.attached)*projection*(1.-wing.trailing_loss[k]);
            }
        }
        live_roll+=.5*wing.control;
        const double authority=wing.control;
        if(elevons)roll+=port*authority*(wing.flap.angle/flap_stop+wing.aileron.angle/delta_outer_stop)/
            (delta_inner_roll+delta_outer_roll);
        else if(ailerons_.count())roll+=port*authority*(ailerons_.count()==1?turn[0]:rolled/std::max(1.e-9,outer_arm));
        weight+=authority;
    }
    // The body between the wing roots carries what they pass on to it.
    for(const double load:root_load){
        const double share=.5*(1.-lift_fraction)*devices_.carry()*load;
        aero.lift_delta+=share;
        flap_pitch-=share*(plan.at(span_at(plan,0)).point(0,.25).z-devices_.balance())/plan.mean_chord;
    }
    a.roll=weight>.001?std::clamp(roll/weight,-1.,1.):0.;
    a.yaw=std::clamp(effective_yaw,-1.,1.);
    if(!elevons){
        // The aerodynamic table scales control authority by the surviving
        // fraction. Average only those servos still attached to the body.
        effective_pitch=aero.tail>1.e-9?effective_pitch/aero.tail:0.;
        // The load on each surface follows its own area, incidence and angle,
        // whole or damaged. A first scratch must not switch to another law.
        for(int side=0;side<2;++side){
            const auto tail=horizontal(*this,side);
            const double live=support[side];
            const double surface=tail.area/area;
            const double alpha_t=alpha-(tail.center.z>0.?downwash(spec_,cl):0.);
            const double baseline=surface*tail.slope()*std::sin(alpha_t);
            const double angle=lifting_[side].elevator.angle;
            // The two halves share the calibrated .078 elevator lift
            // derivative. Its symmetric part is applied by the table.
            // Surfaces that also roll the aircraft keep the lift slope
            // that sets their rolling moment while undamaged.
            const double own=stabilators?stabilator_lift(side):.5*.078*angle/elevator_stop;
            const double lever=(tail.center.z-devices_.balance())/plan.mean_chord;
            const double manual=2.*surface*tail.slope()*lever*sys.trim_incidence/SystemsState::elevator_power;
            effective_pitch-=.5*manual;
            const double control=own+.5*.078*manual;
            // The steady angle held against the flaps.
            const double held=surface*tail.slope()*flap_incidence_*(1.-.75*saturate((std::abs(f.alpha_deg)-30.)/20.));
            aero.lift_delta+=live*held;
            flap_pitch-=live*held*lever;
            // Flaps deepen the downwash. The polar knows only the clean wing.
            const double wash=tail.center.z>0.?-surface*tail.slope()*tail_flow:0.;
            aero.lift_delta+=live*wash;
            flap_pitch-=live*wash*lever;
            const double force=live*(baseline+control+wash+held);
            // Keep the local bearing load on the attached surface.
            if(live>0.)gust_normal_[StabL+side]+=force*q*area;
            if(aero.tail>=1.)continue;
            // The intact CL and Cm curves already contain both fixed
            // surfaces. Remove the missing static force at its own
            // station; JSBSim translates the result to the current CG.
            const double missing_lift=(1.-live)*baseline;
            aero.lift_delta-=missing_lift;
            pitch_shift+=missing_lift*tail.center.z/plan.mean_chord;
            aero.roll_delta-=force*tail.center.x/width;
        }
    }
    aero.tail_normal_n={gust_normal_[StabL],gust_normal_[StabR]};
    a.pitch=std::clamp(effective_pitch,-1.,1.);
    a.flaps=weighted_flap;
    aero.roll=live_roll;
    // The rest of the aircraft retains the old fitted non-wing fraction.
    // The strips now supply the wing term through roll_delta, even at stall.
    aero.roll_damping=.14;
    aero.pitch_bias+=std::clamp(pitch_shift,-.184,.184)+flap_pitch;
    aero.induced_scale=1./std::max(.26,(1.-.65*area_loss)*(.45+.55*projection*projection));
    aero.drag+=.014*(1.-projection)*std::max(.2,1.-f.mach*.63);
    aero_sampled_=true;
    last_sweep_=sweep;
}

double Structure::missing(int part)const{
    const double lost=removed_.at(part);
    return lost/std::max(.001,parts_[part].mass+lost);
}

std::vector<SkinLoss> Structure::take_skin(){
    std::vector<SkinLoss> result;
    result.swap(skin_loss_);
    return result;
}

// A local tear can isolate an arbitrary patch on either side of the
// nominal inner/outer panel split. Only connected material carries load.
// Cover thickness at which an intact section of the wing yields at the
// ultimate load of its own station.
double Structure::cover_gauge(const Rib& rib,const SectionMaterial& mat)const{
    constexpr double ultimate=1.5,thinnest=.0010;
    // The same box as size_joints() gives the root, with its middle at .383 of
    // the chord and the lift at a quarter of it.
    constexpr double wide=.48,deep=.79,ahead=.133;
    const auto& ribs=spec_.plan.ribs;
    const auto& first=ribs[0];const auto& last=ribs[spec_.plan.count-1];
    const double length=std::max(.1,last.span-first.span),u=(rib.span-first.span)/length;
    const double root=ElasticAirframe::design_moment(spec_);
    // A designer gives every station the metal for bending, shear and twist
    // at once. Sweep puts the lift outboard of a station behind its box, the
    // quarter chord puts it ahead.
    const double moment=root*outboard_moment(u);
    const double shear=root/length*1.5*(std::acos(saturate(u))-saturate(u)*std::sqrt(1.-saturate(u)*saturate(u)));
    const double sweep=((last.leading+.25*last.chord())-(first.leading+.25*first.chord()))/length;
    const double twist=std::abs(moment*sweep-shear*ahead*rib.chord());
    const double depth=std::max(1.e-3,rib.depth),chord=std::max(1.e-3,rib.chord());
    const double normal=moment/(depth*chord),across=shear/(2.*depth)+twist/(2.*wide*chord*deep*depth);
    return std::max(thinnest,ultimate/mat.yield*std::sqrt(normal*normal+3.*across*across));
}

void Structure::prune_span(int side,bool reload){
    auto& w=lifting_[side];
    const auto& plan=spec_.plan;
    const auto material_row=[&](const auto& node){
        // Both modules have a ring on the same geometric seam. Each
        // end of a tie must bear on material in its own module. A
        // rounded span alone can leave the outer ring attached to
        // an inner cell when its own stock has entirely departed.
        const int row=int(index_at(plan,std::abs(node.base.x))*5.);
        if(node.part==RootL+side)return std::clamp(row,0,span_cells/2-1);
        if(node.part==WingL+side)return std::clamp(row,span_cells/2,span_cells-1);
        return std::clamp(row,0,span_cells-1);
    };
    std::array<bool,patch_count> reachable{};
    std::array<int,patch_count> queue{};
    int n=0;
    // A flap can remain bolted to its own hinge, but cannot transmit
    // spanwise bending across a severed wing box. Mark the independent
    // moving skins before tracing paths through the fixed caps and webs.
    std::array<int,patch_count> device{};
    std::array<double,patch_count> web_area{};
    std::array<bool,span_cells> ruptured{};
    std::array<Vec,span_cells> force{},moment{};
    // Mass, first and second moment along the span: outboard by row, and all.
    std::array<std::array<double,3>,span_cells> bulk{};
    std::array<double,3> whole{},beyond{};
    if(reload){
        // Resolve the forces that actually entered the beam solve. This
        // includes signed lift, inertia, pylon reactions and the torques
        // already distributed over the hinge bearings. No second impulse.
        std::array<bool,part_count> carried{};
        for(int id=0;id<part_count;++id){
            if(!parts_[id].active || parts_[id].detached)continue;
            for(int parent=id;parent>Keel;parent=parts_[parent].parent)
                if(parent==RootL+side){carried[id]=true;break;}
        }
        // What a mount cannot hold does not reach the wing.
        std::array<double,part_count> share{};
        share.fill(1.);
        for(int i=0;i<spec_.engine_count;++i){
            const int id=engine_part(i);
            if(!carried[id] || mount_hold_[id]<=0.)continue;
            Vec total{};
            for(int k=0;k<cell_nodes;++k)total+=nodes_[begin_[id]+k].force;
            share[id]=std::min(1.,mount_hold_[id]/std::max(1.,total.length()));
        }
        for(const auto& node:nodes_)if(node.connected){
            const double x=side?node.base.x:-node.base.x;
            const std::array<double,3> own{node.mass,node.mass*x,node.mass*x*x};
            for(int q=0;q<3;++q)whole[q]+=own[q];
            if(!carried[node.part])continue;
            const int k=material_row(node);
            for(int q=0;q<3;++q)bulk[k][q]+=own[q];
            const Vec push=node.force*share[node.part];
            force[k]+=push;
            moment[k]+=node.base.cross(push);
        }
    }
    Vec shear{},couple{};
    bool release=false;
    for(int row=span_cells-1;row>=0;--row){
        const int k=row/5;
        const double dx=(span_at(plan,k+1)-span_at(plan,k))*.2;
        const auto rib=plan.at(span_at(plan,k)+(row%5+.5)*dx);
        const int id=(row<span_cells/2?RootL:WingL)+side;
        const auto& member=parts_[id];
        if(member.detached)continue;
        shear+=force[row];couple+=moment[row];
        for(int q=0;q<3;++q)beyond[q]+=bulk[row][q];
        double web=0.,full=0.,width=0.,centroid=0.,sheet=0.,webs=0.;
        std::array<double,depth_cells> skins{},caps{};
        std::array<bool,depth_cells> box{},spar{};
        for(int j=0;j<depth_cells;++j){
            const int cell=row*depth_cells+j;
            const double u=(j+.5)/depth_cells;
            if(u<.115 && devices_.nose_at(rib.span))device[cell]=1;
            if(u>=plan.hinge){
                // Flaps on either side of the structural seam are separate
                // panels. One does not hold the other in place.
                if(const int surface=ailerons_.at(rib.span);surface>=0)device[cell]=5+surface;
                else if(plan.flap_at(rib.span))device[cell]=row<span_cells/2?2:4;
            }
            if(device[cell])continue;
            const double depth=std::sqrt(4.*u*(1.-u))*(1.-.47*u);
            // The two spar stations are also represented in crush() and
            // in the attachment checks below. A skin perforation spares
            // the underlying spar until its own material grid gives way.
            const double cap=j==3 || j==7?3.:0.;
            double skin=1.;
            for(const auto& cut:openings_[id])if((rib.point(side,u)-cut.center).squared()<cut.radius*cut.radius){
                skin=0.;break;
            }
            const double stock=depth*depth*(skin+cap)*(1.-w.damage[cell]);
            web_area[cell]=stock;
            box[j]=true;
            skins[j]=depth*depth*skin*(1.-w.damage[cell]);
            caps[j]=depth*depth*cap*(1.-w.damage[cell]);
            spar[j]=caps[j]>0.;
            full+=depth*depth*(1.+cap);
            sheet+=depth*depth;webs+=depth*depth*cap;
            web+=stock;
            width+=depth*(1.-w.damage[cell])*(skin+cap)/(1.+cap);
            centroid+=stock*u;
        }
        // A completely absent station has already been traversed by
        // the connectivity pass. Do not re-release an empty interval.
        if(!reload || web<=0. || web>=full)continue;
        const auto mat=section_material(spec_,id);
        const double gauge=cover_gauge(rib,mat);
        const double yield=mat.yield*(1.-.79*member.fire)*(1.-.68*member.fatigue);
        // Equivalent stress of what is left, and the one far from the gaps.
        // Lift runs down the webs of the spars, drag through the two covers.
        // A torn cover leaves the webs as they were, and the other way round.
        const auto stressed=[&](double left,double middle){
            double skin_left=0.,spar_left=0.;
            for(int j=0;j<depth_cells;++j){skin_left+=skins[j];spar_left+=caps[j];}
            skin_left=std::max(.000001,skin_left/std::max(1.e-9,sheet));
            spar_left=std::max(.000001,spar_left/std::max(1.e-9,webs));
            const auto pin=rib.point(side,middle);
            const auto torque=couple-pin.cross(shear);
            const double bearing=gauge*std::max(.000001,left/full);
            const double modulus=bearing*rib.depth*rib.chord();
            const double cell_area=rib.chord()*rib.depth*width/depth_cells;
            // Resolve in-plane bending and centrifugal tension as well as
            // out-of-plane bending. All use the same surviving cap stock.
            const double axial=std::abs(shear.x)/std::max(1.e-9,2.*bearing*rib.chord());
            const double chordwise=std::abs(torque.y)/std::max(1.e-9,bearing*rib.chord()*rib.chord()/3.);
            const double normal=std::abs(torque.z)/std::max(1.e-9,modulus*cover_hold_[side])+axial+chordwise;
            const double upright=std::abs(shear.y)/std::max(1.e-9,2.*rib.depth*gauge*spar_left);
            const double along=std::abs(shear.z)/std::max(1.e-9,2.*rib.chord()*gauge*skin_left);
            const double twist=torque.x/std::max(1.e-9,2.*cell_area*gauge);
            const double across=std::max(upright,along)+std::abs(twist);
            return std::pair{std::sqrt(normal*normal+3.*across*across),
                             std::hypot(normal*left/full,along*skin_left+std::abs(twist))};
        };
        auto [stress,far]=stressed(web,centroid/web);
        // Torn sheet parts at the ends of a gap long before the metal beside it
        // yields, at K = s sqrt(pi a) with the stress s far from the gap. The
        // stringers across the gap are gone with the skin. A standing spar
        // stops the crack, and then has to carry what the skin no longer does.
        if(mat.toughness>0.)for(int j=0;j<depth_cells;++j)if(box[j] && skins[j]<=0. && !spar[j]){
            int first=j,last=j;
            while(last+1<depth_cells && box[last+1] && skins[last+1]<=0. && !spar[last+1])++last;
            j=last;
            const bool fore=first==0 || !box[first-1],aft=last+1==depth_cells || !box[last+1];
            const bool runs_fore=!fore && !spar[first-1],runs_aft=!aft && !spar[last+1];
            if(!runs_fore && !runs_aft)continue;
            const bool open=fore || aft;
            const double reach=(last-first+1)*rib.chord()/depth_cells*(open?1.:.5);
            if((open?1.12:1.)*far*std::sqrt(std::numbers::pi*reach)<mat.toughness)continue;
            if(runs_fore)for(int i=first-1;i>=0 && box[i] && !spar[i];--i)skins[i]=0.;
            if(runs_aft)for(int i=last+1;i<depth_cells && box[i] && !spar[i];++i)skins[i]=0.;
        }
        double left=0.,middle=0.;
        for(int j=0;j<depth_cells;++j){const double s=skins[j]+caps[j];left+=s;middle+=s*(j+.5)/depth_cells;}
        if(left<web)stress=left>0.?stressed(left,middle/left).first:yield*2.*rupture_ratio;
        const double ratio=stress/yield;
        auto& part=parts_[id];
        part.bending_ratio=std::max(part.bending_ratio,ratio);
        part.stress=std::max(part.stress,std::min(ratio,rupture_ratio));
        // The existing bilinear fit hardens to 1.15 times yield at
        // terminal strain. Do not release merely because a hole exists.
        auto& gap=span_open_[side][row];
        const double over=ratio/rupture_ratio;
        if(left<=0.)ruptured[row]=true;
        else if(over>1. || gap.moving()){
            double give=0.,swing=0.;
            for(int end=0;end<2;++end){
                const auto about=[&](int q){return end?beyond[q]:whole[q]-beyond[q];};
                give+=1./std::max(.01,about(0));
                swing+=1./std::max(.0001,about(2)-2.*rib.span*about(1)+rib.span*rib.span*about(0));
            }
            const auto lever=couple-rib.point(side,centroid/web).cross(shear);
            const double pull=shear.length()*give+
                (std::abs(lever.z)*rib.depth+std::abs(lever.y)*rib.chord())*swing;
            ruptured[row]=gap.stretch(over,pull,mat.ductility*dx,fixed_dt);
            if(over>1.){shear=shear/over;couple=couple/over;}
        }
        if(ruptured[row]){release=true;shear=couple={};}
    }
    if(reload && !release)return;
    auto alive=[&](int i){
        const int owner=(i<patch_count/2?RootL:WingL)+side;
        return !parts_[owner].detached && !ruptured[i/depth_cells] && w.damage[i]<1.f;
    };
    const auto seed=[&](int i){
        if(!reachable[i] && alive(i)){reachable[i]=true;queue[n++]=i;}
    };
    for(int j=0;j<depth_cells;++j)if(!device[j])seed(j);
    // Flood the fixed structure first. Hinges may receive a reaction
    // from it, never reconnect separate islands through a flap or slat.
    for(int pass=0;pass<2;++pass){
        const int begin=pass?n:0;
        if(pass)for(int i=0;i<begin;++i){
            const int k=queue[i];
            if(k%depth_cells && device[k-1])seed(k-1);
            if(k%depth_cells<depth_cells-1 && device[k+1])seed(k+1);
        }
        for(int i=begin;i<n;++i){
            const int k=queue[i];
            auto edge=[&](int v){if(device[v]==device[k])seed(v);};
            if(k>=depth_cells)edge(k-depth_cells);
            if(k+depth_cells<patch_count)edge(k+depth_cells);
            if(k%depth_cells)edge(k-1);
            if(k%depth_cells<depth_cells-1)edge(k+1);
        }
    }
    // Loss of a path to the root does not itself break any bonds
    // between the free cells. Find those islands across the full span,
    // excluding the crushed cells and the failed bending section.
    std::array<bool,patch_count> loose{};
    for(int i=0;i<patch_count;++i){
        const int owner=(i<patch_count/2?RootL:WingL)+side;
        loose[i]=!parts_[owner].detached && !reachable[i] &&
            !ruptured[i/depth_cells] && w.damage[i]<1.f;
    }
    const auto labels=components<depth_cells,span_cells>(loose);
    std::array<int,patch_count> count{},first{},backing{};
    backing.fill(-1);
    for(int group:labels)if(group>=0)++count[group];
    for(int panel=0;panel<2;panel++){
        const int part=(panel?WingL:RootL)+side;
        auto& p=parts_[part];
        if(p.detached)continue;
        const int start=panel*span_cells/2,end=start+span_cells/2;
        const double x0=span_at(plan,panel*split);
        const double dx=(span_at(plan,(panel+1)*split)-x0)/(end-start);
        const double density=panel_density(plan,w,panel,p.mass);
        double missing=0.;
        for(int i=start;i<end;i++){
            const auto r=plan.at(x0+(i-start+.5)*dx);
            const double size=r.depth*r.chord()*dx/depth_cells;
            // While a fixed path survives a puncture the frame remains
            // on the aircraft. On separation it follows the remaining
            // webs and caps of this rib, not a second empty wing box.
            bool supported=false;
            double bearing=0.;
            for(int j=0;j<depth_cells;++j){
                const int tile=i*depth_cells+j;
                if(device[tile])continue;
                supported|=reachable[tile];
                bearing+=web_area[tile];
            }
            const double frame=!supported && !w.frame_lost[i]?
                (1.-sheet_share)*density*size*depth_cells:0.;
            if(!supported)w.frame_lost[i]=true;
            if(frame>0. && bearing<=0.){
                // The final cut crushed the row itself. Neither spar
                // belongs to a free sheet. Keep their local momentum.
                for(int j:{3,7}){
                    const auto at=material_point(part,r.point(side,(j+.5)/depth_cells));
                    skin_loss_.push_back({part,at,{.5*dx,.5*r.depth,.5*r.chord()/depth_cells},.5*frame,0.});
                }
                missing+=frame;
            }
            for(int j=0;j<depth_cells;++j){
                const int index=i*depth_cells+j;
                if(reachable[index]||w.damage[index]>=1.f)continue;
                const double residual=1.-w.damage[index];
                ++w.revision;
                w.damage[index]=1.f;
                const int section=i/5;
                w.area_loss[section]=saturate(w.area_loss[section]+1./(5*depth_cells));
                if(j<2)w.leading_loss[section]=saturate(w.leading_loss[section]+.1);
                if(j>=9)w.trailing_loss[section]=saturate(w.trailing_loss[section]+1./15.);
                const Vec at=material_point(part,r.point(side,(j+.5)/depth_cells));
                const double mass=sheet_share*density*size+(bearing>0.?frame*web_area[index]/bearing:0.);
                missing+=mass;
                auto& loss=skin_loss_.emplace_back(SkinLoss{part,at,{.5*dx,.5*r.depth,.5*r.chord()/depth_cells},mass,0.});
                const int group=labels[index];
                if(group>=0 && count[group]>1){
                    // Several cuts can arrive before the collector drains
                    // skin_loss_. Index the island by its first actual loss.
                    if(index==group)first[group]=int(skin_loss_.size())-1;
                    backing[index]=int(skin_loss_.size())-1;
                    loss.island=first[group];
                    loss.tile=index;
                    const double stock=(j==3 || j==7)?1.87:j<2 || j>=9?.667:1.;
                    loss.capacity=mass*section_material(spec_,part).specific_work()*stock*
                                  residual*std::max(.19,p.integrity())*(1.-.68*p.fire);
                }
            }
        }
        if(missing>.000001){
            removed_[part]+=missing;
            remass(part,std::max(0.,p.mass-missing));
            p.plastic_loss=0.;
            for(int i=start*depth_cells;i<end*depth_cells;++i)if(w.damage[i]<1.f)
                p.plastic_loss+=w.damage[i]*sheet_share/((end-start)*depth_cells);
        }
    }
    for(auto& c:links_)if(!c.broken && (c.part==RootL+side || c.part==WingL+side)){
        // Sever every load path crossing a failed transverse section,
        // including the longitudinal ties spanning several rib intervals.
        const int a=material_row(nodes_[c.a]);
        const int b=material_row(nodes_[c.b]);
        for(int i=std::min(a,b);i<=std::max(a,b);i++){
            bool connected=false;
            for(int j=0;j<depth_cells;j++)if(!device[i*depth_cells+j] && reachable[i*depth_cells+j]){connected=true;break;}
            if(!connected){fracture(c);break;}
        }
    }
    // Once a footprint has wholly left the carrier, keep only ties
    // seated on the original material in a coherent outboard piece.
    struct Seat {Vec point;int tile;};
    const auto release_support=[&](int id,const std::array<Seat,9>& seats,int n){
        for(auto& tie:links_)if(tie.joint && !tie.broken && tie.part==id){
            const auto point=nodes_[tie.a].base;
            const auto distance=[&](const Seat& seat){return (seat.point-point).squared();};
            const auto fit=std::min_element(seats.begin(),seats.begin()+n,
                [&](const Seat& a,const Seat& b){return distance(a)<distance(b);});
            fracture(tie);
            tie.backing=backing[fit->tile];
        }
    };
    // Podded engines hang from the spars at a specific span station.
    // The truss's nearest inboard joint can still exist on a wing stump
    // after the complete pylon footprint has left with a torn panel.
    for(int i=0;i<spec_.engine_count;++i){
        const int id=engine_part(i);
        const auto& pod=parts_[id];
        if(pod.detached || (pod.parent!=RootL+side && pod.parent!=WingL+side))continue;
        const auto station=std::abs(spec_.units[i].point.x);
        const double width=std::min(pod.half.x*.28,plan.at(station).chord()*.1);
        bool supported=false;
        std::array<Seat,9> seats{};
        int count=0;
        for(double span:{station-width,station,station+width}){
            const int k=std::clamp(int(5.*index_at(plan,span)),0,span_cells-1);
            for(int j:{3,7}){
                supported|=!w.hole(k,j);
                seats[count++]={plan.at(span).point(side,(j+.5)/depth_cells),k*depth_cells+j};
            }
        }
        if(!supported)release_support(id,seats,count);
    }
    // The joint may still reach a distant surviving rib after the
    // material directly under a retracted trunnion has gone.
    for(int leg=1;leg<spec_.leg_count;++leg){
        const auto* fit=gear_leg(spec_.id,leg);
        if(!fit || int(fit->pivot.x>0.)!=side)continue;
        const auto id=gear_part(leg);
        const auto& wheel=parts_[id];
        if(!wheel.active || wheel.detached)continue;
        const auto x=std::abs(fit->pivot.x);
        if(x<plan.ribs[0].span || x>plan.ribs[plan.count-1].span)continue;
        if(wheel.parent!=RootL+side && wheel.parent!=WingL+side)continue;
        const auto seat=plan.at(x);
        if(fit->pivot.z<seat.leading || fit->pivot.z>seat.trailing)continue;
        const auto reach=.5*std::max(fit->width,fit->radius);
        bool bearing=false;
        std::array<Seat,9> seats{};
        int count=0;
        for(double span:{x-reach,x,x+reach}){
            const int k=std::clamp(int(5.*index_at(plan,span)),0,span_cells-1);
            const auto rib=plan.at(span);
            for(double z:{fit->pivot.z-reach,fit->pivot.z,fit->pivot.z+reach}){
                const int j=int((z-rib.leading)*depth_cells/rib.chord());
                if(j<0 || j>=depth_cells || device[k*depth_cells+j])continue;
                seats[count++]={rib.point(side,(j+.5)/depth_cells),k*depth_cells+j};
                bearing|=reachable[k*depth_cells+j];
            }
        }
        if(count && !bearing)release_support(id,seats,count);
    }
    // Map each existing attachment into material coordinates. A cut
    // through a lug removes its own ties. A hole elsewhere in the same
    // rib does not. Brackets overhanging a tip or hinge bear against the
    // nearest fixed part of their original bay, never an aileron.
    for(int rack=side;rack<max_stations;rack+=2){
        if(spec_.body_station(rack))continue;
        const int id=Pylon0+rack;
        const auto& bracket=parts_[id];
        if(!bracket.active || bracket.detached)continue;
        const int begin=bracket.parent==WingL+side?span_cells/2:0;
        const int end=begin+span_cells/2-1;
        const double setback=rack_setback(rack);
        for(auto& c:links_){
            if(c.broken || !c.joint || c.part!=id)continue;
            const auto point=nodes_[c.a].base;
            const double x=std::abs(point.x);
            const int row=std::clamp(int(5.*index_at(plan,x)),begin,end);
            const auto rib=plan.at(x);
            const double chord=(point.z+setback-rib.leading)/rib.chord()*depth_cells;
            int seat=-1;
            double gap=std::numeric_limits<double>::infinity();
            for(int j=0;j<depth_cells;++j){
                const int tile=row*depth_cells+j;
                const double distance=std::abs(j+.5-chord);
                if(device[tile] || distance>=gap)continue;
                gap=distance;
                seat=tile;
            }
            if(seat<0 || !reachable[seat]){
                fracture(c);
                if(seat>=0)c.backing=backing[seat];
            }
        }
    }
}

// A through-tear removes both facing sheets of a wet bay. Track only
// intersections with the actual fuel box. The pressure work that tore the
// sheets has already been charged by crush(), not by the fuel network.
void Structure::route_wet_box(int side,const FuelBay& box,const WetPanel* moving){
    const int tank=box.tank==2?2:side;
    const auto& layout=fuel_tanks(spec_);
    const int bay=moving?-1:int(&box-layout.bays().data());
    const auto& plan=spec_.plan;
    const auto& skin=lifting_[side];
    if(!skin.pierced && !parts_[WingL+side].detached)return;
    bool opened_spar=false;
    // Clip each damaged grid square to the actual diaphragm interval.
    // One broad tear may enter more than one bay but no two bays can
    // claim the same width of torn material.
    auto cut_panel=[&](const WetPanel* panel){
        const int index=panel?int(panel-layout.panels().data()):-1;
        const double inner=panel?panel->inner:box.inner;
        const double outer_end=panel?panel->outer:box.outer;
        for(int i=0;i<span_cells;++i){
            const bool outer=i>=span_cells/2;
            const int first=outer?split:0;
            const double start=span_at(plan,first),end=span_at(plan,first+split);
            const double dx=(end-start)/(span_cells/2);
            const double x0=std::max(inner,start+dx*(i%(span_cells/2)));
            const double x1=std::min(outer_end,start+dx*(i%(span_cells/2)+1));
            if(x0>=x1)continue;
            const double x=.5*(x0+x1);
            const auto rib=plan.at(x);
            const auto half=Vec{(x1-x0)*.5,.5*rib.depth*box.depth,.5*(box.back-box.front)*rib.chord()};
            const auto centre=rib.point(side,.5*(box.front+box.back));
            const bool severed=outer && parts_[WingL+side].detached;
            if(severed && opened_spar)break;
            double area=0.,moment=0.;
            if(!severed){
                for(int j=0;j<depth_cells;++j){
                    if(!skin.hole(i,j))continue;
                    const double u0=std::max(box.front,double(j)/depth_cells);
                    const double u1=std::min(box.back,double(j+1)/depth_cells);
                    if(u1<=u0)continue;
                    const double face=(x1-x0)*(u1-u0)*rib.chord();
                    area+=face;
                    moment+=face*.5*(u0+u1);
                }
                if(area==0.)continue;
            }
            const double chord=box.back-box.front;
            const double u=severed?.5*(box.front+box.back):moment/area;
            const double cut_span=severed?x0:x;
            if(panel){
                // The last few millimetres of a section are occupied by
                // the web. Bound the withdrawal by the clear throat there.
                const double xwet=std::clamp(cut_span,inner+.009*(outer_end-inner),outer_end-.009*(outer_end-inner));
                const auto station=plan.at(xwet);
                const double q=std::clamp(u,box.front+.004*chord,box.back-.004*chord);
                Vec site=station.point(side,q);
                const auto datum=panel->center(side);
                double low,high;
                if(!panel->vertical_cut(xwet,site.z,low,high))continue;
                const double throat=(high-low)*chord*station.chord();
                const auto add=[&](double y,double opening){
                    site.y=y;
                    effects_.apertures.push_back({tank,site-datum,opening,datum,panel->wall.half,false,-1,bay,index,side});
                };
                if(severed){
                    add(std::lerp(low,high,.25),.5*throat);
                    opened_spar=true;
                    break;
                }
                add(low,std::min(area,throat));
                add(high,std::min(area,throat));
                continue;
            }
            // Uninstalled parameter studies have only the old section.
            if(severed){
                const double flow_area=4.*half.y*half.z;
                effects_.apertures.push_back({tank,{(side?-1.:1.)*half.x,-.5*half.y,0.},
                                               flow_area*.5,centre,half,false,-1,bay});
                break;
            }
            const double clear=std::min(area,4.*half.y*half.z);
            for(double surface:{-1.,1.})
                effects_.apertures.push_back({tank,{0.,surface*half.y,(u-.5*(box.front+box.back))*rib.chord()},
                                               clear,centre,half,false,-1,bay});
        }
    };
    if(moving)cut_panel(moving);
    else if(layout.panels().empty())cut_panel(nullptr);
    else for(const auto& panel:layout.panels())if(panel.bay==bay)cut_panel(&panel);
}

void Structure::crush(int part,Vec point,Vec impulse,double radius,double work,
                      int interval,int panel,int bearing_cell,bool facing){
    if(!(work>=0.) || !std::isfinite(work))throw std::invalid_argument("Invalid contact work");
    if(part<0 || part>=part_count || !point.finite() || !impulse.finite() ||
       radius<=0. || !std::isfinite(radius))throw std::invalid_argument("Invalid crush");
    if(!parts_[part].active || parts_[part].detached)return;
    if(work>12.){
        auto& item=parts_[part];
        if(work>item.local_work){
            item.breach=point;item.local_work=work;item.breached=true;
            item.heat=std::max(item.heat,saturate(work/(std::max(1.,item.mass)*9000.)));
        }
        damage_equipment(part,point,radius,work);
    }
    // A single plastic-work budget pays for both the sheet and the
    // supporting section. Open skin cannot be torn off a second time.
    // Interior sections crossed by a store have no extra facing to shed.
    const double bulk=.8*work-(facing?shear_skin(part,point,impulse,radius,.32*work):0.);
    if(part<RootL || part>WingR || work<12.){
        double motion_work=.20*work;
        const double spent=work<12.?0.:crush_solid(part,point,radius,bulk,impulse,&motion_work,bearing_cell);
        transfer_work(part,point,impulse,bulk-spent);
        connectivity();
        transmit(part,point,impulse,radius,motion_work);
        return;
    }
    auto& module=parts_[part];
    const auto& plan=spec_.plan;
    const int side=(part-RootL)%2;
    auto& wing=lifting_[side];
    const int u0=part<WingL?0:split,u1=u0+split;
    const double span=span_at(plan,u1)-span_at(plan,u0);
    const double depth=plan.mean_chord;
    const double cut=std::clamp(radius,.08,1.32*depth);
    const double r2=cut*cut;
    const double initial_mass=module.mass+removed_[part];
    const double post_buckling=compressive_fraction(part);
    constexpr int across=span_cells/2;
    // Use exactly the same material mass in both the erosion and the
    // disconnected-patch pass, including changes of taper at a rib.
    const double density=panel_density(plan,wing,part>=WingL,module.mass);
    struct Cell {
        Vec center,half;
        double weight,mass,required;
        int i,j;
    };
    std::array<Cell,patch_count/2> candidates{};
    int count=0;
    double total=0.;
    for(int i=0;i<across;++i){
        const int row=i+u0*5;
        const double x=span_at(plan,u0)+span*(i+.5)/across;
        const auto rib=plan.at(x);
        // The swept hit may have been offset by flex and sweep. Use the
        // contact cell's material interval when available.
        if(interval>=0 && std::abs(interval-row/5)>1+int(cut*split/span))continue;
        for(int j=0;j<depth_cells;++j){
            const double u=(j+.5)/depth_cells;
            const double hinge=u<.115?.115:plan.hinge;
            const double deflection=u<.115?leading_angle(side,x):u<plan.hinge?0.:
                                    trailing_angle(side,x);
            const auto center=surface_point(side,rib.point(side,u),hinge,deflection,part<WingL?u:0.);
            // Pressure acts on the face, not only its centre. In
            // particular, a chordwise bay on a large aircraft can be
            // wider than the contact footprint.
            const Vec d=center-point;
            const auto half=Vec{span/(2.*across),rib.depth*.5,rib.chord()/(2.*depth_cells)};
            const Vec gap{std::max(0.,std::abs(d.x)-half.x),std::max(0.,std::abs(d.y)-half.y),
                          std::max(0.,std::abs(d.z)-half.z)};
            const auto distance=gap.squared();
            if(distance>r2*6.25 && interval!=row/5)continue;
            const int index=row*depth_cells+j;
            if(wing.damage[index]>=1.f)continue;
            const double material=(j==3 || j==7)?1.87:j<2 || j>=9?.667:1.;
            const double weight=std::exp(-1.78*distance/r2);
            const double match=panel<0 || (u<.115?0:u<plan.hinge?1:2)==panel?1.:.37;
            const double kg=sheet_share*density*8.*half.x*half.y*half.z;
            // Estimated specific plastic work for the game's shell and webs.
            const double required=kg*material*section_material(spec_,part).specific_work()*post_buckling*
                                  std::max(.19,module.integrity())*(1.-.68*module.fire);
            candidates[count++]={center,half,weight*match,kg,required,row,j};
            total+=weight*match;
        }
    }
    if(total<1.e-8){transmit(part,point,impulse,radius,.2*work);return;}
    double removed=0.,spent=0.;
    for(int pass=0;pass<count && total>1.e-9;++pass){
        const double share=(bulk-spent)/total;
        bool filled=false;
        for(int k=0;k<count;++k){
            auto& c=candidates[k];
            if(c.weight<=0.)continue;
            auto& damage=wing.damage[c.i*depth_cells+c.j];
            const double power=std::min(share*c.weight,c.required*(1.-damage));
            if(power<=.000001)continue;
            damage=float(saturate(double(damage)+power/c.required));
            spent+=power;
            ++wing.revision;
            wing.pierced=true;
            if(damage<1.f)continue;
            filled=true;total-=c.weight;c.weight=0.;
            const int segment=c.i/5;
            wing.area_loss[segment]=saturate(wing.area_loss[segment]+1./(5*depth_cells));
            if(c.j>=9)wing.trailing_loss[segment]=saturate(wing.trailing_loss[segment]+1./15.);
            if(c.j<2)wing.leading_loss[segment]=saturate(wing.leading_loss[segment]+.1);
            removed+=c.mass;
            skin_loss_.push_back({part,c.center,c.half,c.mass,power});
        }
        if(!filled || spent>=bulk-.001)break;
    }
    if(removed>.0001){
        removed_[part]+=removed;
        remass(part,std::max(0.,module.mass-removed));
        for(auto& c:links_){
            if(c.broken || c.part!=part)continue;
            const auto u=nodes_[c.a].base,v=nodes_[c.b].base;
            const auto pos=(u+v)*.5;
            const auto rib=plan.at(std::abs(pos.x));
            const int row=std::clamp(int(index_at(plan,std::abs(pos.x))*5),0,span_cells-1);
            const int column=std::clamp(int(depth_cells*(pos.z-rib.leading)/rib.chord()),0,depth_cells-1);
            const double harm=wing.damage[row*depth_cells+column];
            if(harm<.01)continue;
            // Repeatedly passing an old hole cannot do more work.
            c.fatigue=std::max(c.fatigue,harm*.18);
            if(harm>.99 && (wing.area_loss[row/5]>.64 || (u-v).length()<span*.24))fracture(c);
        }
        prune_span(side);
        // Contact can occur after this tick's elastic solve. Transfer
        // disconnected fittings before anyone drains the released sheet
        // or takes another sample of the seam.
        connectivity();
    }
    // The beam network receives the remaining differential impulse. Energy
    // already expended crushing a panel is not spent again by the lattice.
    module.plastic_loss=0.;
    for(int i=u0*5;i<u1*5;++i)for(int j=0;j<depth_cells;j++){
        const double harm=wing.damage[i*depth_cells+j];
        if(harm<1.)module.plastic_loss+=harm*sheet_share/(across*depth_cells);
    }
    transfer_work(part,point,impulse,bulk-spent);
    // The plate is thin. Only the momentum of the participating
    // material and the impulse its surviving web can transmit act on
    // the spar. Load carried by torn-off cells leaves with them.
    const double web=plan.at(std::abs(point.x)).depth;
    const double engaged=std::clamp(std::numbers::pi*r2*web*density-removed,0.,module.mass);
    const auto alloy=section_material(spec_,part);
    const double skin_area=initial_mass/(alloy.density*span);
    const double impulse_capacity=alloy.yield*skin_area*web/std::max(web,span)*fixed_dt*module.integrity();
    const double elastic_budget=std::min(.20*work,.5*impulse_capacity*impulse_capacity/std::max(.1,initial_mass)+
                            .5*engaged*std::pow(alloy.yield/std::sqrt(alloy.density*alloy.young),2.));
    transmit(part,point,impulse,radius,elastic_budget);
}
} // namespace aircombat
