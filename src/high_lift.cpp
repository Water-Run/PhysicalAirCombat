// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/high_lift.hpp>
#include <aircombat/flex.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/shell.hpp>
#include <aircombat/spoilers.hpp>
#include <aircombat/systems.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>
#include <stdexcept>

namespace aircombat {
namespace {
constexpr double pi=std::numbers::pi,degrees=1./radians;
#include "aircraft/high-lift.inc"
double ramp(double lo,double hi,double value){
    const double t=saturate((value-lo)/(hi-lo));
    return t*t*(3.-2.*t);
}
double overlap(double a,double b,double from,double to){return std::max(0.,std::min(b,to)-std::max(a,from));}
// Share of the thin aerofoil value left by viscosity in attached flow, a fit.
constexpr double attached_gain=.83;
}

double Horizontal::slope()const{return 2.*pi*aspect/(2.+std::hypot(2.,aspect));}

std::optional<TailBox> tail_box(const Airframe& a,int side){
    if(a.elevons() || a.id=="Mirage-2000C" || a.id=="F-117A" || a.id=="SR-71A" || a.id=="Tu-144D")return std::nullopt;
    const double d=side?1.:-1.,b=a.span_m*.5,size=std::clamp(b/4.5,.84,7.);
    // Tail surfaces keep their share of the body, on its own extent.
    const double head=ShellProfile::round_body(a,Nose).front().station;
    const double body=(ShellProfile::round_body(a,Tail).back().station-head)/.963;
    // Height of the tail plane in body radii, the mean of the measured types:
    // 0.83 to 0.98 on transports, 0.66 to 1 on bombers, level on fighters.
    const double plane=a.role==Role::liner || a.role==Role::transport?.9:a.role==Role::bomber?.8:0.;
    return TailBox{{d*b*(a.canard?.315:.414),a.id=="MiG-29A"?-.332:a.canard?.43:.04+plane*a.body_radius(),
                    head+((a.canard?-.175:.307)+.587)*body},
                   {b*(a.canard?.168:.208),.083*size,(a.canard?.032:.058)*body}};
}

// Swept surfaces are much smaller than their collision bounding boxes.
// Integrate chord and its first moment over the same linear ribs as the skin.
Horizontal horizontal(const Airframe& spec,int side,const TailBox& box){
    const auto profile=ShellProfile::lookup(spec,StabL+side);
    if(!profile || profile.rows.size()<2)
    {
        if(const auto& tail=high_lift(spec.id).tail;tail.area>0.)
            return {.5*tail.area,tail.span*tail.span/tail.area,{std::copysign(.21*tail.span,box.center.x),box.center.y,box.center.z},0.,.5*tail.span};
        return {4.*box.half.x*box.half.z,2.*box.half.x/std::max(.01,box.half.z),box.center,
                std::abs(box.center.x)-box.half.x,std::abs(box.center.x)+box.half.x};
    }
    double area=0.;
    Vec first{};
    for(size_t k=1;k<profile.rows.size();++k){
        const auto& a=profile.rows[k-1];const auto& b=profile.rows[k];
        const double length=b.station-a.station;
        const double c=a.high-a.low,d=b.high-b.low;
        const Vec l{profile.side*a.station,a.shift,a.low+.25*c};
        const Vec r{profile.side*b.station,b.shift,b.low+.25*d};
        area+=.5*length*(c+d);
        first+=(l*(2.*c+d)+r*(c+2.*d))*(length/6.);
    }
    const double span=profile.rows.back().station-profile.rows.front().station;
    return {area,2.*span*span/area,first/area,profile.rows.front().station,profile.rows.back().station};
}

const HighLiftData& high_lift(std::string_view id){
    for(const auto& fit:high_lift_sets)if(fit.id==id)return fit.data;
    throw std::invalid_argument("No high-lift geometry for "+std::string(id));
}

HingedPlate::HingedPlate(double chord){
    chord=std::clamp(chord,.01,.9);
    arc=std::acos(1.-2.*chord);
    sine=std::sin(arc);
    turn=(arc+sine)/pi;
    couple=-.5*sine*(1.+std::cos(arc));
    // Pressure difference of the vortex sheet over the flap itself. The hinge
    // singularity is logarithmic and the midpoint rule passes it.
    const double hinge=pi-arc;
    constexpr int cuts=400;
    for(int i=0;i<cuts;++i){
        const double t=hinge+arc*(i+.5)/cuts;
        const double width=.5*std::sin(t)*arc/cuts;
        const double aft=.5*(std::cos(hinge)-std::cos(t));
        const double plain=4.*(1.+std::cos(t))/std::sin(t);
        const double bent=arc/pi*plain+4./pi*std::log(std::abs(std::sin(.5*(t+hinge))/std::sin(.5*(t-hinge))));
        normal_alpha+=plain*width/chord;
        normal_turn+=bent*width/chord;
        hinge_alpha+=plain*width*aft/(chord*chord);
        hinge_turn+=bent*width*aft/(chord*chord);
    }
}

Turning flap_turning(double angle,int slots,double blown){
    constexpr std::array<double,4> limits{12.,25.,25.,25.}; // fits, degrees
    const double size=std::abs(angle);
    if(size<1.e-9 || slots<0)return {};
    double limit=limits[std::min(slots,3)]*radians;
    if(size>limit)limit+=saturate(blown)*(size-limit);
    const double turned=std::min(size,limit)+.25*std::max(0.,size-limit);
    return {std::copysign(attached_gain*turned,angle),turned/size};
}

double nose_droop(const HighLiftData::Edge& edge,double share,double thickness){
    using Nose=HighLiftData::Nose;
    if(edge.kind==Nose::none)return 0.;
    const double angle=edge.angle*saturate(share);
    constexpr double limit=25.*radians;
    const double turned=std::min(angle,limit)+.2*std::max(0.,angle-limit);
    // The gain of a slat on a 12 % section is fitted to the stall of a cruise
    // aerofoil, which moves from 13.5 to 21 degrees with the slat out
    // (Rudolph, NASA CR-4746, chapter 1). The others are estimates.
    const double gain=edge.kind==Nose::slat?std::lerp(.77,1.05,saturate((thickness-.06)/.06)):
                      edge.kind==Nose::krueger?.9:.8;
    return gain*turned;
}

// Quarter point of the mean aerodynamic chord. The wing is carried straight
// on to the plane of symmetry, as in the published chord of each aircraft.
static double mean_quarter(const Planform& plan){
    constexpr int cuts=200;
    const double tip=plan.ribs[plan.count-1].span;
    double area=0.,moment=0.;
    for(int i=0;i<cuts;++i){
        const double y=(i+.5)/cuts*tip;
        int k=0;
        while(k<plan.count-2 && plan.ribs[k+1].span<y)++k;
        const auto& a=plan.ribs[k];const auto& b=plan.ribs[k+1];
        const double s=(y-a.span)/(b.span-a.span),chord=std::lerp(a.chord(),b.chord(),s);
        area+=chord;
        moment+=chord*std::lerp(a.point(0,.25).z,b.point(0,.25).z,s);
    }
    return moment/area;
}

double strip_edge(const Planform& plan,int index){
    constexpr int half=lift_strips/2;
    const double start=plan.ribs[0].span;
    const double seam=plan.ribs[plan.division].span;
    const double tip=plan.ribs[plan.count-1].span;
    return index<half?std::lerp(start,seam,index/double(half)):std::lerp(seam,tip,(index-half)/double(half));
}

HighLiftWing::HighLiftWing(const Airframe& spec):spec_(spec),data_(&high_lift(spec.id)){
    const auto& plan=spec.plan;
    const auto& flap=data_->flap;
    const auto& nose=data_->nose;
    const double share=flapped()?flap.chord:1.-plan.hinge;
    tail_=HingedPlate(share);
    extended_=HingedPlate(share/(1.+flap.aft));
    if(nose.chord>0.)edge_=HingedPlate(nose.chord);
    // Slope of the wing with its body against that of an unlimited span. The
    // polar also holds the tail, which works in the wing's downwash.
    double slope=(plan.lift(4.)-plan.lift(-4.))/(8.*radians);
    Horizontal stabilizer{};
    if(const auto box=tail_box(spec,1)){
        stabilizer=horizontal(spec,1,*box);
        tail_lift_=2.*stabilizer.area*stabilizer.slope()/spec.area_m2;
        tail_z_=stabilizer.center.z;
        const double wash=stabilizer.center.z>0.?2.*spec.area_m2/(pi*spec.span_m*spec.span_m)*slope:0.;
        slope-=tail_lift_*std::max(0.,1.-wash);
    }
    plane_=std::clamp(slope/(2.*pi),.2,.97);
    balance_=mean_quarter(plan);
    turning_=std::max(nose.inner,plan.slat_start_m);
    nose_stop_=nose.kind==HighLiftData::Nose::krueger?nose_droop(nose,1.,.1):nose.angle;
    double total=0.;
    for(int k=0;k<lift_strips;++k){
        auto& s=strips_[k];
        const double a=strip_edge(plan,k),b=strip_edge(plan,k+1);
        const auto inner=plan.at(a),outer=plan.at(b),rib=plan.at(.5*(a+b));
        s.span=.5*(a+b);
        s.chord=rib.chord();
        s.area=(b-a)*s.chord;
        total+=s.area;
        s.thickness=rib.depth/s.chord;
        // Thin sections stall from the nose, thick ones from the rear where
        // the flap relieves the main part. The share is an estimate.
        s.front=1.-.4*saturate((s.thickness-.06)/.06);
        const double run=outer.point(0,.25).z-inner.point(0,.25).z;
        const double cosine=(b-a)/std::hypot(b-a,run);
        s.sweep=(1.-.08*cosine*cosine)*std::pow(cosine,.75); // DATCOM 6.1.4.3
        if(flapped())s.flap=saturate((overlap(a,b,flap.inner,flap.outer)-
            overlap(a,b,std::max(flap.inner,flap.gap_inner),std::min(flap.outer,flap.gap_outer)))/(b-a));
        if(drooped())s.nose=saturate(overlap(a,b,nose.inner,nose.outer)/(b-a));
    }
    for(auto& s:strips_)s.weight=s.area/total;
    // A slender body keeps its own lift. The rest of the centre section, such
    // as the glove of a swinging wing, carries what the wing roots carry. The
    // body radius is at most 5.5 % of the length, an estimate.
    const double body=1.-ElasticAirframe::wing_fraction(spec),radius=std::min(plan.ribs[0].span,.055*spec.length_m);
    carry_=saturate(1.-2.*pi*radius*radius/(spec.area_m2*slope*body));
    const double strength=induce(slope);
    if(stabilizer.area>0. && stabilizer.center.z>0.)trail(stabilizer,strength);
    const double most=peak(1.);
    approach_=std::min(most/1.69,this->total(10.,1.));
    if(!flapped())return;
    const double stall=std::sqrt(2.*landing_mass(spec)*gravity/(1.225*spec.area_m2*std::max(.3,most)));
    flap_limit_=1.8*stall;
    const double q=.5*1.225*flap_limit_*flap_limit_;
    // The drive holds the flap down in a 2 g pull at that speed, 14 CFR
    // 25.345(a). The peak of the wing is 1.8^2 g there, so a balance exists.
    double incidence=-10.;
    while(incidence<20. && this->total(incidence,1.)<2.*most/(1.8*1.8))incidence+=.25;
    double moment=0.;
    for(int k=0;k<lift_strips;++k){
        const auto& s=strips_[k];
        const double chord=flap.chord*s.chord;
        moment+=load(k,flap.angle,incidence).hinge*q;
        flap_inertia_+=spec.dry_mass/spec.area_m2*s.area*s.flap*flap.chord*.104*.326*chord*chord;
    }
    flap_torque_=moment;
    flap_inertia_=std::max(.069,flap_inertia_);
}

double HighLiftWing::schedule(double incidence,double qbar,double mach)const{
    if(!data_->nose.automatic)return 0.;
    return ramp(275.,1300.,qbar)*ramp(spec_.critical_aoa_deg*.35,spec_.critical_aoa_deg*.79,incidence)*
           (1.-ramp(.89,1.21,mach));
}

// Lifting line with one horseshoe per strip and one across the body. The
// strength of the induced flow is scaled so that a uniform change of incidence
// gives the slope of the aircraft's own polar.
double HighLiftWing::induce(double slope){
    constexpr int n=lift_strips;
    std::array<std::array<double,n>,n> flow{},opposed{};
    for(int i=0;i<n;++i){
        const double y=strips_[i].span;
        for(int j=0;j<n;++j){
            const double a=strip_edge(spec_.plan,j),b=strip_edge(spec_.plan,j+1);
            const double pull=1./(y-a)+1./(b-y)+1./(y+b)-1./(y+a);
            flow[i][j]=strips_[j].chord/(8.*pi)*pull;
            opposed[i][j]=strips_[j].chord/(8.*pi)*(1./(y-a)+1./(b-y)-1./(y+b)+1./(y+a));
        }
        const double r=strip_edge(spec_.plan,0);
        flow[i][0]+=carry_*strips_[0].chord/(8.*pi)*(1./(y+r)-1./(y-r));
    }
    const auto solve=[&](double scale,const auto& flow){
        // (1 + 2 pi flow) lift = 2 pi incidence, for one unit source per strip.
        std::array<std::array<double,2*n>,n> m{};
        for(int i=0;i<n;++i){
            for(int j=0;j<n;++j)m[i][j]=(i==j)+2.*pi*scale*flow[i][j];
            m[i][n+i]=2.*pi;
        }
        for(int c=0;c<n;++c){
            int best=c;
            for(int r=c+1;r<n;++r)if(std::abs(m[r][c])>std::abs(m[best][c]))best=r;
            std::swap(m[c],m[best]);
            for(int r=0;r<n;++r)if(r!=c){
                const double k=m[r][c]/m[c][c];
                for(int j=c;j<2*n;++j)m[r][j]-=k*m[c][j];
            }
        }
        double mean=0.;
        for(int i=0;i<n;++i)for(int j=0;j<n;++j){
            const double lift=m[i][n+j]/m[i][i];
            mean+=strips_[i].weight*lift;
            wash_[i][j]=(i==j)-lift/(2.*pi);
        }
        return mean;
    };
    double lo=0.,hi=8.;
    for(int i=0;i<40;++i){
        const double mid=.5*(lo+hi);
        (solve(mid,flow)>slope?lo:hi)=mid;
    }
    // Opposed lift on the two wings leaves no lift on the body between them.
    const auto level=wash_;
    const double scale=.5*(lo+hi);
    solve(scale,opposed);
    for(int i=0;i<n;++i)for(int j=0;j<n;++j){
        near_[i][j]=.5*(level[i][j]+wash_[i][j]);
        far_[i][j]=.5*(level[i][j]-wash_[i][j]);
    }
    wash_=level;
    return scale;
}

// The same vortices far behind the wing, averaged over the span of the tail
// at its height.
void HighLiftWing::trail(const Horizontal& tail,double scale){
    const auto& plan=spec_.plan;
    constexpr int cuts=5;
    const auto pair=[&](double edge,double h){
        double sum=0.;
        for(int i=0;i<cuts;++i){
            const double d=std::lerp(tail.inner,tail.outer,(i+.5)/cuts)-edge;
            sum+=d/(d*d+h*h);
        }
        return sum/cuts;
    };
    for(int j=0;j<lift_strips;++j){
        const double a=strip_edge(plan,j),b=strip_edge(plan,j+1);
        const auto rib=plan.at(strips_[j].span);
        // A rolled-up sheet has a core. It also keeps the line off the edge.
        const double h=std::hypot(tail.center.y-rib.height,.05*spec_.span_m);
        double pull=pair(a,h)-pair(b,h)+pair(-b,h)-pair(-a,h);
        if(!j)pull+=carry_*(pair(-a,h)-pair(a,h));
        tail_wash_[j]=scale*strips_[j].chord/(4.*pi)*pull;
    }
}

double permitted_flaps(const Airframe& spec,double cas_mps){
    const auto& flap=high_lift(spec.id).flap;
    return flap.retract_mps>0.?saturate((flap.retract_mps-cas_mps)/(flap.retract_mps-flap.hold_mps)):1.;
}

std::array<Camber,lift_strips> HighLiftWing::camber(const std::array<Setting,lift_strips>& settings,
                                                    const Losses* own,const Losses* other)const{
    std::array<Camber,lift_strips> out{};
    std::array<double,lift_strips> source{},here{},there{};
    const double inverse=1./plane_;
    bool active=false;
    for(int i=0;i<lift_strips;++i){
        const auto& s=strips_[i];
        const auto& set=settings[i];
        auto& bent=out[i];
        if(s.flap>0. && set.flap>0.){
            active=true;
            const auto& flap=data_->flap;
            const double x=saturate(set.flap/flap.angle);
            const double turned=flap_turning(set.flap,flap.split?1:flap.slots,set.blown).angle*s.sweep*s.flap;
            const double arc=std::lerp(tail_.arc,extended_.arc,x),sine=std::lerp(tail_.sine,extended_.sine,x);
            source[i]+=turned*(arc+sine)/pi;
            const double kept=own?1.-std::min(1.,(*own)[i].flap):1.;
            if(own)here[i]-=(1.-kept)*turned*(arc+sine)/pi;
            if(other)there[i]-=std::min(1.,(*other)[i].flap)*turned*(arc+sine)/pi;
            bent.shift+=kept*inverse*turned*s.front*arc/pi;
            bent.rear+=kept*2.*turned*(sine+(1.-s.front)*arc);
            bent.couple+=kept*turned*std::lerp(tail_.couple,extended_.couple,x);
            // Tracks run aft first and turn down last.
            bent.growth=flap.aft*std::sin(.5*pi*x)*s.flap;
        }
        if(s.nose>0. && nose_stop_>0. && set.nose!=set.scheduled){
            active=true;
            const auto& edge=data_->nose;
            const double droop=s.sweep*s.nose*(nose_droop(edge,set.nose/nose_stop_,s.thickness)-
                                              nose_droop(edge,set.scheduled/nose_stop_,s.thickness));
            source[i]-=droop*(edge_.arc-edge_.sine)/pi;
            bent.shift-=inverse*droop*edge_.arc/pi;
            bent.rear+=2.*droop*edge_.sine;
            bent.couple-=.5*droop*edge_.sine*(1.-std::cos(edge_.arc));
        }
    }
    if(own)for(int i=0;i<lift_strips;++i){
        const double cut=(*own)[i].cut;
        here[i]-=cut/(2.*pi);
        out[i].rear-=cut;
        out[i].couple+=SpoilerWake::couple*cut;
    }
    if(other)for(int i=0;i<lift_strips;++i)there[i]-=(*other)[i].cut/(2.*pi);
    if(!active && !own && !other)return out;
    for(int i=0;i<lift_strips;++i){
        double wash=0.;
        for(int j=0;j<lift_strips;++j)wash+=wash_[i][j]*source[j];
        if(own)for(int j=0;j<lift_strips;++j)wash+=near_[i][j]*here[j];
        if(other)for(int j=0;j<lift_strips;++j)wash+=far_[i][j]*there[j];
        out[i].shift=(out[i].shift-inverse*wash)*degrees;
    }
    return out;
}

double HighLiftWing::lift(const Camber& bent,double incidence,double stall)const{
    const double felt=incidence+bent.shift;
    const double grip=1.-ramp(0.,18.,std::abs(felt)-stall);
    return (1.+bent.growth)*(spec_.plan.lift(felt)+bent.rear*grip);
}

HighLiftWing::Load HighLiftWing::load(int strip,double angle,double incidence,double blown)const{
    const auto& s=strips_[strip];
    if(s.flap<=0. || angle<=0.)return {};
    const auto& flap=data_->flap;
    const auto turning=flap_turning(angle,flap.split?1:flap.slots,blown);
    const double turned=turning.angle*s.sweep;
    // Incidence of the section after the wing's own downwash.
    const double local=plane_*std::clamp(incidence,-20.,20.)*radians-(1.-plane_)*tail_.turn*turned;
    const double share=flap.chord;
    const double area=s.area*s.flap*share;
    const double normal=std::clamp(tail_.normal_alpha*local+tail_.normal_turn*turned,-2.5,2.5);
    const double hinge=std::clamp(tail_.hinge_alpha*local+tail_.hinge_turn*turned,-1.2,1.2);
    // Suction on the nose of the wing recovers part of the backward pull of
    // the flap, the more the better its flow stays attached. The shares are
    // fitted to the measured flap drag in Young, ARC R&M 2622.
    const bool slotted=flap.slots>0;
    const double lost=1.-turning.attached;
    const double kept=slotted?.25+.3*lost:.5+.9*lost;
    return {area*normal,area*hinge*share*s.chord,area*std::max(0.,normal)*std::sin(angle)*kept};
}

double HighLiftWing::total(double alpha_deg,double flaps,double nose)const{
    const double fraction=ElasticAirframe::wing_fraction(spec_);
    const double scheduled=schedule(alpha_deg,3000.,.2);
    const double angle=data_->flap.angle*saturate(flaps);
    if(nose<0.)nose=std::max(std::sqrt(saturate(flaps)),scheduled);
    const double half=.5*spec_.span_m,clean=spec_.plan.lift(alpha_deg);
    double wing=0.,root=0.,wash=0.;
    std::array<Setting,lift_strips> settings;
    settings.fill({angle,nose*nose_stop_,scheduled*nose_stop_,0.});
    const auto bent=camber(settings);
    for(int k=0;k<lift_strips;++k){
        const auto& s=strips_[k];
        const double eta=s.span/half;
        const double stall=spec_.critical_aoa_deg-eta*eta*1.43;
        const double cl=lift(bent[k],alpha_deg,stall);
        if(!k)root=cl;
        wing+=s.weight*cl;
        wash+=tail_wash_[k]*(cl-clean);
    }
    return fraction*wing+(1.-fraction)*(clean+carry_*(root-clean))-tail_lift_*wash;
}

double HighLiftWing::peak(double flaps)const{
    double best=0.;
    for(double alpha=0.;alpha<=spec_.critical_aoa_deg+15.;alpha+=.5)best=std::max(best,total(alpha,flaps));
    return best;
}

double HighLiftWing::pitch(double alpha_deg,double flaps)const{
    if(!flapped() || flaps<=0.)return 0.;
    const auto& plan=spec_.plan;
    const double fraction=ElasticAirframe::wing_fraction(spec_);
    const double scheduled=schedule(alpha_deg,3000.,.2),half=.5*spec_.span_m,clean=plan.lift(alpha_deg);
    std::array<Setting,lift_strips> settings;
    settings.fill({data_->flap.angle*saturate(flaps),std::max(std::sqrt(saturate(flaps)),scheduled)*nose_stop_,scheduled*nose_stop_,0.});
    const auto bent=camber(settings);
    double sum=0.,root=0.,wash=0.;
    for(int k=0;k<lift_strips;++k){
        const auto& s=strips_[k];
        const double eta=s.span/half;
        const double cl=lift(bent[k],alpha_deg,spec_.critical_aoa_deg-eta*eta*1.43),added=cl-clean;
        if(!k)root=added;
        sum+=fraction*s.weight*(moment(bent[k],cl)*s.chord-added*(plan.at(s.span).point(0,.25).z-balance_));
        wash+=tail_wash_[k]*added;
    }
    sum-=(1.-fraction)*carry_*root*(plan.at(strip_edge(plan,0)).point(0,.25).z-balance_);
    sum+=tail_lift_*wash*(tail_z_-balance_);
    return sum/plan.mean_chord;
}

double TailTrim::follow(double flaps)const{
    const double x=4.*saturate(flaps);
    const int i=std::min(3,int(x));
    return std::lerp(flap[i],flap[i+1],x-i);
}

TailTrim tail_trim(const Airframe& spec){
    TailTrim trim;
    const auto box=tail_box(spec,1);
    if(!box)return trim;
    const HighLiftWing wing(spec);
    const auto tail=horizontal(spec,1,*box);
    trim.power=2.*tail.area*tail.slope()/spec.area_m2*(tail.center.z-wing.balance())/spec.plan.mean_chord;
    trim.travel=SystemsState::stabilizer_gain*SystemsState::elevator_power/std::abs(trim.power);
    // On a canard the trailing edge holds the flaps itself.
    if(!wing.flapped() || trim.power<0.)return trim;
    // Balanced at the incidence of 1.3 times the stalling speed.
    double alpha=0.;
    while(alpha<20. && wing.total(alpha,1.)<wing.approach_lift())alpha+=.25;
    // Travel of transport stabilizers and of all-moving tails is 10 to 14
    // degrees for the nose up and 3 to 8 for the nose down. These two values
    // are estimates for the whole fleet.
    for(int i=1;i<5;++i)trim.flap[i]=
        std::clamp(wing.pitch(alpha,.25*i)/trim.power,-12.*radians,6.*radians);
    return trim;
}
} // namespace aircombat
