// SPDX-License-Identifier: GPL-3.0-or-later
// Mechanical workbench. Inputs are a relative pose, a material and a
// velocity. No requested event, preferred fracture or target assignment.
#include <aircombat/weapon_effects.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <numeric>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool ok,const std::string& msg){if(!ok)throw std::runtime_error(msg);}
void near(double a,double b,double tol,const std::string& msg){
    if(!(std::abs(a-b)<=tol))throw std::runtime_error(msg+" "+std::to_string(a)+" vs "+std::to_string(b));
}
Effector blank(Weapon model){
    Effector article{2,1,-1,model,{25.,119.,2400.},{0.,0.,-90.}};
    article.up={0.,1.,0.};
    return article;
}
void exhaust(const std::string& root,Terrain& terrain){
    SkinCell panel;
    const Shape coupon{{0.,0.,.001},{1.,1.,.001},Keel};
    for(int i=0;i<8;++i)panel.point[i]=coupon.corner(i);
    panel.fit(Keel);
    auto compare=[&](double offset,double heat,double cool){
        auto body=std::make_unique<Structure>(airframe("F-20"));
        body->exhaust_heat(Keel,{offset,0.,0.},.022,heat);
        body->cool_exhaust(220.,1.225,cool);
        auto pass=cross_sections(*body,{panel},{0.,0.,-.05},{0.,0.,.05},.011,20000.,.12);
        check(!pass.samples.empty(),"empty heated coupon");
        return 20000.-pass.remaining_j;
    };
    const auto ambient=compare(0.,0.,0.);
    const auto warm=compare(0.,47000.,0.);
    const auto cooled=compare(0.,47000.,32.);
    check(warm<cooled && cooled<ambient,"thermal strength or recovery");
    near(ambient,compare(.9,47000.,0.),1.e-6,"local jet softened distant material");
    const Vec tip{0.,0.,.3};
    const auto passes=store_contact({panel},{0.,0.,-.45},{0.,0.,-.9},tip,tip,0.,true);
    const auto approaching=store_contact({panel},{0.,0.,-.45},{0.,0.,-.05},tip,tip,0.,true);
    const auto safe=store_contact({panel},{0.,0.,-.45},{0.,0.,-.05},tip,tip,2.,true);
    check(passes.surface.part<0 && approaching.proximity && !safe.proximity && safe.surface.part==Keel,
          "departure or unarmed overlap generated a burst");
    Effector tracer=blank(Weapon::gun);tracer.age=.1;
    check(!tracer_light(tracer),"ordinary slug glowed");
    tracer.tracer=true;
    check(tracer_light(tracer)>.9,"insert did not light");
    tracer.age=2.5;check(!tracer_light(tracer),"insert never expired");
    auto jet=[](Weapon type,Air air=Air{}){
        auto o=blank(type);
        advance_motor(o,air,.25);
        return exhaust_jet(o,air);
    };
    const auto early=jet(Weapon::aim9b),late=jet(Weapon::aim9m);
    check(early.particles>5.*late.particles && late.watts>0. && late.depth>0.,"low-smoke motor");
    Air high;high.pressure_pa=24000.;high.temperature_c=-56.;high.humidity=.97;high.wind={16.,0.,0.};
    auto cold=jet(Weapon::aim9m,high);
    check(cold.width>late.width && cold.mist>late.mist && cold.axis.x>0.,"ambient jet response");
    for(int hz:{30,120,540}){
        auto hull=std::make_unique<Structure>(airframe("F-20"));
        const auto cells=receiver_skin(*hull,{},0.);
        auto target=hull->part(Keel).center;
        const auto face=sweep_skin(cells,target+Vec{0.,8.,0.},target);
        check(face.part>=0,"no test facing");
        Jet plume=late;
        plume.axis={0.,-1.,0.};
        const Vec exit=face.surface+Vec{0.,.65,0.};
        const double h=1./hz;
        auto away=plume;away.axis=-away.axis;
        check(!expose_jet(*hull,cells,away,exit,h).skin,"reverse exhaust heated panel");
        Jet off{};
        check(!expose_jet(*hull,cells,off,exit,h).skin,"cold exhaust heated panel");
        double paid=0.;
        for(int i=0;i<hz;++i){
            hull->cool_exhaust(0.,1.225,h);
            auto result=expose_jet(*hull,cells,plume,exit,h);
            check(result.skin>0. && result.skin+result.ingested<=result.incident,"jet budget");
            paid+=result.skin;
        }
        const auto& patch=hull->part(face.part).exhaust;
        const auto density=section_material(hull->spec(),face.part).density;
        const auto hot=patch.rise(density);
        const double charred=patch.char_m2;
        check(hot>180. && charred>0. && hull->part(face.part).fire==0.,"no scorch or phantom fuel");
        hull->cool_exhaust(170.,1.225,3.);
        check(patch.rise(density)<hot && patch.char_m2==charred,"cooling erased paint damage");
        double stored=0.,lost=0.;
        for(const auto& p:hull->parts()){stored+=p.exhaust.stored_j;lost+=p.exhaust.lost_j;}
        near(paid,stored+lost,.001,"jet heat ledger");
        std::cout<<"fixed jet "<<hz<<" Hz, rise "<<hot<<" K, after cooling "<<patch.rise(density)
                 <<" K, scorch "<<charred<<" m2, skin "<<paid<<" J\n";
    }
    Mission m;m.aircraft="F-20";m.physics_hz=120;m.weather=Weather::clear;
    World w(root+"/data/fdm",terrain,m);
    w.advance(5);
    auto& a=w.at(0);
    auto cells=receiver_skin(a.structure,a.flight,a.systems.state().controls.gear);
    const Vec entrance=inlet_mouth(a.spec,a.structure,0);
    const Vec start=entrance-Vec{0.,0.,1.2};
    auto feed=early;feed.axis={0.,0.,1.};
    auto test=[&](Vec from,const std::vector<SkinCell>& skin){
        return expose_jet(a.structure,skin,feed,from,1./120.,&a.systems,&a.flight);
    };
    check(!test(start+Vec{-6.,0.,0.},cells).ingested,"exhaust alongside duct ingested");
    auto covered=cells;
    SkinCell block;
    const Shape shield{start+Vec{0.,0.,.46},{.78,.78,.04},RootR};
    for(int k=0;k<8;++k)block.point[k]=shield.corner(k);
    block.fit(RootR);
    covered.push_back(block);
    const auto stopped=test(start,covered);
    check(stopped.skin>0. && !stopped.ingested,"shield failed to intercept jet");
    const auto baseline=a.systems.state().intake[0].margin;
    for(int i=0;i<8;++i){
        const auto r=test(start,cells);
        check(r.ingested>0. && r.skin+r.ingested<=r.incident,"duct missed or duplicated jet");
        w.step();
    }
    const auto& gas=a.systems.state().exhaust[0];
    const auto peak=gas.rise_k;
    const auto margin=a.systems.state().intake[0].margin;
    check(peak>0. && margin<baseline,"hot gas did not reach compressor");
    w.advance(80);
    check(gas.rise_k<.01*peak && a.systems.state().intake[0].margin>margin,"hot gas did not clear");
    std::cout<<"F-20 inlet rise "<<peak<<" K, margin "<<baseline<<" -> "<<margin<<" -> "
             <<a.systems.state().intake[0].margin<<"\n";
}

void surfaces(const std::string& root,Terrain& terrain){
    Mission m;m.aircraft="F-20";m.physics_hz=120;m.weather=Weather::clear;
    const auto strips=runways();
    const auto it=std::find_if(strips.begin(),strips.end(),[](const auto& r){return r.airport=="YIXU";});
    check(it!=strips.end(),"missing training yard");
    m.runway=int(it-strips.begin());
    World w(root+"/data/fdm",terrain,m);
    const auto station=it->point(780.);
    const auto tower=it->point(it->length_m*.5,220.,19.);
    const Frame frame(it->heading_deg,0.,0.);
    auto wall=w.store_surface(frame.world({-16.,0.,0.}).added_to(tower),frame.world({32.,0.,0.}),0.,.05);
    check(wall.part==int(SolidKind::tower) && wall.fraction<.5,"wall tunnelling");
    const auto impact=strike_at(m,terrain,wall,tower,0.,frame.world({300.,0.,0.}),1.);
    check(std::string_view(impact.material)=="masonry" && impact.normal_j>44000.,"wall material");
    const Geo sea{24.,120.,0.};
    for(int hz:{30,120,540})for(int kind=0;kind<4;++kind){
        m.physics_hz=hz;
        World run(root+"/data/fdm",terrain,m);
        const auto type=kind<2?Weapon::gun:Weapon::aim9m;
        auto o=blank(type);o.owner=0;o.vel={0.,-300.,0.};o.age=1.;
        o.pos=kind==1?sea:station;
        o.test_body=true;o.fault=kind==2?3:0;
        o.pos.alt=terrain.surface(o.pos.lat,o.pos.lon)+Avionics::nose(type)+2.3;
        run.objects.push_back(o);run.serial=2;
        run.advance(int(.02*hz)+1);
        const auto event=std::find_if(run.history.begin(),run.history.end(),[](const auto& e){return e.surface.has_value();});
        check(event!=run.history.end() && run.objects.empty(),"surface event missing");
        check(event->surface->material==std::string_view(kind==1?"water":"concrete"),"floor classification");
        check(event->kinetic_j>0. && (event->source_energy>0.)==(kind==3),"unarmed surface release");
        near(event->deposited+event->escaped_j,event->kinetic_j+event->source_energy,.001,"terminal work");
        if(kind==3){
            double mass=event->cloud_kg;
            for(const auto& d:run.debris)if(d.store==type)mass+=d.mass;
            near(mass,o.mass_kg(),.001,"lost surface casing mass");
        }
    }
    std::cout<<"Tower, concrete, waves, safe and active stores at 30/120/540 Hz passed\n";
}

void contours(){
    int skins=0,plates=0;
    for(int code=2;code<int(Weapon::count);++code){
        const auto type=Weapon(code);
        const auto& cells=store_skin(type);
        if(external_tank(type)){
            check(cells.empty(),"tank wall duplicated");
            continue;
        }
        check(!cells.empty(),"missing dry shell");
        const auto h=Avionics::envelope(type);
        double lo=0.,hi=0.;
        int count=0;
        for(const auto& cell:cells){
            for(const auto& p:cell.point){
                check(p.finite(),"non-finite contour vertex");
                lo=std::min(lo,p.z);hi=std::max(hi,p.z);
                check(std::abs(p.x)<=h.x+.0001 && std::abs(p.y)<=h.y+.0001,"outboard of baked envelope");
            }
            count=std::max(count,cell.interval);
        }
        near(lo,-Avionics::nose(type),.0001,"nose drift "+std::to_string(code));
        near(hi-lo,h.z*2.,.0001,"tail drift "+std::to_string(code));
        if(receiver(type)!=Receiver::none){
            const auto across=skin_spans(cells,{-1.,0.,0.},{1.,0.,0.});
            double length=0.;
            for(const auto& span:across)length+=span.end_m-span.start_m;
            check(length>=Avionics::body_radius(type)*1.94,"hole in model waist "+std::to_string(code));
        }
        check(count%4==0,"missing clocked surface");
        plates+=count;
        ++skins;
    }
    auto& cells=store_skin(Weapon::aim120c5);
    const auto fin=sweep_skin(cells,{.125,.125,2.},{.125,.125,.9},.002);
    check(fin.part>=0 && fin.interval>0,"fin not solid");
    check(sweep_skin(cells,{.125,0.,2.},{.125,0.,.9},.002).part<0,"air between fins became solid");
    check(sweep_skin(cells,{.125,.125,.9},{.125,.125,.05},.002).part<0,"fin extended to empty waist");
    std::cout<<skins<<" hulls and "<<plates<<" plates agree with baked envelopes\n";
}

StoreImpact load(Effector& article,const SectionMaterial& material,Vec start,Vec end,double speed,int family=5){
    auto round=blank(Weapon::gun);
    round.gun=family;
    const auto radius=gun_type(family).bore_mm*.0005;
    const auto site=sweep_skin(store_skin(article.type),start,end,radius);
    auto before=store_motion(article);
    const auto initial=article.damage.work_j;
    round.vel=before.point_velocity(site.local)+before.basis.world((end-start).normalized()*speed);
    const auto mv=before.velocity*before.mass+round.vel*round.mass_kg();
    const auto ke=before.kinetic_energy()+.5*round.mass_kg()*round.vel.squared();
    const auto result=cross_store(round,article,material,site,radius);
    const auto after=store_motion(article);
    near((mv-after.velocity*after.mass-round.vel*round.mass_kg()).length(),0.,1.e-8,"linear momentum");
    near(ke-after.kinetic_energy()-.5*round.mass_kg()*round.vel.squared(),result.work_j,1.e-6,"kinetic work");
    near(result.residual_j+result.work_j,result.incident_j,1.e-6,"passage budget");
    near(article.damage.work_j-initial,result.work_j,1.e-6,"double-funded structure");
    return result;
}

void passages(const SectionMaterial& material){
    const auto model=Weapon::aim120c5;
    auto fresh=blank(model);
    auto miss=fresh,wing=fresh,mild=fresh;
    const auto gap=load(miss,material,{.125,0.,2.},{.125,0.,.9},200.);
    check(gap.incident_j==0. && miss.damage.work_j==0.,"empty gap applied an impulse");
    const auto bevel=load(wing,material,{.125,.125,2.},{.125,.125,.9},200.);
    check(bevel.work_j>0. && wing.damage.fin_j>0. && !wing.damage.broken() &&
          !wing.damage.disconnected(),"plate load reached remote electronics");
    const auto light=load(mild,material,{-1.,0.,0.},{1.,0.,0.},.01);
    check(light.work_j>0. && light.stopped && !mild.damage.broken() && !mild.damage.disconnected(),"light contact");
    for(int i=0;i<StoreDamage::count;++i){
        const auto& unit=store_units[i];
        const double z=Avionics::envelope(model).z*(unit.start+unit.stop)-Avionics::nose(model);
        Vec a{-1.,0.,z},b{1.,0.,z};
        auto left=fresh,right=fresh;
        const auto x=load(left,material,a,b,360.);
        const auto y=load(right,material,b,a,360.);
        near(x.work_j,y.work_j,.001,"asymmetric passage work");
        near(x.depth_m,y.depth_m,1.e-6,"asymmetric path");
        near(left.spin.y,-right.spin.y,1.e-7,"asymmetric rotation");
        near(left.vel.x,-right.vel.x,1.e-7,"asymmetric translation");
        check(left.damage.loss[i]>0.,"unit received no work");
        for(int j=0;j<StoreDamage::count;++j)if(i!=j)near(left.damage.loss[j],0.,0.,"distant group failed");
        auto near_skin=fresh;
        const auto radius=Avionics::body_radius(model);
        a.y=b.y=radius*.93;
        const auto shallow=load(near_skin,material,a,b,360.);
        check(shallow.work_j>0. && shallow.work_j<x.work_j && near_skin.damage.loss[i]==0.,"grazing depth");
    }
    auto full=fresh,empty=fresh;
    empty.reserve=0.;
    const auto first=load(full,material,{-1.,0.,0.},{1.,0.,0.},620.);
    const auto second=load(empty,material,{-1.,0.,0.},{1.,0.,0.},620.);
    check(first.residual_j>0. && first.work_j>=second.work_j,"remaining mass ignored");
    std::cout<<"Miss, bevel, mirrored work, five inner volumes and tangential controls passed\n";
}
void shell_contacts(const SectionMaterial& material,const std::string& root,Terrain& terrain){
    const auto model=Weapon::aim120c5;
    const auto& type=gun_type(16);
    const auto& motor=store_units[StoreDamage::motor];
    const auto station=Avionics::envelope(model).z*(motor.start+motor.stop)-Avionics::nose(model);
    const double radius=.0005*type.bore_mm;
    int count=0;
    auto trial=[&](int sign,RoundKind mode,double speed,double air,Vec carrier){
        auto article=blank(model),round=blank(Weapon::gun);
        article.free_axis={0.,0.,-1.};article.vel=carrier;
        const Vec from{-double(sign),0.,station},to{double(sign),0.,station};
        const auto site=sweep_skin(store_skin(model),from,to,radius);
        round.gun=16;round.ammunition=mode;
        round.vel=carrier+Vec{sign*speed,0.,0.};
        const auto before=store_motion(article);
        const auto r=cross_store(round,article,material,site,radius,air);
        const auto after=store_motion(article);
        const auto& wave=r.release;
        near(r.work_j+r.shell_j+r.residual_j+r.carry_j,r.incident_j,1.e-7,"free shell contact balance");
        near(article.damage.work_j,r.work_j+r.burst_j,1.e-6,"duplicate damage in free article");
        near(round.shell_work_j,r.shell_j,1.e-6,"carried shell work");
        near(article.drive.wall_j,r.heat_j,1.e-7,"wall heat");
        near(article.drive.supplied_j,r.heat_j,1.e-7,"heat source counted twice");
        if(wave.reserve_j>0.){
            near(r.carry_j+wave.radial_j(),r.air_j+r.burst_j+r.escaped_j+wave.recoil_j,1.e-6,"free packet work");
            near((r.emitted-r.transferred-r.departed).length(),0.,1.e-6,"packet momentum");
            near((before.basis.world(r.transferred)+r.impulse-(after.velocity-before.velocity)*after.mass).length(),
                0.,1.e-7,"momentum did not reach free store");
            near((r.emitted-wave.medium.drift*type.projectile_kg).length(),0.,1.e-6,"directional bias");
            check(r.stopped && !r.residual_j && r.burst_j>0. && r.travel_s>0.,"intact slug escaped breakup");
            check(r.heat_j<=wave.medium.thermal_j+1.e-6,"hot reserve exceeded");
        }
        ++count;
        return r;
    };
    const auto cold=trial(1,RoundKind::fragment,type.speed_mps,1.225,{});
    const auto warm=trial(1,RoundKind::incendiary,type.speed_mps,1.225,{});
    const auto reverse=trial(-1,RoundKind::incendiary,type.speed_mps,1.225,{});
    const auto empty=trial(1,RoundKind::incendiary,type.speed_mps,0.,{});
    const auto ground=trial(1,RoundKind::incendiary,type.speed_mps,1.225,{33.,11.,-100.});
    const auto slow=trial(1,RoundKind::incendiary,7.,1.225,{});
    const auto solid=trial(1,RoundKind::solid,type.speed_mps,1.225,{});
    check(!solid.shell_j && !solid.release.reserve_j && solid.residual_j>0.,"solid free control");
    check(!slow.release.reserve_j && slow.shell_j>0.,"weak contact released shell");
    check(warm.release.reserve_j>0. && warm.heat_j>0. && !cold.heat_j,"wall exposure");
    check(empty.air_j==0. && warm.air_j>0.,"missing air response");
    near(warm.work_j,cold.work_j,1.e-7,"reserve changed casing stock");
    near(warm.work_j,reverse.work_j,1.e-7,"mirrored work");
    near(warm.origin.x,-reverse.origin.x,1.e-7,"mirrored opening");
    near(warm.burst_j,ground.burst_j,1.e-6,"moving frame changed relative work");
    near(warm.heat_j,ground.heat_j,1.e-6,"moving frame changed heating");
    for(int hz:{30,120,540,720})for(bool reverse_order:{false,true}){
        Mission m;m.aircraft="F-15C";m.scenario=Scenario::free;m.weather=Weather::clear;m.physics_hz=hz;
        World w(root+"/data/fdm",terrain,m);
        auto article=blank(model),round=blank(Weapon::gun);
        article.owner=0;article.reserve=0.;article.free_axis={0.,0.,-1.};article.vel={};
        round.owner=0;round.serial=3;round.gun=16;round.born_fraction=.18;
        round.vel={type.speed_mps,0.,0.};
        round.pos=Vec{-(Avionics::body_radius(model)+radius+.35*type.speed_mps/hz),0.,station}.added_to(article.pos);
        w.serial=3;w.objects={article,round};
        if(reverse_order)std::reverse(w.objects.begin(),w.objects.end());
        w.step();
        const auto event=std::find_if(w.history.begin(),w.history.end(),[](const auto& e){return e.name=="store_strike";});
        check(event!=w.history.end() && event->metal && event->metal->reserve_j>0. &&
              !event->remaining_j && event->burst_work_j>0.,"missing airborne rupture receipt");
        check(std::none_of(w.objects.begin(),w.objects.end(),[](const auto& o){return o.serial==3;}),
              "ruptured bullet remained in world");
        check(std::none_of(w.debris.begin(),w.debris.end(),[&](const auto& d){return d.mass==type.projectile_kg;}),
              "ruptured bullet returned as whole slug");
        ++count;
    }
    std::cout<<count<<" free shell contacts, packet work, moving receivers and single ownership passed\n";
}

void time_of_contact(const std::string& root,Terrain& terrain){
    int cases=0;
    for(int hz:{30,120,540,720})for(int side:{-1,1})for(bool reverse:{false,true})for(bool gap:{false,true}){
        Mission m;m.aircraft="F-15C";m.scenario=Scenario::free;m.weather=Weather::clear;m.physics_hz=hz;
        World w(root+"/data/fdm",terrain,m);
        auto body=blank(Weapon::aim120c5);
        body.owner=0;body.reserve=0.;body.free_axis={0.,0.,-1.};body.vel={};
        auto round=blank(Weapon::gun);
        round.owner=0;round.serial=3;round.gun=5;
        round.born_fraction=.18;
        round.vel={side*440.,0.,0.};
        const auto x=Avionics::body_radius(body.type)+.01;
        const auto& drive=store_units[StoreDamage::motor];
        const auto& module=store_units[StoreDamage::load];
        const double z=Avionics::envelope(body.type).z*(gap?
            (module.stop+drive.start):(drive.start+drive.stop))-Avionics::nose(body.type);
        round.pos=Vec{-side*(x+.35*440./hz),0.,z}.added_to(body.pos);
        w.serial=3;
        w.objects={body,round};
        if(reverse)std::reverse(w.objects.begin(),w.objects.end());
        w.step();
        const auto event=std::find_if(w.history.begin(),w.history.end(),[](const auto& e){return e.name=="store_strike";});
        check(event!=w.history.end(),"crossing was skipped");
        check(event->other_serial==3 && event->article_serial==2 && event->struck==body.type,"object order changed receipt");
        near(event->fraction,.53,.004,"contact time did not follow relative sweep");
        near(event->deposited+event->remaining_j,event->kinetic_j,1.e-6,"world contact energy");
        const auto at=std::find_if(w.objects.begin(),w.objects.end(),[](const auto& o){return o.serial==2;});
        check(at!=w.objects.end() && at->damage.work_j>0. && at->spin.length()>0.,"unmarked airborne article");
        if(gap){
            check(at->damage.loss[StoreDamage::motor]==0. && at->damage.loss[StoreDamage::load]==0.,
                  "a collar between groups activated an inner component");
        }else check(at->damage.loss[StoreDamage::motor]>0.,"aft group still intact");
        near(at->age,1./hz,1.e-9,"substep double-aged receiver");
        const auto slug=std::find_if(w.objects.begin(),w.objects.end(),[](const auto& o){return o.serial==3;});
        check(slug!=w.objects.end() && side*slug->vel.x<440. && side*slug->vel.x>0.,"missing residual round");
        near(slug->age,.82/hz,1.e-9,"substep double-aged slug");
        w.advance(3);
        check(std::count_if(w.history.begin(),w.history.end(),[](const auto& e){return e.name=="store_strike";})==1,
              "paid the same passage twice");
        ++cases;
    }
    std::cout<<cases<<" free-body crossings with mirrored velocities, clocks and storage order passed\n";
}
void screens(const std::string& root,Terrain& terrain){
    // The support aircraft moves through the interval. Its real skin
    // can intercept the projectile before a free object behind it.
    Mission m;m.aircraft="F-15C";m.opponent="MiG-29A";m.scenario=Scenario::duel;
    m.physics_hz=30;m.weather=Weather::clear;
    for(int layer:{0,1,2}){
        World w(root+"/data/fdm",terrain,m);
        auto& aircraft=w.at(1);
        const auto basis=aircraft.frame();
        auto body=blank(Weapon::aim120c5);
        body.owner=1;body.reserve=0.;body.free_axis=-basis.back;body.up=basis.up;
        const auto here=aircraft.structure.part(Keel).center;
        const auto remote=layer?Vec{0.,85.,0.}:Vec{};
        const auto center=basis.world(here+remote).added_to(aircraft.geo());
        body.pos=(basis.right*4.).added_to(center);
        body.vel=aircraft.velocity();
        auto shot=blank(Weapon::gun);
        shot.owner=0;shot.serial=3;shot.gun=5;
        shot.vel=body.vel+basis.right*720.;
        shot.pos=(basis.right*(-12.)).added_to(center);
        if(layer==2)body.born_fraction=.9;
        w.serial=3;w.objects={body,shot};
        w.step();
        int strikes=0,direct=0;
        for(const auto& e:w.history){
            if(e.name=="store_strike")++strikes;
            if(e.name=="direct" && e.weapon==Weapon::gun)++direct;
        }
        if(!layer)check(!strikes && direct==1,"earlier airframe contact did not own the shot");
        if(layer==1)check(strikes==1 && !direct,"clear path was occluded");
        if(layer==2)check(!strikes && !direct,"hit an article before its birth");
    }
    std::cout<<"Airframe occlusion, clear path and late-birth controls passed\n";
}

void isolated_functions(const std::string& root,Terrain& terrain){
    Mission m;m.aircraft="F-15C";m.scenario=Scenario::free;m.physics_hz=120;m.weather=Weather::clear;
    for(int unit=0;unit<StoreDamage::count;++unit){
        World w(root+"/data/fdm",terrain,m);
        auto o=blank(Weapon::aim120c5);
        o.owner=0;
        const auto& g=store_units[unit];
        const double z=Avionics::envelope(o.type).z*(g.start+g.stop)-Avionics::nose(o.type);
        auto projectile=blank(Weapon::gun);
        projectile.owner=0;projectile.serial=3;projectile.gun=3;
        projectile.vel=o.vel+Vec{580.,0.,0.};
        projectile.pos=Vec{-.3,0.,z}.added_to(o.pos);
        w.serial=3;w.objects={projectile,o};
        w.step();
        auto find=[&]()->const Effector&{
            const auto it=std::find_if(w.objects.begin(),w.objects.end(),[](const auto& shot){return shot.serial==2;});
            check(it!=w.objects.end(),"local component work ruptured the entire body");
            return *it;
        };
        const auto& hit=find();
        check(hit.damage.loss[unit]>=1.,"contact did not disconnect the local group "+std::to_string(unit));
        check(hit.offline()==(unit<=StoreDamage::battery),"power did not follow series connection");
        check(hit.inert_load()==(unit==StoreDamage::load),"load isolation");
        check(hit.stopped_motor()==(unit==StoreDamage::motor),"drive isolation");
        const auto left=hit.reserve;
        w.advance(4);
        const auto& coast=find();
        if(unit==StoreDamage::motor)
            check(coast.thrust_n==0. && coast.plume==0. && coast.reserve==left,"failed drive burned inventory");
        else check(coast.reserve<left,"local contact erased an intact drive");
        if(unit<=StoreDamage::battery)
            check(coast.charge==0. && coast.target<0 && !coast.detector.draw_w,"lost supply still driving a receiver");
        else check(coast.charge>0. && coast.detector.draw_w>0.,"intact detector lost power");
    }
    std::cout<<"Five contact-driven interruptions and intact adjacent systems passed\n";
}
void discharge(const std::string& root,Terrain& terrain){
    const auto& spec=airframe("F-20");
    const auto& section=store_units[StoreDamage::load];
    const Vec heading{0.,0.,-1.};
    int count=0;
    for(int code=2;code<int(Weapon::count);++code){
        const auto model=Weapon(code);
        const auto* unit=payload(model);
        if(!unit || unit->kind==PayloadKind::unknown)continue;
        const auto h=Avionics::envelope(model);
        const auto kg=Avionics::weight_of(model);
        const auto nose=Avionics::nose(model);
        const auto item=burst_fit(model);
        auto solve=[&](bool proximity,bool live,double pressure,StoreDamage prior={}){
            auto shell=std::make_unique<Structure>(spec);
            const auto skin=receiver_skin(*shell,{},0.);
            const auto contact=store_contact(skin,-heading*spec.length_m,heading*spec.length_m,
                                             heading*nose,heading*nose,0.,proximity);
            check(contact.surface.part>=0 && contact.proximity==proximity,"charge support");
            FlightState state;
            state.static_pressure_pa=pressure;
            const auto result=receive_store(*shell,state,0.,skin,contact,model,0,heading,heading*130.,kg,live,prior);
            const auto& wave=result.burst;
            if(!live){
                check(!result.casing.broken() && !wave.mass && !result.source_j && !wave.work && !result.case_j,
                      "inert contact released contents");
                return result;
            }
            const auto datum=proximity?contact.surface.local:contact.surface.surface-heading*nose;
            near((result.origin-datum).z,h.z*(section.start+section.stop)-nose,1.e-10,"wrong source datum");
            near(wave.mass,item.inventory_kg,1.e-9,"sample mass budget");
            near(wave.emitted_momentum.length(),0.,1.e-8,"unbalanced ejection");
            near(result.case_j+result.source_j,item.energy_j(),1.e-5,"containment cost");
            check(result.casing.broken() && result.casing.separation_j<=result.case_j,"unfunded shell release");
            near(wave.air_work+wave.work+wave.escaped,result.source_j,.0001,"source or transport budget");
            check(wave.last_s>0. && std::isfinite(wave.last_s),"cloud duration");
            check(wave.air_work>=0. && wave.escaped>=0.,"negative transport");
            if(!pressure)check(wave.air_work==0. && !wave.entrained,"gas in vacuum");
            else check(wave.air_work>0. && wave.entrained>0.,"air had no effect");
            for(size_t k=0;k<wave.incident_j.size();++k){
                near(wave.absorbed_j[k]+wave.air_j[k]+wave.escaped_j[k],wave.incident_j[k],.00001,
                     "angular ledger");
            }
            for(const auto& hit:wave.samples){
                check(hit.arrival_s>=0. && hit.arrival_s<=wave.last_s,"material contact outside propagation");
                check(hit.arrival_s>=wave.transfer.first_s && hit.arrival_s<=wave.transfer.last_s,
                      "missing sample in transfer window");
            }
            const double offset=module_station(model);
            const auto pieces=cut_store(model,kg-wave.mass,result.casing.split_z,-wave.mass*offset/(kg-wave.mass));
            near(pieces[0].mass+pieces[1].mass+wave.mass,kg,1.e-8,"spent assembly returned to casing");
            near(pieces[0].mass*pieces[0].offset.z+pieces[1].mass*pieces[1].offset.z+wave.mass*offset,
                 0.,1.e-8,"release changed the first moment");
            for(auto& piece:pieces)check(piece.mass>0. && piece.hi>piece.lo,"invalid casing ownership");
            return result;
        };
        const auto cold=solve(false,false,101325.);
        const auto direct=solve(false,true,101325.);
        near(direct.kinetic_j,cold.kinetic_j,.0001,"contact work depends on release");
        near(direct.contact.remaining_j,cold.contact.remaining_j,.0001,"crossing charged twice");
        const auto vacuum=solve(true,true,0.);
        const auto normal=solve(true,true,101325.);
        // Keep the original end-of-travel regression for this fixture.
        check(normal.burst.last_s>=vacuum.burst.last_s,"no delay in air");
        // Compare the same ray at the same receiver. A packet which
        // stops in a layer can finish earlier than one that traverses
        // that layer in vacuum. Their final ages are then not comparable.
        check(!normal.burst.samples.empty() && !vacuum.burst.samples.empty(),"missing arrival sample");
        const auto& dry_hit=vacuum.burst.samples.front();
        const auto& air_hit=normal.burst.samples.front();
        check(dry_hit.part==air_hit.part && dry_hit.sector==air_hit.sector,"first contact changed");
        near((air_hit.point-dry_hit.point).length(),0.,1.e-9,"first contact moved with density");
        const auto gap=(air_hit.point-normal.origin).length();
        FlightState sea;sea.static_pressure_pa=101325.;
        const auto medium=burst_medium(model,store_air_density(sea));
        const double speed=std::sqrt(2.*normal.source_j/medium.kg);
        const auto travel=[&](double d){
            return d/speed*(1.+.5*d*medium.density*medium.area_m2/medium.kg);
        };
        check(gap>0. && air_hit.arrival_s>dry_hit.arrival_s,"missing first-arrival delay");
        near(dry_hit.arrival_s,gap/speed,1.e-10,"vacuum arrival");
        near(air_hit.arrival_s,travel(gap),1.e-10,"air arrival");
        // Also check the last sample when every direction covers the
        // same full distance. The open control must do no solid work.
        auto free=std::make_unique<Structure>(spec);
        auto open=[&](double density){
            auto parcel=medium;parcel.density=density;
            return free->burst({},normal.origin,heading,normal.reach,normal.source_j,
                               item.ring,{},item.distribution,parcel);
        };
        const auto empty=open(0.),gas=open(medium.density);
        check(!empty.work && !gas.work && gas.last_s>empty.last_s,"no delay in free air");
        check(gas.transfer.first_s<0. && gas.transfer.last_s<0.,"free path reported a receiver");
        near(empty.last_s,normal.reach/speed,1.e-10,"free vacuum duration");
        near(gas.last_s,travel(normal.reach),1.e-10,"free air duration");
        StoreDamage worn;
        worn.strain[1]=.5;
        const auto used=solve(true,true,101325.,worn);
        check(used.case_j<normal.case_j && used.source_j>normal.source_j,"shell repaired just before opening");
        ++count;
    }
    std::cout<<count<<" active exhibits: vacuum, air, opposed samples, first moments and worn shells passed\n";
    for(auto model:{Weapon::aim9m,Weapon::r27t,Weapon::aim120c5}){
        Mission m;
        m.aircraft="F-20";m.loadout=3;m.physics_hz=120;m.scenario=Scenario::free;
        m.weather=Weather::clear;m.assist=false;
        auto& t=m.test;
        t.kind=payload(model)->kind==PayloadKind::rod?TestConditions::Kind::ring:TestConditions::Kind::pressure;
        t.model=model;t.height=2400.;t.sink=0.;t.distance=25.;t.azimuth=-90.;
        World w(root+"/data/fdm",terrain,m);
        const auto start=w.objects.at(0);
        for(int i=0;i<40 && !w.objects.empty();++i)w.step();
        const auto fired=std::find_if(w.history.begin(),w.history.end(),[](const auto& e){return e.cloud_kg>0.;});
        check(fired!=w.history.end() && fired->article_serial==start.serial,"missing airborne receipt");
        double mass=fired->cloud_kg;
        int pieces=0;
        for(const auto& d:w.debris)if(d.store==model){
            check(d.store_hi>d.store_lo && d.mass>0.,"invalid free casing");
            mass+=d.mass;
            ++pieces;
        }
        check(pieces==2 && w.objects.empty(),"case and original own the same object");
        near(mass,start.mass_kg(),1.e-7,"world mass ledger");
        near(fired->burst_work_j+fired->escaped_j+fired->air_j,fired->source_energy,.0001,"world energy ledger");
        if(burst_fit(model).ring>0.){
            check(fired->arc_seconds!=nullptr,"rod travel lost in flight");
            for(const auto& delay:*fired->arc_seconds)
                check(delay>=0. && delay<=fired->propagation_s,"arc outside simulated time");
        }
        World dead(root+"/data/fdm",terrain,m);
        dead.objects.at(0).damage.loss[StoreDamage::battery]=1.;
        dead.advance(40);
        for(const auto& e:dead.history){
            check(e.name!="proximity" && e.name!="direct","dead article still sensed a target "+e.name);
            if(e.source_energy<=0.)continue;
            // A cold casing can still puncture a fuel bay. Account for
            // the origin of every release, including secondary fires.
            check(e.name=="fuel_flash" && e.weapon==Weapon::none && e.value>0.,
                  "unexplained release after electrical isolation "+e.name);
            near(e.source_energy,e.value*jet_fuel_heat_j_kg,.0001,"fuel pulse accounting");
            std::cout<<"isolated article, independent "<<e.name<<" "<<e.source_energy<<" J\n";
        }
        check(std::any_of(dead.history.begin(),dead.history.end(),[](const auto& e){
            return e.name=="inert_contact" || e.name=="inert_exit" || e.name=="ricochet";
        }),"power loss disabled mechanical contact");
    }
}

void split_in_flight(const std::string& root,Terrain& terrain){
    Mission m;m.aircraft="F-15C";m.scenario=Scenario::free;m.physics_hz=120;m.weather=Weather::clear;
    for(bool meet:{false,true}){
        World w(root+"/data/fdm",terrain,m);
        auto a=blank(Weapon::aim120c5),b=a;
        a.owner=b.owner=0;
        a.reserve=b.reserve=0.;
        b.serial=3;w.serial=3;
        a.pos=Vec{0.,0.,2.1}.added_to(a.pos);
        b.pos=Vec{meet?0.:1.,0.,-2.1}.added_to(b.pos);
        a.vel.z=-120.;b.vel.z=120.;
        w.objects={a,b};
        w.step();
        if(!meet){
            check(w.objects.size()==2 && w.debris.empty(),"nearby pair crossed in empty space");
            continue;
        }
        const auto broken=std::count_if(w.history.begin(),w.history.end(),[](const auto& e){return e.name=="store_break";});
        check(broken==2 && w.objects.empty(),"overload did not leave the free-body solver");
        double mass=0.,moment=0.;
        Vec momentum{};
        for(const auto& d:w.debris){
            check(d.station<0 && d.store==a.type && d.part<0 && d.store_lo<d.store_hi,"airborne shard claimed a pylon");
            check(d.age>0. && d.age<1./120.,"debris lost remainder of contact step");
            mass+=d.mass;
            moment+=d.mass*d.source_center.z;
            momentum+=d.vel*d.mass;
        }
        check(w.debris.size()==4,"free-body fracture count");
        near(mass,a.mass_kg()+b.mass_kg(),1.e-7,"dry inventory multiplied");
        near(moment,0.,1.e-7,"shifted joint at rupture");
        check((momentum/mass+Vec{0.,gravity/120.,0.}).length()<.005,"free-body pair added momentum");
        w.advance(5);
        check(std::count_if(w.history.begin(),w.history.end(),[](const auto& e){return e.name=="store_break";})==2,
              "rupture repeated after handover");
    }
    std::cout<<"Opposing free lofts, empty space, gravity and four actual slices passed\n";
}
}
int main(int argc,char** argv){
    try{
        contours();
        const std::string root=argc>1?argv[1]:".";
        Terrain terrain(root+"/data/terrain/strait.acd");
        Mission m;m.aircraft="F-15C";m.scenario=Scenario::free;m.weather=Weather::clear;
        World w(root+"/data/fdm",terrain,m);
        passages(section_material(w.at(0).spec,Pylon0));
        time_of_contact(root,terrain);
        shell_contacts(section_material(w.at(0).spec,Pylon0),root,terrain);
        discharge(root,terrain);
        split_in_flight(root,terrain);
        screens(root,terrain);
        isolated_functions(root,terrain);
        exhaust(root,terrain);
        surfaces(root,terrain);
    }catch(const std::exception& e){std::cerr<<"store body: "<<e.what()<<"\n";return 1;}
}
