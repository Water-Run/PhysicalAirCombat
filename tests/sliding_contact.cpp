// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/motion.hpp>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <memory>
#include <stdexcept>

using namespace aircombat;
namespace {
void require(bool ok,const char* what){if(!ok)throw std::runtime_error(what);}

SkinCell shoe(Vec center){
    SkinCell pad;
    pad.bounds={center,{.38,.022,.65},RootL};
    for(int j=0;j<8;++j)pad.point[j]=pad.bounds.corner(j);
    pad.fit(RootL);
    return pad;
}

double kinetic(const Motion& body){
    return .5*(body.mass*body.velocity.squared()+body.inertia.x*body.omega.x*body.omega.x+
               body.inertia.y*body.omega.y*body.omega.y+body.inertia.z*body.omega.z*body.omega.z);
}
Vec angular(const Motion& body,Geo origin){
    const auto& w=body.omega;const auto& I=body.inertia;
    return Vec::between(origin,body.pos).cross(body.velocity*body.mass)+body.basis.world({w.x*I.x,w.y*I.y,w.z*I.z});
}

struct Result {double absorbed{},heat{},normal{},distance{},wear{};};
Result trial(double dt,double speed,double depth,double pressure,double lateral=.0,double separating=.0){
    Motion a,b;
    a.mass=4400.;b.mass=7250.;
    a.inertia={4500.,8500.,7400.};b.inertia={7100.,15560.,13300.};
    a.pos={26.,119.,2200.};
    b.pos=Vec{0.,.044-depth,0.}.added_to(a.pos);
    a.velocity={0.,0.,-speed};b.velocity={0.,separating,0.};
    const auto pad=shoe({lateral,0.,0.});
    auto hit=sliding_patch(a,{pad},b,{pad},dt);
    if(depth<=0. || speed==0. || separating>0.){
        require(!hit,"clear or separating faces received traction");
        return {};
    }
    require(hit && hit->depth>0.,"loaded sliding pair not found");
    const auto first=a,second=b;
    const auto approach=a.point_velocity(hit->arm_a)-b.point_velocity(hit->arm_b);
    require(std::abs(approach.dot(hit->normal))<1.e-7,"test had a normal impact");
    const Compaction law{pressure,pressure*15.,.55};
    const auto j=slide_impulse(a,b,*hit,.306,.088,law,law,dt);
    const auto after=a.point_velocity(hit->arm_a)-b.point_velocity(hit->arm_b);
    Patch sampling;
    sampling.impulse=j;
    sampling.penetration=hit->depth;
    sampling.measure(-approach,-after,hit->normal,law,.088,dt);
    const auto spent=kinetic(first)+kinetic(second)-kinetic(a)-kinetic(b);
    const auto momentum=(a.velocity-first.velocity)*a.mass+(b.velocity-second.velocity)*b.mass;
    require(momentum.length()<1.e-7,"linear momentum");
    const auto torque=angular(a,a.pos)+angular(b,a.pos)-angular(first,a.pos)-angular(second,a.pos);
    require(torque.length()<1.e-6,"angular momentum");
    require(std::abs(spent-sampling.dissipated)<1.e-6,"contact energy");
    require(sampling.friction_heat_j>=0. && sampling.material_work()>=0. &&
            std::abs(sampling.friction_heat_j+sampling.material_work()-spent)<1.e-6,"heat counted twice");
    require(j.dot(hit->normal)>=0. && after.dot(hit->normal)<=1.e-8,"adhesive contact");
    require(after.dot(approach)>=0.,"tangential impulse reversed sliding");
    const double wear=.001*std::max(0.,j.dot(hit->normal))*sampling.slide_mps/3.;
    return {spent,sampling.friction_heat_j,j.dot(hit->normal),sampling.slide_mps*dt,wear};
}

void wear(){
    const auto& plane=airframe("MiG-29A");
    auto frame=std::make_unique<Structure>(plane);
    const auto& part=frame->part(Keel);
    const Vec p=part.center+Vec{part.half.x,0.,0.};
    const auto before=part.mass;
    const auto metal=section_material(plane,Keel);
    const double work=metal.density*metal.specific_work();
    const double force=1.7e4,travel=180.,k=.001;
    const double worn=k*force*travel/(3.*metal.yield);
    for(int i=0;i<3600;++i)frame->abrade(Keel,p,.029,worn*work/3600.,.306*force*travel/3600.-worn*work/3600.);
    require(std::abs(part.wear_m3-worn)<1.e-12,"lost wear across substeps");
    require(std::abs(part.rub_heat_j+part.rub_work_j-.306*force*travel)<1.e-5,"sliding work");
    require(part.mass<before && part.opened_m2>0.,"per-step threshold swallowed sustained wear");
    require(before-part.mass<=worn*metal.density+1.e-8,"removed more metal than paid for");
    require(!frame->openings(Keel).empty() && frame->openings(Keel).front().rim_heat>0. &&
            part.fire==0. && frame->part(Nose).rub_heat_j==0.,"dry heating exported mass or flame");
}

// A sliding test rig maintains indentation and relative velocity over
// successive fresh lengths of a long sheet. Only the clamp supplies work.
double drawbar(int hz,double speed,double depth){
    const auto& plane=airframe("MiG-29A");
    auto frame=std::make_unique<Structure>(plane);
    const auto& part=frame->part(Keel);
    const auto material=section_material(plane,Keel);
    const Vec p=part.center+Vec{part.half.x,0.,0.};
    double work=0.,heat=0.,travel=0.;
    // Prescribed kinematics are identical at each material site.
    const auto sample=trial(1./hz,speed,depth,6.4e6);
    for(int i=0;i<12*hz;++i){
        travel+=sample.distance;
        const double wear=.5*sample.wear*material.work_strain();
        const double thermal=std::min(.5*sample.heat,.5*sample.absorbed-wear);
        frame->abrade(Keel,p,.029,wear,thermal);
        work+=wear;
        heat+=thermal;
    }
    const auto volume=work/(material.density*material.specific_work());
    require(std::abs(part.rub_heat_j-heat)<1.e-6 && std::abs(part.wear_m3-volume)<1.e-12,
            "sustained sliding not conserved");
    if(depth>0.)require(volume>0. && heat>0. && part.opened_m2>0.,"slip did not load the sheet");
    else require(volume==0. && heat==0. && part.opened_m2==0.,"clear drawbar heated the skin");
    std::cout<<hz<<" Hz, 12 s, "<<travel<<" m, wear "<<part.wear_m3*1.e9<<" mm3, removed "
             <<part.opened_m2*1.e6<<" mm2, heat "<<part.rub_heat_j<<" J\n";
    return volume;
}

void comparisons(){
    constexpr double mechanical=1.1e6;
    trial(1./240.,12.,-.002,mechanical);
    trial(1./240.,0.,.003,mechanical);
    trial(1./240.,12.,.003,mechanical,.0,.021);
    const auto regular=trial(1./240.,12.,.003,mechanical);
    const auto mirror=trial(1./240.,-12.,.003,mechanical);
    const auto light=trial(1./240.,12.,.00035,mechanical);
    const auto soft=trial(1./240.,12.,.003,mechanical*.22);
    const auto fast=trial(1./240.,20.,.003,mechanical);
    require(regular.heat>0. && regular.normal>0. && regular.absorbed>light.absorbed &&
            regular.absorbed>soft.absorbed && fast.absorbed>regular.absorbed,"friction response");
    require(std::abs(regular.absorbed-mirror.absorbed)<1.e-6,"reflection");
    for(int hz:{30,120,480,1440}){
        const auto at=trial(1./hz,12.,.003,mechanical,.21);
        require(std::abs(at.normal*hz-regular.normal*240.)<1.e-5,"contact force varies with clock");
        std::cout<<hz<<" Hz normal "<<at.normal*hz<<" N, work "<<at.absorbed
                 <<" J, heat "<<at.heat<<" J\n";
    }
}

// Whether a sheet is still rubbed or already ploughed must not depend on how
// finely the time is divided.
void bearing(){
    constexpr double power=9.e4,limit=1700.,radius=.09; // W/m2, J/m2, m
    for(double slip:{0.,.4,8.,120.}){
        const double k=slip/(2.*radius);
        const auto exact=[&](double t){return k>0.?power/k*-std::expm1(-k*t):power*t;};
        for(int hz:{30,120,540,1440,5760}){
            const double h=1./hz;BearingWork sheet;double crossed=-1.;
            for(int n=1;n<=hz;++n){
                const double sum=sheet.press(power*h,slip,radius,h,h);sheet.close(h);
                require(std::abs(sum-exact(n*h))<1.e-9*power,"even work adds up differently on another clock");
                if(crossed<0. && sum>limit)crossed=n*h;
            }
            if(exact(1.)>limit){
                const double due=k>0.?-std::log1p(-limit*k/power)/k:limit/power;
                require(crossed>=due-1.e-9 && crossed<due+h+1.e-9,"the clock decided when a sheet yields");
            }else require(crossed<0.,"fresh sheet yielded");
        }
    }
    // One blow, whole or in parts.
    BearingWork whole,parts;
    const double once=whole.press(2400.,0.,radius,.01,.01);double sum=0.;
    for(int i=0;i<8;++i){sum=parts.press(300.,0.,radius,.00125,.00125);parts.close(.00125);}
    require(std::abs(once-sum)<1.e-9 && once>limit && 300.<limit,"a divided blow was taken for rubbing");
}

double wingtip(Terrain& atlas,int hz,int side,double overlap,double speed,bool wakes){
    Mission m;
    m.aircraft="J-7G";m.weather=Weather::clear;m.loadout=3;m.physics_hz=hz;
    m.wing_wakes=wakes;
    World world("data/fdm",atlas,m);
    world.slots.clear();
    const Geo origin{26.,119.,3500.};
    double span=0.;
    for(int i=0;i<2;++i){
        const auto point=i?Vec{side*(span-overlap),0.,-.112}.added_to(origin):origin;
        Start start;
        start.aircraft=m.aircraft;start.heading_deg=0.;start.pitch_deg=0.;
        start.latitude_deg=point.lat;start.longitude_deg=point.lon;start.altitude_m=point.alt;
        start.ground_m=atlas.surface(point.lat,point.lon);
        start.tas_mps=155.+(i?0.:speed);
        world.slots.push_back(std::make_unique<AircraftSlot>(i,0,Control::pilot,"data/fdm",start,m));
        if(!i){
            const auto& model=world.at(0);
            for(const auto& cell:collision_skin(model.structure,model.flight,0.))
                for(const auto v:cell.point)span=std::max(span,2.*std::abs(v.x));
        }
    }
    std::array<double,2> measured{};
    if(overlap>0.){
        const auto& x=world.at(0);const auto& y=world.at(1);
        const auto a=Motion::flight(x.flight),b=Motion::flight(y.flight);
        const auto first=collision_skin(x.structure,x.flight,0.);
        const auto second=collision_skin(y.structure,y.flight,0.);
        const auto initial=sliding_patch(a,first,b,second,1./1440.);
        require(initial && std::abs(initial->depth-overlap)<1.e-6 && initial->normal.x*side>.9999,
                "initial lateral bearing missing");
    }
    for(int k=0;k<std::max(1,hz/30);++k){
        world.step();
        for(int id=0;id<2;++id)measured[id]+=world.at(id).contact_energy;
    }
    for(int id=0;id<2;++id){
        const auto& actor=world.at(id);
        double heat=0.,total=0.,wear=0.,wear_j=0.,paid=0.;
        int count=0,patches=0;
        for(const auto& e:world.history)if(e.actor==id && e.name=="collision"){
            double received=0.;
            for(const auto& r:e.received)received+=r.work;
            require(e.target==1-id && e.deposited>=e.sliding_j-1.e-8 &&
                    e.sliding_j>=e.friction_heat_j+e.wear_j-1.e-8 && e.contact_until>=e.tick,
                    "wrong contact receipt");
            require(std::abs(received-e.deposited)<1.e-7,"collision deposited twice");
            heat+=e.friction_heat_j;total+=e.deposited;patches+=int(e.contact_patches);++count;
            paid+=e.wear_j;
        }
        for(int j=0;j<part_count;++j){
            wear+=actor.structure.part(j).wear_m3;
            wear_j+=actor.structure.part(j).rub_work_j;
        }
        std::cout<<hz<<" Hz wakes "<<wakes<<" side "<<side<<" inset "<<overlap<<" m, slip "<<speed
                 <<" m/s actor "<<id<<" contacts "<<count<<" patches "<<patches<<" work "<<total
                 <<" heat "<<heat<<" J wear "<<wear*1.e9<<" mm3\n";
        require(std::abs(measured[id]-total)<1.e-6,"actual work and receipts differ");
        require(std::abs(paid-wear_j)<1.e-9,"material ledger and event disagree");
        if(overlap<=0.)require(count==0 && total==0. && wear==0.,"lateral clearance ignored");
        else{
            require(heat>0. && wear>0. && count==1,"loaded tips slid without wear or caught a seam");
            require(count<=patches && count<=world.tick,"contact events repeated in pressure subdivisions");
            require(!actor.structure.part(side*(id?-1:1)>0?WingR:WingL).detached,
                    "gentle rub broke off wing");
        }
    }
    require((world.at(0).velocity()-world.at(1).velocity()).length()>.8*std::abs(speed),
            "sliding aircraft stuck together");
    return measured[0]+measured[1];
}
}
int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        comparisons();wear();bearing();
        drawbar(120,22.,-.001);
        const auto volume=drawbar(540,22.,.013);
        for(int hz:{30,120,480}){
            const auto reverse=drawbar(hz,-22.,.013);
            require(std::abs(reverse-volume)<.003*volume,"sliding wear changed under reflection or timing");
        }
        Terrain atlas("data/terrain/strait.acd");
        for(int hz:{120,540}){
            for(int side:{-1,1})for(bool wakes:{false,true})wingtip(atlas,hz,side,-.012,8.,wakes);
            // Mirror a prescribed contact in undisturbed air. With coupled
            // wakes, also require wear and conservation on each side, but
            // let the relative normal velocity change under the local flow.
            const auto left=wingtip(atlas,hz,-1,.002,8.,false);
            const auto right=wingtip(atlas,hz,1,.002,8.,false);
            require(std::abs(left-right)<.001*left,"choice of chord cell changes on reflection");
            for(int side:{-1,1})wingtip(atlas,hz,side,.002,8.,true);
        }
    }catch(const std::exception& e){
        std::cerr<<e.what()<<'\n';
        return 1;
    }
}
