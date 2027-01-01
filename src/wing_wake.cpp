// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/wing_wake.hpp>

namespace aircombat {
namespace {
constexpr double pi=std::numbers::pi;
// Beyond this many spacings the two vortices cancel to a few centimetres per
// second. The last quarter fades out.
constexpr double reach=8.;
constexpr double ageing=.25; // seconds between updates of a whole trail
constexpr double least_circulation=.5; // m2/s, a taxiing aircraft leaves no trail
// A straight piece of vortex. Inside the core the velocity falls to zero.
Vec filament(Vec from,Vec to,double circulation,double core,Vec point){
    const Vec a=point-from,b=point-to,line=to-from;
    const double la=a.length(),lb=b.length();
    const Vec across=a.cross(b);
    const double square=across.squared()+core*core*line.squared();
    if(la<1.e-6 || lb<1.e-6 || square<1.e-12)return {};
    return across*(circulation/(4.*pi)*(line.dot(a)/la-line.dot(b)/lb)/square);
}
// Lifetime in turnovers against the dimensionless dissipation (Sarpkaya,
// J. Aircraft 37, 2000). Calm air leaves about nine. The stretch between the
// two fitted ranges is joined without a step.
double lifetime(double e){
    constexpr double weak=.0121,strong=.2535;
    const auto rough=[](double x){return std::pow(.7475/x,.75);};
    const auto calm=[](double x){return std::min(9.,9.18-180.*x);};
    if(e>=strong)return rough(e);
    if(e<=weak)return calm(e);
    return calm(weak)*std::pow(rough(strong)/calm(weak),std::log(e/weak)/std::log(strong/weak));
}
double circulation_of(const WingWake::Source& s){
    return s.speed>20.?s.lift_n/(s.density*s.speed*pi/4.*s.span):0.;
}
}
double eddy_dissipation(Weather weather){
    switch(weather){
    case Weather::clear:return 1.e-5;
    case Weather::scattered:return 1.e-4;
    case Weather::overcast:return 3.e-4;
    case Weather::squall:return 1.e-2;
    default:return 3.e-2;
    }
}
void WingWake::age(double now){
    if(now<=stamp_)return;
    stamp_=now;
    for(auto& s:stations_){
        const double dt=now-s.stamp;
        s.stamp=now;
        s.at+=s.motion*dt;
        const double t=now-s.born,turns=t/s.turnover;
        // Slow decay while the pair holds together, then it breaks up.
        s.strength=s.first*std::exp(-.45*turns/s.life-1.4*std::max(0.,turns-s.life));
        s.core=std::sqrt(std::pow(.05*s.spacing,2.)+5.02*(1.5e-5+2.e-4*std::abs(s.first))*t);
        const double y=.5*s.spacing,z=std::max(.3*y,s.height),r2=y*y+z*z;
        const double k=s.strength/(4.*pi);
        s.motion=s.wind+s.down*(k*z*z/(y*r2));
        s.spacing+=2.*std::abs(k)*y*y/(z*r2)*dt;
        s.height=std::max(.3*y,s.height+(s.motion-s.wind).y*dt);
    }
    // A gap stays a gap when the station in front of it is gone.
    bool gone=false;
    for(auto& s:stations_){
        if(gone)s.joined=false;
        gone=std::abs(s.strength)<=.03*std::abs(s.first);
    }
    std::erase_if(stations_,[](const Station& s){return std::abs(s.strength)<=.03*std::abs(s.first);});
    while(stations_.size()>1600)stations_.pop_front();
    if(!stations_.empty())stations_.front().joined=false;
    runs_.clear();
    constexpr size_t length=24;
    for(size_t from=1;from<stations_.size();from+=length){
        // Each run starts from the station that closes its first segment.
        Run run{from,std::min(from+length,stations_.size()),{},0.};
        for(size_t k=from-1;k<run.to;++k)run.centre+=stations_[k].at/double(run.to-from+1);
        for(size_t k=from-1;k<run.to;++k){
            const auto& s=stations_[k];
            run.radius=std::max(run.radius,(s.at-run.centre).length()+reach*s.spacing+s.motion.length()*ageing*2.);
        }
        runs_.push_back(run);
    }
}
void WingWake::drift(double now){
    flying_=false;cut_=true;circulation_=0.;
    if(now-stamp_>=ageing)age(now);
}
void WingWake::advance(double now,const Source& s,Vec wind,double dissipation){
    const double circulation=circulation_of(s);
    if(std::abs(circulation)<least_circulation)return drift(now);
    wing_=s;
    circulation_=circulation;
    flying_=true;
    if(now-stamp_>=ageing)age(now);
    const double gap=pi/4.*s.span;
    const double moved=stations_.empty() || cut_?1.e9:(s.at-stations_.back().at).length();
    // One station each spacing and a half. A tight turn is still a polygon
    // of a few degrees per side.
    if(moved<1.5*gap)return;
    const double descent=std::max(.02,std::abs(circulation_)/(2.*pi*gap));
    Station n;
    n.at=s.at;n.right=s.right;n.down=-s.up;n.wind=wind;
    n.spacing=gap;n.first=n.strength=circulation_;n.core=.05*gap;n.height=s.height;n.born=n.stamp=now;
    n.turnover=gap/descent;
    n.life=lifetime(std::cbrt(dissipation*gap)/descent);
    n.motion=wind+n.down*(circulation_/(2.*pi*gap));
    // An aircraft placed elsewhere does not drag its wake along.
    n.joined=!cut_ && moved<12.*gap;
    cut_=false;
    stations_.push_back(n);
}
void WingWake::near(double now,Vec centre,double skip,std::vector<Piece>& out)const{
    const auto add=[&](Vec a,Vec ra,double ga,double fa,Vec b,Vec rb,double gb,double fb,double core,bool wing){
        const Vec line=b-a;
        const double u=saturate((centre-a).dot(line)/std::max(1.e-9,line.squared()));
        const double gap=std::max(ga,gb),distance=(centre-a-line*u).length()/gap;
        const double weight=saturate((reach-distance)/(.25*reach));
        if(weight<=0.)return;
        out.push_back({{a-ra*(.5*ga),b-rb*(.5*gb)},{a+ra*(.5*ga),b+rb*(.5*gb)},{fa,fb},core,weight,wing});
    };
    const auto place=[&](const Station& s){return s.at+s.motion*(now-s.stamp);};
    const auto range=[&](size_t from,size_t to){
        for(size_t i=from;i<to;++i){
            const auto& a=stations_[i-1];const auto& b=stations_[i];
            if(now-b.born<skip)return;
            if(b.joined)add(place(a),a.right,a.spacing,a.strength,
                            place(b),b.right,b.spacing,b.strength,.5*(a.core+b.core),false);
        }
    };
    size_t aged=1;
    for(const auto& run:runs_){
        aged=run.to;
        if((centre-run.centre).squared()<run.radius*run.radius)range(run.from,run.to);
    }
    range(aged,stations_.size());
    if(!flying_ || skip>0. || stations_.empty())return;
    const auto& b=stations_.back();
    const double gap=pi/4.*wing_.span;
    add(place(b),b.right,b.spacing,b.strength,wing_.at,wing_.right,gap,circulation_,.05*gap,true);
}
Vec WingWake::velocity(const std::vector<Piece>& pieces,Vec point){
    Vec sum{};
    for(const auto& p:pieces){
        const double k=.5*(p.strength[0]+p.strength[1])*p.weight;
        // The circulation leaves the left tip against the flight and returns
        // along the right one: it runs forward, across the wing, and back.
        sum+=filament(p.left[0],p.left[1],k,p.core,point)+filament(p.right[1],p.right[0],k,p.core,point);
        if(p.wing)sum+=filament(p.left[1],p.right[1],p.strength[1]*p.weight,p.core,point);
    }
    return sum;
}
WakeAir wake_across(const std::vector<WingWake::Piece>& pieces,Vec centre,const Frame& body,double span,double length){
    WakeAir air;
    if(pieces.empty())return air;
    const auto at=[&](Vec arm){return WingWake::velocity(pieces,centre+arm);};
    air.centre=at({});
    constexpr int strips=12;
    double lift=0.,moment=0.;
    Vec turning{};
    for(int i=0;i<strips;++i){
        // Equal steps of angle: the weight is the square of the sine.
        const double angle=pi*(i+.5)/strips,x=.5*span*std::cos(angle),w=std::pow(std::sin(angle),2.);
        const Vec v=at(body.right*x);
        air.carried+=v*w;
        turning+=v*(w*x);
        lift+=w;moment+=w*x*x;
    }
    air.carried=air.carried/lift;
    air.gradient.lateral=body.body(turning/moment);
    const auto slope=[&](Vec direction,double extent){
        const double r=.5*extent;
        return body.body(at(direction*r)-at(direction*-r))/(2.*r);
    };
    air.gradient.vertical=slope(body.up,std::max(.5,.17*span));
    air.gradient.longitudinal=slope(body.back,std::max(1.,.84*length));
    return air;
}
} // namespace aircombat
