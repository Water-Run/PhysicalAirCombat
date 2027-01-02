// SPDX-License-Identifier: GPL-3.0-or-later
// Shear, bending and torsion along the fuselage. Everything that touches the
// aircraft is summed against the inertia it causes, so that both free ends
// carry nothing. A cut loaded beyond the strength of its shell stretches at
// the rate at which the excess can move the two halves apart.
#include <functional>
#include <aircombat/structure.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/shell.hpp>
#include <aircombat/spoilers.hpp>
#include <algorithm>
#include <cmath>

namespace aircombat {
namespace {
constexpr int bands=MaterialGrid::length;
constexpr double tear_hz=1440.; // clock of a section that tears
constexpr double damping=.05;  // of the swing of the two halves about a cut
bool barrel(int id){return id==Keel || id==Nose || id==Tail;}
int segment(int id){return id==Nose?0:id==Keel?1:2;}
// Solve J a = b for the symmetric inertia built from second moments.
Vec against(Vec square,Vec cross,Vec b){
    const double xx=square.y+square.z,yy=square.x+square.z,zz=square.x+square.y;
    const double xy=-cross.x,yz=-cross.y,zx=-cross.z;
    const Vec a{yy*zz-yz*yz,yz*zx-xy*zz,xy*yz-yy*zx};
    const double det=xx*a.x+xy*a.y+zx*a.z;
    if(!(det>1.e-9))return {};
    const Vec c{a.y,xx*zz-zx*zx,xy*zx-xx*yz},d{a.z,c.z,xx*yy-xy*xy};
    return Vec{a.dot(b),c.dot(b),d.dot(b)}/det;
}
}

void Structure::Stock::add(double kg,Vec r){
    mass+=kg;first+=r*kg;
    square+=Vec{r.x*r.x,r.y*r.y,r.z*r.z}*kg;
    cross+=Vec{r.x*r.y,r.y*r.z,r.z*r.x}*kg;
}
void Structure::Stock::add(const Stock& s){
    mass+=s.mass;first+=s.first;square+=s.square;cross+=s.cross;
}
Vec Structure::Stock::spread(Vec v)const{
    return {square.x*v.x+cross.x*v.y+cross.z*v.z,
            cross.x*v.x+square.y*v.y+cross.y*v.z,
            cross.z*v.x+cross.y*v.y+square.z*v.z};
}

bool Structure::hull_at(double z)const{return hull_left(hull_.bay(z))>0.;}

int Structure::HullLayout::bay(double z)const{
    for(int k=0;k<3;++k)if(z<joint[k+1] || k==2){
        const double t=(z-joint[k])/(joint[k+1]-joint[k])*bands;
        return k*bands+std::clamp(int(t),0,bands-1);
    }
    return 0;
}

// A body or a wing is a bundle of long thin walled cells. Pressed across, the
// walls fold at plastic hinges, at half the yield stress times the square of
// the share of volume that is metal (Gibson and Ashby, honeycomb in its own
// plane). Pressed endwise, they carry the load as columns.
// A 707 barrel dropped at 6.1 m/s folded by 0.6 m below its floor at a mean of
// 4 g, its centre section with box and wheel wells was several times as hard
// (three sections dropped at Langley, NASA TM-85679 and TM-89025).
Compaction Structure::compaction(int id,Vec point,Vec normal)const{
    auto law=compaction(id);
    const bool motor=id==MotorL || id==MotorR || (id>=ExtraMotor && id<Pylon0);
    if(motor || gear_part_id(id) || pylon(id) || normal.squared()<1.e-12)return law;
    const bool fin=id==FinL || id==FinR;
    const auto& part=parts_[id];
    const auto mat=section_material(spec_,id);
    // The wing box stiffens the belly or the crown only where it lies there.
    const auto& root=spec_.plan.ribs[0];
    const bool box=std::abs(point.y-root.height)<.5*root.depth;
    const double stock=barrel(id)?hull_stock_[hull_.bay(point.z)]+(box?box_stock_[hull_.bay(point.z)]:0.):
        std::clamp(baseline_mass_[id]/(mat.density*8.*part.half.x*part.half.y*part.half.z),0.,1.);
    const double across=.5*law.dense_pa*stock*stock;
    if(across<=0. || across>=law.plateau_pa)return law;
    const auto n=normal.normalized();
    const double end=barrel(id)?n.z:fin?n.y:n.x,side=std::sqrt(std::max(0.,1.-end*end));
    law.plateau_pa=1./std::hypot(end/law.plateau_pa,side/across);
    // The fold ends on what is stowed inside. Equipment packs to about a tonne
    // per cubic metre.
    const double full=std::min(.9,1.4*baseline_mass_[id]/(1000.*8.*part.half.x*part.half.y*part.half.z));
    law.stroke_fraction=std::lerp(1.-full,law.stroke_fraction,end*end);
    return law;
}

void Structure::lay_out_hull(){
    auto& h=hull_;
    const auto& nose=parts_[Nose];const auto& keel=parts_[Keel];const auto& tail=parts_[Tail];
    // Box families overlap a little at the joints. Meet in the middle.
    h.joint={nose.center.z-nose.half.z,
             .5*(nose.center.z+nose.half.z+keel.center.z-keel.half.z),
             .5*(keel.center.z+keel.half.z+tail.center.z-tail.half.z),
             tail.center.z+tail.half.z};
    const auto edge=[&](int i){
        const int k=std::min(2,i/bands);
        return std::lerp(h.joint[k],h.joint[k+1],double(i-k*bands)/bands);
    };
    for(int i=0;i<hull_bays;++i){
        h.middle[i]=.5*(edge(i)+edge(i+1));
        if(i)hull_cut_[i-1].station=edge(i);
    }
    const auto cover=[&](std::array<double,hull_bays>& share,double from,double to,double center){
        double sum=0.,mean=0.,spread=0.;
        for(int i=0;i<hull_bays;++i)
            sum+=share[i]=std::max(0.,std::min(to,edge(i+1))-std::max(from,edge(i)));
        if(sum<=0.){share.fill(0.);share[h.bay(center)]=1.;return;}
        for(int i=0;i<hull_bays;++i){share[i]/=sum;mean+=share[i]*h.middle[i];}
        for(int i=0;i<hull_bays;++i)spread+=share[i]*(h.middle[i]-mean)*(h.middle[i]-mean);
        // Lean the distribution so that its centre is the given one.
        const double slope=spread>0.?(center-mean)/spread:0.;
        for(int i=0;i<hull_bays;++i)share[i]*=1.+slope*(h.middle[i]-mean);
    };
    for(int id:{Nose,Keel,Tail}){
        const auto& p=parts_[id];
        cover(h.share[segment(id)],p.center.z-p.half.z,p.center.z+p.half.z,p.center.z);
    }
    h.fuel=&fuel_tanks(spec_);
    double from=1.e9,to=-1.e9;
    for(const auto& cell:h.fuel->cells()){
        from=std::min(from,cell.center.z-cell.half.z);
        to=std::max(to,cell.center.z+cell.half.z);
    }
    const double center=h.fuel->tank[2].center.z;
    if(from>to){from=center-.5*keel.half.z;to=center+.5*keel.half.z;}
    cover(h.tank,from,to,center);
    // The published empty centre belongs to the whole aircraft. Equipment
    // that no part accounts for moves the hull stock until the sums agree.
    // Lengthwise only. The height of the empty centre is no measurement: the
    // flight model puts the centre with 75% fuel at its origin. To follow it
    // the hull of a high winged transport would lie 4 m below its own axis.
    Stock dry;
    for(int id=0;id<part_count;++id){
        const auto& p=parts_[id];
        if(!p.active)continue;
        const double own=p.mass-p.payload;
        if(barrel(id))for(int i=0;i<hull_bays;++i)dry.add(own*h.share[segment(id)][i],{0.,p.center.y,h.middle[i]});
        else dry.add(own,p.center);
    }
    const double lack=spec_.mass_x_m*dry.mass-dry.first.z;
    double spread=0.,mean=0.,weight=0.;
    for(int i=0;i<hull_bays;++i){
        h.fitted[i]=nose.mass*h.share[0][i]+keel.mass*h.share[1][i]+tail.mass*h.share[2][i];
        weight+=h.fitted[i];mean+=h.fitted[i]*h.middle[i];
    }
    mean/=weight;
    for(int i=0;i<hull_bays;++i)spread+=h.fitted[i]*(h.middle[i]-mean)*(h.middle[i]-mean);
    const double reach=std::max(h.middle.back()-mean,mean-h.middle.front());
    const double slope=std::clamp(lack/spread,-.9/reach,.9/reach);
    for(int i=0;i<hull_bays;++i)h.fitted[i]=1.+slope*(h.middle[i]-mean);
}

void Structure::stock_hull(){
    const auto& h=hull_;
    // About a third of what the body weighs is its structure, the mean of the
    // transports whose shell was compared with published weights. Frames and
    // floors follow the skin and stringers along the body. The covers of the
    // wing box run through it, and its webs, ribs and the keel beam weigh
    // about as much again.
    constexpr double structure=1./3.,framed=2.;
    const double cover_m=size_wing(spec_).root;
    const double kg=baseline_mass_[Nose]+baseline_mass_[Keel]+baseline_mass_[Tail];
    const double frames=structure*kg/std::max(1.,shell_->kg);
    for(int i=0;i<hull_bays;++i){
        const auto& cut=shell_->cut[std::min(i,hull_cuts-1)];
        const double face=std::numbers::pi*cut.half*cut.depth;
        hull_stock_[i]=std::min(.5,frames*cut.area/face);
        const bool inside=h.middle[i]>form_->front && h.middle[i]<form_->rear;
        box_stock_[i]=inside?std::min(.5,framed*4.*cover_m*cut.half/face):0.;
    }
}

void Structure::reaction(int id,Vec point,Vec impulse){
    if(id<0 || id>=part_count)return;
    contact_[id]+=impulse;
    contact_moment_[id]+=point.cross(impulse);
    audit_.contact+=impulse.length();
    if(!hull_.fuel)lay_out_hull();
    if(barrel(id))hull_contact_[hull_.bay(point.z)].add(point,impulse);
}

void Structure::trace_hull(const FlightState& f,const AirLoads* flow){
    if(!hull_.fuel)lay_out_hull();
    const auto& h=hull_;
    const auto pushed=contact_,twisted=contact_moment_;
    const auto pressed=hull_contact_;
    contact_seen_=contact_;
    contact_={};contact_moment_={};hull_contact_={};
    const Vec omega{f.q_rad_s,-f.r_rad_s,-f.p_rad_s};
    double external=0.;
    Vec applied{},touched{};
    // Shares of the bays in what belongs to the whole of a part.
    using Share=std::array<double,hull_bays>;
    const auto among=[](Share share,const Share& kept){
        double sum=0.;
        for(int i=0;i<hull_bays;++i)sum+=share[i]*=kept[i];
        if(sum>0.)for(auto& s:share)s/=sum;
        return share;
    };
    const auto intact=[&](int id){return !volumes_[id].lost && !parts_[id].detached;};
    const bool sound=intact(Nose) && intact(Keel) && intact(Tail);
    Share here{},tank=h.tank;
    std::array<Share,3> blown{};
    for(int i=0;i<hull_bays;++i)here[i]=hull_kept(i);
    for(int k=0;k<3;++k)blown[k]=sound?h.share[k]:among(h.share[k],here);
    if(!sound)tank=among(h.tank,here);
    // Once more for the rest of the step after a section has parted in it. The
    // sections end up with the loads of the body that is left.
    for(double left=fixed_dt;;){
        const bool first=left==fixed_dt;
        // A part that broke within has lost all that lay beyond the break. Air,
        // contacts and fuel were measured at the start of the step. What was on
        // a bay that has come off since has left with it. A bay crushed earlier
        // or in place hands on what it bears.
        Share kept{};
        for(int i=0;i<hull_bays;++i)kept[i]=hull_kept(i);
        const auto left_with=[&](int i){return here[i]>0. && kept[i]<=0.;};
        std::array<Wrench,hull_bays> bays{};
        std::array<Wrench,part_count> joint{};
        std::array<Stock,hull_bays> stock{};
        std::array<Stock,part_count> hung{};
        std::array<int,part_count> seat{};
        const auto count=[&](Vec force){if(first){applied+=force;external+=force.length();}};
        const auto load=[&](int id,Vec at,Vec force){joint[seat[id]].add(at,force);count(force);};
        // A chain of parts reaches the hull through its innermost member.
        for(int id=0;id<part_count;++id){
            auto& s=seat[id]=id;
            const auto& p=parts_[id];
            if(!p.active || p.detached || barrel(id))continue;
            while(!barrel(parts_[s].parent) && parts_[s].parent>=0)s=parts_[s].parent;
            if(stocked_[id]!=p.mass){
                stock_[id]={};
                for(int k=0;k<cell_nodes;++k){
                    const auto& n=nodes_[begin_[id]+k];
                    stock_[id].add(n.mass,n.base);
                }
                stocked_[id]=p.mass;
            }
            hung[s].add(stock_[id]);
            load(id,p.center,p.air_force*passes_[id]);
            if(first)applied+=p.air_force*(1.-passes_[id]); // the whole body already took it
            joint[s].moment+=p.air_moment*passes_[id];
        }
        for(int id:{Nose,Keel,Tail}){
            const auto& p=parts_[id];
            if(p.detached)continue;
            const bool whole=sound && (first || (intact(Nose) && intact(Keel) && intact(Tail)));
            const auto metal=whole?h.share[segment(id)]:among(h.share[segment(id)],kept);
            const auto& share=blown[segment(id)];
            double middle=p.center.z,arm=0.;
            Vec couple=p.air_moment;
            if(!sound){
                // The same force and moment on the bays that are left.
                middle=0.;
                for(int i=0;i<hull_bays;++i)middle+=share[i]*h.middle[i];
                couple-=Vec{0.,0.,middle-p.center.z}.cross(p.air_force);
            }
            for(int i=0;i<hull_bays;++i)arm+=share[i]*(h.middle[i]-middle)*(h.middle[i]-middle);
            // Spread the pressure evenly and its couple as a linear gradient.
            const Vec slope=Vec{couple.y,-couple.x,0.}/std::max(1.e-6,arm);
            for(int i=0;i<hull_bays;++i){
                const Vec at{p.center.x,p.center.y,h.middle[i]};
                if(share[i]!=0. && !left_with(i)){
                    bays[i].add(at,(p.air_force+slope*(h.middle[i]-middle))*share[i]);
                    bays[i].moment.z+=p.air_moment.z*share[i];
                }
                if(metal[i]==0.)continue;
                const double kg=p.mass*metal[i]*h.fitted[i];
                stock[i].add(kg,at);
                stock[i].square+=Vec{p.half.x*p.half.x,p.half.y*p.half.y,0.}*kg*.5;
            }
            count(p.air_force);
        }
        for(int i=0;i<spec_.engine_count;++i){
            const int id=engine_part(i);
            if(!parts_[id].active || parts_[id].detached)continue;
            const double push=flow?flow->thrust_n[i]:f.engines[i].thrust_n;
            if(push!=0.)load(id,parts_[id].center,{0.,0.,-push});
        }
        if(!flow)for(int i=0;i<spec_.leg_count;++i){
            const int id=gear_part(i);
            const auto& wheel=f.wheels[i];
            if(!parts_[id].active || parts_[id].detached)continue;
            if(!wheel.count && wheel.down)load(id,wheel.point,wheel.force);
            for(int k=0;k<wheel.count;++k)load(id,wheel.tyres[k].point,wheel.tyres[k].force);
        }
        for(int i=0;i<3;++i){
            const double kg=f.tanks_kg[i];
            const auto at=h.fuel->tank[i].center;
            if(kg<=0. || (i<2 && parts_[RootL+i].detached))continue;
            if(i<2){hung[seat[RootL+i]].add(kg,at);continue;}
            for(int k=0;k<hull_bays;++k)if(tank[k]!=0. && !left_with(k))stock[k].add(kg*tank[k],{at.x,at.y,h.middle[k]});
        }
        // Contacts were summed per part and, on the hull itself, per bay.
        for(int id=0;id<part_count;++id){
            if(pushed[id].squared()==0. && twisted[id].squared()==0.)continue;
            const Vec force=pushed[id]/fixed_dt;
            if(first){applied+=force;touched+=force;}
            if(!barrel(id)){
                joint[seat[id]].force+=force;
                joint[seat[id]].moment+=twisted[id]/fixed_dt;
            }
        }
        for(int i=0;i<hull_bays;++i){
            if(parts_[i<bands?Nose:i<2*bands?Keel:Tail].detached || left_with(i))continue;
            bays[i].force+=pressed[i].force/fixed_dt;
            bays[i].moment+=pressed[i].moment/fixed_dt;
        }
        // Inertia relief: the acceleration that these loads give to this mass. A
        // part that pulls harder than its mount holds is on its way off. Its mount
        // hands on no more than it can bear, and the rest accelerates the part.
        std::array<bool,part_count> parting{};
        Vec base{},turn{};
        const auto relieve=[&](Wrench& w,const Stock& s){
            const double trace=s.square.x+s.square.y+s.square.z;
            w.force-=base*s.mass+turn.cross(s.first)+omega.cross(omega.cross(s.first));
            w.moment-=s.first.cross(base)+turn*trace-s.spread(turn)+s.spread(omega).cross(omega);
        };
        for(bool settled=false;!settled;){
            Stock all;Wrench total;
            for(int i=0;i<hull_bays;++i){all.add(stock[i]);total.add(bays[i]);}
            for(int id=0;id<part_count;++id)if(hung[id].mass>0.){
                if(!parting[id])all.add(hung[id]);
                total.add(joint[id]);
            }
            if(!(all.mass>1.e-6))return;
            const Vec c=all.first/all.mass;
            const Vec square=all.square-Vec{c.x*c.x,c.y*c.y,c.z*c.z}*all.mass;
            const Vec cross=all.cross-Vec{c.x*c.y,c.y*c.z,c.z*c.x}*all.mass;
            const Vec gyro=omega.cross(Vec{square.x*omega.x+cross.x*omega.y+cross.z*omega.z,
                                           cross.x*omega.x+square.y*omega.y+cross.y*omega.z,
                                           cross.z*omega.x+cross.y*omega.y+square.z*omega.z});
            // w x (J w) = -w x (C w), with J = trace(C) - C.
            turn=against(square,cross,total.moment-c.cross(total.force)+gyro);
            base=total.force/all.mass-turn.cross(c)-omega.cross(omega.cross(c));
            settled=true;
            for(int id=0;id<part_count;++id){
                if(hung[id].mass<=0. || parting[id] || mount_hold_[id]<=0.)continue;
                auto w=joint[id];
                relieve(w,hung[id]);
                const double hold=mount_strength(id);
                const double asked=w.force.length();
                if(asked<=hold)continue;
                joint[id].force=w.force*(hold/asked);
                joint[id].moment=w.moment*(hold/asked);
                parting[id]=true;settled=false;
            }
        }
        for(int i=0;i<hull_bays;++i)relieve(bays[i],stock[i]);
        for(int id=0;id<part_count;++id){
            if(hung[id].mass<=0.)continue;
            auto w=joint[id];
            if(!parting[id])relieve(w,hung[id]);
            // Two frames take the joint: a couple in pitch or yaw becomes a pair
            // of opposite forces on them, torsion and thrust are shared.
            const auto& p=parts_[id];
            double front=p.center.z-.5*p.half.z,back=p.center.z+.5*p.half.z,high=p.center.y;
            if(id==RootL || id==RootR){
                const auto& rib=spec_.plan.ribs[0];
                front=rib.leading+.15*rib.chord();
                back=rib.leading+.65*rib.chord();
                high=rib.height;
            }else if(gear_part_id(id)){
                const auto* leg=gear_leg(spec_.id,gear_index(id));
                const double half=.5*(leg?brace_base(*leg):std::max(.3,p.half.y)),at=leg?leg->pivot.z:p.center.z;
                front=at-half;back=at+half;
                if(leg)high=leg->pivot.y;
            }
            front=std::clamp(front,h.joint.front(),h.joint.back()-.1);
            back=std::clamp(back,front+.1,h.joint.back());
            const double length=back-front;
            const Vec axial{0.,0.,.5*w.force.z};
            const double pitch=w.moment.x-high*w.force.z,yaw=w.moment.y;
            Vec aft{(yaw-front*w.force.x)/length,(-pitch-front*w.force.y)/length,0.};
            const Vec fore=Vec{w.force.x,w.force.y,0.}-aft+axial;
            aft+=axial;
            auto& a=bays[h.bay(front)];auto& b=bays[h.bay(back)];
            a.add({0.,high,front},fore);
            b.add({0.,high,back},aft);
            const double roll=w.moment.z+high*w.force.x;
            a.moment.z+=.5*roll;b.moment.z+=.5*roll;
        }
        Wrench ahead;
        for(int i=0;i<hull_cuts;++i){
            ahead.add(bays[i]);
            auto& cut=hull_cut_[i];
            const auto& p=parts_[i<bands?Nose:i<2*bands?Keel:Tail];
            cut.force=ahead.force;
            cut.moment=ahead.moment-Vec{0.,p.center.y,cut.station}.cross(ahead.force);
        }
        if(!shell_ || left<=0.)break;
        for(int id=0;id<part_count;++id)if(hung[id].mass>0. && !parting[id])stock[h.bay(hung[id].first.z/hung[id].mass)].add(hung[id]);
        left=bend_hull(stock,left);
        if(left<0.)break; // nothing parted
    }
    // Compare with the speed that the rigid body really gained. A part that
    // left took its own motion along, so start from the speed that the present
    // centre of gravity already had in the previous step. JSBSim extrapolates
    // from the two steps before, the free body applies a force at once.
    const Vec velocity{f.east_mps,f.climb_mps,-f.north_mps};
    const Frame frame(f.heading_deg,f.pitch_deg,f.roll_deg);
    const Vec push=frame.world(applied-touched)/f.mass_kg;
    const int departed=int(std::ranges::count_if(parts_,[](const auto& p){return p.active && p.detached;}));
    if(audited_>=2){
        const Vec before=last_velocity_+frame.world(last_spin_.cross(f.mass_center-last_center_));
        const Vec gained=velocity-before+Vec{0.,gravity*fixed_dt,0.};
        const Vec given=(flow?push:last_push_[0]*1.5-last_push_[1]*.5)*fixed_dt+frame.world(touched)*(fixed_dt/f.mass_kg);
        // A piece of a part can leave as well. Fuel and water never take a
        // thousandth of the aircraft along in one step.
        const bool whole=departed==departed_ && f.mass_kg>.999*audit_mass_;
        (whole?audit_.missing:audit_.released)+=(gained-given)*f.mass_kg;
        audit_.exchanged+=external*fixed_dt;
    }else ++audited_;
    audit_mass_=f.mass_kg;
    last_push_={push,last_push_[0]};
    last_velocity_=velocity;last_spin_=omega;last_center_=f.mass_center;departed_=departed;
}

double takeoff_mass(const Airframe& a){
    return a.design_mass_kg>0.?a.design_mass_kg:a.dry_mass+a.fuel_capacity_kg;
}

// At its corner speed the wing reaches the limit load at its largest lift.
// A tail surface with the same lift coefficient sees the same pressure.
void Structure::limit_surfaces(){
    constexpr double fill=.6; // planform of a swept surface in its box, fitted
    const double pressure=spec_.limit_g*takeoff_mass(spec_)*gravity/spec_.area_m2;
    for(int id:{StabL,StabR,FinL,FinR})if(parts_[id].active){
        const auto& h=parts_[id].half;
        surface_limit_[id]=pressure*fill*4.*h.z*(id>=FinL?h.y:h.x);
    }
    // distribute_air() gives the fin a side force coefficient of 0.16 of the
    // wing area with full rudder in a gust of 15 m/s. At the corner speed the
    // wing has a lift coefficient of about 1.2.
    for(int id:{FinL,FinR})if(parts_[id].active)
        surface_limit_[id]=std::max(surface_limit_[id],.16/1.2*pressure*spec_.area_m2/(spec_.twin_fin?2.:1.));
}

// Ties are laid out by geometry alone. Give each of them the metal that its
// own part of the certification loads asks for, as a designer would: all of
// them reach yield together at the ultimate load, none at the limit load. The
// joint is an elastic group of ties between two stiff bodies.
void Structure::size_joints(){
    constexpr double ultimate=1.5,crushed=1./.81; // compressed ties yield first
    constexpr double fitting=1.15;                // 14 CFR 25.625
    constexpr double least=.6;                    // of the mean tie, fitted
    struct Case {Vec force{},moment{};};
    using Row=std::array<double,7>;
    const auto root=ElasticAirframe::design_moment(spec_);
    const auto lift=.5*spec_.limit_g*takeoff_mass(spec_)*gravity;
    const auto& ribs=spec_.plan.ribs;
    std::function<std::vector<Case>(int,Vec)> wanted;
    wanted=[&](int id,Vec seat)->std::vector<Case>{
        const auto& p=parts_[id];
        const auto at=[&](Vec point,Vec force){return Case{force,(point-seat).cross(force)};};
        if(id==Nose || id==Tail){
            const auto& cut=shell_->cut[id==Nose?bands-1:2*bands-1];
            const double s=1./ultimate; // the shell is given at its ultimate
            return {{{0.,s*cut.shear,0.},{s*std::min(cut.sag,cut.hog),0.,0.}},
                    {{s*cut.shear,0.,0.},{0.,s*cut.side,0.}},{{},{0.,0.,s*cut.torque}}};
        }
        // The lift of a panel moves between a quarter and half of its chord and
        // twists the box about the joint. Limit moment known, arm aft added.
        const auto panel=[&](double force,double moment){
            std::vector<Case> out;
            for(double aft:{p.center.z-.5*p.half.z,p.center.z})
                out.push_back({{0.,force,0.},{-(aft-seat.z)*force,0.,moment}});
            // The box is wider than deep. In its own plane it holds no less.
            out.push_back({{0.,0.,force},{0.,moment,0.}});
            // What the mounts of its engines can pass on, one engine at a time.
            for(int k=MotorL;k<Pylon0;++k)
                if((k<=MotorR || k>=ExtraMotor) && parts_[k].active && (parts_[k].parent==id || (parts_[k].parent>=WingL && parts_[k].parent<=WingR && parts_[parts_[k].parent].parent==id)))
                    for(const auto& load:wanted(k,seat))out.push_back(load);
            return out;
        };
        if(id==RootL || id==RootR)return panel(lift,root);
        if(id==WingL || id==WingR){
            const double u=(ribs[spec_.plan.division].span-ribs[0].span)/(ribs[spec_.plan.count-1].span-ribs[0].span);
            return panel(lift*(1.-u),root*outboard_moment(u));
        }
        const double n=surface_limit_[id];
        const double dead=spec_.limit_g*p.mass*gravity;
        if(id==StabL || id==StabR){
            std::vector<Case> out;
            for(double aft:{-.5,0.,.3})out.push_back(at(p.center+Vec{0.,0.,aft*p.half.z},{0.,n+dead,0.}));
            // The box is wider than deep and a spindle is round, so either
            // holds at least as much in its own plane.
            out.push_back(at(p.center,{0.,0.,n+dead}));
            return out;
        }
        if(id==FinL || id==FinR){
            std::vector<Case> out;
            for(double aft:{-.5,0.,.3})out.push_back(at(p.center+Vec{0.,0.,aft*p.half.z},{n,dead,0.}));
            out.push_back(at(p.center,{0.,dead,n}));
            // A tailplane on top brings both of its halves, and 14 CFR 25.427
            // asks for one of them at full load with 0.8 of it on the other.
            Case both{},uneven{};
            for(int k:{StabL,StabR})if(parts_[k].active && parts_[k].parent==id){
                const auto one=at(parts_[k].center,{0.,surface_limit_[k]+spec_.limit_g*parts_[k].mass*gravity,0.});
                both.force+=one.force;both.moment+=one.moment;
                const double part=k==StabL?1.:.8;
                uneven.force+=one.force*part;uneven.moment+=one.moment*part;
            }
            if(both.force.y>0.){
                out.push_back(both);
                // The same with the gust on the fin itself.
                for(std::size_t i=0;i<3;++i)out.push_back({out[i].force+uneven.force,out[i].moment+uneven.moment});
            }
            return out;
        }
        if(gear_part_id(id)){
            const int i=gear_index(id);
            const auto* leg=gear_leg(spec_.id,i);
            const double tyres=tyre_count(spec_,i);
            // Share of the leg at the landing mass and at the takeoff mass.
            double share=contact_share(spec_,i)*tyres/(spec_.dry_mass+.75*spec_.fuel_capacity_kg);
            // Brakes and spin-up at a friction of 0.8 pitch the aircraft on to
            // the legs ahead of the centre of gravity.
            if(p.center.z<spec_.mass_x_m){
                int ahead=0;
                for(int k=0;k<spec_.leg_count;++k)ahead+=parts_[gear_part(k)].center.z<spec_.mass_x_m;
                share+=.8*spec_.gear_height_m/(spec_.main_x_m-spec_.nose_x_m)/ahead;
            }
            const double down=share*landing_mass(spec_)*3.048*3.048/(2.*.8*strut_stroke(spec_,i));
            const double ramp=share*takeoff_mass(spec_)*gravity,v=std::max(down,1.5*ramp);
            const Vec foot=leg && leg->support.active()?Vec{leg->axle.x,leg->axle.y-leg->radius,leg->axle.z}:
                Vec{p.center.x,p.center.y-p.half.y,p.center.z};
            // 14 CFR 25.479 level landing with spin-up and springback, 25.485
            // from the side, 25.493 braked.
            return {at(foot,{0.,v,.4*v}),at(foot,{0.,v,-.4*v}),at(foot,{.4*v,.5*v,0.}),
                    at(foot,{-.4*v,.5*v,0.}),at(foot,{0.,ramp,.8*ramp})};
        }
        if(id==MotorL || id==MotorR || (id>=ExtraMotor && id<Pylon0)){
            // 25.337 with a margin for the bounce of a pylon, 25.363 sideways.
            // A jet pushes about five times its weight, and twice that while
            // the pylon springs back from a sudden change. Fitted.
            const double w=p.mass*gravity,g=1.25*std::max(2.5,spec_.limit_g);
            std::vector<Case> out{at(p.center,{0.,g*w,-10.*w}),at(p.center,{0.,-g*w,-10.*w}),
                    at(p.center,{std::max(1.33,spec_.limit_g/3.)*w,w,0.})};
            // Airliners that slid to a stop on their nacelles kept them.
            // 14 CFR 25.721 asks for such a landing. The aircraft rests on
            // the pods below its belly and on the tail, friction 0.4.
            if(p.parent!=Keel){
                int skids=0;
                const auto lowest=[&](int k){return parts_[k].active && parts_[k].center.y-parts_[k].half.y<parts_[Keel].center.y-parts_[Keel].half.y;};
                for(int k=MotorL;k<Pylon0;++k)if((k<=MotorR || k>=ExtraMotor) && lowest(k))++skids;
                if(skids && lowest(id)){
                    const double rest=.9*landing_mass(spec_)*gravity/(ultimate*skids);
                    out.push_back(at(p.center-Vec{0.,p.half.y,0.},{0.,rest,.4*rest}));
                }
            }
            return out;
        }
        return {};
    };
    // The two webs of the wing box carry the lift as shear and the twist as a
    // flow around the box. Both add in one of them, and it yields at the
    // ultimate load. Without lift all of it is left for twist.
    for(int side=0;side<2;++side){
        const auto& rib=ribs[0];
        const Vec seat=rib.point(side,.383);
        const auto twist=[&](int id){
            double most=0.;
            for(const auto& load:wanted(id,seat))most=std::max(most,std::abs(load.moment.x));
            return most;
        };
        const auto outboard=[&](int id){
            while(id>Keel && id!=RootL+side)id=parts_[id].parent;
            return id==RootL+side;
        };
        double pods=0.,legs=0.;
        for(int id=MotorL;id<Pylon0;++id)if(parts_[id].active && outboard(id)){
            if(gear_part_id(id))legs=std::max(legs,twist(id));
            else if(id==MotorL || id==MotorR || id>=ExtraMotor)pods+=twist(id);
        }
        const double width=.48*rib.chord();
        box_torsion_[side]=ultimate*(lift*width+std::max({twist(RootL+side),pods,legs}));
    }
    for(int id=Nose;id<part_count;++id){
        if(!parts_[id].active || pylon(id))continue;
        std::vector<Link*> ties;
        Vec seat{};
        for(auto& c:links_)if(c.joint && c.part==id){ties.push_back(&c);seat+=(nodes_[c.a].base+nodes_[c.b].base)*.5;}
        if(ties.empty())continue;
        seat=seat/double(ties.size());
        const auto cases=wanted(id,seat);
        if(cases.empty())continue;
        for(const auto& load:cases)mount_hold_[id]=std::max(mount_hold_[id],ultimate*fitting*load.force.length());
        // Force of one tie when the part moves by u and turns by w.
        const auto reply=[&](const Link& c,Vec u,Vec w){
            const Vec r=(nodes_[c.a].base+nodes_[c.b].base)*.5-seat,d=u+w.cross(r);
            const double along=c.tangent.dot(d);
            return c.tangent*(along/c.compliance)+(d-c.tangent*along)/c.transverse;
        };
        const auto unit=[](int i){return Vec{double(i==0),double(i==1),double(i==2)};};
        // More metal is stronger and stiffer in the same measure, and the
        // stiffer tie then draws more of the load. Repeat until both agree.
        const auto thicken=[](Link& c,double share){c.strength*=share;c.compliance/=share;c.transverse/=share;};
        const auto stock=[&]{double sum=0.;for(const auto* c:ties)sum+=c->strength;return sum;};
        const double before=stock();
        for(int round=0;round<12;++round){
        std::array<Row,6> stiffness{};
        double scale=0.;
        for(int k=0;k<6;++k){
            Case sum;
            for(const auto* c:ties){
                const Vec f=reply(*c,k<3?unit(k):Vec{},k<3?Vec{}:unit(k-3));
                sum.force+=f;sum.moment+=((nodes_[c->a].base+nodes_[c->b].base)*.5-seat).cross(f);
            }
            const double column[]{sum.force.x,sum.force.y,sum.force.z,sum.moment.x,sum.moment.y,sum.moment.z};
            for(int i=0;i<6;++i)stiffness[i][k]=column[i];
            scale=std::max(scale,stiffness[k][k]);
        }
        std::vector<double> need(ties.size());
        for(const auto& load:cases){
            auto m=stiffness;
            const double right[]{load.force.x,load.force.y,load.force.z,load.moment.x,load.moment.y,load.moment.z};
            for(int i=0;i<6;++i){m[i][i]+=1.e-9*scale;m[i][6]=right[i];}
            for(int i=0;i<6;++i)for(int j=0;j<6;++j)if(j!=i){
                const double f=m[j][i]/m[i][i];
                for(int k=i;k<7;++k)m[j][k]-=f*m[i][k];
            }
            std::array<double,6> x{};
            for(int i=0;i<6;++i)x[i]=m[i][6]/m[i][i];
            for(std::size_t k=0;k<ties.size();++k){
                const Vec f=reply(*ties[k],{x[0],x[1],x[2]},{x[3],x[4],x[5]});
                const double along=ties[k]->tangent.dot(f);
                need[k]=std::max(need[k],std::sqrt(along*along+1.4*(f-ties[k]->tangent*along).squared()));
            }
        }
        double mean=0.;
        for(std::size_t k=0;k<ties.size();++k)mean+=need[k]/double(ties.size());
        if(mean<=0.)break;
        double moved=0.;
        for(std::size_t k=0;k<ties.size();++k){
            const double share=ultimate*fitting*crushed*std::max(need[k],least*mean)/ties[k]->strength;
            moved=std::max(moved,std::abs(share-1.));
            // A step of half the way, in proportion, does not swing about.
            thicken(*ties[k],round?std::sqrt(share):share);
        }
        if(moved<.01)break;
        }
        // The lattice behind the joint carries the same loads.
        for(auto& c:links_)if(c.part==id && !c.joint)thicken(c,stock()/before);
    }
}

// Certification loads of this type on the layout that the model flies.
HullDesign Structure::hull_design()const{
    HullDesign d;
    const auto& h=hull_;
    constexpr int bays=HullDesign::bays;
    static_assert(bays==hull_bays);
    const double last=h.joint.back();
    std::array<ShellProfile,3> outline{ShellProfile::lookup(spec_,Nose),ShellProfile::lookup(spec_,Keel),
                                       ShellProfile::lookup(spec_,Tail)};
    double cabin=0.,volume=0.;
    for(int i=0;i<bays;++i){
        const int k=i/bands,id=k==0?Nose:k==1?Keel:Tail;
        d.edge[i]=std::lerp(h.joint[k],h.joint[k+1],double(i-k*bands)/bands);
        const double z=h.middle[i];
        {
            const auto& rows=outline[k].rows;
            std::size_t j=1;
            while(j+1<rows.size() && rows[j].station<z)++j;
            const auto& a=rows[j-1];const auto& b=rows[j];
            const double t=saturate((z-a.station)/std::max(1.e-9,b.station-a.station));
            d.half[i]=std::lerp(a.half,b.half,t);
            d.depth[i]=.5*std::lerp(a.high-a.low,b.high-b.low,t);
            d.axis[i]=.5*std::lerp(a.high+a.low,b.high+b.low,t);
        }
        d.half[i]=std::max(.08,d.half[i]);d.depth[i]=std::max(.08,d.depth[i]);
        cabin=std::max(cabin,d.half[i]*d.depth[i]);
        d.kg[i]=parts_[id].mass*h.share[k][i]*h.fitted[i];
    }
    d.edge[bays]=last;
    // The outline of a twin follows the body between its engines. Frames go
    // round the bays, so the section encloses every case that it overlaps.
    for(int e=0;e<spec_.engine_count;++e){
        const auto& p=parts_[engine_part(e)];
        if(!p.active || !p.internal_engine || !barrel(p.parent))continue;
        const double x=std::abs(p.center.x),front=p.center.z-p.half.z,rear=p.center.z+p.half.z;
        if(x-p.half.x>d.half[h.bay(p.center.z)])continue;
        for(int i=0;i<bays;++i)if(d.edge[i+1]>front && d.edge[i]<rear){
            d.half[i]=std::max(d.half[i],x+p.half.x);
            d.depth[i]=std::max(d.depth[i],p.half.y);
        }
    }
    const double fuel=spec_.fuel_capacity_kg;
    for(int i=0;i<bays;++i)d.fuel_kg[i]=fuel*h.fuel->tank[2].share*h.tank[i];
    // Payload fills the part of the body that has its full section.
    const double empty=spec_.dry_mass,loaded=std::max(empty,spec_.zero_fuel_kg);
    for(int i=0;i<bays;++i)if(d.half[i]*d.depth[i]>.8*cabin)volume+=d.edge[i+1]-d.edge[i];
    for(int i=0;i<bays;++i)if(d.half[i]*d.depth[i]>.8*cabin)
        d.load_kg[i]=(loaded-empty)*(d.edge[i+1]-d.edge[i])/volume;
    for(int i=0;i<2;++i){
        const auto& tank=h.fuel->tank[i];
        d.wing_fuel_kg+=fuel*tank.share;d.wing_fuel_z+=fuel*tank.share*tank.center.z;
    }
    if(d.wing_fuel_kg>0.)d.wing_fuel_z/=d.wing_fuel_kg;
    for(int id=0;id<part_count;++id){
        const auto& p=parts_[id];
        if(!p.active || barrel(id))continue;
        int seat=id;
        while(!barrel(parts_[seat].parent))seat=parts_[seat].parent;
        if(seat==RootL || seat==RootR){
            d.wing_kg+=p.mass-p.payload;d.wing_z+=(p.mass-p.payload)*p.center.z;
        }else d.kg[h.bay(p.center.z)]+=p.mass-p.payload;
    }
    const auto& rib=spec_.plan.ribs[0];
    d.front=rib.leading+.15*rib.chord();
    d.rear=rib.leading+.65*rib.chord();
    if(d.wing_kg>0.)d.wing_z/=d.wing_kg;
    // Spars of a surface, where trace_hull() puts its frames.
    const auto spars=[&](int id,double& at,double& base){
        const auto& p=parts_[id];
        const double fore=std::min(p.center.z-.5*p.half.z,last-.1),aft=std::min(p.center.z+.5*p.half.z,last);
        at=.5*(fore+aft);base=.5*(aft-fore);
    };
    d.fore=parts_[Nose].center.z;
    d.tail=d.trim=d.rear;
    if(parts_[StabL].active){
        // Trimming loads up to a twentieth of the lift either way. Fitted.
        spars(StabL,d.trim,d.trim_base);d.trim_share=.05;
        // 25.427: all of the load on one side, no more than 80% on the other.
        // 25.349(a): full stick to one side at the manoeuvring speed, where
        // the wing has a lift coefficient of about 1.2.
        const auto side=horizontal(spec_,1,{parts_[StabR].center,parts_[StabR].half});
        const double q=spec_.limit_g*takeoff_mass(spec_)*gravity/(1.2*spec_.area_m2);
        d.tail_twist_nm=std::abs(side.center.x)*std::max(.2*surface_limit_[StabR],
            2.*q*side.area*side.slope()*std::sin(tail_differential(spec_)));
        if(!spec_.canard){
            d.tail=d.trim;d.tail_base=d.trim_base;
            // The manoeuvring speed is where the wing stalls at the limit
            // load. There the tail plane reaches about 0.7 of the lift
            // coefficient of the wing on its own share of the area. Swept,
            // tapered panels fill 0.6 of their box. Both are fitted.
            const auto& s=parts_[StabL].half;
            d.elevator_n=.7*spec_.limit_g*gravity*takeoff_mass(spec_)*(.6*8.*s.x*s.z)/spec_.area_m2;
        }
    }
    d.takeoff_kg=takeoff_mass(spec_);
    d.landing_kg=landing_mass(spec_);
    d.stroke=strut_stroke(spec_,1);
    d.wing_gear=!barrel(parts_[GearL].parent);
    d.gear=spec_.main_x_m;d.nose=spec_.nose_x_m;
    d.nose_share=std::clamp(spec_.nose_load(spec_.mass_x_m),0.,.5);
    {
        // Axle height of the main legs, or the published height of the gear.
        const auto* leg=gear_leg(spec_.id,1);
        const double foot=leg && leg->support.active()?leg->axle.y-leg->radius:
            parts_[GearL].center.y-parts_[GearL].half.y;
        d.drop=std::max(0.,d.axis[h.bay(d.gear)]-foot-.5*d.stroke);
        d.gear_base=leg?brace_base(*leg):std::max(.3,parts_[GearL].half.y);
        const auto* front=gear_leg(spec_.id,0);
        d.nose_base=front?brace_base(*front):std::max(.3,parts_[NoseGear].half.y);
    }
    d.braked_share=std::min(1.,d.nose_share+.8*spec_.gear_height_m/(spec_.main_x_m-spec_.nose_x_m));
    d.limit_g=spec_.limit_g;d.speed_mps=spec_.reference_speed;
    d.pressure_pa=spec_.cabin_pa;
    if(parts_[FinL].active){
        spars(FinL,d.fin,d.fin_base);
        d.fin_arm=std::abs(parts_[FinL].center.y-parts_[Tail].center.y);
        d.fin_force_n=surface_limit_[FinL]+surface_limit_[FinR];
    }
    return d;
}

// What is left of each cut after the losses of the coarse material grid and
// the openings in the skin. Stringers survive a hole in the facing.
void Structure::weigh_cuts(){
    const auto& h=hull_;
    for(int k=0;k<3;++k){
        const int id=k==0?Nose:k==1?Keel:Tail;
        const auto& p=parts_[id];const auto& grid=volumes_[id];
        double mark=0.;
        if(grid.changed || !openings_[id].empty()){
            for(float x:grid.strain)mark+=x;
            mark+=3.*grid.lost;
            for(const auto& o:openings_[id])mark+=1.+o.radius;
        }
        for(int i=std::max(0,k*bands-1);i<std::min(hull_cuts,(k+1)*bands);++i)if(tear_[i]>0.)
            for(int j=0;j<hull_fibres;++j){
                if(rip_[i][j]>=1.f)mark+=1000.*(i+1)+j+1.;
                mark+=(i+1)*std::floor(20.*fold_[i][j]);
            }
        if(mark==hull_mark_[k])continue;
        hull_mark_[k]=mark;
        if(k<2)hull_mark_[k+1]=-1.; // weigh the shared seam again
        const auto metal=section_material(spec_,id);
        // Folded sheet keeps what it bears in a crash. See compaction().
        const double folded=compressive_fraction(id);
        for(int i=std::max(0,k*bands-1);i<std::min(hull_cuts,(k+1)*bands);++i){
            const auto& cut=shell_->cut[i];
            const double delta=.25*(h.joint[k+1]-h.joint[k])/bands;
            const double z=std::clamp(cut.station,h.joint[k]+delta,h.joint[k+1]-delta);
            HullMetal held;
            auto& share=held.share;
            // A force runs in the sheet that lies along it: an upright one in
            // the sides, one across in the crown and the belly.
            Vec sheet{},whole{};
            for(int j=0;j<hull_fibres;++j){
                const auto f=hull_fibre(cut,j);
                const Vec skin{p.center.x+f.x,p.center.y+f.y,z};
                // The coarse box maps the frames of a tapering end on to its
                // outer cells, not on to the few that lie on the axis.
                const Vec core{p.center.x+f.x/cut.half*p.half.x*.9,p.center.y+f.y/cut.depth*p.half.y*.9,z};
                double solid=1.,web=1.;
                for(double s:{-delta,delta}){
                    solid=std::min(solid,1.-double(grid.strain[MaterialGrid::at(p,skin+Vec{0.,0.,s})]));
                    web=std::min(web,1.-double(grid.strain[MaterialGrid::at(p,core+Vec{0.,0.,s})]));
                }
                const double window=.5*(h.joint[k+1]-h.joint[k])/bands;
                for(const auto& o:openings_[id]){
                    auto d=skin-o.center;
                    d.z=std::max(0.,std::abs(d.z)-window);
                    if(d.squared()<o.radius*o.radius){solid=0.;break;}
                }
                share[j]=std::max(0.,(cut.skin*solid+cut.stringer*web)/(cut.skin+cut.stringer));
                if(rip_[i][j]>=1.f)share[j]=0.;
                held.press[j]=std::lerp(1.,folded,double(fold_[i][j]));
                const Vec lies{std::abs(f.y)*cut.half,std::abs(f.x)*cut.depth,1.};
                sheet+=lies*share[j];whole+=lies;
            }
            sheet={sheet.x/whole.x,sheet.y/whole.y,sheet.z/whole.z};
            // A seam belongs to both of its neighbours. Keep the weaker.
            const auto bending=hull_bending(cut,shell_->pitch,metal,held);
            const bool shared=i==k*bands-1 && k>0;
            if(shared){
                const auto& other=left_[i].web;
                sheet={std::min(sheet.x,other.x),std::min(sheet.y,other.y),std::min(sheet.z,other.z)};
            }
            if(shared && left_[i].bending.area<bending.area)left_[i].web=sheet;
            else left_[i]={bending,sheet,held};
        }
    }
}

// The elastic answer of a cut. Its frequency follows from the section and from
// the mass on both sides. The factor 1.5 gives a uniform free beam its first
// mode. The damping ratio is that of built-up sheet metal, fitted.
void Structure::spring(int i,Crease& c,const Stock& fore,const Stock& all){
    const auto& cut=shell_->cut[i];
    const double area=left_[i].bending.area;
    if(std::abs(all.mass-c.mass)<.005*c.mass && c.area==area)return;
    c.mass=all.mass;c.area=area;
    double turn=0.,cross=0.,reach=0.;
    c.give=c.along=0.;
    for(int side=0;side<2;++side){
        const auto& a=side?all:fore;
        const double m=std::max(1.,a.mass-(side?fore.mass:0.));
        const double f=a.first.z-(side?fore.first.z:0.),s=a.square.z-(side?fore.square.z:0.);
        const double own=std::max(1.,s-f*f/m+m*cut.half*cut.half),arm=f/m-cut.station;
        turn+=1./own;c.give+=1./m+arm*arm/own;c.along+=1./m;cross+=arm/own;
        reach+=std::sqrt(own/m+arm*arm);
    }
    c.free=std::max(1.e-15,turn-cross*cross/c.give);
    c.turn=turn;c.cross=cross;
    const double young=section_material(spec_,i<bands?Nose:i<2*bands?Keel:Tail).young;
    c.bend=1.5*young*std::max(1.e-6,area)*.5*cut.depth*cut.depth/reach;
    c.swift=std::sqrt(c.bend*c.free);c.span=0.;
}
void Structure::Crease::swing(const HullSection& goal,double h){
    if(h!=span){
        const double wd=swift*std::sqrt(1.-damping*damping);
        const double fade=std::exp(-damping*swift*h),s=std::sin(wd*h)/wd,x=std::cos(wd*h);
        keep=fade*(x+damping*swift*s);feed=fade*s;hold=fade*(x-damping*swift*s);
        span=h;
    }
    const double stiff=bend*free;
    const auto follow=[&](Vec& held,Vec& rate,Vec wanted){
        const Vec off=held-wanted,was=rate;
        held=wanted+off*keep+was*feed;
        rate=was*hold-off*(stiff*feed);
    };
    follow(load.force,pace.force,goal.force);
    follow(load.moment,pace.moment,goal.moment);
}

double Structure::bend_hull(const std::array<Stock,hull_bays>& stock,double span){
    weigh_cuts();
    std::array<Stock,hull_bays+1> ahead{};
    for(int k=0;k<hull_bays;++k){ahead[k+1]=ahead[k];ahead[k+1].add(stock[k]);}
    // A cut that yields passes on no more than it can bear. The piece beyond
    // it then turns with the hinge instead of being dragged along, and every
    // other cut of that cantilever is relieved in the same proportion. So the
    // motion gathers at the weakest cut, as in a rigid-plastic beam. The wing
    // box carries two cantilevers, one ahead of the mass centre and one behind.
    const double middle=ahead[hull_bays].mass>0.?ahead[hull_bays].first.z/ahead[hull_bays].mass:0.;
    const auto side=[&](int i){return int(shell_->cut[i].station>middle);};
    std::array<double,hull_cuts> ratio{};
    std::array<int,2> weakest{-1,-1};
    std::vector<int> torn;
    const auto carrier=[](int i){return std::pair{i<bands?Nose:i<2*bands?Keel:Tail,i+1<bands?Nose:i+1<2*bands?Keel:Tail};};
    const auto gone=[&](int i){
        const auto [fore,aft]=carrier(i);
        return parts_[fore].detached || parts_[aft].detached || tear_[i]>=1.;
    };
    // Share of the strength that is left of a cut which a load takes up.
    const auto use=[&](int i,const HullSection& c){
        const auto& cut=shell_->cut[i];const auto& have=left_[i];
        const auto [fore,aft]=carrier(i);
        const auto& p=parts_[aft==Keel?fore:aft];
        const double sound=(1.-.79*p.fire)*(1.-.68*p.fatigue);
        if(have.bending.area<=0. || sound<=0.)return 1.e9;
        const double up=c.moment.x>0.?have.bending.sag:have.bending.hog;
        const double bend=std::hypot(c.moment.x/std::max(1.,up),c.moment.y/std::max(1.,have.bending.side))+
            std::abs(c.force.z)/(have.bending.area*section_material(spec_,fore).yield*rupture_ratio);
        const auto held=[](double share){return std::max(1.e-6,share);};
        // Bending works the crown and the belly, a transverse force the sides,
        // a twist all of them alike.
        const double twist=std::abs(c.moment.z)/(cut.torque*held(have.web.z));
        const double shear=std::hypot(c.force.x/held(have.web.x),c.force.y/held(have.web.y))/cut.shear+twist;
        return std::max(std::hypot(bend,twist),std::cbrt(bend*bend*bend+shear*shear*shear))/sound;
    };
    bool calm=true;
    for(int i=0;i<hull_cuts;++i){
        auto& hinge=hinge_[i];
        if(gone(i)){hinge={};continue;}
        spring(i,hinge,ahead[i+1],ahead[hull_bays]);
        const auto& asked=hull_cut_[i];
        if(!hinge.set){hinge.load=asked;hinge.pace={};hinge.set=true;}
        if(calm && !hinge.open){
            // Neither end of the swing may come near the strength.
            const auto size=[](Vec v){return Vec{std::abs(v.x),std::abs(v.y),std::abs(v.z)};};
            HullSection reach;
            reach.force=size(hinge.load.force-asked.force)*1.1+size(hinge.pace.force)*(1.1/hinge.swift);
            reach.moment=size(hinge.load.moment-asked.moment)*1.1+size(hinge.pace.moment)*(1.1/hinge.swift);
            auto back=reach;back.moment.x=-back.moment.x;
            calm=use(i,asked)+std::max(use(i,reach),use(i,back))<1.;
        }else calm=false;
    }
    // A step of flight is long against the tearing of a section, and against
    // the swing that leads up to it. Both are followed on a clock of their own
    // until a section has parted. Or a slow clock would take off the nose and
    // the tail together, where the loss of the first relieves the second. Far
    // from the strength one interval does, since the swing is exact.
    const int parts=calm?1:std::max(1,int(std::ceil(span*tear_hz-1.e-9)));
    const double h=span/parts;
    int done=0;
    for(;done<parts && torn.empty();++done){
        if(done && std::ranges::any_of(hinge_,[](const Crease& c){return c.open;}))weigh_cuts();
        for(int i=0;i<hull_cuts;++i)if(!gone(i) && !hinge_[i].open)hinge_[i].swing(hull_cut_[i],h);
        weakest={-1,-1};
        for(int i=0;i<hull_cuts;++i)if(!gone(i)){
            ratio[i]=use(i,hinge_[i].open?hull_cut_[i]:hinge_[i].load);
            auto& lead=weakest[side(i)];
            if(lead<0 || ratio[i]>ratio[lead])lead=i;
        }
        for(int i=0;i<hull_cuts;++i){
            auto& hinge=hinge_[i];
            if(gone(i))continue;
            const auto [fore,aft]=carrier(i);
            const auto& cut=shell_->cut[i];
            const auto& have=left_[i];
            auto& p=parts_[aft==Keel?fore:aft];
            if(have.bending.area<=0.){tear_[i]=1.;hinge={};torn.push_back(i);continue;}
            const int lead=weakest[side(i)];
            const double relief=i==lead?1.:std::max(1.,ratio[lead]);
            HullSection asked=hull_cut_[i];
            asked.force=asked.force/relief;asked.moment=asked.moment/relief;
            double r=ratio[i]/relief;
            p.bending_ratio=std::max(p.bending_ratio,r*rupture_ratio);
            p.stress=std::max(p.stress,std::min(1.,r)*rupture_ratio);
            if(!hinge.open){
                if(r<=1.)continue;
                // The halves reach the yield load with the speed of the swing.
                const auto closing=[](Vec load,Vec pace){return std::max(0.,pace.dot(load.normalized()));};
                hinge.rate=closing(hinge.load.moment,hinge.pace.moment)/hinge.bend;
                hinge.slip=closing(hinge.load.force,hinge.pace.force)*hinge.free/(hinge.bend*hinge.give);
                hinge.load.force=hinge.load.force/r;hinge.load.moment=hinge.load.moment/r;hinge.pace={};
                hinge.open=true;
                r=use(i,asked);
            }
            // Two free halves joined at the cut. What the section cannot hold
            // turns and slides them against each other, force and couple at once.
            // In motion the strength brakes them.
            const auto turning=[&](const HullSection& c){
                return std::hypot(c.moment.x*hinge.turn+c.force.y*hinge.cross,c.moment.y*hinge.turn-c.force.x*hinge.cross);
            };
            const auto sliding=[&](const HullSection& c){
                return std::hypot(c.force.x*hinge.give-c.moment.y*hinge.cross,c.force.y*hinge.give+c.moment.x*hinge.cross)+
                    std::abs(c.force.z)*hinge.along;
            };
            const double over=1.-1./std::max(1.e-6,r);
            const auto& drive=r>1.?asked:hinge.load;
            const double excess=r>1.?over:std::max(r,0.)-1.;
            hinge.rate=std::max(0.,hinge.rate+turning(drive)*excess*h);
            hinge.slip=std::max(0.,hinge.slip+sliding(drive)*excess*h);
            if(r>1.){hinge.load.force=asked.force/r;hinge.load.moment=asked.moment/r;}
            const double metal=section_material(spec_,fore).ductility*shell_->pitch;
            // The halves turn about the neutral line of what is left: one side
            // stretches and tears, the other folds. They slide as a whole.
            const auto& turn=drive.moment;
            const double level=std::max(1.e-9,std::hypot(turn.x,turn.y));
            const auto pulled=[&](const Vec& f){return (turn.y*f.x-turn.x*f.y)/level;};
            const double line=hull_axis(cut,shell_->pitch,section_material(spec_,fore),have.metal,{turn.y/level,-turn.x/level,0.});
            double sum=0.;
            for(int j=0;j<hull_fibres;++j){
                const double opening=hinge.rate*(pulled(hull_fibre(cut,j))-line);
                auto& strip=rip_[i][j];auto& fold=fold_[i][j];
                strip=float(std::min(1.,strip+(std::max(0.,opening)+hinge.slip)*h/metal));
                fold=float(std::min(1.,fold+std::max(0.,-opening)*h/metal));
                sum+=strip;
            }
            tear_[i]=sum/hull_fibres;
            if(tear_[i]>.9999)tear_[i]=1.;
            if(tear_[i]>=1.)torn.push_back(i);
            if(tear_[i]>.02)p.bent=true;
            if(hinge.rate<=0. && hinge.slip<=0.)hinge.open=false;
        }
    }
    // From the ends inwards, so that each piece leaves with what it carries.
    std::sort(torn.begin(),torn.end(),[&](int a,int b){
        return std::abs(shell_->cut[a].station-middle)>std::abs(shell_->cut[b].station-middle);});
    for(int cut:torn)part_hull(cut);
    return torn.empty()?-1.:std::max(0.,span-done*h);
}

// Open the whole section. What lies beyond leaves with everything on it.
void Structure::part_hull(int cut){
    tear_[cut]=1.;hinge_[cut]={};
    const double z=shell_->cut[cut].station;
    if(cut==bands-1 || cut==2*bands-1){
        const int id=cut==bands-1?Nose:Tail;
        for(auto& c:links_)if(c.joint && c.part==id)fracture(c);
    }else{
        const int id=cut<bands?Nose:cut<2*bands?Keel:Tail;
        auto& p=parts_[id];
        const auto& grid=volumes_[id];
        if(grid.lost>=MaterialGrid::size)return;
        const bool forward=id==Nose || (id==Keel && z<p.center.z);
        const double kg=p.mass/(MaterialGrid::size-grid.lost);
        shed_solid(id,{},0.,kg,kg*section_material(spec_,id).specific_work()*compressive_fraction(id),
                   {0.,0.,forward?-1.:1.},forward?-z:z);
    }
    connectivity();
}
} // namespace aircombat
