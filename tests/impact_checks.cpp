// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <iomanip>
#include <iostream>
#include <stdexcept>
using namespace aircombat;
namespace {
void check(bool ok,const char* why){if(!ok)throw std::runtime_error(why);}
double sum_masses(const World& w,int owner){
    double mass=0.;
    for(const auto& c:w.wreckage)if(c.owner==owner)mass+=c.mass();
    for(const auto& c:w.debris)if(c.owner==owner)mass+=c.mass;
    return mass;
}
void coupled_debris(Terrain&){
    for(int hz:{120,480,720}){
        const double h=1./hz;
        const Geo origin{26.,119.,1250.};
        for(int load:{0,1,2}){
            Debris boom{0,Tail,origin,{0,0,-128.},{},{}};
            boom.serial=45;boom.half={.8,.8,2.};boom.mass=630.;
            Debris plane{0,StabR,Vec{2.,0.,0.}.added_to(origin),{0,load==1?120.:.8,-128.},{},{}};
            plane.mass=132.;plane.half={1.2,.16,1.};
            plane.source_center={2.,0.,0.};plane.carrier=boom.serial;
            for(double z:{-.55,.55})for(double y:{-.09,.09})
                plane.fasteners.push_back({{.8,y,z},2.1e7,85000.,.026});
            if(load==2){
                boom.material.lost=MaterialGrid::size;
                boom.material.strain.fill(1.f);
            }
            const Vec offset=Vec::between(boom.pos,plane.pos);
            auto linear=[&]{return plane.vel*plane.mass+boom.vel*boom.mass;};
            const auto rotational=[](const Debris& d){
                const auto j=Motion::box_tensor(d.mass,d.half);
                return Vec{j.x*d.spin.x,j.y*d.spin.y,j.z*d.spin.z};
            };
            auto angular=[&]{return rotational(boom)+rotational(plane)+offset.cross(plane.vel*plane.mass);};
            auto energy=[&]{return .5*(plane.mass*plane.vel.squared()+boom.mass*boom.vel.squared()+
                                        rotational(plane).dot(plane.spin)+rotational(boom).dot(boom.spin));};
            const auto l=angular(),p=linear();
            const double before=energy();
            const auto pulse=plane.constrain(boom,h);
            check((linear()-p).length()<1.e-6 && (angular()-l).length()<1.e-5,
                  "separated joint changes system momentum");
            check(energy()<=before+1.e-4,"separated joint creates kinetic energy");
            if(!load)check(plane.carrier && boom.vel.y>0. && plane.joint_load>0. &&
                           !pulse.joules,"lost a lightly loaded surviving mount");
            else check(!plane.carrier && plane.fasteners.empty() && ((pulse.joules>0.)==(load==1)),
                       "failed or eroded support still carries a member");
        }
    }
}

void erosion(Terrain&){
    auto test_piece=[](Vec point,double work){
        Debris d{0,Nose,{26,119,100},{120,-2,0},{},{0,0,2}};
        d.half={.64,.62,2.4};d.mass=192.;d.work_capacity=192000.;
        Motion body{d.pos,Frame(0,0,0),d.vel,d.spin,Motion::box_tensor(d.mass,d.half),d.mass};
        const Vec p=body.velocity*body.mass;
        const double m=body.mass;
        auto chips=d.erode(body,point,{0,1,0},work,false);
        check(std::abs(m-d.mass-chips.mass())<1.e-8,"contact creates dry mass");
        check((p-body.velocity*body.mass-chips.momentum()).length()<1.e-6,"chip recoil");
        check(chips.work<=work+.1,"erosion energy");
        return d;
    };
    auto gentle=test_piece({0,-.62,-1.9},100.);
    auto bow=test_piece({0,-.62,-1.9},45000.);
    auto stern=test_piece({0,-.62,1.9},45000.);
    check(!gentle.material.lost && bow.material.lost>0 && bow.material.lost<96,"partial erosion");
    check(bow.removed_center.z>0. && stern.removed_center.z<0.,"fracture follows contact");
}
void uneven_piece(Terrain&){
    // The measured centre of mass of a broken part is not the middle of its
    // cells. Tear a few cells off a turning piece. They leave with the speed
    // that they had, whatever the offset.
    for(double offset:{0.,-.3,.3})for(double fuel:{0.,60.})for(double work:{9000.,45000.}){
        Debris d{0,Nose,{26,119,100},{0,-60,0},{4.,0.,1.},{0,0,2}};
        d.half={.64,.62,2.4};d.mass=192.+fuel;d.fuel=fuel;d.work_capacity=192000.;
        d.removed_center={0.,.1*offset,offset};
        if(fuel>0.)d.tank_center={0.,.1,.4};
        Motion body{d.pos,Frame(0,0,0),d.vel,d.spin,Motion::box_tensor(d.mass,d.half),d.mass};
        const Vec p=body.velocity*body.mass;
        const double before=body.velocity.length(),reach=d.half.length()+d.removed_center.length();
        const auto chips=d.erode(body,{0,-.62,-1.9},{0,1,0},work,false);
        check(!chips.shards.empty(),"no cells left the piece");
        check((p-body.velocity*body.mass-chips.momentum()).length()<1.e-6,"uneven piece lost momentum");
        for(const auto& c:chips.shards)
            check(c.velocity.length()<=before+d.spin.length()*reach+1.e-6,"torn cells were thrown by the offset of the centre of mass");
    }
}
void yielded_joint(Terrain&){
    // Pull a wing off its root until the bolts slip, short of breaking. They
    // store limit^2/2k each and may give back no more than that.
    for(int hz:{120,540})for(double speed:{3.,6.}){
        const double h=1./hz;
        const Geo origin{26.,119.,1250.};
        Debris boom{0,Tail,origin,{},{},{}};
        boom.serial=45;boom.half={.8,.8,2.};boom.mass=6300.;
        Debris plane{0,StabR,Vec{2.,0.,0.}.added_to(origin),{0,speed,0.},{},{}};
        plane.mass=132.;plane.half={1.2,.16,1.};
        plane.source_center={2.,0.,0.};plane.carrier=boom.serial;
        double stored=0.;
        for(double z:{-.55,.55})for(double y:{-.09,.09}){
            plane.fasteners.push_back({{.8,y,z},2.1e6,8500.,3.});
            stored+=8500.*8500./(2.*2.1e6);
        }
        const auto energy=[&]{
            double e=0.;
            for(const auto* d:{&plane,&boom}){
                const auto j=Motion::box_tensor(d->mass,d->half);
                e+=.5*(d->mass*d->vel.squared()+j.x*d->spin.x*d->spin.x+j.y*d->spin.y*d->spin.y+j.z*d->spin.z*d->spin.z);
            }
            return e;
        };
        double least=energy(),returned=0.;
        const double start=least;
        for(int i=0;i<hz;++i){
            plane.constrain(boom,h);
            for(auto* d:{&plane,&boom}){
                d->pos=(d->vel*h).added_to(d->pos);
                Motion m{d->pos,Frame(-d->attitude.y/radians,d->attitude.x/radians,-d->attitude.z/radians),d->vel,d->spin,d->inertia(),d->mass};
                m.integrate(h);
                d->attitude=m.attitude();
            }
            const double now=energy();
            least=std::min(least,now);returned=std::max(returned,now-least);
        }
        std::cout<<"yielded joint "<<hz<<" Hz "<<speed<<" m/s: "<<start<<" J, left "<<least<<" J, gave back "<<returned<<" J, can store "<<stored<<" J\n";
        check(plane.carrier && least<.6*start,"joint did not hold and slip");
        check(returned<1.5*stored,"a yielded joint returned more than it can store");
    }
}
void flat_falls(Terrain& atlas){
    // Ground does no work on what falls on it. Most of the motion must go
    // into the metal, and no piece may leave faster than it came. A nose
    // that whips down around a stopped tail does come faster: a rigid body
    // alone reaches 1.8 times the speed of the fall at its far end. What all
    // the pieces hold together never grows.
    struct Case{const char* id;double speed,pitch;int hz;};
    for(const auto& c:{Case{"J-12",60.,8.,480},Case{"MiG-29A",115.,0.,540},Case{"MiG-29A",60.,0.,120},Case{"F-20",60.,0.,240},Case{"B737-800",60.,0.,540},Case{"B-52H",115.,0.,540}}){
        Mission m;m.aircraft=c.id;m.weather=Weather::clear;m.physics_hz=c.hz;
        World w("data/fdm",atlas,m);
        auto& p=w.at(0);auto& f=p.flight;
        const auto level=runways().front().point(1200.,0.);
        f.latitude_deg=level.lat;f.longitude_deg=level.lon;f.ground_m=atlas.elevation(level.lat,level.lon);
        f.north_mps=f.east_mps=0.;f.climb_mps=-c.speed;
        f.pitch_deg=c.pitch;f.roll_deg=0.;f.p_rad_s=f.q_rad_s=f.r_rad_s=0.;f.wow=false;
        f.altitude_m=f.ground_m+50.;f.agl_m=50.;
        // Start with the lowest skin .3 m over the ground.
        const auto q=Motion::flight(f);
        double low=0.;
        for(const auto& face:collision_skin(p.structure,f,0.))if(!gear_part_id(face.bounds.part))
            for(const auto& v:face.point)low=std::min(low,q.basis.world(v).y);
        f.agl_m=.3-low;f.altitude_m=f.ground_m+f.agl_m;
        const double inbound=.5*f.mass_kg*c.speed*c.speed;
        p.enter_wreck(End::wreck);
        double rise=0.,fastest=0.,prior=0.,gained=0.;
        for(int i=0;i<c.hz*3/4;++i){
            const auto clouds=w.wreckage.size();
            w.advance(1);
            const auto height=[&](const Motion& body){
                return body.mass*gravity*(body.basis.world(body.mass_center).y+body.pos.alt-f.ground_m);
            };
            double held=0.,chips=0.;
            if(p.end!=End::shattered){const auto body=Motion::flight(f);held=body.kinetic_energy()+height(body);}
            for(const auto& d:w.debris){
                const Frame frame(-d.attitude.y/radians,d.attitude.x/radians,-d.attitude.z/radians);
                const Motion body{d.pos,frame,d.vel,d.spin,d.inertia(),d.mass};
                held+=body.kinetic_energy()+body.mass*gravity*(d.pos.alt-f.ground_m);
            }
            for(auto k=clouds;k<w.wreckage.size();++k)
                for(const auto& s:w.wreckage[k].shards)chips+=.5*s.mass*s.velocity.squared();
            if(i && p.end!=End::shattered)gained+=std::max(0.,held+chips-prior);
            prior=held;
            double up=f.mass_kg>0. && f.climb_mps>0.?.5*f.mass_kg*f.climb_mps*f.climb_mps:0.;
            auto add=[&](double mass,Vec v){
                if(v.y>0.)up+=.5*mass*v.y*v.y;
                if(mass>1. && v.y>0.)fastest=std::max(fastest,v.length());
            };
            for(const auto& d:w.debris)add(d.mass,d.vel);
            for(const auto& set:w.wreckage)for(const auto& s:set.shards)add(s.mass,s.velocity);
            rise=std::max(rise,up);
        }
        std::cout<<"flat fall "<<c.id<<' '<<c.speed<<" m/s, "<<c.hz<<" Hz, pitch "<<c.pitch<<": "<<100.*rise/inbound
                 <<"% of the energy turned upward, fastest piece up "<<fastest<<" m/s, gained "<<100.*gained/inbound<<"%\n";
        check(gained<.0015*inbound,"the wreck and its pieces gained energy");
        check(rise<.03*inbound,"ground threw the wreck back up");
        check(fastest<c.speed,"a piece left the ground faster than the aircraft came");
    }
    set_physics_hz(120);
}
void connected_pieces(Terrain& atlas){
    std::array<bool,patch_count> mask{};
    mask[24*12+11]=mask[25*12]=mask[24*12+4]=mask[25*12+4]=true;
    auto group=aircombat::components<12,50>(mask);
    check(group[24*12+4]==group[25*12+4],"mesh seam incorrectly cut a wing");
    check(group[24*12+11]!=group[25*12],"end of chord wrapped to next row");
    std::array<bool,MaterialGrid::size> solid{};
    solid[0]=solid[5]=solid[16]=solid[1]=true;
    auto a=aircombat::components<4,4,12>(solid);
    check(a[0]==a[5] && a[0]==a[16],"lost a face neighbour");
    solid[1]=false;
    auto b=aircombat::components<4,4,12>(solid);
    check(b[0]!=b[5] && b[0]==b[16],"diagonal material path survived a void");

    for(int part:{int(Keel),int(WingL)}){
        Debris d{0,part,{26.,119.,630.},{70.,-15.,-106.},{},{0.,0.,2.}};
        for(int i=0;i<5;++i){
            int tile=part==Keel?16*i:12*(i+23);
            d.cluster.push_back({tile,Vec{.2*(i-2),0.,0.},{.1,.026,.064},1.,100.});
        }
        d.measure_cluster();
        const auto initial=d.mass;
        Motion body{d.pos,Frame(0,0,0),d.vel,d.spin,d.cluster_inertia,d.mass};
        auto p=body.velocity*body.mass;
        auto touch=d.erode(body,{.4,0.,0.},{0.,1.,0.},4.,false);
        check(touch.shards.empty() && d.work_capacity<500. && d.mass==initial,"elastic history or premature chips");
        auto chips=d.erode(body,{.4,0.,0.},{0.,1.,0.},170.,false);
        check(d.mass>0. && d.mass<initial && d.removed_center.x<0.,"wrong end of the free sheet failed");
        check(std::abs(d.mass+chips.mass()-initial)<1.e-8,"cluster mass not closed");
        check((p-body.velocity*body.mass-chips.momentum()).length()<1.e-7,"cluster lost linear momentum");
        check(chips.work<=170. && d.work_capacity<=400.,"paid contact work twice");
        for(int corner=0;corner<8;++corner)
            check(d.contact_corner(corner).x+d.removed_center.x<.4,"lost tip retained a contact arm");
    }
    // Find the first connected material by state, not a particular tick.
    // Fly the mirror case too. Which wing keeps a sheet across the seam
    // depends on the ribs that fail first: about six crashes in ten leave
    // one, so two crashes are too few to look at.
    int largest=0;
    bool across=false;
    for(double bank:{46.,-46.,38.,-38.,30.,-30.,54.,-54.,22.,-22.}){
        if(across)break;
        Mission m;m.aircraft="J-12";m.physics_hz=360;m.weather=Weather::clear;m.fuel=.75;m.loadout=3;
        m.test.kind=TestConditions::Kind::flight;
        m.test.height=26.;m.test.speed=142.;m.test.sink=23.;m.test.bank=bank;m.test.pitch=-13.;
        World w("data/fdm",atlas,m);
        for(int k=0;k<440;++k){
            w.step();
            for(const auto& d:w.debris)if(!d.cluster.empty()){
                Vec moment{};
                double mass=0.;
                bool root=false,tip=false;
                for(const auto& cell:d.cluster){
                    moment+=(cell.center-d.removed_center)*cell.mass;
                    mass+=cell.mass;
                    root|=cell.tile<patch_count/2;tip|=cell.tile>=patch_count/2;
                }
                check(moment.length()<1.e-6 && std::abs(mass-d.mass)<1.e-6,"wrong island mass centre");
                if(!d.sheet_rails.empty()){
                    check(d.sheet_rails.size()==66,"missing frozen wing shape");
                    largest=std::max(largest,int(d.cluster.size()));
                    across|=root&&tip;
                }
            }
        }
    }
    check(across && largest>1,"airframe split on mesh seam instead of material paths");
    std::cout<<"connected wing cells "<<largest<<" over mesh seam "<<across<<'\n';
    set_physics_hz(120);
}
void fracture(Terrain& atlas){
    const auto strip=runways().front().point(720.,0.);
    FragmentSet skid;
    skid.origin={strip.lat,strip.lon,atlas.surface(strip.lat,strip.lon)};
    auto& chip=skid.shards.emplace_back();
    chip.half={.13,.08,.2};chip.center.y=chip.half.y;
    chip.mass=53.;chip.velocity={89.,-8.,0.};chip.omega={2.,0.,0.};
    auto clear=skid;
    clear.shards.front().center.y+=1.;
    const auto wind=chip.velocity;
    clear.advance(atlas,wind);
    skid.advance(atlas,wind);
    check(clear.marks.empty() && skid.marks.size()==1 && skid.marks.front().work>0. &&
          std::abs(skid.marks.front().work+skid.energy()-clear.energy())<1.e-6,
          "ground scar charged for kinetic energy retained by a sliding fragment");
    for(auto id:{"F-20","MiG-29A","F-15C","J-7G","J-10A","J-8I","F-CK-1A","B-36J"}){
        const auto& spec=airframe(id);
        FlightState f;
        f.mass_kg=spec.dry_mass+800;f.fuel_kg=800;f.tanks_kg={140.,140.,520.};
        f.inertia_kg_m2=spec.inertia;
        f.east_mps=66.;f.climb_mps=7.;f.north_mps=-11.;
        f.latitude_deg=26.;f.longitude_deg=119.;f.altitude_m=3200.;
        f.roll_deg=23.;f.pitch_deg=6.;f.heading_deg=175.;
        f.p_rad_s=.73;f.r_rad_s=.173;f.q_rad_s=-.98;
        f.mass_center={.291,-.127,.814};
        const auto m=Motion::flight(f);
        const double work=f.mass_kg*5350.;
        Structure structure(spec);
        const auto site=structure.part(Nose).center;
        auto cloud=disintegrate(structure,f,0.,site,{0,1,0},work,false,73U);
        const auto dust=disintegrate(structure,f,0.,site,{0,1,0},work*2.75,false,73U);
        std::cout<<id<<" fragments "<<cloud.shards.size()<<" / "<<dust.shards.size()
                 <<" mass residual "<<cloud.mass()-m.mass<<" energy fraction "<<
                    (cloud.energy()-m.kinetic_energy())/work<<'\n';
        const auto cg=m.basis.world(m.mass_center).added_to(m.pos);
        const auto last=splinter(m,{.2,.4,.6},Keel,0.,false,73U);
        check(Vec::between(cg,cloud.origin).length()<1.e-6 && Vec::between(cg,last.origin).length()<1.e-6,
              "released packet was recentered on the former model origin");
        check(cloud.shards.size()>120 && dust.shards.size()>cloud.shards.size(),"fracture work ordering");
        check(std::abs(cloud.mass()-m.mass)<.00001,"fragment mass loss");
        check((cloud.momentum()-m.velocity*m.mass).length()<1.e-5,"fragment linear momentum drift");
        const auto spin=m.basis.world({m.omega.x*m.inertia.x,m.omega.y*m.inertia.y,m.omega.z*m.inertia.z});
        check((cloud.angular_momentum()-spin).length()<1.e-3,"orbital angular momentum drift");
        check(cloud.energy()<=m.kinetic_energy()+work,"fragment kinetic energy creation");
        for(int i=0;i<20;++i)cloud.advance(atlas,{2.,-1.,3.});
        check(std::all_of(cloud.shards.begin(),cloud.shards.end(),[](const auto& s){
            return s.mass>0 && s.center.finite()&&s.velocity.finite()&&s.omega.finite()&&
                   std::abs(s.axes.back.length()-1.)<1.e-7;
        }),"invalid spinning material cell");
    }
}
World pair(Terrain& atlas,double lateral,double vertical,double apart,double speed,int loadout=3,bool mixed=false) {
    Mission m;m.aircraft="F-20";m.loadout=loadout;m.weather=Weather::clear;
    World w("data/fdm",atlas,m);
    w.slots.clear();
    const Geo start{26.,119.,3500.};
    for(int i=0;i<2;++i){
        Start f;
        f.aircraft=mixed?(i?"B737-800":"J-7G"):m.aircraft;f.heading_deg=i?180.:0.;f.tas_mps=speed;
        const auto where=i?Vec{lateral,vertical,-apart}.added_to(start):start;
        f.latitude_deg=where.lat;f.longitude_deg=where.lon;f.altitude_m=where.alt;
        f.pitch_deg=0.;f.ground_m=atlas.surface(where.lat,where.lon);f.fuel=.73;
        Avionics fit;fit.set_loadout(m,airframe(f.aircraft));f.mounts_kg=fit.suspended();
        f.store_kg=fit.weight()[0]+fit.weight()[1];
        w.slots.push_back(std::make_unique<AircraftSlot>(i,0,mixed && i?Control::computer:Control::pilot,"data/fdm",f,m));
    }
    return w;
}
void railway(Terrain&){
    Scenery scenery("data/fdm",0);
    std::vector<SkinCell> near;
    auto probe=[&](Geo p,SolidKind type){
        scenery.nearby(p,2.,near);
        check(std::any_of(near.begin(),near.end(),[&](const SkinCell& s){
            return s.bounds.part==int(type);
        }),"track and physics atlas disagree");
    };
    probe({26.040993,119.36490,8.2486},SolidKind::track);
    probe({26.058363,119.36640,15.1063},SolidKind::track);
    probe({26.058197,119.36644,7.},SolidKind::rail_pier);
    probe({26.058193,119.36641,17.},SolidKind::rail_post);
    // Both tracks serving Shangteng are underground. An untagged height
    // on the platform polygon must not create a wall on the street.
    scenery.nearby({26.046976,119.315575,19.3749},2.,near);
    check(std::none_of(near.begin(),near.end(),[](const SkinCell& s){
        return s.bounds.part==int(SolidKind::platform);
    }),"underground station blocks the street");
    probe({26.11606747,119.31787835,8.84043},SolidKind::platform);
    // Test the actual deck, including the gap below its midspan.
    const auto at=scenery.sweep({26.058363,119.36640,18.1063},{0.,-6.,0.},.015);
    check(at.part==int(SolidKind::track) && std::abs(at.fraction-.5)<.05,"rail deck sweep");
    const auto under=scenery.sweep({26.058363,119.36640,10.1063},{.15,.35,.35},.04);
    check(under.part<0,"filled space under railway");
}
void airliner_skin(Terrain&){
    const auto& type=airframe("B737-800");
    Structure structure(type);
    const auto& barrel=structure.part(Keel);
    check(std::abs(barrel.half.x-1.88)<.01 && barrel.half.y>1.9,"transport inherited fighter barrel");
    const auto skin=collision_skin(structure,{},0.);
    auto tip=sweep_skin(skin,{0.,-.632,-22.},{0.,-.632,-16.});
    check(tip.part==Nose && std::abs(tip.surface.z-(type.nose_x_m-4.09))<.02,"nose contact ahead of radome");
    check(sweep_skin(skin,{2.1,1.4,-24.},{2.1,1.4,7.}).part<0,"aircraft hit empty space outside the barrel");
    for(int i=0;i<2;++i){
        const auto motor=type.units[i].point;
        auto inlet=sweep_skin(skin,motor-Vec{0,0,4.},motor);
        check(inlet.part==MotorL+i && std::abs(inlet.surface.z-motor.z+1.886)<.012,"nacelle displaced from declared engine");
        const double x=(i?1.:-1.)*17.76;
        check(sweep_skin(skin,{x,2.,2.},{x,2.,9.}).part==WingL+i,"upright tip collision missing");
    }
    check(sweep_skin(skin,{0.,8.,13.},{0.,8.,22.}).part==FinL,"missing fin sweep");
}
void widebody_surface(Terrain&){
    const auto& spec=airframe("A340-313");
    Structure structure(spec);
    const auto skin=collision_skin(structure,{},0.);
    const auto tip=sweep_skin(skin,{0.,0.,-30.},{0.,0.,-27.});
    check(tip.part==Nose && std::abs(tip.surface.z+28.96)<.01,"forward contact outside nose profile");
    const auto shoulder=sweep_skin(skin,{4.,.5,-15.},{0.,.5,-15.});
    check(shoulder.part==Nose && std::abs(shoulder.surface.x-2.82)<.04,"forward shoulder contact");
    for(int i=0;i<spec.engine_count;++i){
        const auto mount=spec.units[i].point;
        const auto inlet=sweep_skin(skin,mount-Vec{0.,0.,3.},mount);
        check(inlet.part==engine_part(i) && std::abs(inlet.surface.z-mount.z+1.93)<.01,
              "suspended inlet does not match model station");
    }
    const auto fin=sweep_skin(skin,{0.,8.,23.},{0.,8.,32.});
    check(fin.part==FinL && std::abs(fin.surface.z-27.68)<.025,"swept fin contact");
    check(sweep_skin(skin,{-1.,8.,25.},{1.,8.,25.}).part<0,"fictitious contact ahead of fin");
    check(sweep_skin(skin,{8.,6.,33.},{8.,1.,33.}).part==StabR,"missing horizontal tail");
}
void fragment_view(Terrain& atlas){
    World w("data/fdm",atlas,Mission{});
    const auto p=w.at(0).geo();
    FragmentSet cloud;
    cloud.owner=0;cloud.origin=p;
    Shard first;
    first.half={.21,.34,.52};
    first.mass=11.;first.center={1.,2.,3.};
    cloud.shards.push_back(first);
    w.wreckage.push_back(cloud);
    FragmentSet spill;
    spill.owner=0;spill.origin=p;
    spill.marks.push_back({{},120000.,3.,0.});
    w.wreckage.push_back(spill);
    cloud.shards[0].mass=9.;
    cloud.shards[0].center={4.,5.,6.};
    w.wreckage.push_back(cloud);
    FragmentView stream;
    stream.collect(w,0);
    check(stream.ranges.size()==3 && stream.ranges[1].count==0,"empty burn site lost");
    check(stream.copy(w,nullptr,0)==2,"burn site truncated the fragment count");
    std::array<float,32> values{};
    check(stream.copy(w,values.data(),1)==1 && values[15]==11.f && values[31]==0.f,"fragment write capacity");
    check(stream.copy(w,values.data(),2)==2 && values[15]==11.f && values[31]==9.f &&
          values[3]==1.f && values[19]==4.f,"fragment order after empty site");
}

void receipts(Terrain& atlas){
    using Kind=TestConditions::Kind;
    for(const auto& id:{"J-7G","MiG-29A","B737-800"}){
        for(const auto kind:{Kind::pressure,Kind::ring}){
            Mission mission;
            mission.aircraft=id;mission.weather=Weather::clear;
            mission.test={kind,1250.,179.,0.,0.,1.,-.5,.3,265.,0};
            World w("data/fdm",atlas,mission);
            for(int n=0;n<80 && !w.objects.empty();++n)w.step();
            auto it=std::find_if(w.history.begin(),w.history.end(),[](const auto& e){
                return e.name=="direct" || e.name=="proximity";
            });
            check(it!=w.history.end() && it->deposited>0.,"no contact receipt for established sample");
            double total=0.,area=0.;
            std::array<bool,part_count> seen{};
            for(const auto& r:it->received){
                check(r.part>=0 && r.part<part_count && !seen[r.part],"repeated receiving material");
                seen[r.part]=true;
                check(r.work>0. && r.opening>=0.,"negative contact or opening");
                check(std::abs(w.at(0).contact_work[r.part]-r.work)<1.e-6,"applied work at wrong contact");
                total+=r.work;area+=r.opening;
            }
            const auto& body=w.at(0).structure;
            double observed=0.;
            for(const auto& p:body.parts())observed+=p.opened_m2;
            check(std::abs(total-it->deposited)<1.e-6,"event work not conserved");
            check(std::abs(observed-area)<1.e-7,"receipt does not match added sheet damage");
            std::cout<<"receipt "<<id<<" samples in "<<it->received.size()<<" regions, "<<total<<" J, "<<area<<" m2\n";
        }
    }

    // Hold placement fixed and vary distance alone. A remote sample must
    // not create an opening. The close sample must pay each patch once.
    Structure shell(airframe("F-20"));
    const auto clear=shell.burst({0,30,0},{1,0,0},3.,200000.,.4);
    check(clear.samples.empty() && clear.work==0. && shell.integrity()==1.,"work across open air");
    const auto local=shell.burst({0,1,0},{1,0,0},3.,200000.,.4);
    Vec impulse{},moment{};
    double work=0.;
    for(const auto& patch:local.samples){
        impulse+=patch.impulse;
        moment+=patch.point.cross(patch.impulse);
        work+=patch.work;
    }
    check(local.samples.size()>1 && work<=200000. && std::abs(work-local.work)<1.e-7,"surface work budget");
    check((local.impulse-impulse).length()<1.e-8 && (local.moment-moment).length()<1.e-8,"incomplete contact moment");
}

void partition(Terrain&){
    // Spinning beam, free end removed without an additional impulse.
    Motion body{{26.,119.,4000.},Frame(47.,12.,7.),{131.,8.,23.},{0.,1.7,0.},
                {18000.,24000.,6100.},4600.};
    const auto initial=body;
    const Vec r{0,0,-5.},h{.6,.6,1.2};
    const double kg=420.;
    Motion nose{body.pos,body.basis,body.point_velocity(r),body.omega,Motion::box_tensor(kg,h),kg};
    body.remove_mass(kg,r,h);
    check((body.velocity*body.mass+nose.velocity*kg-initial.velocity*initial.mass).length()<1.e-7,"CG split momentum");
    check((body.mass_center*body.mass+r*kg).length()<1.e-9,"first mass moment");
    check(std::abs(body.kinetic_energy()+nose.kinetic_energy()-initial.kinetic_energy())<1.e-6,"spin split energy");
    check((body.point_velocity(r)-nose.velocity).length()<1.e-9,"artificial kick at separation");
    check(body.inertia.x<initial.inertia.x && body.inertia.y<initial.inertia.y,"inertia retained after split");
}

// Optional, passive capture of the original encounter fixtures. The
// first entry, contact work and last state can be diffed across builds.
void trace_flight(World& w,int shot){
    const auto& a=w.at(0);
    const auto& name=w.mission.aircraft;
    std::cout<<std::setprecision(16);
    size_t prior=0;
    for(int n=0;n<=w.hz;++n){
        const auto& f=a.flight;
        auto point=[](Vec x){std::cout<<' '<<x.x<<' '<<x.y<<' '<<x.z;};
        if(!w.objects.empty()){
            const auto& o=w.objects.front();
            std::cout<<"path "<<name<<' '<<shot<<' '<<n;
            point(a.frame().body(Vec::between(a.geo(),o.pos)));
            point(a.frame().body(o.vel-a.velocity()));
            std::cout<<' '<<f.mass_kg<<' '<<f.fuel_kg<<' '<<f.roll_deg<<' '<<f.pitch_deg<<' '<<f.heading_deg<<'\n';
        }
        for(size_t i=prior;i<w.history.size();++i){
            const auto& e=w.history[i];
            if(e.name!="direct" && e.name!="proximity")continue;
            std::cout<<"hit "<<name<<' '<<shot<<' '<<n<<' '<<e.fraction<<' '<<e.part;
            point(a.frame().body(Vec::between(a.geo(),e.point)));
            point(a.frame().body(e.effect_axis));point(a.frame().body(e.first_axis));
            std::cout<<' '<<e.deposited<<' '<<e.burst_work_j<<' '<<e.air_j<<' '<<e.escaped_j<<' '<<e.sectors
                     <<' '<<a.structure.broken_links()<<' '<<a.structure.integrity()<<'\n';
            for(const auto& r:e.received)std::cout<<"part "<<name<<' '<<shot<<' '<<r.part<<' '<<r.work<<' '<<r.opening<<'\n';
        }
        prior=w.history.size();
        if(n<w.hz)w.step();
    }
}

void local_trials(Terrain& atlas,bool trace){
    for(const auto* name:{"F-20","F-15C"})for(int shot=0;shot<4;++shot){
        Mission m;m.aircraft=name;m.assist=false;m.assist_level=0;m.loadout=3;
        m.weather=Weather::clear;m.physics_hz=live_physics_hz;
        auto& t=m.test;
        t={TestConditions::Kind::ring,1250.,179.,0.,0.,1.,.2,.45,245.,2};
        t.distance=78.;
        if(shot){
            t.distance=117.;t.azimuth=-38.;t.elevation=14.;t.offset=1.6;t.vertical=.85;
            if(shot==2)t.contact_only=true;
            if(shot==3)t.offset=26.;
        }
        World w("data/fdm",atlas,m);
        auto& a=w.at(0);
        const double initial=a.flight.mass_kg;
        const double intact=a.structure.integrity();
        if(trace)trace_flight(w,shot);
        else w.advance(w.hz);
        double work=0.,area=0.,heat=0.;
        const FlightEvent* hit=nullptr;
        for(const auto& e:w.history)if(e.name=="direct" || e.name=="proximity"){
            check(!hit,"single trial article produced duplicate contacts");
            hit=&e;
            work+=e.deposited;
            for(const auto& r:e.received)area+=r.opening;
        }
        double burned=0.;
        for(const auto& p:a.structure.parts()){
            heat=std::max(heat,p.fire);
            burned+=p.burned_kg;
        }
        if(trace){
            std::cout<<"end "<<name<<' '<<shot<<' '<<work<<' '<<area<<' '<<a.structure.integrity()
                     <<' '<<a.structure.broken_links()<<' '<<heat<<' '<<initial-a.flight.mass_kg<<'\n';
            continue;
        }
        if(shot==3){
            check(!hit && work==0. && area==0. && a.structure.integrity()>.999,"clear pass damaged aircraft");
            check(burned==0. && heat==0.,"clear pass ignited fuel");
            for(int i=0;i<a.spec.engine_count;++i)
                check(a.flight.engines[i].running && a.structure.effects().engine_connection[i].delivery>0.,
                      "clear pass interrupted an engine");
        }else{
            check(hit && work>0. && area>0. && a.structure.broken_links()>0,"blast left skin and lattice intact");
            check(a.structure.integrity()<intact,"local material loss absent from structural health");
        }
        if(shot==1)check(initial-a.flight.mass_kg>50. && a.structure.broken_links()>20,"oblique blast was only cosmetic");
        if(shot==2){
            // Overall integrity is mass-weighted. Test the interrupted
            // service on the same engine and the actual fuel reaction.
            check(hit->name=="direct" && hit->burst_work_j>0. && work>hit->burst_work_j,
                  "missing contact or release work on direct pass");
            bool shutdown=false;
            for(int i=0;i<a.spec.engine_count;++i){
                const auto& motor=a.flight.engines[i];
                const auto& line=a.structure.effects().engine_connection[i];
                if(line.delivery>0. || motor.running || motor.fuel_kg_h>.001)continue;
                shutdown=std::any_of(w.history.begin(),w.history.end(),[&](const auto& e){
                    return e.sequence>hit->sequence && e.actor==a.id && e.name=="engine_off" && e.part==i;
                });
                if(shutdown)break;
            }
            check(shutdown,"no post-contact shutdown on a fuel-starved engine");
            check(heat>.005 && burned>0. && a.fuel_released_kg>=burned,"missing or unfunded fuel reaction");
        }
        std::cout<<"blast "<<name<<" "<<shot<<" received "<<work<<" m2 "<<area<<" health "
                 <<a.structure.integrity()<<" kg "<<initial-a.flight.mass_kg<<" breaks "<<a.structure.broken_links()
                 <<" fire "<<heat<<" burned_kg "<<burned<<" released_kg "<<a.fuel_released_kg
                 <<" end "<<int(a.end)<<std::endl;
    }
}

void local_response(Terrain& atlas){
    local_trials(atlas,false);
    for(int scenario=0;scenario<3;++scenario){
        Mission m;m.aircraft="F-20";m.loadout=3;m.assist=false;m.assist_level=0;m.physics_hz=live_physics_hz;
        m.test={TestConditions::Kind::flight,4.,91.,2.,18.,3.};
        m.test.sea=true;m.weather=Weather::clear;
        if(scenario==1){m.test.speed=155.;m.test.bank=56.;}
        // It falls most of 4 m with little lift and meets the water at 5.9 m/s, not 0.7.
        if(scenario==2){m.test.speed=66.;m.test.bank=0.;m.test.sink=.7;m.test.pitch=5.;}
        World w("data/fdm",atlas,m);
        auto& a=w.at(0);
        w.advance(2*w.hz);
        check(a.water.wet_time>0. && a.water.crush_work>0.,"water entry missing");
        if(scenario==1)check(a.structure.broken_links()>20,"high-speed wing immersion did no work");
        if(scenario==2)check(a.structure.integrity()>.95,"gentle ditching lost");
        std::cout<<"water entry "<<scenario<<" pressure "<<a.water.peak_pa<<" J "<<a.water.crush_work
                 <<" integrity "<<a.structure.integrity()<<" breaks "<<a.structure.broken_links()
                 <<" end "<<int(a.end)<<std::endl;
    }
}
void liner_trial(Terrain& atlas){
    for(int profile:{0,1,2,3,4}){
        Mission m;m.aircraft="B737-800";m.loadout=3;m.weather=Weather::clear;m.physics_hz=live_physics_hz;
        m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
        auto& t=m.test;
        t.kind=TestConditions::Kind::flight;t.speed=130.;t.height=70.;t.sink=0.;t.pitch=1.;t.offset=-5.;
        t.crossing=profile<3;
        if(profile==0)t.peer=TestConditions::Peer{"F-15C",400.,0.,90.,0.,1.,.4};
        if(profile==1){t.peer=TestConditions::Peer{"B737-800",176.,0.,90.,0.,1.,1.5};t.height=150.;}
        if(profile==2){t.peer=TestConditions::Peer{"F-20",176.,0.,90.,0.,1.,.45};t.height=1250.;}
        if(profile==3){t.height=26.;t.bank=46.;t.pitch=-13.;t.speed=142.;t.sink=6.;}
        if(profile==4){t.height=62.;t.bank=70.;t.pitch=-22.;t.speed=385.;t.sink=136.;}
        World w("data/fdm",atlas,m);
        auto& a=w.at(0);
        double peak=-1.e9,centre=-1.e9,spin=0.,initial=a.flight.mass_kg;
        for(int i=0;i<3*w.hz && a.end!=End::shattered;++i){
            w.step();
            if(profile==3 && a.structure.integrity()<1.){
                // A scrap of 300 kg tumbles up at 0 to 6 m/s, by chance. What
                // may not recoil is the hull while it is one, and the centre
                // of everything that is left.
                const bool whole=a.end!=End::shattered && a.flight.mass_kg>1.e-6;
                if(whole && a.flight.mass_kg>=initial/8.)peak=std::max(peak,a.flight.climb_mps);
                Vec momentum=whole?Motion::flight(a.flight).velocity*a.flight.mass_kg:Vec{};
                double kg=whole?a.flight.mass_kg:0.;
                for(const auto& d:w.debris){momentum+=d.vel*d.mass;kg+=d.mass;}
                for(const auto& c:w.wreckage)for(const auto& s:c.shards){
                    if(!s.sleeping)momentum+=s.velocity*s.mass;
                    kg+=s.mass;
                }
                centre=std::max(centre,momentum.y/kg);
            }
            spin=std::max(spin,Motion::flight(a.flight).omega.length());
        }
        check(a.flight.mass_kg>=0. && spin<36.,"airliner mass or angular instability");
        if(profile<3)check(a.last_collision>=0 && a.structure.integrity()<1.,"liner crossing missed");
        if(profile==3){
            std::cout<<"liner 3 hull rises "<<peak<<" centre of all pieces "<<centre<<" m/s, "<<a.flight.mass_kg/initial<<" of the mass left"<<std::endl;
            check(peak<4. && a.flight.mass_kg<.8*initial,"liner recoiled as rigid hull");
            check(centre<2.,"the wreck as a whole recoiled");
        }
        if(profile==4)check(a.end==End::shattered,"high-energy impact preserved the parent");
        for(int k=0;k<a.spec.engine_count;++k){
            auto& pod=a.structure.part(engine_part(k));
            check(pod.detached || !a.structure.part(pod.parent).detached,"engine on missing wing");
        }
        std::cout<<"liner "<<profile<<" end "<<int(a.end)<<" spin "<<spin
                 <<" remaining "<<a.flight.mass_kg/initial<<" breaks ";
        for(int j:{0,1,2,3,4,7,8,11,14,15}){
            auto& p=a.structure.part(j);
            if(p.detached)std::cout<<j<<"x ";
            else if(p.integrity()<.99||a.structure.missing(j)>.01)
                std::cout<<j<<":"<<int(a.structure.missing(j)*100)<<"/"<<int(p.mount*100)<<" ";
        }
        std::cout<<std::endl;
    }
}
// What comes through the skin beside a seat injures whoever sits there. The
// same burst at the tail leaves the crew alone, and so does an intact skin.
void cabin_fragments(Terrain& atlas){
    using Kind=TestConditions::Kind;
    const auto observe=[&](const char* id,Kind kind,int side,double height,double aft){
        Mission m;m.aircraft=id;m.assist=false;m.assist_level=0;m.loadout=3;
        m.weather=Weather::clear;m.physics_hz=live_physics_hz;m.pilot_tolerance=0.;
        const auto& spec=airframe(id);
        m.test={kind,1250.,179.,0.,0.,1.,spec.eye.z+aft,spec.eye.y+height,245.,side};
        World w("data/fdm",atlas,m);
        auto& a=w.at(0);
        double opening=0.;
        for(int n=0;n<2*w.hz && opening==0.;++n){
            w.step();
            for(const auto& e:w.history)if(e.name=="direct" || e.name=="proximity")
                for(const auto& r:e.received)if(r.part==Nose || r.part==Keel)opening+=r.opening;
        }
        const auto person=a.structure.pilot();
        std::cout<<"cabin "<<id<<" kind "<<int(kind)<<" side "<<side<<" up "<<height<<" aft "<<aft
                 <<" m2 "<<opening<<" injury "<<person.injury<<" condition "<<person.condition()
                 <<" authority "<<person.authority()<<" nose "<<a.structure.part(Nose).integrity()<<std::endl;
        return person;
    };
    for(const auto* id:{"F-15C","J-7G","MiG-29A","B737-800"}){
        const auto beside=observe(id,Kind::pressure,0,-.2,.1);
        check(beside.condition()>=2,"a cabin opened beside the seat left its occupant fit");
        const auto tail=observe(id,Kind::pressure,0,-.2,.55*airframe(id).length_m);
        check(tail.injury<.2,"a burst at the tail reached the crew");
    }
    // A little farther aft the shock alone is survivable. The opening is not.
    for(const auto* id:{"F-15C","J-7G","MiG-29A"})
        check(observe(id,Kind::pressure,0,-.2,2.5).injury>=.35,"an open cabin did not injure the pilot");

    Mission cfg;cfg.aircraft="J-7G";cfg.assist=false;
    Start initial;initial.aircraft=cfg.aircraft;
    auto rig=std::make_unique<AircraftSlot>(0,0,Control::pilot,"data/fdm",initial,cfg);
    const Vec chest=rig->structure.material_point(Nose,rig->seat_eye(0)+Vec{0.,-.37,.045});
    const auto enter=[&](Vec heading,double work,double opening,int pieces){
        auto& person=rig->structure.pilot();
        person={};
        for(int k=0;k<pieces;++k)rig->enter_cabin({Nose,chest+Vec{-.6,0.,0.},heading,work/pieces,opening});
        return person.injury;
    };
    const double whole=enter({1.,0.,0.},9000.,.1,1);
    check(whole>0. && whole<1.,"the sample must stay between unhurt and lost");
    check(std::abs(enter({1.,0.,0.},9000.,.1,12)-whole)<1.e-12,"splitting a load changed the injury");
    check(enter({1.,0.,0.},9000.,0.,1)==0.,"an unbroken skin let something through");
    check(enter({-1.,0.,0.},9000.,.1,1)==0.,"material flying away from the seat injured its occupant");
    rig->escape.launched=true;
    check(enter({1.,0.,0.},9000.,.1,1)==0.,"a seat that has left was hit in the cabin");
}
void pierced_frame(Terrain&){
    // Fixed energy and impulse magnitude, changing only the direction.
    // Do not add the work transmitted through the shell to the contact.
    const auto& spec=airframe("F-15C");
    const auto sample=[&](double across,double work){
        auto test=std::make_unique<Structure>(spec);
        const auto& part=test->part(Nose);
        const auto point=part.center+Vec{-.5*part.half.x,.26*part.half.y,.075*part.half.z};
        const double j=4000.;
        const Vec impulse{across,0.,std::sqrt(j*j-across*across)};
        test->crush(Nose,point,impulse,.26,work);
        return part.frame_shear_j;
    };
    constexpr double work=200000.;
    const auto low=sample(500.,work),high=sample(1000.,work);
    check(sample(0.,work)==0. && sample(4000.,0.)==0.,"axial or dry pulse spent shear work");
    check(low>0. && std::abs(high-4.*low)<1.e-4,"frame shear is not proportional to squared transverse impulse");
    check(std::abs(sample(-1000.,work)-high)<1.e-5,"sign alone changed frame work");
    check(std::abs(sample(4000.,work)-.20*work)<1.e-6,"frame shear bypassed the transmitted-work budget");
}

void transverse_pass(Terrain& atlas){
    // The revised J-12 fin has more sweep and a shorter root. Retain
    // the 7 m reference pass and sample a second track across the same
    // fin. Measure local work: a subsequent nacelle strike must not
    // count towards the forward section's fracture budget.
    // Height of the other aircraft over the Eagle where the two meet, metres.
    // The Eagle's engines have since gone up by 0.2 m and its nose has not. At
    // these heights the fin still meets the nose as in the reference pass. On
    // the 6.8 m track the J-12's body then only grazes the engine that it used
    // to hit. On the 6 m track it hits it with both aircraft.
    struct Track {const char* id;double offset,level;};
    // Retain both original reference rates and tracks. Sample the
    // transition as well: finite panel contact is sensitive to step phase.
    constexpr Track tracks[]={{"J-12",6.,-.687},{"J-12",6.8,-.687},{"J-12",7.,-.687},{"J-12",7.3,-.687},
                              {"J-12",8.,-.687},{"F-5A",7.,-1.079},{"B737-800",7.,2.472}};
    for(int rate:{480,live_physics_hz,720}){
      bool released=false;
      for(const auto& [opponent,offset,level]:tracks){
        Mission m;
        m.aircraft="F-15C"; m.loadout=3; m.weather=Weather::clear;
        m.physics_hz=rate; m.assist=false; m.assist_level=0; m.bare_controls=true; m.pilot_tolerance=0.;
        auto& t=m.test;
        t.kind=TestConditions::Kind::flight; t.crossing=true;
        t.height=1250.; t.speed=230.; t.sink=0.; t.pitch=1.;
        t.peer=TestConditions::Peer{opponent,276.,0.,90.,0.,1.,1.};
        {
            // Both fly free for the second before they meet, and how far each
            // climbs in it follows its own trim. Fly it once well clear, then
            // start so that they meet at the height of the reference pass.
            t.offset=90.;
            World clear("data/fdm",atlas,m);
            for(int i=0;i<clear.hz;++i)clear.step();
            check(clear.at(0).last_collision<0,"the clear pass touched");
            t.vertical=level-(clear.at(1).flight.altitude_m-clear.at(0).flight.altitude_m);
            check(std::abs(t.vertical)<2.,"the free second carried the aircraft far apart");
        }
        t.offset=offset;
        World w("data/fdm",atlas,m);
        auto& a=w.at(0);
        double spin=0.,forward=1.,gap=0.,loss=0.,n=0.,root=0.,carried=0.,asked=0.;
        Vec path{};
        bool initial=true;
        for(int i=0;i<w.hz*3/2;++i){
            const Motion before=Motion::flight(a.flight);
            const double start=a.life;
            const bool live=a.alive();
            w.step();
            check(std::abs(fixed_dt-w.step_dt)<1.e-12,"local contact clock escaped its step");
            if(live && a.alive())check(std::abs(a.life-start-w.step_dt)<1.e-10,
                                      "contact advanced the flight clock twice");
            const auto& fin=w.at(1).structure.part(FinL);
            root=std::max(root,fin.tie_stress);
            asked=std::max(asked,a.structure.part(Nose).bending_ratio);
            for(int k=0;k<2;++k)for(const auto& part:w.at(k).structure.parts())
                carried=std::max(carried,part.stress);
            if(a.last_collision<0)continue;
            if(initial){path=before.velocity;initial=false;}
            const Motion after=Motion::flight(a.flight);
            spin=std::max(spin,after.omega.length());
            forward=std::min(forward,after.velocity.dot(path)/path.squared());
            loss=std::max(loss,a.structure.missing(Nose));
            for(const auto& d:w.debris)if(d.owner==0 && d.part==Nose && d.mass>n){
                n=d.mass;
                gap=(d.vel-before.point_velocity(d.source_center)).length();
            }
        }
        double nose_work=0.,aft_work=0.;
        int nose_tick=-1,engine_tick=-1,striker=-1,second=-1;
        for(const auto& e:w.history)if(e.actor==1 && e.name=="collision"){
            if(striker<0)striker=e.part;
            else if(second<0 && e.part!=striker)second=e.part;
        }
        for(const auto& e:w.history)if(e.actor==0 && e.name=="collision"){
            check(e.fraction>=0. && e.fraction<=1.,"reported contact outside parent interval");
            for(const auto& item:e.received){
                if(item.part==Nose && nose_tick<0)nose_tick=e.tick;
                if((item.part==MotorL || item.part==MotorR) && engine_tick<0)engine_tick=e.tick;
                if(item.part==Nose)nose_work+=item.work;
                else aft_work+=item.work;
            }
        }
        std::cout<<"oblique pass "<<opponent<<" offset "<<offset<<" nose_J "<<nose_work
                 <<" other_J "<<aft_work<<" spin "<<spin<<" retained "<<forward
                 <<" fin root "<<root<<" sections "<<carried<<" nose "<<loss<<" section "<<n<<" dv "<<gap<<" asked "<<asked<<" end "<<int(a.end)
                 <<" fins "<<a.structure.section_health(FinL)<<"/"<<a.structure.section_health(FinR)<<'\n';
        check(!initial && spin<35. && forward>.52,"transverse contact lost inertia");
        // What a torn section was asked for can be twenty times its yield
        // load. What it carried until it parted cannot.
        check(carried<=rupture_ratio+1.e-9,"a section carried more than its breaking load");
        if(std::string_view(opponent)!="B737-800")
            check(spin<5. && forward>.86 && gap<6.,"light crossing spun whole aircraft");
        // The contact pays for the speed of what it knocks off.
        check(.5*n*gap*gap<=nose_work,"a released nose gained more than the work done on it");
        if(std::string_view(opponent)=="J-12"){
            check(nose_work>0. && loss>0.,"no local damage in oblique pass");
            // Fin on nose first, then body on engine, a hundredth of a second
            // apart. That order held before the engines went up as well.
            if(offset==6.8){
                check(striker==FinL && (second==Keel || second==Tail),"another part of the crossing aircraft struck");
                check(nose_tick>=0 && engine_tick>nose_tick,"the engine was struck before the nose");
            }
            // The engine side takes the heavy blow on the first track at every
            // rate, and on all from 5 to 6.2 m.
            if(offset==6.)check(aft_work>nose_work,"the engine side was not struck");
            if(offset<7.)check(!n || asked>rupture_ratio,"aft deposit fractured an unloaded nose");
            // The root of the striking fin yields within 4 ms and lets go.
            // It once held 7.3 times its yield load, hit a second time and
            // cut the nose. The free fin is not resolved against the nose.
            check(root<=1.001,"striking fin was held by more than its yield load");
            if(offset==8.)check(w.at(1).structure.part(FinL).detached,"overloaded fin root held");
        }
        if(n>20.){
            // Either the contact ate through the section, or the load on it
            // broke the body as a beam.
            check(loss>.5 || asked>rupture_ratio,"massive section released without local fracture");
            released=true;
        }
      }
      check(released,"no forward section released across the transverse sweep");
    }
}
// Optional CPU microbenchmark. Run the same two skins over 64 relative
// positions, twice. Native frames, disk and graphics are outside the timer.
void contact_cost(Terrain& terrain){
    using Clock=std::chrono::steady_clock;
    auto report=[](std::vector<double>& samples){
        if(samples.empty()){std::cout<<" -";return;}
        std::sort(samples.begin(),samples.end());
        std::cout<<' '<<samples[samples.size()/2]<<'/'<<samples[95*samples.size()/100];
    };
    for(const auto& [first,second]:std::array<std::pair<const char*,const char*>,3>{{
        {"F-15C","J-12"},{"B737-800","An-22"},{"MiG-29A","B737-800"}}}){
        Mission m;
        m.aircraft=first;m.loadout=3;m.weather=Weather::clear;m.physics_hz=540;
        m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
        auto& t=m.test;
        t.kind=TestConditions::Kind::flight;t.height=1250.;t.speed=230.;t.sink=0.;t.pitch=1.;t.offset=7.;
        t.crossing=true;t.peer=TestConditions::Peer{second,276.,0.,90.,0.,1.,.09};
        World w("data/fdm",terrain,m);
        w.advance(12);
        const auto& a=w.at(0);const auto& b=w.at(1);
        auto p=Motion::flight(a.flight),q=Motion::flight(b.flight);
        const auto origin=q.pos;
        const auto path=q.velocity-p.velocity;
        std::vector<double> skin,clear,touch;
        double checksum=0.;
        int count=0;
        for(int i=0;i<128;++i){
            q.pos=(path*(.035+.061*(i%64)/63.)).added_to(origin);
            const auto before=Clock::now();
            const auto x=collision_skin(a.structure,a.flight,0.);
            const auto y=collision_skin(b.structure,b.flight,0.);
            const auto middle=Clock::now();
            const auto contacts=manifold(p,x,q,y,1./1440.);
            const auto end=Clock::now();
            skin.push_back(std::chrono::duration<double,std::micro>(middle-before).count());
            (contacts.empty()?clear:touch).push_back(std::chrono::duration<double,std::micro>(end-middle).count());
            for(const auto& e:contacts){
                checksum+=e.arm_a.dot(e.arm_b)+e.fraction+e.duration_s+e.id_a+e.id_b+e.normal.z;
                ++count;
            }
        }
        std::cout<<first<<'/'<<second<<" contacts "<<count<<" checksum "<<std::setprecision(16)<<checksum
                 <<std::setprecision(5)<<" median/p95 us (skin, miss, hit)";
        report(skin);report(clear);report(touch);
        std::cout<<'\n';
    }
}
void loaded_pass(Terrain& atlas){
    auto mounted=pair(atlas,7.77,0.,18.,157.,0);
    mounted.advance(48);
    for(const auto& event:mounted.history)if(event.name=="store_break" || event.name=="mount_lost" ||
                                             event.name=="collision"){
        std::cout<<event.name<<" tick "<<event.tick<<" slot "<<event.actor<<" part "<<event.part<<" J";
        for(const auto& part:event.received)std::cout<<" "<<part.part<<"="<<part.work;
        std::cout<<"\n";
    }
    for(auto& p:mounted.slots) {
        std::cout<<"loaded pass "<<p->id<<" part "<<p->impact_part<<" end "<<int(p->end)
                 <<" lost mount "<<p->structure.part(Pylon3).detached<<'\n';
        check(p->alive() && p->structure.part(Pylon3).detached && !p->structure.part(Pylon2).detached,
              "external rack strike transmitted terminal work to the fuselage");
    }

}

void midair(Terrain& atlas){
    auto pass=pair(atlas,9.8,0.,23.,178.);
    pass.advance(24);
    check(pass.history.size()==1 && pass.at(0).alive()&&pass.at(1).alive(),"near miss generated phantom collision");
    auto glancing=pair(atlas,7.77,0.,18.,157.);
    glancing.advance(48);
    for(int i=0;i<2;++i){
        auto& p=glancing.at(i);
        std::cout<<"glance "<<i<<" end "<<int(p.end)<<" part "<<p.impact_part<<" links "<<p.structure.broken_links()
                 <<" roll "<<p.flight.roll_deg<<" work "<<p.crush_joules<<'\n';
        check(p.alive() && p.last_collision>0 && p.impact_part==WingR,"glancing collision localised to the wrong section");
        check(p.structure.part(WingL).integrity()>.93,"undamaged opposite wing lost");
    }
    check(glancing.at(0).structure.broken_links()+glancing.at(1).structure.broken_links()>0,
          "wingtip collision did not load either truss");
    loaded_pass(atlas);
    // A perpendicular pass clips the other aircraft's centre section.
    // Inspect both material IDs, independent of later impulse exchange.
    Structure sample(airframe("F-20"));
    auto surface=collision_skin(sample,{},0.);
    Motion first{{26.,119.,2400.},Frame(0.,0.,0.),{0.,0.,-91.}};
    Motion second{Vec{4.13,-.14,1.56}.added_to(first.pos),Frame(0.,0.,0.),{-14.,0.,-91.}};
    bool crossed=false;
    for(const auto& x:surface)if(x.bounds.part==WingR)
        for(const auto& y:surface)if(y.bounds.part==Keel){
            const auto hit=intersect(first,x,second,y,fixed_dt);
            crossed|=hit && hit->id_a==WingR && hit->id_b==Keel;
        }
    check(crossed,"wing-fuselage cell contact missing");
    auto transport=pair(atlas,0.,0.,31.,98.,3,true);
    for(int step=0;step<30 && transport.at(0).last_collision<0;++step)transport.step();
    for(int i=0;i<2;i++){
        const auto& actor=transport.at(i);
        auto receipt=std::find_if(transport.history.begin(),transport.history.end(),[&](const auto& event){
            return event.name=="collision" && event.actor==i && event.target==1-i;
        });
        check(receipt!=transport.history.end() && receipt->deposited>0. && receipt->fraction<=1.,
              "mixed collision missing paired work");
        double total=0.;
        for(const auto& sample:receipt->received)total+=sample.work;
        check(std::abs(total-receipt->deposited)<1.e-6,"mixed contact ledger lost work");
        check(actor.structure.integrity()<1. && actor.structure.missing(receipt->part)>0.,
              "mixed collision left one airframe unmarked");
        std::cout<<"mixed impact "<<actor.spec.id<<" J "<<receipt->deposited<<" health "<<actor.structure.integrity()<<'\n';
    }
    auto lethal=pair(atlas,0.,0.,24.,201.);
    const auto mass=lethal.at(0).flight.mass_kg;
    lethal.advance(14);
    for(int i=0;i<2;++i){
        const auto& p=lethal.at(i);
        std::cout<<"direct "<<i<<" end "<<int(p.end)<<" part "<<p.impact_part<<" fragments "<<sum_masses(lethal,i)
                 <<" vented "<<p.fuel_released_kg<<" J/kg "<<p.crush_joules/mass<<'\n';
        const auto first=std::find_if(lethal.history.begin(),lethal.history.end(),[&](const auto& event){
            return event.name=="collision" && event.actor==i;
        });
        // The peak pulse may follow the first cut as the two bulkheads meet.
        check(first!=lethal.history.end() && first->part==Nose && p.end==End::shattered,
              "high-energy head-on impact");
        check(p.fuel_released_kg>=0. && p.fuel_released_kg<=p.spec.fuel_capacity_kg,
              "invalid liquid inventory");
        check(std::abs(sum_masses(lethal,i)+p.fuel_released_kg-mass)<.5,"missing mass after head-on");
        check(!p.flight.engines[0].running && p.velocity().length()==0.,"powered invisible parent");
        check(p.structure.integrity()==0 && p.structure.section_health(Keel)==0 &&
              p.structure.part(Keel).mount==0 && p.structure.broken_links()>0,"ghost structure after breakup");
        check(p.flight.mass_kg==0 && p.flight.fuel_kg==0 && p.systems.state().bus_volts==0 &&
              p.systems.state().hydraulic[0]==0,"live parent after breakup");
    }
    const auto location=lethal.at(0).geo();
    lethal.command(0,"start");
    lethal.advance(24);
    check(Vec::between(location,lethal.at(0).geo()).length()<1.e-7 &&
          std::count_if(lethal.history.begin(),lethal.history.end(),[](const auto& e){
              return e.name=="breakup";
          })==2,
          "anchor moved or a duplicate terminal event fired");
    auto delayed=pair(atlas,0.,0.,18.,49.);
    delayed.advance(4);
    check(delayed.at(0).last_collision>=0 && delayed.at(0).end!=End::shattered,
          "lower work collision exceeded remaining load path");
    Structure intact(airframe("MiG-29A"));
    auto before=intact.collapse_work();
    intact.hit(RootL,{intact.part(RootL).center,{0.,-1.,0.},1.96});
    for(int k=0;k<20;++k)intact.update({},{},{});
    check(intact.collapse_work()<before && intact.collapse_work()>0.,"residual load paths did not affect failure work");
}
void water(Terrain& atlas){
    // Same F-15C, sea and mass. Change entry vector, with the sustained
    // G effect off. Check work, crew and submerged contact independently.
    for(const int rate:{120,360,480,720})for(const bool steep:{false,true}){
        Mission m;m.aircraft="F-15C";m.loadout=3;m.weather=Weather::clear;
        m.physics_hz=rate;m.pilot_tolerance=0.;m.test.kind=TestConditions::Kind::flight;
        m.test.sea=true;m.test.height=steep?11.46:1.7;m.test.speed=steep?115.7:67.;
        // A ditching is flown on to the water, tail first and nearly level. At
        // a few m/s of sink this type breaks behind the wing and digs in.
        m.test.sink=steep?111.8:.3;m.test.pitch=steep?-73.:9.5;m.test.flaps=steep?0.:.6;
        m.test.gear=false;m.fuel=.3;
        // Stores are dropped before a ditching.
        if(!steep){m.loadout=Mission{}.loadout;m.assist=false;m.assist_level=0;}
        World w("data/fdm",atlas,m);
        auto& a=w.at(0);
        check(a.structure.pilot().tolerance==0.,"G option changed in water trial");
        const double initial=.5*a.flight.mass_kg*std::pow(a.flight.tas_mps,2);
        // Hold the attitude with the stick, as the crew of a ditching does.
        double stick=0.;
        if(!steep)a.control=Control::pilot;
        for(int k=0;k<3*rate && a.end!=End::shattered;++k){
            if(!steep){
                InputFrame in;in.source=InputSource::stick;
                in.touch.throttle=0.;in.touch.roll=0.;in.touch.pitch=0.;
                if(a.flight.tas_mps>20.){
                    const double error=m.test.pitch-a.flight.pitch_deg;
                    stick=std::clamp(stick+error*.3/rate,-1.,1.);
                    in.touch.pitch=std::clamp(stick+error*.2-a.flight.q_rad_s*2.,-1.,1.);
                }
                a.input=in;
            }
            w.step();
        }
        const auto& crew=a.structure.pilot();
        std::cout<<"F-15C "<<rate<<" Hz entry "<<steep<<" work "<<a.water.crush_work
            <<" J, initial "<<initial<<" J, remaining "<<a.structure.integrity()
            <<" crew "<<crew.condition()<<" peak "<<crew.peak_positive<<" alt "<<a.flight.altitude_m<<'\n';
        check(a.water.wet_time>0. && a.water.crush_work<initial*1.02,"water work overflow");
        if(steep){
            check(crew.dead && crew.peak_positive>12.,"restraint shock missing");
            check(a.structure.integrity()<.45 && !a.alive(),"dive left the cabin in flight");
            check(a.end==End::shattered || a.water_contact,"wreck fell through water");
        }else for(const auto& e:w.history)if(e.name=="water"){
            std::cout<<"  touched at "<<e.value<<" m/s\n";
            break;
        }
        if(!steep)check(!crew.dead && a.structure.integrity()>.86,"controlled entry destroyed cabin");
    }
    // Towing tank models of jet fighters stay whole when they touch nose up,
    // slow and without wing tanks, and dig in from a flat touch (NACA tests of
    // the F-86, ntrs.nasa.gov/citations/20050030044, abstract). Profiles 0 and
    // 1 are such landings without stores, the second with some bank, profile 4
    // the flat and fast one with tanks. It has to cost the airframe more.
    for(const auto* type:{"F-20","MiG-29A"}){
    double kept=0.;
    for(int profile:{0,1,2,3,4}){
        Mission m;m.aircraft=type;m.loadout=profile<2?Mission{}.loadout:3;m.weather=Weather::clear;
        World w("data/fdm",atlas,m);
        w.slots.clear();
        Start s;s.aircraft=type;s.latitude_deg=24.;s.longitude_deg=120.;
        s.altitude_m=0.;s.heading_deg=0.;s.starting_power=.02;
        s.fuel=profile<2?.38:.78;
        s.tas_mps=profile==0?67.:profile==1?72.:profile==4?91.:185.;
        s.pitch_deg=profile<2?10.:profile==4?3.:-36.;
        s.climb_mps=profile==0?-1.2:profile==1?-1.:profile==4?-2.:-114.;
        s.roll_deg=profile==1?8.:profile==4?18.:0.;
        if(profile==3){
            s.tas_mps=132.27;s.climb_mps=-5.89;s.roll_deg=-.56;
            s.pitch_deg=6.56;s.fuel=.01;s.starting_power=.056;
        }
        // The lowest skin starts just above the water.
        const Frame pose(0.,s.pitch_deg,s.roll_deg);
        for(const auto& face:collision_skin(Structure(airframe(type)),FlightState{},0.))if(!gear_part_id(face.bounds.part) && face.rotor<0)
            for(const auto& v:face.point)s.altitude_m=std::max(s.altitude_m,.05-pose.world(v).y);
        w.slots.push_back(std::make_unique<AircraftSlot>(0,0,Control::pilot,"data/fdm",s,m));
        auto& a=w.at(0);
        int left=-1,right=-1;
        double leaning=0.; // roll when the first intake filled
        for(int i=0;i<480 && a.end!=End::shattered;i++){
            // The pilot holds the attitude of the touch while the tail answers.
            if(profile<2){
                InputFrame in;in.source=InputSource::stick;
                if(a.flight.tas_mps>20.)in.touch.pitch=std::clamp((s.pitch_deg-a.flight.pitch_deg)*.2-a.flight.q_rad_s*2.,-1.,1.);
                a.input=in;
            }
            w.advance(1);
            if(left<0 && right<0)leaning=a.flight.roll_deg;
            if(a.water.ingestion[0]>=1. && left<0)left=i;
            if(a.water.ingestion[1]>=1. && right<0)right=i;
        }
        std::cout<<type<<" water "<<profile<<" intake L/R "<<left<<" "<<right<<" AGL "<<a.flight.agl_m
                 <<" displaced "<<a.water.displaced<<" wet "<<a.water.wet_time<<" peak "<<a.water.peak_pa
                 <<" crush "<<a.water.crush_work<<" health "<<a.structure.integrity()
                 <<" contacts "<<a.structure.broken_links()<<" sink "<<a.flight.climb_mps<<" speed "<<a.flight.tas_mps<<" leaning "<<leaning<<'\n';
        check(!a.task.landed && std::none_of(w.history.begin(),w.history.end(),[](const auto& e){
            return e.name=="ditched" || e.name=="landed";
        }),"water contact awarded a runway landing");
        if(profile==3){
            check(a.water.crush_work>0. && a.structure.integrity()<.90,"high-speed water entry left the shell intact");
            continue;
        }
        if(profile==2){
            check(a.end==End::shattered && !w.wreckage.empty() && a.water_contact,"high energy entry survived");
            continue;
        }
        if(profile==4){
            check(a.water_contact && a.structure.integrity()<=kept,"a flat fast touch did less harm than a slow one");
            continue;
        }
        if(profile==1)kept=a.structure.integrity();
        check(a.alive() && a.water_contact,"survivable ditching lost");
        check(left>=0 && !a.flight.engines[0].running && a.water.flooded>0.,"intake not flooded");
        check(a.flight.tas_mps<18.,"kept its way in the water");
        // It still bobs, one that dug its nose in more than the other. Nine
        // seconds later the swing must have died out with the weight carried
        // by the water. Level, it floats the right side up. The intakes below
        // the wing of a MiG-29 scoop water under the centre of gravity. With
        // a wing low that can bury the nose and roll it over on its back,
        // and the source says nothing of that. It may not come to rest on a side.
        w.advance(1080);
        const double carried=a.water.displaced*1024./a.flight.mass_kg;
        std::cout<<"  afloat: sink "<<a.flight.climb_mps<<" m/s, water carries "<<carried<<" of the weight, pitch "
                 <<a.flight.pitch_deg<<" roll "<<a.flight.roll_deg<<"\n";
        check(a.alive() && std::abs(a.flight.climb_mps)<.25 && std::abs(carried-1.)<.1 &&
              std::abs(a.flight.pitch_deg)<15.,"unstable displacement");
        const double tilt=std::abs(a.flight.roll_deg);
        const bool scoops=type==std::string_view("MiG-29A");
        check(tilt<30. || (scoops && profile==1 && tilt>150.),"floats on its side or capsized");
        if(profile==1 && m.aircraft=="MiG-29A")
            check(left>=0 && right>=0 && left!=right && (right<left)==(leaning>0.),"the lower intake did not flood first");
    }
    }
}
void scenery(Terrain&){
    Scenery world("data/fdm",0);
    const auto& field=runways()[0];
    std::vector<SkinCell> objects;
    // A debris-sized sphere traverses an entire lamp post between two
    // samples. Both sides of the interval are outside the same post.
    const auto launch=field.point(field.length_m*.5-1.,218.9,33.);
    const auto travel=Vec::between(launch,field.point(field.length_m*.5-1.,221.1,33.));
    const auto pole=world.sweep(launch,travel,.017);
    check(pole.part==int(SolidKind::light) && pole.fraction>.4 && pole.fraction<.5 &&
          pole.normal.dot(travel)<0.,"fragment tunnelled through tower antenna");
    const auto miss=world.sweep(field.point(field.length_m*.5-1.6,218.9,33.),travel,.017);
    check(miss.part<0,"false collision beside tower antenna");
    world.nearby(field.point(field.length_m*.5,220.,26.),6.,objects);
    check(std::any_of(objects.begin(),objects.end(),[](auto& p){return p.bounds.part==int(SolidKind::tower);}),
        "tower absent near airport");
    world.nearby({26.057,119.31,12.},780.,objects);
    check(std::any_of(objects.begin(),objects.end(),[](auto& p){
        return p.bounds.part==int(SolidKind::footprint)||p.bounds.part==int(SolidKind::infill);
    }),"missing urban collision data");
    std::array<Vec,8> deck;
    for(int k=0;k<8;k++)deck[k]={(k&1)?6.:-6.,((k&2)?-.64:0.)+((k&4)?1.:0.),(k&4)?16.:-16.};
    auto bridge=Scenery::bridge(deck,.87);
    check(bridge.size()==3 && bridge[0].point[2].y==0. && bridge[0].point[6].y==1. &&
        bridge[1].bounds.center.x<-5.8 && bridge[2].bounds.center.x>5.8,"bridge clearance or barriers");
    SkinCell probe;
    for(int k=0;k<8;k++)probe.point[k]=Shape{{},{.15,.15,.15},Keel}.corner(k);
    probe.fit(Keel);
    Motion fixed{},moving{};
    fixed.pos={25.,120.,0.};moving.pos=fixed.pos;
    moving.pos.alt=1.7; moving.velocity={0.,-33.,0.};
    check(intersect(moving,probe,fixed,bridge[0],.1).has_value(),"missed swept bridge deck");
    moving.pos.alt=-2.; moving.velocity={65.,0.,0.};
    check(!intersect(moving,probe,fixed,bridge[0],.1),"invisible wall below bridge");
}
void rack_ground(Terrain& atlas){
    const auto& spec=airframe("F-15C");
    const auto base=spec.stations[0];
    // Equal contact speed, different supported mass. Both overload the lugs.
    // The light one is stopped while they still hold, the heavy one goes on
    // and uses up their stretch.
    for(double mass:{180.,18000.}){
        Structure shell(spec);
        shell.station(0,86.,Avionics::envelope(Weapon::aim9m));
        Motion body{{26,119,-base.y},Frame(0,0,0),{0,-1.,0},{},Vec{12.,20.,8.}*mass,mass};
        const auto initial=body.kinetic_energy();
        const auto incoming=body.velocity;
        const auto dry=shell.part(Pylon0).mass;
        SkinCell cell{};
        cell.area=.035;cell.depth=.21;cell.bounds.part=Pylon0;
        MountReactions reactions{};
        const auto patch=ground_contact(body,{},shell,cell,base,1./720.,reactions);
        check(patch.impulse.length()>0.,"missing station contact");
        check(((body.velocity-incoming)*mass-patch.impulse).length()<1.e-6,"mount impulse counted twice");
        check(std::abs(body.kinetic_energy()+patch.dissipated-initial)<1.e-6,"mount contact energy");
        check(patch.impulse.length()*720.<shell.station_strength(0)+.1,"rack carried above ultimate load");
        auto detached=shell.take_detached();
        const auto closing=[&]{return -body.point_velocity(base).y;};
        for(int k=0;k<360 && detached.empty() && closing()>1.e-6;++k){
            body.pos.alt+=body.velocity.y/720.;
            MountReactions next{};
            ground_contact(body,{},shell,cell,base,1./720.,next);
            detached=shell.take_detached();
        }
        if(mass<200.){
            check(detached.empty() && closing()<.01,"light station contact torn away");
        }else{
            check(detached.size()==1 && detached.front().part==Pylon0,"overload did not break local support");
            check(std::abs(detached.front().mass-dry)<1.e-6,"lost store mass");
            check(shell.part(Pylon0).load_factor>1. && !shell.part(RootL).detached,"wrong failure path");
        }
    }
    Structure shell(spec);
    shell.station(0,86.);
    const double capacity=shell.station_strength(0);
    Structure::Bearing bearing;
    const Vec v{0.,capacity*.6,0.};
    constexpr double h=1./720.,inverse=1./15000.;
    check(shell.contact_limit(Pylon0,base,v,bearing,inverse,h)==1.,"partial support");
    check(shell.contact_limit(Pylon0,base,v,bearing,inverse,h)<1. && !shell.part(Pylon0).detached,
          "lugs parted before their metal had stretched");
    // Held under the same overload the aircraft gains speed past the rack.
    double speed=0.;int steps=0;
    for(;steps<720 && !shell.part(Pylon0).detached;++steps){
        speed+=.2*capacity*h*inverse;
        Structure::Bearing now;
        const double asked=capacity+speed/(h*inverse);
        check(shell.contact_limit(Pylon0,base,{0.,asked,0.},now,inverse,h)<1.,"independent vertex budgets held the airframe up");
    }
    check(shell.part(Pylon0).detached && steps>3,"a lasting overload did not part the lugs");
    Structure long_arm(spec);
    long_arm.station(0,86.);
    bearing={};
    check(long_arm.contact_limit(Pylon0,base+Vec{0.,0.,1.},v,bearing,inverse,h)<1.,"eccentric bending ignored");
    // Same configuration as an unpowered belly slide, followed through
    // load transfer into the deformable free body.
    Mission m;m.aircraft="F-15C";m.fuel=.75;m.physics_hz=720;m.weather=Weather::clear;m.assist=false;
    m.test={TestConditions::Kind::flight,9.,119.,6.,-3.,-2.};
    World w("data/fdm",atlas,m);
    w.advance(920);
    int broken=0;
    for(const auto& e:w.history)if(e.name=="mount_lost")++broken;
    std::cout<<"belly contact released "<<broken<<" supports\n";
    check(broken>0,"belly slide used hanging loads as landing gear");
}
void ground(Terrain& atlas){
    Mission m;m.weather=Weather::clear;
    for(double speed:{6.,115.}){
        World w("data/fdm",atlas,m);
        auto& p=w.at(0);
        auto& f=p.flight;
        // Drop on the level runway. The ground under the default start lies
        // outside the field, among houses, and moves whenever the runway does.
        const auto level=runways().front().point(1200.,0.);
        f.latitude_deg=level.lat;f.longitude_deg=level.lon;f.ground_m=atlas.elevation(level.lat,level.lon);
        f.altitude_m=f.ground_m+.8;f.agl_m=.8;
        f.north_mps=f.east_mps=0.;f.climb_mps=-speed;
        f.pitch_deg=0.;f.roll_deg=0.;f.wow=false;
        const double inbound=f.mass_kg;
        p.enter_wreck(End::wreck);
        w.advance(20);
        std::cout<<"ground "<<speed<<" end "<<int(p.end)<<" mass "<<f.mass_kg<<" health "<<p.structure.integrity()
                 <<" lost "<<p.structure.volume(Keel).lost<<" fragments "<<sum_masses(w,p.id)<<" work/kg "<<p.crush_joules/inbound<<'\n';
        if(speed>90.){
            // Force a vertical drop. Material that did not intersect the
            // ground and is still connected must continue under load.
            size_t count=0;
            for(const auto& set:w.wreckage)count+=set.shards.size();
            std::cout<<"released cells "<<count<<"\n";
            check(count>100 && sum_masses(w,p.id)>.25*inbound,"missing local debris");
            check(!p.water_contact && p.structure.integrity()<.60 && p.structure.broken_links()>0,
                  "high energy drop retained a load-bearing shell");
            check((p.end==End::shattered)==p.structure.exhausted(),"nonlocal breakup of surviving material");
            check(p.structure.volume(Keel).lost>0,"uncrushed centre after vertical impact");
            if(p.end!=End::shattered)check(p.flight.mass_kg>0. && p.structure.section_health(Keel)>0.,
                                          "missing residual mass or dead load path");
        }else{
            check(p.end!=End::shattered && p.structure.integrity()>.94,"light drop destroyed aircraft");
            check(p.structure.part(Tail).mount>.80,"short landing pulse weakened the remote aft mounting");
        }
    }
}
void damaged_aero_and_visual_power(Terrain& atlas){
    // Real flight integration: mirrored wing damage must induce opposite roll/yaw.
    std::array<double,3> roll{};
    for(int mode:{0,1,2}){
        Mission m;m.aircraft="F-20";m.scenario=Scenario::free;m.loadout=3;m.weather=Weather::clear;m.assist=false;
        World w("data/fdm",atlas,m);
        if(mode>0)w.fault(0,mode==1?WingL:WingR,1.25);
        w.advance(120);
        roll[mode]=w.at(0).flight.roll_deg;
        std::cout<<"aero integration mode "<<mode<<" roll "<<roll[mode]<<" intact "
                 <<w.at(0).structure.wing_integrity()[0]<<'/'<<w.at(0).structure.wing_integrity()[1]<<'\n';
    }
    check(std::abs(roll[0])<3.5,"intact aircraft rolled excessively at zero stick");
    check(roll[1]<roll[0]-.8 && roll[2]>roll[0]+.8,"damaged flight integration did not diverge symmetrically");

    // Pre-water-entry snapshot (476 km/h, -5.89 m/s sink) logging impulses and ingestion.
    {
        Mission m;m.aircraft="MiG-29A";m.loadout=3;m.weather=Weather::clear;
        World w("data/fdm",atlas,m);
        w.slots.clear();
        Start s;s.aircraft="MiG-29A";s.latitude_deg=24.;s.longitude_deg=120.;
        s.altitude_m=1.0;s.heading_deg=0.;s.tas_mps=132.27;s.climb_mps=-5.89;
        s.roll_deg=-.56;s.pitch_deg=6.56;s.fuel=.05;s.starting_power=.056;
        w.slots.push_back(std::make_unique<AircraftSlot>(0,0,Control::pilot,"data/fdm",s,m));
        auto& a=w.at(0);
        const double v0=a.flight.tas_mps,sink0=a.flight.climb_mps;
        // It can skip off the water. Keep the most that came in.
        double flooded=0.;
        for(int k=0;k<120 && a.end!=End::shattered;++k){w.advance(1);flooded=std::max(flooded,a.water.flooded);}
        std::cout<<"water snapshot dv_tas "<<(a.flight.tas_mps-v0)<<" sink "<<sink0<<"->"<<a.flight.climb_mps
                 <<" wet "<<a.water.wet_time<<" peak_pa "<<a.water.peak_pa<<" flood "<<flooded
                 <<" ingest "<<a.water.ingestion[0]<<'/'<<a.water.ingestion[1]<<" health "<<a.structure.integrity()<<'\n';
        check(a.water.wet_time>0. && a.water.peak_pa>1.e4 && a.water.crush_work>0. && flooded>0.,
              "pre-water snapshot did not register hydro impulse/flooding");
        check(!a.task.landed,"pre-water snapshot awarded a runway landing");
    }

    // Visual sighting survives electrical power loss (U266).
    {
        Mission m;m.aircraft="MiG-29A";m.opponent="MiG-29A";m.scenario=Scenario::duel;
        m.loadout=3;m.weather=Weather::clear;
        World w("data/fdm",atlas,m);
        const auto p0=w.at(0).geo();
        auto& target=w.at(1);
        const auto placed=Vec{0.,0.,-2500.}.added_to(p0);
        target.flight.latitude_deg=placed.lat;target.flight.longitude_deg=placed.lon;
        target.flight.altitude_m=p0.alt;target.flight.heading_deg=0.;
        w.at(0).flight.heading_deg=0.;
        w.command(0,"engine1",0.);
        w.command(0,"engine2",0.);
        w.command(0,"power",0.);
        // Let the engine-driven generator spool down before verifying visual track persistence.
        w.advance(360);
        auto& v=w.at(0).avionics;
        std::cout<<"u266 unpowered powered="<<w.at(0).systems.state().powered
                 <<" radar="<<v.radar<<" contacts="<<v.contacts.size()<<'\n';
        check(!w.at(0).systems.state().powered && !v.radar,"power switch failed to turn off bus");
        check(!v.contacts.empty() && v.contacts[0].visual && v.contacts[0].signal==0.,
              "electrical loss wiped out pilot visual sighting");
    }
}
}
int main(int argc,char** argv){
    if(argc>1)std::filesystem::current_path(argv[1]);
    Terrain t("data/terrain/strait.acd");
    int fail=0;
    if(argc>2 && std::string_view(argv[2])=="mounted"){
        try{loaded_pass(t);}
        catch(const std::exception& e){std::cerr<<"FAILED "<<e.what()<<'\n';return 1;}
        return 0;
    }
    if(argc>2 && std::string_view(argv[2])=="timing"){
        contact_cost(t);
        return 0;
    }
    if(argc>2 && std::string_view(argv[2])=="cabin"){
        try{cabin_fragments(t);}
        catch(const std::exception& e){std::cerr<<"FAILED "<<e.what()<<'\n';return 1;}
        return 0;
    }
    if(argc>2)for(const auto& [name,fun]:{std::pair{"water",water},std::pair{"ground",ground},std::pair{"pieces",connected_pieces},std::pair{"racks",rack_ground}})
        if(std::string_view(argv[2])==name){
            try{fun(t);}
            catch(const std::exception& e){std::cerr<<"FAILED "<<e.what()<<'\n';return 1;}
            return 0;
        }
    if(argc>2 && std::string_view(argv[2])=="trace_stores"){
        local_trials(t,true);
        return 0;
    }
    if(argc>2 && std::string_view(argv[2])=="encounters"){
        for(auto fun:{partition,local_response,liner_trial,pierced_frame,transverse_pass})try{fun(t);}
            catch(const std::exception& e){std::cerr<<"FAILED "<<e.what()<<'\n';++fail;}
        return fail;
    }
    for(auto fun:{coupled_debris,erosion,uneven_piece,yielded_joint,flat_falls,connected_pieces,fracture,railway,airliner_skin,widebody_surface,fragment_view,receipts,midair,rack_ground,ground,water,scenery,damaged_aero_and_visual_power})try{fun(t);}
        catch(const std::exception& e){std::cerr<<"FAILED "<<e.what()<<'\n';++fail;}
    return fail;
}
