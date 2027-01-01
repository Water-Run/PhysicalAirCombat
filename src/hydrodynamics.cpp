// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/hull.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
constexpr double rho=1024.;
// Preserve the pressure footprint along the length and across the
// width of each carrier. Each sample contributes to exactly one patch.
struct WaterPatch {
    Vec impulse{},where{};
    double weight=0.,area=0.,work=0.,dominant=0.;
    int interval=-1,panel=-1;
};
struct Wetted {
    double volume=0.,wet=0.,head=0.;
    std::array<WaterPatch,6> patches{};
};
// Representative skin gauge / unsupported bay width. A uniformly loaded
// simply supported strip first yields at p = 4/3 * sigma_y * (t/b)^2.
// Stiffeners and two-way action share the bending moment. These are
// effective section estimates, not aircraft-specific test data.
double panel_limit(const SectionMaterial& m,const PartState& piece,bool solid,bool wing){
    const double bay=std::clamp(std::min(piece.half.z*.28,piece.half.x*.44),.105,.31);
    const double gauge=solid?.0045:wing?.00165:.0021;
    const double slender=gauge/bay;
    const double reserve=std::max(.09,piece.integrity()*(1.-.62*piece.fire));
    return (4./3.)*m.yield*slender*slender*(solid?3.1:2.5)*reserve;
}
// The covers between the spars carry the wing bending and are far thicker
// than the nose and the flaps. Same strip, with the gauge of the sized cover.
double cover_limit(const SectionMaterial& m,const Planform::Support& cover,const PartState& piece){
    if(cover.gauge<=0. || cover.width<=0.)return 0.;
    const double slender=cover.gauge*(1.-cover.framed)/cover.width;
    return (4./3.)*m.yield*slender*slender*2.5*std::max(.09,piece.integrity()*(1.-.62*piece.fire));
}
bool barrel(int id){return id==Nose || id==Keel || id==Tail;}
// Slamming force of a circular section on its diameter and the pressure of
// the entry speed, by submergence over diameter. Measured by Campbell and
// Weynberg (1980): 5.15 at first contact, near 0.8 when it is covered.
double slam_coefficient(double depth){return 5.15/(1.+19.*depth)+.55*depth;}
bool motor(int id){return id==MotorL || id==MotorR || (id>=ExtraMotor && id<Pylon0);}
}
Vec inlet_mouth(const Airframe& spec,const Structure& hull,int i) {
    if(spec.id=="MiG-29A")return {i?.91:-.91,-.34,-3.4};
    if(spec.id=="F-5A")return {i?.69:-.69,-.067,-2.218};
    if(spec.id=="F-5E")return {i?.75:-.75,-.052,-2.73};
    if(spec.id=="F-20")return {i?.827:-.827,-.182,-2.35};
    if(spec.id=="J-7G")return {0.,.015,-6.65};
    if(spec.id=="J-12")return {0.,.02,-5.679};
    // The centre engine breathes through the dorsal S-duct. The two
    // side nacelles can be immersed while that lip remains dry.
    if(spec.id=="Trident-1E")return i==2?Vec{0.,2.0575,5.352}:spec.units[i].point+Vec{0.,0.,-2.236};
    if(spec.id=="B737-800")return spec.units[i].point+Vec{0,0,-1.886};
    const auto& section=hull.part(engine_part(i));
    return section.center-Vec{0.,0.,section.half.z};
}
DamageEffects AircraftSlot::failures()const {
    auto condition=structure.effects();
    for(int i=0;i<spec.engine_count;++i)
        condition.engine_health[i]*=1.-water.ingestion[i]*water.ingestion[i];
    condition.bus_short|=water.bus_wet;
    for(int i=0;i<2;++i)
        condition.hydro_health[i]*=1.-saturate(water.fill[RootL+i]*.66+water.fill[Keel]*.46);
    return condition;
}

// Drag of the waves that a hull under way leaves behind, N. Michell (1898) for
// a slender body: every cut counts with its submerged area at the depth of its
// centroid. Within a tenth of the full integral for the Wigley hull between
// Froude numbers of .3 and .8.
static double wave_making(const double* edge,const double* area,const double* depth,int count,double speed){
    constexpr int nodes=40;
    constexpr double last=3.2;
    const double k=gravity/(speed*speed);
    double sum=0.;
    for(int q=0;q<=nodes;++q){
        const double lambda=std::cosh(last*q/nodes),turn=k*lambda,sink=k*lambda*lambda;
        double real=0.,imaginary=0.,before=0.;
        // The area changes at the edges between the cuts.
        for(int i=0;i<=count;++i){
            const double now=i<count && area[i]>0.?.5*area[i]*std::exp(-sink*.42*depth[i]):0.;
            const double step=now-before;before=now;
            if(step==0.)continue;
            // Spread over the length of a cut: a real hull has no steps.
            const double width=.5*turn*(edge[std::min(i+1,count)]-edge[std::max(0,i-1)])*.5;
            const double soft=width>1.e-4?std::sin(width)/width:1.;
            real+=step*soft*std::cos(turn*edge[i]);imaginary+=step*soft*std::sin(turn*edge[i]);
        }
        sum+=(q==0 || q==nodes?.5:1.)*(real*real+imaginary*imaginary)*lambda*lambda;
    }
    return 4.*rho*gravity*gravity/(std::numbers::pi*speed*speed)*sum*last/nodes;
}

// Fuselage in moving water, cut by cut. Seen from still water each cross
// section is a body that enters as the hull slides through: the 2D+t view of
// planing and ditching. Its apparent mass m = pi/2 rho c^2, with c the wetted
// half beam and its pile-up, takes up momentum m w. Force on a section:
//   slam     1/2 rho 2b Cs(h) w^2     measured for circular sections
//   flow     m U dw/dz                the keel bends away from or into the flow
//   skin     friction along the wetted girth
//   side     cross flow on the submerged side
// Behind the bend of a tail that sweeps up w falls aft, and the second term
// pulls the tail down. That suction is what raises the nose of a transport
// that ditches. Water follows the bend only as far as the atmosphere can press
// it there. Past that point a pocket of vapour opens. The atmosphere bends the
// water back, and where it meets the hull again it gives up the speed it has
// across it. A pocket that runs out to the end of the wetted length fills with
// air and pulls no more. Both fronts travel at 1.8 times the speed along the
// hull, as measured at full scale (Spinosa, Grizzi and Iafrati,
// arXiv 2408.06952, section 3.6).
// That view holds while the hull is fast for its length. Slower, the waves it
// makes take over, see wave_making(). Both count energy left in the water, so
// the larger of the two is used and not their sum.
// Chines and the wake of the nose on the aft body are not in the model.
void AircraftSlot::plane_hull(const Motion& body,double level,Vec up,double h,std::vector<HullPatch>& out){
    const auto& form=structure.hull_form();
    constexpr int bays=HullDesign::bays;
    constexpr double boil=98.e3;
    constexpr double friction=.003,cross_flow=.8,front=1.8;
    constexpr int slices=4;
    struct Cut {
        bool whole=false;
        double keel=0.,beam=0.,tall=0.,depth=0.,entry=0.,bend=0.;
        Vec at{},out{},velocity{};
        Vec down{}; // across the hull, straight into the water
        Swell sea{};
    };
    std::array<Cut,bays> cut;
    const auto owner=[](int i){return i<bays/3?Nose:i<2*bays/3?Keel:Tail;};
    for(int i=0;i<bays;++i){
        const auto& piece=structure.part(owner(i));
        auto& c=cut[i];
        c.whole=piece.active && !piece.detached && structure.hull_left(i)>.35;
        const double a=form.half[i],b=form.depth[i];
        c.sea=swell(body,level,up,{0.,form.axis[i],.5*(form.edge[i]+form.edge[i+1])});
        auto& down=c.down;
        down=body.basis.body(-c.sea.up);down.z=0.;
        down=down.squared()>1.e-6?down.normalized():Vec{0.,-1.,0.};
        const double reach=std::hypot(a*down.x,b*down.y);
        c.keel=down.y*form.axis[i]+reach;
        c.beam=std::hypot(a*down.y,b*down.x);c.tall=2.*reach;
        c.at={a*a*down.x/reach,form.axis[i]+b*b*down.y/reach,.5*(form.edge[i]+form.edge[i+1])};
    }
    const Vec aft=body.basis.back;
    const auto beside=[&](int i,int step){
        const int j=i+step;
        return j>=0 && j<bays && cut[j].whole?j:i;
    };
    for(int i=0;i<bays;++i){
        auto& c=cut[i];
        if(!c.whole)continue;
        const int fore=beside(i,-1),rear=beside(i,1);
        const double slope=rear>fore?(cut[rear].keel-cut[fore].keel)/(cut[rear].at.z-cut[fore].at.z):0.;
        c.out=(body.basis.world(c.down)-aft*slope).normalized();
        c.velocity=body.point_velocity(c.at)-c.sea.flow;
        c.entry=c.velocity.dot(c.out);
        c.depth=c.sea.level-body.basis.world(c.at).dot(c.sea.up);
    }
    for(int i=0;i<bays;++i){
        const int fore=beside(i,-1),rear=beside(i,1);
        if(cut[i].whole && rear>fore)
            cut[i].bend=(cut[rear].entry-cut[fore].entry)/(cut[rear].at.z-cut[fore].at.z);
    }
    // Each bay meets the water gradually along its length.
    struct Load {double force=0.,slam=0.,mass=0.,wet=0.,girth=0.,side=0.,front=0.,moment=0.,weight=0.;};
    std::array<Load,bays> load;
    double apparent=0.;
    // Distance from the hull to the water that has left it, and the speed
    // across the hull with which it left.
    double gap=-1.,path=0.;
    int opened=-1;
    // Air moves into or out of the bays from first to last.
    const auto breathe=[&](int first,int last,double goal,double ahead){
        const double run=std::max(.1,form.edge[last+1]-form.edge[first]);
        for(int j=first;j<=last;++j)
            hull_air[j]+=(goal-hull_air[j])*std::min(1.,front*std::max(1.,ahead)*h/run);
    };
    for(int i=0;i<bays;++i){
        const auto& c=cut[i];
        if(!c.whole){
            if(opened>=0)breathe(opened,i-1,1.,-cut[i-1].velocity.dot(aft));
            gap=-1.;opened=-1;hull_air[i]=1.;continue;
        }
        const double length=form.edge[i+1]-form.edge[i],ahead=std::max(0.,-c.velocity.dot(aft));
        const double stagnation=.5*rho*c.velocity.squared();
        auto& l=load[i];
        bool touched=false;
        for(int k=0;k<slices;++k){
            const double f=(k+.5)/slices-.5;
            const auto& n=cut[beside(i,f<0.?-1:1)];
            const auto mix=[&](double Cut::*m){return std::lerp(c.*m,n.*m,std::abs(f));};
            const double entry=mix(&Cut::entry);
            const double depth=mix(&Cut::depth)-std::max(0.,gap);
            if(depth<=0.){
                if(opened>=0)breathe(opened,i,1.,ahead);
                gap=-1.;opened=-1;continue;
            }
            touched=true;
            const double beam=mix(&Cut::beam),tall=mix(&Cut::tall);
            const double t=std::min(1.,depth/tall);
            const double wet=t<.5?std::min(beam,2.*std::numbers::sqrt2*beam*std::sqrt(t*(1.-t))):beam;
            const double mass=.5*std::numbers::pi*rho*wet*wet;
            const double slam=entry>0.?rho*beam*slam_coefficient(t)*entry*entry:0.;
            const double hold=wet*std::min(boil,stagnation)*(1.-hull_air[i]);
            double force=std::min(slam+mass*ahead*mix(&Cut::bend),std::max(slam,2.*wet*stagnation));
            if(gap<0. && force<-hold){gap=1.e-9;path=entry;opened=i;force=-hold;}
            else if(gap>=0.){
                const double run=length/(slices*std::max(1.,ahead));
                path-=hold/mass*run;gap+=(path-entry)*run;
                force=-hold;
                if(gap<=0.){
                    force=mass*ahead*std::max(0.,entry-path)*slices/length;
                    breathe(opened,i,0.,ahead);
                    gap=-1.;opened=-1;
                }
            }
            // A section that bobs sends waves out to both sides, and they carry
            // its motion away. Strip theory: rho g^2 A^2 / w^3 per metre and
            // m/s, with A the height of the wave over that of the motion, at
            // the frequency at which this section floats.
            if(const double line=4.*beam*std::sqrt(t*(1.-t));line>.01){
                const double under=.5*std::numbers::pi*beam*tall*t;
                const double beat=std::sqrt(gravity*line/(under+.125*std::numbers::pi*line*line));
                const double wave=-std::expm1(-beat*beat*line/gravity);
                force+=rho*gravity*gravity*wave*wave/(beat*beat*beat)*entry;
            }
            l.force+=force/slices;l.slam+=slam/slices;l.mass+=mass/slices;l.wet+=wet/slices;
            l.girth+=(beam+.5*tall)*std::acos(std::clamp(1.-2.*t,-1.,1.))/slices;
            l.side+=std::min(depth,tall)/slices;
            l.front+=.5*beam*tall*(std::acos(std::clamp(1.-2.*t,-1.,1.))-2.*(1.-2.*t)*std::sqrt(t*(1.-t)))/slices;
            l.moment+=std::abs(force)*f*length;l.weight+=std::abs(force);
        }
        apparent+=l.mass*length;
        if(!touched)hull_air[i]=1.;
        else if(opened<0)breathe(i,i,0.,ahead);
    }
    if(opened>=0)breathe(opened,bays-1,1.,-cut[bays-1].velocity.dot(aft));
    if(apparent<=0.)return;
    const std::size_t first=out.size();
    double power=0.,pulled=0.;
    double under=0.,ahead=0.,resisted=0.;
    for(int i=0;i<bays;++i)if(cut[i].whole){
        const double volume=load[i].front*(form.edge[i+1]-form.edge[i]);
        under+=volume;ahead-=volume*cut[i].velocity.dot(aft);
    }
    if(under>0.)ahead/=under;
    water.since+=h;
    if(water.since>=1./60. || under<=0. || std::abs(ahead)<.5){
        water.since=0.;water.making=0.;
        if(under>0. && std::abs(ahead)>=.5){
            std::array<double,bays> area{},deep{};
            for(int i=0;i<bays;++i)if(cut[i].whole){area[i]=load[i].front;deep[i]=load[i].side;}
            water.making=wave_making(form.edge.data(),area.data(),deep.data(),bays,std::abs(ahead))/(ahead*ahead);
        }
    }
    const Vec heading=aft*(ahead>0.?-1.:1.);
    for(int i=0;i<bays;++i){
        const auto& c=cut[i];
        const auto& l=load[i];
        if(!c.whole || l.wet<=0.)continue;
        const double length=form.edge[i+1]-form.edge[i],speed=c.velocity.length();
        // The apparent mass shares the change of speed that the force makes.
        const double shared=1./(1.+apparent*body.inverse_mass(c.at,c.out));
        HullPatch p;
        p.part=owner(i);p.at=c.at;p.normal=c.out;p.entry=std::max(0.,c.entry);p.speed=speed;
        if(l.weight>0.)p.at.z+=l.moment/l.weight;
        p.pressure=std::max(0.,l.force)/(2.*std::max(l.wet,.25*c.beam));
        p.area=2.*l.wet*length;p.beam=l.wet;p.bay=i;
        double push=l.force*shared*length*h;
        if(push*c.entry>0.)push/=1.+std::abs(push)*body.inverse_mass(c.at,c.out)/std::abs(c.entry);
        p.impulse=-c.out*push;resisted+=push*c.out.dot(heading);
        water.bed_n[i]=push/h;water.bed_m2[i]=p.area;
        p.work=std::max(0.,push*c.entry);
        if(push<0.)pulled+=std::min(0.,push*c.entry);
        const Vec along=c.velocity-c.out*c.entry,side=body.basis.world({-c.down.y,c.down.x,0.});
        Vec drag=along*(-.5*rho*friction*l.girth*length*along.length());
        const double slip=c.velocity.dot(side);
        drag-=side*(.5*rho*cross_flow*l.side*length*slip*std::abs(slip));
        drag*=h;
        if(speed>1.e-6)drag*=1./(1.+drag.length()*body.inverse_mass(c.at,c.velocity/speed)/speed);
        p.impulse+=drag;
        power-=p.impulse.dot(c.velocity);
        out.push_back(p);
    }
    if(const double lacking=water.making*ahead*ahead*h-std::max(0.,resisted);lacking>0. && under>0.){
        const double mass=1./body.inverse_mass({},heading);
        const double eased=lacking/(1.+lacking/(mass*std::abs(ahead)));
        for(std::size_t k=first;k<out.size();++k){
            auto& p=out[k];
            const int i=p.bay;
            p.impulse-=heading*(eased*load[i].front*(form.edge[i+1]-form.edge[i])/under);
        }
    }
    // The water has no energy of its own to give.
    if(power<0. && pulled<0.){
        const double keep=saturate(1.+power/-pulled);
        for(std::size_t k=first;k<out.size();++k){
            auto& p=out[k];
            const double push=-p.impulse.dot(p.normal);
            if(push<0.)p.impulse+=p.normal*(push*(1.-keep));
        }
    }
    // Where the part ahead is gone the hull is an open tube. Water runs in
    // along the wall and past whatever is installed, which takes some of its
    // speed. A wing box low in the hull or the end of the tube stops the rest.
    // The frames do not: a web 1.5 mm thick and 0.15 m deep bends flat at some
    // 20 kPa, a hundredth of the pressure of this stream. Stopped on the first
    // frame, the water tore off one bay after the other.
    int open=-1;
    for(int i=1;i<bays && open<0;++i)if(cut[i].whole && !cut[i-1].whole && load[i].front>0.)open=i;
    const double inside=open<0?0.:std::max(0.,-cut[open].velocity.dot(aft));
    if(inside<=0.){water.stream=0.;return;}
    water.stream+=inside*h;
    const double mouth=load[open].front,dynamic=.5*rho*inside*inside;
    // Friction on a wall with folded frames. Installed equipment weighs about
    // 400 kg for each cubic metre of its own. Both are estimates.
    constexpr double rough=.01,packed=400.;
    const auto& shell=structure.hull_shell();
    const auto& root=spec.plan.ribs[0];
    double left=1.;
    for(int i=open;i<bays && cut[i].whole && left>.01;++i){
        const double length=form.edge[i+1]-form.edge[i];
        if(form.edge[i]-form.edge[open]>water.stream)break;
        const auto& piece=structure.part(owner(i));
        double room=0.,metal=0.;
        for(int k=0;k<bays;++k)if(owner(k)==owner(i)){
            const double span=form.edge[k+1]-form.edge[k];
            room+=std::numbers::pi*form.half[k]*form.depth[k]*span;
            const auto fore=std::max(0,k-1),rear=std::min(k,bays-2);
            metal+=.5*(shell.cut[fore].area+shell.cut[rear].area)*span*section_material(spec,owner(i)).density;
        }
        const double wall=rough*std::max(load[i].girth,load[open].girth)*length;
        const double spar=root.leading+.15*root.chord();
        const bool box=spar>=form.edge[i] && spar<form.edge[i+1] && root.height<form.axis[i];
        double share=box || i+1==bays || !cut[i+1].whole?1.:
            1.-(1.-saturate((piece.mass-metal)/(packed*room)))*std::exp(-wall/mouth);
        // What stands in the way folds and lets the rest pass.
        const double crush=structure.compaction(owner(i)).plateau_pa;
        share=std::min(share,crush/std::max(1.,dynamic*left));
        const double stopped=dynamic*left*share;
        HullPatch p;
        const double depth=std::min(std::max(0.,cut[i].depth),cut[i].tall);
        p.part=owner(i);p.normal=cut[i].out;p.speed=inside;
        // Middle of the wetted part of the section.
        p.at=cut[i].at-cut[i].down*(depth*(.6-.1*depth/cut[i].tall));
        p.pressure=stopped;p.area=mouth;
        const double push=stopped*mouth*h;
        p.impulse=aft*(push/(1.+push*body.inverse_mass(p.at,aft)/inside));
        p.work=.5*p.impulse.dot(aft)*inside;
        out.push_back(p);
        left*=1.-share;
    }
}
AircraftSlot::Swell AircraftSlot::swell(const Motion& body,double level,Vec up,Vec point)const{
    if(!water.sea.rough())return {level,up,{}};
    const Vec arm=body.basis.world(point);
    const auto place=water.sea.at(body.pos,arm);
    return {Vec{arm.x,level+place.height,arm.z}.dot(place.normal),place.normal,place.velocity};
}
// A point inside the fuselage shell. An engine or a wing root in there
// meets no stream as long as that shell stands.
bool AircraftSlot::sheltered(Vec p)const{
    const auto& form=structure.hull_form();
    for(int i=0;i<HullDesign::bays;++i)if(p.z>=form.edge[i] && p.z<form.edge[i+1]){
        const auto& piece=structure.part(i<HullDesign::bays/3?Nose:i<2*HullDesign::bays/3?Keel:Tail);
        if(!piece.active || piece.detached || structure.hull_left(i)<=.35)return false;
        return std::pow(p.x/form.half[i],2)+std::pow((p.y-form.axis[i])/form.depth[i],2)<1.;
    }
    return false;
}

// Where the water goes that a hull pushes aside. Pressure at the edge of the
// wetted face falls to that of the air, so the sheet leaves with the full speed
// of the stream past the hull (Bernoulli) and only its direction changes. Seen
// from still water it then runs along with the hull and out to the side. The
// power spent on a sheet fixes its mass. A fifth of the power of the pressure
// goes into it, the rest stays behind as waves and turbulence. That share and
// the two angles are fitted.
std::vector<WaterJet> AircraftSlot::water_jets()const{
    std::vector<WaterJet> out;
    if(!water.contact)return out;
    constexpr double share=.2,turned=70.*radians,raised=40.*radians,least=.2,crest=.4;
    const Frame basis=frame();
    const auto& form=structure.hull_form();
    for(int k=0;k<int(water.stir.size());++k){
        const auto& s=water.stir[k];
        if(s.watt<1.)continue;
        const Vec at=s.at/s.watt,v=s.speed/s.watt;
        const double speed=v.length();
        if(speed<1.)continue;
        const bool hull=k<Immersion::hull_stirs;
        const int id=k-Immersion::hull_stirs;
        const bool panel=!hull && ((id>=RootL && id<=WingR) || id==StabL || id==StabR);
        const Vec level{v.x,0.,v.z};
        Vec out_side=basis.right;out_side.y=0.;
        out_side=out_side.squared()>1.e-6?out_side.normalized():Vec{1.,0.,0.};
        const Vec rise{0.,1.,0.};
        for(int side:{-1,1}){
            if(panel && side*at.x<0.)continue;
            WaterJet j;
            j.key=2*k+(side>0);
            j.velocity=level*(1.-std::cos(turned))+
                (out_side*(side*std::cos(raised))+rise*std::sin(raised))*(speed*std::sin(turned));
            // A sheet that gravity stops within a hand's breadth never leaves
            // the surface. It is a bow wave. The height is a fit.
            const double rise_m=j.velocity.y*j.velocity.y/(2.*gravity);
            j.kg_s=share*s.watt*(panel?1.:.5)/(.5*j.velocity.squared())*-std::expm1(-rise_m*rise_m/(crest*crest));
            if(j.kg_s<least)continue;
            j.at=at+Vec{side*s.beam/s.watt,0.,0.};
            j.level=water.surface+(water.sea.rough()?water.sea.at(geo(),basis.world(j.at)).height:0.);
            if(hull){
                constexpr int group=HullDesign::bays/Immersion::hull_stirs;
                j.reach={0.,0.,.5*(form.edge[(k+1)*group]-form.edge[k*group])};
            }else{
                const auto& half=structure.part(id).half;
                j.reach=panel?Vec{.6*half.x,0.,0.}:Vec{0.,0.,.5*half.z};
            }
            out.push_back(j);
        }
    }
    return out;
}

// Integration over the surviving, deformed surface. Lift on a moving
// inclined bottom is evaluated separately from displacement at rest. Only
// part of the work lost to spray and wake is transmitted to the truss.
// Wetting coefficients and sealed volume fractions are game estimates.
void AircraftSlot::interact_water(Motion& body,const Floor& floor,const std::vector<SkinCell>& cells,
                                  double h,bool live) {
    std::array<Wetted,part_count> sum{};
    const Vec initial_cabin=body.point_velocity(spec.eye);
    water.contact=false;
    water.displaced=water.flooded=water.impact=0.;
    water.surface=floor.elevation;
    constexpr double blur=.03; // s, over which the spray is averaged
    const double fresh=-std::expm1(-h/blur);
    for(auto& s:water.stir)s.fade(1.-fresh);
    const auto still=floor.normal;
    const double rest=floor.elevation-body.pos.alt;
    double first_depth=-1.;
    // Length of the torn stretch of the fuselage around each bay, zero where
    // the shell still stands and plane_hull() carries the moving water. What
    // is left of a torn stretch is an open stump in the stream.
    const auto& form=structure.hull_form();
    constexpr int bays=HullDesign::bays;
    const auto owner=[](int i){return i<bays/3?Nose:i<2*bays/3?Keel:Tail;};
    std::array<double,bays> torn{};
    for(int first=0;first<bays;){
        int end=first;
        while(end<bays && structure.part(owner(end)).active && !structure.part(owner(end)).detached && structure.hull_left(end)<=.35)++end;
        for(int i=first;i<end;++i)torn[i]=form.edge[end]-form.edge[first];
        first=std::max(end,first+1);
    }
    for(const auto& cell:cells){
        const int id=cell.bounds.part;
        const auto& piece=structure.part(id);
        if(!piece.active || piece.detached)continue;
        auto& part=sum[id];
        const bool gear=gear_part_id(id);
        const bool fin=id==FinL||id==FinR;
        const bool panel=id>=RootL&&id<=WingR;
        const bool engine=motor(id);
        const bool solid=gear || pylon(id) || engine;
        double capacity=panel_limit(section_material(spec,id),piece,solid,panel);
        if(panel && cell.panel==1)capacity=std::max(capacity,cover_limit(section_material(spec,id),spec.plan.wing_support,piece));
        // Four columns per cell, sampled about the midpoints of the faces.
        // Corner order is span, thickness, chord, shared with collision_skin.
        const auto& p=cell.point;
        const Vec width=((p[1]-p[0])+(p[5]-p[4]))*.5;
        const Vec chord=((p[4]-p[0])+(p[5]-p[1]))*.5;
        const Vec thickness=((p[2]-p[0])+(p[7]-p[5]))*.5;
        const double nominal=std::abs(width.cross(chord).dot(thickness));
        const double shape=gear?.42:fin?.57:panel?.58:engine?.69:.765;
        const double volume=nominal*shape;
        part.volume+=volume;
        const auto [level,up,flow]=swell(body,rest,still,cell.bounds.center);
        const Vec axis=body.basis.body(up);
        const double projected=std::max(.006,std::abs(axis.dot(thickness))+
                         .41*(std::abs(axis.dot(width))+std::abs(axis.dot(chord))));
        const double bottom=level-body.basis.world(cell.bounds.center).dot(up);
        if(bottom+cell.bounds.half.length()+body.velocity.length()*h<0.)continue;
        const double area=.25*volume/projected;
        const double held=std::lerp(1.,solid?.41:.074,water.fill[id]);
        const Vec facing=body.basis.world(chord.cross(width).normalized());
        const Vec normal=facing.dot(up)>0.?facing:-facing;
        const Vec middle=cell.bounds.center;
        int bay=0;
        while(bay+1<bays && middle.z>=form.edge[bay+1])++bay;
        const double stump=barrel(id)?torn[bay]:0.;
        for(int k:{0,1,4,5}){
            const Vec arm=middle*.30+(p[k]+p[k+2])*.35;
            const Vec initial_v=body.point_velocity(arm)-flow;
            const double entry=-initial_v.dot(up);
            const double depth=level-body.basis.world(arm).dot(up)+.5*projected+.5*entry*h;
            if(depth<=0.)continue;
            water.contact=true;
            if(depth>first_depth){first_depth=depth;water.first=id;}
            const double fraction=saturate(depth/projected);
            const double displaced=.25*volume*fraction;
            const double wetted=area*std::sqrt(fraction);
            part.wet+=displaced;
            part.head=std::max(part.head,depth);
            const double sealed=displaced*held;
            water.displaced+=sealed;
            const Vec lift=up*(rho*gravity*sealed*h);
            if((barrel(id) && stump<=0.) || sheltered(arm)){
                // The sections of plane_hull() carry the moving water.
                body.apply(arm,lift);
                const auto local=body.basis.body(lift);
                structure.reaction(id,arm,local);
                if(live)dynamics.impulse(arm,local);
                continue;
            }
            const double speed=initial_v.length();
            const Vec dir=initial_v.normalized();
            const double entering=std::max(0.,entry);
            const double down=-initial_v.dot(normal);
            // Steady flow past a flat face that the water leaves at its
            // edges, for the aspect ratio of the whole surface: Shuford's
            // theory of planing plates (NACA Report 1355), the circulation
            // term and the flow across the face. Near a right angle the
            // latter falls to .88, a plate square to the stream with its
            // wake open. Water reaches the upper face only once that is
            // covered too.
            const double across=std::min(chord.length()*(panel?3.:1.),2.*(panel?piece.half.x:piece.half.z));
            const double slope=std::min(1.,std::abs(down)/std::max(1.e-6,speed)),level_share=1.-slope*slope;
            const double aspect=panel?spec.span_m*spec.span_m/spec.area_m2:2.*piece.half.x/std::max(.1,2.*piece.half.z);
            const double lifting=.5*std::numbers::pi*aspect/(1.+aspect)*std::asin(slope)*std::sqrt(level_share)*(1.-slope)+
                slope*slope*(4./3.*level_share+.88*slope*slope);
            // The sheet of water above a face under way turns with it and can
            // push no harder than its own momentum allows.
            const double sheet=std::max(0.,depth-projected);
            const double cover=down>=0.?1.:
                saturate(2.*sheet*slope/std::max(1.e-6,std::max(.05,across)*lifting));
            const double face=.5*rho*wetted*cover*speed*speed*lifting;
            // While it sinks in, a plate gathers the added mass of its lower
            // face, rho pi/8 c for each square metre of a strip of width c.
            const double gathered=fraction<1.?rho*std::numbers::pi*.125*across*area*entering/projected:0.;
            const Vec thrust=(normal*std::copysign(face,down)+up*(gathered*entering))*h;
            // Skin friction on both wetted faces and, for a section with its
            // wake open to the air, pi/8 (t/c)^2 of its plan area (Tulin).
            const double thin=projected/std::max(.05,across);
            const double nose=std::abs(body.basis.back.dot(dir));
            const double lateral=std::abs(body.basis.right.dot(dir));
            const double frontal=std::min(1.,projected/std::max(.2,stump>0.?stump:chord.length()));
            // A stump stops the stream like a short open cylinder, end on or
            // from the side (Hoerner, Fluid-Dynamic Drag, 1965, chapter 3).
            const double blunt=gear?.61:engine?.104:solid?.053:stump>0.?.8:0.;
            const double flank=solid?.198:stump>0.?.8*std::min(1.,projected/(2.*form.half[bay])):0.;
            const double rubbing=.003*(1.+saturate(depth/projected-1.));
            const double factor=blunt*frontal*nose+flank*lateral+
                rubbing+(solid?0.:std::numbers::pi*.125*std::min(.25,thin*thin));
            const Vec drag=-dir*(.5*rho*wetted*factor*speed*speed*std::sqrt(fraction)*h);
            // Quadratic resistance on the mass felt at this point, integrated
            // over the step: u' = -k u^2. It slows the water entry and never
            // turns it round, whatever the step.
            Vec reaction=thrust+drag;
            double eased=1.;
            if(const double push=reaction.length();push>1.e-9){
                const Vec direction=reaction/push;
                const double closing=-initial_v.dot(direction);
                eased=closing>0.?1./(1.+push*body.inverse_mass(arm,direction)/closing):0.;
                reaction*=eased;
            }
            const Vec impulse=reaction+lift;
            body.apply(arm,impulse);
            const auto local=body.basis.body(impulse);
            structure.reaction(id,arm,local);
            if(live)dynamics.impulse(arm,local);
            structure.water_impulse(id,arm,local);
            const Vec passing=(initial_v+body.point_velocity(arm)-flow)*.5;
            const double work=std::max(0.,-reaction.dot(passing));
            // Friction throws nothing up, and neither does what a face does
            // well below the surface.
            const double parted=-eased*(thrust+drag*(1.-rubbing/factor)).dot(passing);
            if(parted>0.)water.stir[Immersion::hull_stirs+id].add(
                parted/h*fresh*std::exp(-sheet/std::max(.1,projected)),arm,passing,panel?0.:piece.half.x);
            // Friction heats water. Only the normal impact and the
            // intercepted frontal flow are available to deform the shell.
            // The gathered mass is that of the whole face, not of the sliver
            // already under the surface.
            const double pressure=eased*(face/std::max(1.e-8,wetted)+gathered*entering/area);
            // Blunt fittings also stop part of the stream on their front.
            const double ram=.5*rho*speed*speed*std::sqrt(fraction);
            const double incidence=saturate(entering/std::max(.01,speed));
            const double rake=std::max(incidence,saturate(std::max(0.,down)/std::max(.01,speed)));
            const double exposure=solid || stump>0.?std::clamp(1.-.0067/factor,0.,1.):rake;
            const double load=pressure+(solid || stump>0.?ram*exposure*std::lerp(.58,.93,rake):0.);
            water.peak_pa=std::max(water.peak_pa,load);
            const double plastic=saturate(1.-capacity/std::max(load,1.));
            const double normal_work=std::max(0.,-.5*eased*thrust.dot(initial_v+body.point_velocity(arm)-flow));
            // The wetted face that carries stagnation pressure is also
            // loaded in a shallow entry. Through-flow over the elastic
            // face transfers very little work until the skin folds.
            const double folded=saturate(1.-3.8*capacity/std::max(load,1.));
            // Once panel supports yield, newly exposed frames intercept
            // the stream too. Bound the extra work by the face's own
            // drag work, including shallow entry of a banked wing.
            const double edge_load=saturate(std::abs(facing.dot(dir))*plastic+lateral);
            const double intercepted=std::lerp(std::min(work,normal_work),work,
                                                exposure*std::lerp(std::max(rake,edge_load),1.,folded));
            // Longitudinal flow primarily leaves as spray and wake.
            // Broadside impact couples a much larger share to the shell.
            const double transferred=intercepted*plastic*plastic*std::lerp(solid?.23:.36,.71,rake);
            const auto d=arm-piece.center;
            const double along=(panel?std::abs(arm.x)-std::abs(piece.center.x):d.z)/
                std::max(.01,panel?piece.half.x:piece.half.z);
            const int bin=std::clamp(int(1.5*(along+1.)),0,2)*2+int((panel?d.z:d.x)>0.);
            auto& patch=part.patches[bin];
            if(transferred>patch.dominant){
                patch.interval=cell.interval;patch.panel=cell.panel;patch.dominant=transferred;
            }
            patch.work+=transferred;
            patch.impulse+=local;
            const auto weight=impulse.length();
            patch.where+=arm*weight;patch.weight+=weight;
            patch.area+=wetted;
        }
    }
    const bool shared=spec.id=="F-20";
    const auto duct=[&](int k){
        const int i=shared?0:k;
        const auto at=inlet_mouth(spec,structure,k);
        const double lip=spec.id=="MiG-29A"?.385:std::clamp(structure.part(engine_part(i)).half.y*.67,.12,.84);
        return std::pair{at,lip};
    };
    // The compressor blocks a flooded duct. Water that runs into the intake
    // stops there and leaves its momentum.
    for(int k=0;k<(shared?2:spec.engine_count);++k){
        int id=engine_part(shared?0:k);
        if(structure.part(id).detached)continue;
        const auto [at,lip]=duct(k);
        const auto [level,up,flow]=swell(body,rest,still,at);
        const double t=saturate((level-body.basis.world(at).dot(up)+lip)/(2.*lip));
        const double ahead=std::max(0.,-(body.point_velocity(at)-flow).dot(body.basis.back));
        if(t<=0. || ahead<=0.)continue;
        if(sheltered(structure.part(id).center)){
            const auto& form=structure.hull_form();
            int bay=0;
            while(bay+1<HullDesign::bays && at.z>=form.edge[bay+1])++bay;
            id=bay<HullDesign::bays/3?Nose:bay<2*HullDesign::bays/3?Keel:Tail;
            if(structure.part(id).detached)continue;
        }
        const double area=lip*lip*(std::acos(1.-2.*t)-2.*(1.-2.*t)*std::sqrt(t*(1.-t)));
        const double stopped=.5*rho*area*ahead*ahead*h;
        const Vec impulse=body.basis.back*(stopped/(1.+stopped*body.inverse_mass(at,body.basis.back)/ahead));
        body.apply(at,impulse);
        const auto local=body.basis.body(impulse);
        structure.reaction(id,at,local);
        structure.water_impulse(id,at,local);
        if(live)dynamics.impulse(at,local);
        water.contact=true;
        const auto& piece=structure.part(id);
        const int third=std::clamp(int(1.5*((at.z-piece.center.z)/std::max(.01,piece.half.z)+1.)),0,2);
        auto& patch=sum[id].patches[third*2+int(at.x>piece.center.x)];
        const double weight=impulse.length();
        patch.impulse+=local;patch.where+=at*weight;patch.weight+=weight;patch.area+=area;
    }
    std::vector<HullPatch> strips;
    water.bed_n.fill(0.);water.bed_m2.fill(0.);
    plane_hull(body,rest,still,h,strips);
    for(const auto& s:strips){
        body.apply(s.at,s.impulse);
        const auto local=body.basis.body(s.impulse);
        structure.reaction(s.part,s.at,local);
        if(live)dynamics.impulse(s.at,local);
        water.contact=true;
        water.peak_pa=std::max(water.peak_pa,s.pressure);
        const auto& piece=structure.part(s.part);
        const double capacity=panel_limit(section_material(spec,s.part),piece,false,false);
        const double plastic=saturate(1.-capacity/std::max(s.pressure,1.));
        const double rake=saturate(s.entry/std::max(.01,s.speed));
        const double transferred=s.work*plastic*plastic*std::lerp(.36,.71,rake);
        if(s.bay>=0 && s.work>0.)water.stir[s.bay*Immersion::hull_stirs/HullDesign::bays].add(
            s.work/h*fresh,s.at,body.point_velocity(s.at)-swell(body,rest,still,s.at).flow,s.beam);
        const auto d=s.at-piece.center;
        const int bin=std::clamp(int(1.5*(d.z/std::max(.01,piece.half.z)+1.)),0,2)*2+int(d.x>0.);
        auto& patch=sum[s.part].patches[bin];
        const auto weight=s.impulse.length();
        patch.work+=transferred;patch.impulse+=local;
        patch.where+=s.at*weight;patch.weight+=weight;patch.area+=s.area;
    }
    if(!water.contact)return;
    water.wet_time+=h;
    const Vec change=body.point_velocity(spec.eye)-initial_cabin;
    const double nz=change.dot(body.basis.up)/(gravity*h);
    for(int i=0;i<crew_count;++i){
        if((!i && escape.launched) || !aboard(i))continue;
        (i?additional_crew[i-1]:structure.pilot()).jolt(change,nz);
    }
    for(int id=0;id<part_count;++id){
        const auto& p=sum[id];
        if(p.volume<1.e-7)continue;
        const auto& section=structure.part(id);
        if(p.wet>0.){
            structure.wet_section(id,p.wet/p.volume,h);
            const double damage=1.-section.integrity();
            const double gaps=(motor(id)?.092:id==Nose?.00045+canopy*.09:.00026)+.106*damage*damage;
            // Integrate the submerged part of each aperture. A hole in
            // the upper surface cannot take in water through the keel.
            // As the compartment fills, its internal head opposes inflow.
            const double span=std::max(.01,p.head*p.volume/p.wet);
            const double inside=water.fill[id]*std::min(span,2.*section.half.length());
            const double net=std::max(0.,p.head-inside);
            double flux=gaps*std::sqrt(net)*saturate(p.wet/p.volume*3.);
            if(id<Pylon0)for(const auto& cut:structure.openings(id)){
                if(cut.radius<1.e-6)continue;
                const auto opening=structure.material_point(id,cut.center);
                const auto [level,up,flow]=swell(body,rest,still,opening);
                const double head=level-body.basis.world(opening).dot(up);
                const double wet=saturate(.5+.5*head/cut.radius);
                const double pressure=std::min(net,std::max(0.,head+.5*cut.radius*(1.-wet)));
                flux+=std::numbers::pi*cut.radius*cut.radius*wet*std::sqrt(pressure);
            }
            water.fill[id]=saturate(water.fill[id]+.62*std::sqrt(2.*gravity)*flux*h/p.volume);
        }
        water.flooded+=p.volume*water.fill[id];
        for(const auto& patch:p.patches){
            if(patch.weight<.001)continue;
            const Vec at=patch.where/patch.weight;
            water.crush_work+=patch.work;
            water.impact+=patch.work;
            if(patch.work>1.)absorb(id,at,patch.impulse,patch.work);
            const double radius=std::clamp(std::sqrt(patch.area/std::numbers::pi),.06,.74);
            structure.crush(id,at,patch.impulse,radius,patch.work,patch.interval,patch.panel);
        }
    }
    for(int k=0;k<(shared?2:spec.engine_count);++k){
        const int i=shared?0:k;
        if(structure.part(engine_part(i)).detached || water.ingestion[i]>=1.)continue;
        const auto [intake,lip]=duct(k);
        const auto [level,up,flow]=swell(body,rest,still,intake);
        const double depth=level-body.basis.world(intake).dot(up)+lip;
        const double fraction=saturate(depth/(2.*lip));
        if(fraction<=0.)continue;
        const double inflow=std::max(0.,-body.point_velocity(intake).dot(body.basis.back));
        const double demand=saturate(flight.engines[i].n2/100.);
        const double opening=spec.id=="MiG-29A"?1.-systems.state().intake[i].ramp:1.;
        water.ingestion[i]=saturate(water.ingestion[i]+h*fraction*opening*(.49+3.4*demand+.12*inflow));
        if(water.ingestion[i]>=1.)commands.run[i]=false;
    }
    const auto [level,up,flow]=swell(body,rest,still,spec.eye);
    const auto seat=body.basis.world(spec.eye).dot(up);
    water.underwater=level>seat?water.underwater+h:std::max(0.,water.underwater-h);
    if(water.fill[Keel]>.37 || water.fill[Nose]>.25 || water.underwater>.19)water.bus_wet=true;
}
} // namespace aircombat
