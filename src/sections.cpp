// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>

namespace aircombat {
namespace {
constexpr int split=ring_count-1;

double smooth(double lo,double hi,double value) {
    const double t=saturate((value-lo)/(hi-lo));
    return t*t*(3.-2.*t);
}
Vec mix(Vec a,Vec b,double v){return a+(b-a)*v;}

// Each physical module has six material rings. The ring at the common
// seam is shared. Neither a hinge nor an outboard store owns a bending curve.
double span_at(const Planform& plan,int index) {
    const double start=plan.ribs[0].span;
    const double seam=plan.ribs[plan.division].span;
    const double tip=plan.ribs[plan.count-1].span;
    return index<split?std::lerp(start,seam,index/double(split)):
                       std::lerp(seam,tip,(index-split)/double(split));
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

void Hinge::drive(double demand,double stop,double max_rate,double inertia,double capacity,
                  double supply,double integrity,double restoring,double flow_angle) {
    pressure=saturate(supply);
    // Broken bearing paths can jam under a load. A pressure loss alone
    // instead lets the aerodynamic moment drive the unpowered servo.
    jammed|=integrity<.21;
    const double command=std::clamp(demand,-stop,stop);
    const double available=capacity*pressure*integrity;
    const double max_speed=max_rate*std::sqrt(pressure);
    const double damping=2.*inertia*53.;
    const double h=fixed_dt*.25;
    for(int i=0;i<4;++i){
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
    const double x=std::abs(p.x);
    const auto rib=plan.at(x);
    const auto slot=index_at(plan,x);
    const int i=std::min(section_count-1,int(slot));
    const double chord=std::clamp((p.z-rib.leading)/rib.chord(),-.28,1.28);
    const auto& a=edge[i];const auto& b=edge[i+1];
    return mix(mix(a.front,a.rear,chord),mix(b.front,b.rear,chord),slot-i);
}

Vec Structure::surface_point(int side,Vec p,double fraction,double angle) const {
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
    const double c=std::cos(angle),s=std::sin(angle);
    return center+arm*c+axis.cross(arm)*s+axis*(axis.dot(arm)*(1.-c));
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
            auto d=[&](int n){
                const auto& node=nodes_[begin_[id]+4*k+n];
                return node.pos-node.base;
            };
            const auto turn=[&](Vec p,int index){
                const auto residual=(d(index)+d(index+1))*.5;
                const double arm=p.z-(rib.leading+.383*rib.chord());
                auto point=p+residual+Vec{0.,rise-arm*std::sin(angle),arm*(std::cos(angle)-1.)};
                const auto r=point-pivot;
                return pivot+Vec{cosine*r.x-sign*sine*r.z,r.y,sign*sine*r.x+cosine*r.z}-p;
            };
            value.front=turn(rib.point(side,0),0);
            value.rear=turn(rib.point(side,1),2);
            const double front=.5*(paths[4*k]+paths[4*k+1]);
            const double rear=.5*(paths[4*k+2]+paths[4*k+3]);
            value.skin=saturate((.573*front+.427*rear)*part.mount);
            value.hinge=saturate(rear*part.mount);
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

void Structure::aerodynamics(const FlightState& f,const SystemsState& sys,const ElasticState& flex,
                            Actuators& a,double shear,double sweep) {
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
    const double lift_fraction=std::clamp(.91-.71*plan.ribs[0].span/width,.673,.875);
    const double flap_stop=plan.flap_angle*radians;
    const double elevator_stop=.406;
    const double aileron_stop=.391;
    const double rudder_stop=.417;
    const bool slats=spec_.id!="F-15C" && spec_.id!="F-5E";
    const double leading=slats?std::max(a.flaps,smooth(spec_.critical_aoa_deg*.35,
                spec_.critical_aoa_deg*.79,base)*(1.-smooth(.89,1.21,f.mach))):0.;
    const double alpha=base*radians,beta=f.beta_deg*radians;
    const Vec air{tas*std::sin(beta),-tas*std::sin(alpha)*std::cos(beta),
                 -tas*std::cos(alpha)*std::cos(beta)};
    const Vec angular{f.q_rad_s,-f.r_rad_s,-f.p_rad_s};
    auto& aero=a.aero;
    const double system_drag=std::max(0.,aero.drag-.081*(2.-wing_integrity()[0]-wing_integrity()[1]));
    const double system_yaw=aero.yaw_bias-.022*(wing_integrity()[0]-wing_integrity()[1]);
    aero.lift=1.-lift_fraction;
    aero.roll_bias=aero.lift_delta=aero.roll_delta=aero.side_delta=0.;
    aero.drag=system_drag;
    aero.yaw_bias=system_yaw;
    aero.pitch_damping=.243+.757*aero.tail;
    double left_flap=0.,right_flap=0.,effective_pitch=0.,effective_yaw=0.,roll=0.,weight=0.;
    double live_roll=0.,live_r2=0.,total_r2=0.,area_loss=0.,pitch_shift=0.,weighted_flap=0.;
    for(int side=0;side<2;++side){
        frame_rails(side,flex,sweep);
        auto& wing=lifting_[side];
        const double sign=side?1.:-1.;
        const double port=-sign;
        const double supply=saturate((std::max(sys.hydraulic[side],sys.hydraulic[1-side]*.791)-.08)/.85);
        double inner=0.,outer=0.;
        for(int j=0;j<=section_count;++j){
            const double ribs=wing.edge[j].hinge;
            if(j<=split)inner+=ribs/ring_count;
            if(j>=split)outer+=ribs/ring_count;
        }
        const double root=parts_[RootL+side].integrity();
        if(parts_[WingL+side].detached)outer=0.;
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
        drive(wing.aileron,port*a.roll,aileron_stop,1.84,outer,.028,.177,supply,.078*alpha);
        drive(wing.flap,a.flaps,flap_stop,.189,inner,.059,.292,supply,.041*alpha);
        drive(wing.slat,-leading,.246,.184,root,.043,.113,supply,-.069*alpha);
        const int fin=spec_.twin_fin?FinL+side:FinL;
        const double differential=spec_.twin_fin?.207:0.;
        drive(wing.elevator,-a.pitch+port*differential*a.roll,elevator_stop,1.57,
              parts_[StabL+side].integrity(),.097,.443,supply,.028*alpha);
        drive(wing.rudder,a.yaw,rudder_stop,1.46,parts_[fin].integrity(),.039,.241,supply,.074*beta);
        wing.actuator_watts=wing.aileron.power+wing.flap.power+wing.slat.power+
                            wing.elevator.power+wing.rudder.power*(spec_.twin_fin?1.:.5);
        const auto flap=std::clamp(wing.flap.angle/flap_stop,0.,1.);
        if(side)right_flap=flap;else left_flap=flap;
        effective_pitch-=.5*wing.elevator.angle/elevator_stop;
        effective_yaw+=.5*wing.rudder.angle/rudder_stop;
        weighted_flap+=.5*flap*inner;
        wing.normal=wing.drag=wing.fraction=wing.moment=wing.control=0.;
        double total=0.,outer_arm=0.;
        for(int k=0;k<section_count;++k){
            auto& strip=wing.strip[k];
            const double x=span_at(plan,k),y=span_at(plan,k+1),mid=.5*(x+y);
            const auto rib=plan.at(mid);
            strip.span=mid;
            strip.area=(y-x)*rib.chord();
            total+=strip.area;
            if(k>=split)outer_arm+=strip.area*mid;
        }
        for(int k=0;k<section_count;++k){
            auto& strip=wing.strip[k];
            const auto& lo=wing.edge[k];const auto& hi=wing.edge[k+1];
            const bool outboard=k>=split;
            const auto& part=parts_[(outboard?WingL:RootL)+side];
            const auto rib=plan.at(strip.span);
            const double chord=rib.chord();
            const auto rest=rib.point(side,.285);
            const auto front=(lo.front+hi.front)*.5;
            const auto rear=(lo.rear+hi.rear)*.5;
            const Vec center=rest+mix(front,rear,.285);
            const auto axis=Vec{0.,0.,chord}+rear-front;
            const auto run=plan.at(span_at(plan,k+1)).point(side,.285)+mix(hi.front,hi.rear,.285)-
                           plan.at(span_at(plan,k)).point(side,.285)-mix(lo.front,lo.rear,.285);
            const auto normal=(axis.cross(run)*sign).normalized();
            const double dz=std::hypot(axis.x,axis.z);
            const double twist=std::atan2(-axis.y,std::max(.05,dz));
            const double eta=strip.span/(width*.5);
            const double local_up=strip.valid?std::clamp((center.y-strip.previous)/fixed_dt,-19.,19.):0.;
            strip.previous=center.y;
            strip.point=center;
            strip.velocity=std::lerp(strip.velocity,local_up,.18);
            strip.airflow=air+angular.cross(center)+Vec{0.,strip.velocity-port*eta*shear,0.};
            const double through=-strip.airflow.dot(normal);
            const double horizontal=std::sqrt(std::max(.01,strip.airflow.squared()-through*through));
            const double forward=strip.airflow.z<0.?horizontal:-horizontal;
            const double local_angle=std::atan2(through,forward)/radians;
            const double static_dihedral=std::atan2(
                plan.at(span_at(plan,k+1)).height-plan.at(span_at(plan,k)).height,
                span_at(plan,k+1)-span_at(plan,k));
            // Clean derivatives (including p, q and beta) are already in
            // the FDM. Apply only the incremental local departures.
            const double reference=base+(f.p_rad_s*rest.x+f.q_rad_s*rest.z)/(tas*radians)
                +sign*std::sin(static_dihedral)*f.beta_deg;
            const double incidence=base+std::clamp(local_angle-reference,-25.,25.);
            const double loss=1.-.5*(lo.skin+hi.skin);
            const double surviving=part.detached?0.:std::clamp(1.-1.12*loss,0.,1.);
            const double stall=spec_.critical_aoa_deg-6.7*loss-eta*eta*1.43-
                               wing.slat.angle*6.34;
            const double separation=smooth(stall-5.,stall+6.,std::abs(local_angle));
            const double attached=1.-separation;
            const double convective=chord/tas*(attached<strip.attached?3.1:5.4);
            if(!strip.valid)strip.attached=attached;
            strip.attached+=(-std::expm1(-fixed_dt/std::max(.009,convective)))*(attached-strip.attached);
            strip.valid=true;
            strip.twist=twist;
            strip.incidence=local_angle;
            strip.fraction=surviving;
            const double slope=std::clamp(normal.y,.0,1.);
            const double flow=std::clamp(strip.airflow.squared()/(tas*tas),.44,1.74);
            const double scale=surviving*slope*lever;
            const double w=strip.area/total;
            const double lift_weight=lift_fraction*.5*w;
            const double ratio=center.x/width;
            const double missing=1.-surviving;
            const double clean_cl=plan.lift(incidence);
            const double dynamic=.28*std::clamp(strip.attached-attached,-.6,.6)*cl;
            const double local_delta=clean_cl-cl+dynamic-.238*missing*cl+
                (flow-1.)*clean_cl*smooth(0.,.24,missing);
            const double lift=scale*(cl+local_delta);
            const double loss_drag=missing*(.142+.074*std::abs(cl))+
                surviving*(.083*(1.-slope)+.38*twist*twist+.014*separation*loss);
            const double drag=loss_drag*lift_weight;
            aero.lift+=lift_weight*scale;
            aero.lift_delta+=lift_weight*scale*local_delta;
            aero.roll_bias-=lift_weight*(scale*ratio-rest.x/width);
            aero.roll_delta-=lift_weight*scale*ratio*local_delta;
            aero.side_delta+=lift_weight*lift*normal.x;
            aero.yaw_bias+=drag*ratio;
            aero.drag+=drag;
            pitch_shift-=lift_weight*(lift*center.z-cl*rest.z)/plan.mean_chord;
            total_r2+=w*eta*eta;
            live_r2+=w*eta*eta*scale*projection*projection;
            area_loss+=lift_weight*missing;
            wing.fraction+=w*surviving;
            const double local_lift=lift_weight*q*area*lift;
            strip.normal=local_lift;
            strip.drag=q*area*(drag+lift_weight*scale*(.014+plan.induced*lift*lift));
            strip.moment=local_lift*std::abs(center.x);
            wing.normal+=local_lift;wing.drag+=strip.drag;wing.moment+=strip.moment;
            if(outboard){
                const double ratio_arm=strip.area*strip.span/outer_arm;
                wing.control+=ratio_arm*scale*(.72+.28*strip.attached)*projection;
            }
        }
        live_roll+=.5*wing.control;
        const double authority=wing.control;
        roll+=port*authority*wing.aileron.angle/aileron_stop;
        weight+=authority;
    }
    a.roll=weight>.001?std::clamp(roll/weight,-1.,1.):0.;
    a.yaw=std::clamp(effective_yaw,-1.,1.);
    a.pitch=std::clamp(effective_pitch,-1.,1.);
    a.flaps=weighted_flap;
    aero.roll=live_roll;
    aero.roll_damping=std::clamp(.14+.86*live_r2/std::max(.001,total_r2),.1,1.19);
    aero.pitch_bias+=std::clamp(pitch_shift,-.184,.184);
    aero.roll_delta+=.033*(left_flap-right_flap);
    aero.induced_scale=1./std::max(.26,(1.-.65*area_loss)*(.45+.55*projection*projection));
    aero.drag+=.014*(1.-projection)*std::max(.2,1.-f.mach*.63);
    aero_sampled_=true;
    last_sweep_=sweep;
}
} // namespace aircombat
