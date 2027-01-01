// SPDX-License-Identifier: GPL-3.0-or-later
// One change at a time. Exercise installed aircraft and the same observations
// and balances used by the flight loop. No prescribed intercept or breakup.
#include <aircombat/store_flight.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <numeric>
#include <stdexcept>
#include <string>

using namespace aircombat;
namespace {
void check(bool ok,const std::string& message){if(!ok)throw std::runtime_error(message);}
void near(double a,double b,double tolerance,const std::string& message){
    if(!(std::abs(a-b)<=tolerance))
        throw std::runtime_error(message+" "+std::to_string(a)+" vs "+std::to_string(b));
}
Effector round_for(Weapon w){return {1,0,1,w,{25.,119.,1800.},{0.,0.,-190.}};}

// Independent archival check for the common exercise scale. The old
// unsteered speed update is replayed in a straight, target-free bench.
// Only original air articles are included. Solve one least-squares fit
// to the changes in speed at cutoff. Do not use any mission or target.
double legacy_bench(){
    double cross=0.,square=0.;
    for(int index:{2,3,4,5,6,7,10,11,12,13,14,15,16,26,29,30,31,35}){
        const bool long_body=index==6 || index==7 || index==16 || index==26 || index==30 || index==35;
        const bool early=index>=10 && index<=12;
        constexpr double h=1./120.;
        double speed=1.,reserve=1.;
        for(int tick=1;tick<840;++tick){
            const double age=tick*h;
            const double motor=saturate(((long_body?6.7:3.28)-age)/.25)*(long_body && age>2.2?.48:1.);
            reserve=saturate(reserve-h*motor/(early?2.89:long_body?5.94:3.22));
            if(!reserve || !motor)break;
            // Exclude the old per-step drag: the new flight loop
            // integrates resistance separately from this vacuum fit.
            speed=std::lerp(speed,long_body?840.:581.,h*1.52*motor);
        }
        const double reference=-std::log1p(-motor_fit(Weapon(index)).fraction);
        cross+=reference*(speed-1.);
        square+=reference*reference;
    }
    return cross/square;
}

void motors(){
    near(legacy_bench(),2065.,.5,"common scale drifted from the historical bench");
    const double fuel_share=2.2/(2.2+(6.7-2.2-.125)*.48);
    const double response=1.-std::pow(1.-1.52/120.,2.2*120.);
    near(1.-motor_fit(Weapon::aim7).tail_share,.5*(fuel_share+response),.005,"independent bench split");
    for(int rate:{30,120,540,720}){
        Geo p{25.,119.,1700.};
        Vec v{3.,.5,-180.};
        for(int step=0;step<rate;++step)p=free_fall(p,v,1./rate);
        near(p.alt,1700.+.5-.5*gravity,1.e-8,"vertical drift within a trial step");
        near(v.y,.5-gravity,1.e-9,"free fall velocity");
    }
    int count=0;
    Air vacuum;
    vacuum.density=0.;
    for(int i=0;i<int(Weapon::count);++i){
        const auto w=Weapon(i);
        if(receiver(w)==Receiver::none)continue;
        const auto fit=motor_fit(w);
        const double loaded=Avionics::weight_of(w);
        const auto effect=burst_fit(w);
        check(fit.duration()>0. && fit.fraction>0. && fit.fraction<1. && fit.drag_m2>0.,"missing flight article "+std::to_string(i));
        check(payload(w) && effect.energy_j()>0. && effect.ring>=0. && effect.ring<=1.,"missing burst class");
        check((payload(w)->kind==PayloadKind::rod)==(effect.ring>0.),"payload and sample family disagree");
        double reference=0.;
        near(fit.consumption(0.),0.,0.,"fuel used before ignition");
        near(fit.consumption(fit.duration()),1.,0.,"fuel not exhausted");
        check(fit.consumption(.001)<.001*fit.peak_rate()*.1,"no pressure build-up");
        check(1.-fit.consumption(fit.duration()-.001)<.001*fit.peak_rate()*.1,"abrupt cutoff");
        if(fit.tail_share>0.){
            const double p=fit.transition(),d=.0001;
            const double forward=(fit.consumption(p+d)-fit.consumption(p))/d;
            const double prior=(fit.consumption(p)-fit.consumption(p-d))/d;
            near(forward,prior,.001,"discontinuous changeover");
        }
        for(int hz:{30,120,540,720}){
            auto body=round_for(w);
            double impulse=0.,fuel=0.;
            bool tail=false,plateau=false;
            const double dt=1./hz;
            for(int j=0;j<int(std::ceil(fit.duration()*hz))+2;++j){
                const double before=body.mass_kg();
                advance_motor(body,vacuum,dt);
                check(body.reserve>=0. && body.reserve<=1. && body.mass_kg()<=before,"inventory reversed");
                check(body.vel.finite() && body.motor>=0. && body.motor<=1.,"non-finite or unbounded power");
                impulse+=body.thrust_n*dt;
                fuel+=before-body.mass_kg();
                if(body.motor>.99)plateau=true;
                if(plateau && body.motor>0. && body.motor<.9 && body.reserve>.05)tail=true;
                near(body.drive.wall_j+body.drive.shed_j,body.drive.supplied_j,1.e-6,"wall heat ledger");
                near(body.plume,body.motor*fit.smoke,1.e-10,"empty plume or ghost emission");
            }
            near(body.reserve,0.,1.e-10,"stranded inventory");
            near(body.motor+body.plume+body.thrust_n,0.,1.e-8,"thrust after depletion");
            near(fuel,fit.fraction*loaded,1.e-8,"mass did not leave the moving body");
            near(body.drive.impulse_ns,impulse,1.e-5,"impulse accumulator");
            near(impulse,2065.*fuel,1.e-5,"impulse accounting");
            check(plateau && tail==(fit.tail_share>0.),"incorrect sustaining phase");
            if(hz==30)reference=body.vel.length();
            else near(body.vel.length(),reference,1.e-7,"vacuum step sensitivity");
        }
        auto failed=round_for(w);
        failed.fault=2;
        advance_motor(failed,vacuum,.4);
        near(failed.mass_kg(),loaded,1.e-9,"failed motor lost mass");
        near(failed.vel.length(),190.,1.e-9,"failed motor changed speed in vacuum");
        check(failed.drive.supplied_j==0. && failed.drive.elapsed==0.,"cold motor gained heat");
        auto burn=round_for(w);
        advance_motor(burn,vacuum,1.);
        const auto warm=burn.drive.temperature(w);
        const auto left=burn.reserve;
        auto blown=burn;
        burn.fault=2;blown.fault=2;
        advance_motor(burn,vacuum,.2);
        advance_motor(blown,Air{},.2);
        check(warm>15. && burn.drive.temperature(w)<warm &&
              blown.drive.temperature(w)<burn.drive.temperature(w),"cooling independent of airflow");
        near(burn.reserve,left,0.,"failed motor lost residual mass");
        check(!burn.plume && !burn.thrust_n,"failed motor still emitting");
        auto trial=round_for(w);
        trial.test_body=true;
        advance_motor(trial,Air{},.5);
        near(trial.mass_kg(),loaded,1.e-9,"powered test body");
        near(trial.vel.length(),190.,1.e-9,"trial diverged from ballistic preview");
        ++count;
    }
    Air windy;
    windy.wind={25.,0.,60.};
    auto calm=round_for(Weapon::aim120c5);
    calm.reserve=0.;
    auto wind=calm;
    advance_motor(calm,Air{},.1);
    advance_motor(wind,windy,.1);
    check(wind.vel.x>0. && wind.vel.z>calm.vel.z && calm.vel.z>-190.,"drag ignored wind or coast");
    near(motor_fit(Weapon::red_top_training).duration(),0.,0.,"inert exhibit gained thrust");
    near(burst_fit(Weapon::r27).energy_j(),burst_fit(Weapon::r27t).energy_j(),0.,"receiver changed a common payload");
    near(burst_fit(Weapon::mica).energy_j(),burst_fit(Weapon::mica_ir).energy_j(),0.,"receiver changed a common payload");
    check(burst_fit(Weapon::aim120c5).energy_j()!=burst_fit(Weapon::aim120b).energy_j(),"different assemblies collapsed");
    std::cout<<count<<" motor inventories at 30/120/540/720 Hz, coast, failure and trial checks passed\n";
}

void detector_benches(){
    int seen=0;
    for(int i=0;i<int(Weapon::count);++i){
        const auto type=Weapon(i);
        const auto& layout=receiver_layout(type);
        check((layout.pattern!=ReceiverLayout::none)==(receiver(type)!=Receiver::none),"receiver catalogue mismatch");
        if(layout.pattern==ReceiverLayout::none)continue;
        check(layout.radio()==radio_store(type),"receiver technology mismatch");
        check((layout.pattern==ReceiverLayout::imaging)==(receiver(type)==Receiver::imaging),"array family mismatch");
        DetectorField field;
        field.add(.69,-.32,.8);
        DetectorState slow,fast,warm;
        for(int n=0;n<90;++n)slow.advance(layout,field,1./30.);
        for(int n=0;n<1620;++n)fast.advance(layout,field,1./540.);
        near(fast.phase,slow.phase,1.e-11,"wheel depended on render rate");
        near(fast.element,slow.element,1.e-11,"cooling depended on render rate");
        near(fast.output,slow.output,1.e-11,"readout depended on render rate");
        near(fast.heat_error(),0.,1.e-9,"heat ledger");
        near(fast.battery_error(),0.,1.e-9,"electrical ledger");
        if(layout.wheel()){
            check(fast.phase>0. && fast.angular_speed>0.,"wheel stuck");
            int visible=0;
            for(int n=0;n<360;++n)visible+=layout.mask(.69,-.32,n*std::numbers::pi/180.)>0.;
            check(visible!=0 && visible<360,"wheel failed to modulate");
            int open=0;
            DetectorState cycle;
            for(int n=0;n<360;++n){
                cycle.step(layout,field);
                open+=cycle.reading.transmitted>0.;
            }
            check(open>0 && open<360,"finite spot never cleared or darkened");
        }else check(fast.angular_speed==0. && fast.reading.transmitted>0.,"static receiver");
        field.cooler=false;
        warm.advance(layout,field,3.);
        if(layout.cooling)check(warm.element>fast.element && warm.energy>fast.energy,"free cooling or inverted heat path");
        field.uncovered=false;
        fast.advance(layout,field,1.);
        check(fast.reading.input==0. && fast.output<.00001,"occlusion supplied energy");
        field.powered=false;
        const auto remaining=fast.energy;
        fast.advance(layout,field,.5);
        near(fast.energy,remaining,1.e-10,"open switch lost charge");
        if(layout.wheel())check(fast.angular_speed>0. && fast.angular_speed<slow.angular_speed,"wheel failed to coast");
        field.powered=true;field.uncovered=true;field.external_power=true;
        fast.advance(layout,field,2.);
        near(fast.energy,remaining,1.e-10,"rail drained the internal cell");
        check(fast.external_j>0.,"rail provided no work");
        near(fast.heat_error(),0.,1.e-8,"rail heat ledger");
        near(fast.battery_error(),0.,1.e-8,"rail electricity ledger");
        ++seen;
    }
    DetectorField pair;
    pair.add(-.46,0.,.75);pair.add(.46,0.,.75);
    DetectorPixels pixels{};
    DetectorState device;
    const auto& imager=receiver_layout(Weapon::mica_ir);
    device.step(imager,pair,&pixels);
    near(device.reading.x,0.,1.e-10,"mirrored images did not balance");
    for(int x=0;x<detector_grid;++x)
        near(pixels[6*detector_grid+x],pixels[7*detector_grid-1-x],1.e-10,"image not symmetric");
    pair.points[0].intensity=0.;
    device.step(imager,pair,&pixels);
    check(device.reading.x>.4 && device.reading.x<.5,"image did not follow bright component");
    near(*std::max_element(pixels.begin(),pixels.end()),device.reading.transmitted,1.e-12,"pixel and instrument disagree");
    ReceivedLight received{};
    pair.points[0]={.46,0.,1.5};
    device.step(imager,pair,&pixels,&received);
    near(std::accumulate(received.begin(),received.end(),0.),
         std::accumulate(pixels.begin(),pixels.end(),0.),1.e-10,"saturated pixel counted twice");
    near(received[0],2.*received[1],1.e-10,"overlapping spot contributions");
    const auto& wheel=receiver_layout(Weapon::aim9b);
    pair.points[0]={.71,0.,.8};
    pair.points[1]={-.71,0.,1.};
    device.phase=0.;
    device.expose(wheel,pair,nullptr,&received);
    check(received[0]>0. && received[1]>0.,"halo did not straddle the edge");
    device.phase=-.30;
    device.expose(wheel,pair,nullptr,&received);
    check(received[0]>.79 && received[1]==0.,"closed aperture supplied a signal");
    device.energy=.0001;
    device.step(imager,pair,&pixels);
    check(!device.energy && !device.reading.response,"depleted cell still powering imager");
    near(device.heat_error(),0.,1.e-9,"partial last step overcooled");
    std::cout<<seen<<" detector layouts, field, array, heat and bus transitions passed\n";
}

void observations(const std::string& root){
    Terrain terrain(root+"/data/terrain/strait.acd");
    Mission m;
    m.aircraft="F-15C";m.opponent="MiG-29A";m.scenario=Scenario::duel;m.weather=Weather::clear;
    World world(root+"/data/fdm",terrain,m);
    auto& carrier=world.at(0);
    auto& target=world.at(1);
    auto& v=carrier.avionics;
    auto body=round_for(Weapon::aim7);
    const auto basis=target.frame();
    body.pos=(basis.back*1000.).added_to(target.geo());
    body.vel=-basis.back*300.;
    v.contacts={{1,target.geo(),target.velocity(),false,false,true,1.,1.,0.,true}};
    v.track=v.selected=1;v.radar=true;v.locked=true;
    const auto read=[&](){return observe_store(world,body,carrier,target);};
    check(read().source==SignalSource::external,"missing external illumination");
    v.contacts.front().shared=true;
    check(read().source==SignalSource::none,"shared cue became illumination");
    v.contacts.front().shared=false;
    v.radar=false;
    check(read().source==SignalSource::none,"unpowered illuminator supplied a return");
    body.type=Weapon::aim120c5;
    check(read().source==SignalSource::echo,"nearby active echo incorrectly needed a carrier");
    body.vel=-body.vel;
    check(read().source==SignalSource::none,"receiver saw through its back");
    body.vel=-body.vel;
    body.charge=0.;
    check(read().source==SignalSource::none,"empty battery supplied a sample");
    body.charge=1.;
    body.pos=(basis.back*38000.).added_to(target.geo());
    check(read().source==SignalSource::none,"unobserved distant body tracked by truth");
    v.radar=true;
    const auto stale=v.contacts.front().position;
    v.contacts.front().position=(basis.right*23.).added_to(stale);
    const auto reports=read();
    check(reports.source==SignalSource::link,"missing fresh report");
    near((reports.offset-Vec::between(body.pos,v.contacts.front().position)).length(),0.,.001,"carrier report secretly refreshed");
    v.contacts.front().age=1.;
    check(read().source==SignalSource::none,"stale report kept updating");
    body.pos=(basis.back*1000.).added_to(target.geo());
    body.type=Weapon::r73;
    auto& left=target.flight.engines[0];
    auto& right=target.flight.engines[1];
    left.afterburner=right.afterburner=false;
    left.egt_c=right.egt_c=20.;
    check(read().source==SignalSource::none,"cold aircraft generated a heat source");
    left.egt_c=700.;
    const auto lhs=read();
    left.egt_c=20.;right.egt_c=700.;
    const auto rhs=read();
    check(lhs.source==SignalSource::heat && rhs.source==SignalSource::heat,"missing single-engine emission");
    const auto delta=Vec::between(body.pos,target.geo());
    const auto l=basis.body(lhs.offset-delta),r=basis.body(rhs.offset-delta);
    check(l.x*r.x<0. && std::abs(l.x-r.x)>.4,"both engines observed at the aircraft origin");
    near(lhs.strength,rhs.strength,.001,"asymmetric brightness in mirror case");
    body.type=Weapon::mica_ir;
    check(read().source==SignalSource::imager,"imaging source misclassified");
    world.decoys.push_back({1,false,target.geo(),target.velocity()});
    check(read().source==SignalSource::imager,"wrong-band decoy");
    world.decoys[0].hot=true;
    check(read().source==SignalSource::decoy,"luminous source invisible");
    world.decoys[0].age=3.;
    check(read().source==SignalSource::imager,"expired source permanently stole the image");
    std::cout<<"Single-engine offsets "<<l.x<<" / "<<r.x<<" m, source and lost-signal controls passed\n";
}

void sight_frames(){
    for(double bank:{-170.,-90.,0.,75.,145.})for(double pitch:{-60.,0.,55.})for(double yaw:{-179.,3.,179.}){
        const Frame body{yaw,pitch,bank};
        const auto ray=-Frame{-27.,18.,0.}.back;
        const auto external=body.world(ray*135.);
        const auto read=sight_angles(body.body(external),-27.,18.);
        near(read.azimuth,-27.,1.e-10,"bank changed bearing in the mounted frame");
        near(read.elevation,18.,1.e-10,"bank changed elevation in the mounted frame");
        near(read.offset,0.,1.e-10,"same ray missed the aperture");
    }
    near(sight_angles(-Frame{-179.,0.,0.}.back,179.,0.).offset,2.,1.e-10,"heading wrap");
    near(sight_angles({},0.,0.).offset,180.,0.,"zero line acquired");
    Avionics v;
    auto& mount=v.mounts[0];
    mount.state=Rack::loaded;mount.store=Weapon::aim9m;
    v.in_view=true;v.selected=0;v.lock_request=true;v.heat_signal=.4;
    v.contacts={{0,{},{},false,false,false,0.,.6,0.,true}};
    check(v.tracking_reason().empty(),"first-hand thermal cue discarded without visual identification");
    v.contacts[0].shared=true;
    check(v.tracking_reason()=="target","shared thermal report became first-hand");
}

void receiver_continuity(const std::string& root){
    Terrain terrain(root+"/data/terrain/strait.acd");
    Mission m;
    m.aircraft="F-15C";m.opponent="MiG-29A";m.scenario=Scenario::duel;m.weather=Weather::clear;m.physics_hz=120;
    World world(root+"/data/fdm",terrain,m);
    auto& carrier=world.at(0);
    auto& subject=world.at(1);
    auto& v=carrier.avionics;
    world.command(0,"arm");world.command(0,"mode",2);world.command(0,"lock");
    world.advance(160);
    check(v.lock_request && v.locked && carrier.scanner_drive(false)>0.,"initial radar track");
    const auto basis=subject.frame();
    auto receiver=round_for(Weapon::aim7);
    receiver.pos=(basis.back*55.).added_to(subject.geo());
    receiver.vel=-basis.back*180.;receiver.up=basis.up;
    auto seen=[&]{return observe_store(world,receiver,carrier,subject).source;};
    check(seen()==SignalSource::external,"near return not visible");
    auto fresh=receiver;
    sample_receiver(world,fresh,carrier,15.,DetectorState::step_s*.5);
    check(!fresh.tracking_sample && fresh.sample.source==SignalSource::none,"fabricated an early sample");
    sample_receiver(world,fresh,carrier,15.,DetectorState::step_s*.5);
    check(fresh.tracking_sample && fresh.sample.source==SignalSource::external,
          "fresh return was suppressed after release");
    world.command(0,"next_type");
    check(!v.locked && v.lock_request && seen()==SignalSource::external,"station switch interrupted the carrier");
    world.step();
    check(seen()==SignalSource::external,"contact expired on the selector clock");
    world.command(0,"lock",0.);
    check(seen()==SignalSource::none,"explicit unlock kept the transmitter alive");
    check(observe_store(world,receiver,carrier,subject).gap==SignalGap::illumination,"missing illumination reason");
    world.step();
    check(seen()==SignalSource::none,"station restored a cancelled lock");
    auto optical=round_for(Weapon::aim9m);
    optical.pos=receiver.pos;optical.vel=receiver.vel;
    for(auto& engine:subject.flight.engines){engine.egt_c=760.;engine.afterburner=true;}
    sample_receiver(world,optical,carrier,15.,DetectorState::step_s);
    check(optical.sample.source==SignalSource::heat,"powered near optical exposure");
    optical.vel=-optical.vel;
    sample_receiver(world,optical,carrier,15.,DetectorState::step_s);
    check(optical.sample.source==SignalSource::none && optical.sample.gap==SignalGap::view && optical.sample.offset.squared()==0. &&
          optical.detector.output>0.,"residual voltage steered a blind receiver");
    std::cout<<"Near exposure, carrier continuity, explicit cancellation and residual charge passed\n";
}

void ballistics(){
    const Vec initial{390.,-6.,9.};
    const auto& gun=gun_type(5);
    Air vacuum;vacuum.density=0.;
    const auto free=gun_travel(gun,initial,vacuum,.75);
    near((free.delta-initial*.75+Vec{0.,.5*gravity*.75*.75,0.}).length(),0.,1.e-9,"vacuum has resistance");
    near(free.drag_j+free.wind_j,0.,0.,"vacuum heat");
    Air tail,cross,head;
    tail.wind={460.,0.,0.};cross.wind={0.,0.,16.};head.wind={-30.,0.,0.};
    const auto strong=gun_travel(gun,initial,head,.12);
    const auto calm=gun_travel(gun,initial,Air{},.12);
    const auto draft=gun_travel(gun,initial,tail,.12);
    tail.wind.x=30.;
    const auto following=gun_travel(gun,initial,tail,.12);
    // Wind work is drag impulse dotted with wind, not a signed speed.
    // A weak following flow moves against the impulse, while a flow
    // overtaking the body adds more work than is dissipated.
    check(strong.exit.x<calm.exit.x && following.exit.x>calm.exit.x && draft.exit.x>initial.x &&
          draft.wind_j>draft.drag_j && following.wind_j<0. && strong.wind_j>0.,"wind and drag sign");
    const auto side=gun_travel(gun,initial,cross,.12);
    check(side.exit.z>initial.z && side.exit.z<cross.wind.z,"cross-flow or drag reversal");
    const auto dense=gun_travel(gun,{140.,0.,0.},Air{},.05);
    Air thin;thin.density=.35;
    check(gun_travel(gun,{140.,0.,0.},thin,.05).exit.x>dense.exit.x,"density ignored");
    int feeds=0;
    for(int k=0;k<gun_type_count();++k){
        const auto& round=gun_type(k);
        const double mass=round.projectile_kg;
        const Vec v0{4.,-15.,-round.speed_mps};
        Vec fastest{},reference{};
        for(int hz:{720,540,120,30}){
            auto v=v0;
            Vec distance{};
            double air_loss=0.,wind=0.;
            for(int i=0;i<hz;++i){
                const auto step=gun_travel(round,v,cross,1./hz);
                check(step.drag_j>=0. && step.exit.finite(),"negative heat or unbounded velocity");
                v=step.exit;
                distance+=step.delta;
                wind+=step.wind_j;air_loss+=step.drag_j;
            }
            near(.5*mass*(v.squared()-v0.squared())+mass*gravity*distance.y+air_loss-wind,
                 0.,1.e-6,"inertial + potential + dissipated - wind");
            if(hz==720){fastest=v;reference=distance;}
            else{
                near((v-fastest).length()/fastest.length(),0.,.0001,"exit speed integration");
                near((distance-reference).length()/reference.length(),0.,.0001,"projectile integration");
            }
        }
        ++feeds;
    }
    std::cout<<feeds<<" round profiles, vacuum, wind, work and step-rate checks passed\n";
}

void independent_feeds(const std::string& root){
    const auto& single=gun_mount("J-7G").feeds;
    check(single[0].type==14 && single[0].rounds==60 && !single[1].type,"export variant used on J-7G");
    near((single[0].muzzle-Vec{.32,-.49,-2.90}).length(),0.,1.e-8,"ventral barrel alignment");
    const auto& pair=gun_mount("J-12").feeds;
    near((pair[0].muzzle-Vec{-.546,-.2045,-2.711}).length(),0.,1.e-8,"port lip");
    near((pair[1].muzzle-Vec{.546,-.2045,-2.711}).length(),0.,1.e-8,"starboard lip");
    check(pair[0].support==RootL && pair[1].support==RootR,"both feeds share one root");
    auto quiet=pair[0],stream=pair[0];
    quiet.cycle(0.);stream.cycle(0.);
    quiet.cool(1.,0.,.6);
    for(int i=0;i<72;++i)stream.cool(1.,170.,1./120.);
    check(stream.heat_j<quiet.heat_j && stream.released_j>quiet.released_j,"air motion had no thermal effect");
    near(stream.input_j,stream.heat_j+stream.released_j,1.e-8,"gun heat ledger");

    Terrain terrain(root+"/data/terrain/strait.acd");
    double reference_heat=0.;
    for(int hz:{30,120,540,720}){
        Mission m;m.aircraft="J-12";m.scenario=Scenario::free;m.weather=Weather::clear;
        m.physics_hz=hz;m.loadout=3;
        World w(root+"/data/fdm",terrain,m);
        auto& pilot=w.at(0);
        auto& av=pilot.avionics;
        av.armed=true;
        InputFrame input{};
        input.cannon=true;
        w.issue(0,input);
        av.feeds[0].input_j=av.feeds[0].heat_j=1.5*GunFeed::scale_j;
        const auto before=pilot.geo();
        const auto frame=pilot.frame();
        const auto port=pilot.structure.material_point(RootR,av.feeds[1].muzzle);
        w.advance(hz/5);
        check(av.feeds[0].rounds==80 && av.feeds[1].rounds<120,"hot barrel blocked another feed");
        const auto first=std::find_if(w.history.begin(),w.history.end(),[](const auto& e){return e.name=="gun";});
        check(first!=w.history.end() && first->feed==1 && first->article_serial>0,"missing live feed");
        const auto delta=frame.body(Vec::between(before,first->point))-port;
        near(delta.length(),0.,.006,"projectile and visible lip diverged");
        const auto& right=av.feeds[1];
        near(right.input_j,right.heat_j+right.released_j,1.e-7,"hot/cold feed balance");
        if(hz==30)reference_heat=right.heat_j;
        else near(right.heat_j/reference_heat,1.,.0001,"cycling heat drift");
        av.feeds[1].connected=false;
        check(av.inhibit(true,false,true)=="heat","disconnected support continued firing");
        av.feeds[0].connected=false;
        check(av.inhibit(true,false,true)=="feed","total support loss not reported");
    }
    std::cout<<"Port, starboard and ventral origins, isolated cooling and single-side failure passed\n";
}

void barrel_cycles(){
    const auto& pair=gun_mount("J-10A").feeds[0];
    const auto& rotor=gun_mount("F-15C").feeds[0];
    check(pair.type==16 && gun_type(pair.type).barrels==2 && pair.support==Nose,"twin mounting");
    check(gun_type(rotor.type).barrels==6 && rotor.support==RootR,"rotary mounting");
    check(gun_mount("MiG-29A").feeds[0].support==RootL,"left extension");
    check(gun_mount("F-CK-1A").feeds[0].support==Nose,"forward service shroud");
    for(const auto& original:{pair,rotor}){
        const auto& spec=gun_type(original.type);
        double previous=-1.;
        for(int hz:{30,120,540,720}){
            const auto dt=1./hz;
            std::array<GunFeed,4> bank{original};
            auto& feed=bank[0];
            int count=0;
            for(int i=0;i<hz;++i){
                feed.cool(1.2,160.,dt);
                for(;;){
                    auto [id,at]=next_feed(bank,dt);
                    if(id<0)break;
                    check(id==0 && feed.barrel==count%spec.barrels,"barrel order");
                    const auto delta=feed.lip()-original.muzzle;
                    if(spec.barrels==2){
                        check(delta.x*(count%2?1.:-1.)>0.,"fixed pair used the same lip");
                        near(delta.length(),original.half_spacing.length(),1.e-10,"lip spacing");
                    }else near(delta.length(),0.,0.,"rotary group moved its firing aperture");
                    const auto old=feed.retained;
                    feed.discharge(dt,at);
                    for(int k=0;k<spec.barrels;++k)
                        check((feed.retained[k]>old[k])==(k==count%spec.barrels),"shared barrel heat");
                    ++count;
                }
                advance_feeds(bank,dt);
            }
            check(count==spec.rpm/60 && count==original.rounds-feed.rounds,"barrel count multiplied feed rate");
            near(std::accumulate(feed.retained.begin(),feed.retained.end(),0.),feed.heat_j,1.e-6,"unassigned heat");
            near(feed.released_j+feed.heat_j,feed.input_j,1.e-6,"cooling balance");
            if(previous>=0.)near(feed.heat_j,previous,1.e-5,"barrel heat depends on rate");
            previous=feed.heat_j;
            feed.retained[feed.barrel]=1.1*GunFeed::scale_j;
            check(next_feed(bank,dt).slot<0,"skipped hot tube in coupled feed");
        }
    }
    std::cout<<"Twin and rotary groups, per-tube heat, common feed and four clocks passed\n";
}

void firing(const std::string& root){
    Terrain terrain(root+"/data/terrain/strait.acd");
    for(int rate:{30,120,540}){
        for(const auto& name:{"F-15C","F-20","J-12","J-7G","MiG-29A","J-10A","F-CK-1A"}){
            Mission m;
            m.aircraft=name;m.scenario=Scenario::free;m.loadout=3;
            m.physics_hz=rate;m.weather=Weather::clear;
            World w(root+"/data/fdm",terrain,m);
            auto& av=w.at(0).avionics;
            av.mode=Mode::seeker;
            InputFrame controls{};
            controls.cannon=true;
            w.issue(0,controls);
            const int capacity=av.gun_rounds;
            w.step();
            check(av.gun_rounds==capacity && w.objects.empty(),"safe gun produced a shot");
            const auto dry_before=w.at(0).flight.mass_kg-w.at(0).flight.fuel_kg;
            const auto carrier_before=w.at(0).structure.part(Keel).mass;
            w.command(0,"arm",1);
            w.advance(rate/5);
            int rounds=0,expended=0;
            const auto& initial=gun_mount(name).feeds;
            for(int slot=0;slot<4;++slot){
                const auto& feed=av.feeds[slot];
                const auto fired=initial[slot].rounds-feed.rounds;
                const int expected=int(std::ceil(.2*gun_type(feed.type).rpm/60.-1.e-8));
                check(fired==expected,std::string(name)+" cycle count at "+std::to_string(rate)+
                      " Hz "+std::to_string(fired)+" vs "+std::to_string(expected));
                expended+=fired;
                rounds+=feed.rounds;
            }
            check(rounds==av.gun_rounds && expended==capacity-rounds,"round counter drift");
            check(int(w.objects.size())==expended,"discarded or duplicated projectile");
            const int events=int(std::count_if(w.history.begin(),w.history.end(),[](const auto& e){return e.name=="gun";}));
            check(events==expended,"release event count differs from physical projectiles");
            double outgoing=0.;
            std::array<int,4> phase{};
            for(const auto& shot:w.objects){
                check(shot.type==Weapon::gun && shot.gun>0,"anonymous live projectile");
                check(shot.feed>=0 && shot.feed<int(phase.size()) &&
                      shot.barrel==phase[shot.feed]++%gun_type(shot.gun).barrels,"wrong release port");
                near(shot.mass_kg(),gun_type(shot.gun).projectile_kg,0.,"incorrect in-flight projectile mass");
                outgoing+=shot.mass_kg();
            }
            near(w.at(0).flight.mass_kg-w.at(0).flight.fuel_kg+outgoing,dry_before,.01,
                 "spent rounds still on carrier");
            near(w.at(0).structure.part(Keel).mass+outgoing,carrier_before,1.e-6,
                 "airframe volume retained expended mass");
            if(m.aircraft=="J-12"){
                check(initial[0].rounds==80 && initial[1].rounds==120,"mixed magazines combined");
                check(w.objects[0].mass_kg()!=w.objects[1].mass_kg(),"mixed calibres collapsed");
            }
            if(m.aircraft=="F-15C"){
                for(size_t j=1;j<w.objects.size();++j)
                    near(w.objects[j-1].age-w.objects[j].age,.01,1.e-7,"coarse step collapsed multiple releases");
            }
        }
    }
    std::cout<<"Independent magazines, events and projectile count at 30/120/540 Hz passed\n";
}

void separation(const std::string& root){
    Terrain terrain(root+"/data/terrain/strait.acd");
    Mission m;m.aircraft="F-15C";m.scenario=Scenario::free;m.weather=Weather::clear;
    World w(root+"/data/fdm",terrain,m),hold(root+"/data/fdm",terrain,m);
    auto& aircraft=w.at(0);
    auto& v=aircraft.avionics;
    v.armed=true;
    DetectorField bus;
    bus.external_power=true;
    DetectorState prepared;
    prepared.advance(receiver_layout(v.mounts[0].store),bus,.77);
    v.mounts[0].detector=prepared;
    for(int k:{0,6}){
        v.mounts[k].state=Rack::opening;
        v.mounts[k].phase=.99999;
    }
    v.mounts[0].dent_store(aircraft.spec,0,v.mounts[0].location,60.,1);
    const double prior_strain=v.mounts[0].damage.strain[1];
    check(prior_strain>0. && !v.mounts[0].broken(),"light wear fixture");
    hold.step();
    w.step();
    check(w.objects.size()==2,"two rails did not separate");
    const auto& a=w.objects.front();
    const auto& b=w.objects.back();
    near(a.damage.strain[1],prior_strain,1.e-14,"premature structural repair on release");
    near(b.damage.strain[1],0.,0.,"damage leaked between rails");
    const auto& meter=a.detector;
    const auto period=DetectorState::step_s;
    const auto elapsed=period*std::round((meter.spent_j-prepared.spent_j)/(1.50*period))
                      +meter.pending_s-prepared.pending_s;
    near(elapsed,1./w.mission.physics_hz,1.e-9,"duplicated receiver time at separation");
    near(meter.external_j,prepared.external_j,1.e-9,"rail feeding a released body");
    near(meter.heat_error(),0.,1.e-9,"separation changed detector heat");
    near(meter.battery_error(),0.,1.e-9,"separation changed charge balance");
    near(hold.at(0).flight.mass_kg-aircraft.flight.mass_kg,2.*157.,.001,"delayed carrier mass transfer");
    check(aircraft.structure.part(Pylon0).payload==0. && aircraft.structure.part(Pylon0+6).payload==0.,
          "rack kept its payload");
    const auto before=Motion::flight(hold.at(0).flight);
    const auto after=Motion::flight(aircraft.flight);
    Vec momentum=after.velocity*after.mass-before.velocity*before.mass;
    for(const auto& body:w.objects){
        // Restore each velocity to the instant of release. All subsequent
        // motor impulse, wind drag and gravity act on the free body.
        const auto slot=body.serial==a.serial?0:6;
        momentum+=(before.point_velocity(v.mounts[slot].location)+before.basis.world({0.,-1.4,-6.}))*157.;
    }
    // The second point departs from a carrier that received the first
    // recoil, so a small difference from the simultaneous limit is expected.
    check(momentum.length()<60.,"missing or reversed rack recoil");
    near(a.up.dot(b.up),std::sqrt(.5),.002,"lost nacelle clocking on release");
    for(const auto& body:w.objects){
        near(body.up.dot(body.vel.normalized()),0.,1.e-8,"release frame is not orthogonal");
        check(body.mass_kg()<157. && body.thrust_n>0.,"first powered step failed");
    }
}

void selection(const std::string& root){
    Terrain terrain(root+"/data/terrain/strait.acd");
    Mission m;
    m.aircraft="F-15C";m.scenario=Scenario::duel;m.weather=Weather::clear;m.physics_hz=120;
    World w(root+"/data/fdm",terrain,m);
    auto& v=w.at(0).avionics;
    w.command(0,"arm");
    w.command(0,"mode",2);
    w.command(0,"lock");
    w.advance(160);
    check(v.rack==0 && v.selected_weapon()==Weapon::aim120c5 && v.seeker==Seeker::tracking,"initial request did not acquire");
    const double prepared=v.mounts[2].preparation;
    w.command(0,"next_type");
    check(infrared(v.selected_weapon()) && v.lock_request,"type change must skip all other radar stations");
    near(v.cooling,prepared,1.e-10,"unselected thermal station did not prepare");
    w.command(0,"next_type");
    check(v.selected_weapon()==Weapon::gun,"gun missing from type cycle");
    w.command(0,"default_weapon");
    check(v.rack==0 && v.cooling==1.,"default selection lost or reset station power");
    w.command(0,"next_weapon");
    check(v.rack==1,"manual station cycle changed");
    w.command(0,"default_weapon");
    w.advance(120);
    check(v.seeker==Seeker::tracking && v.inhibit(true,false,false).empty(),"not ready for simultaneous request");
    auto input=w.at(0).input;
    input.cannon=input.trigger=true;
    const int before=v.gun_rounds;
    w.issue(0,input);w.step();
    check(v.mounts[0].state==Rack::opening && v.gun_rounds<before,"triggers blocked each other");
    check(v.release_wait>0. && v.inhibit(true,false,true).empty(),"rail delay inhibited the cannon");
    input.trigger=false;w.issue(0,input);
    w.advance(21);
    check(v.gun_rounds<before-5 && v.rack==1 && v.cooling==1.,"follow-up not on the balanced ready rail");
    w.command(0,"next_type");
    w.command(0,"default_weapon");
    check(v.rack==1 && !v.mounts[0].attached(),"default resurrected a spent store");
    w.command(0,"lock",0.);
    w.step();
    check(!v.lock_request && !v.locked,"cancelled request returned");
    w.command(0,"mode",1);
    w.command(0,"lock");
    check(v.lock_request && v.mode==Mode::search,"explicit lock did not leave navigation");
    w.command(0,"arm",0.);
    const int left=v.gun_rounds;
    w.advance(4);
    check(v.gun_rounds==left && v.cooling<1.,"master safe did not interrupt power and ammunition");

    Mission optical;
    optical.aircraft="J-12";optical.opponent="F-5A";optical.scenario=Scenario::acm;
    World j(root+"/data/fdm",terrain,optical);
    auto& s=j.at(0).avionics;
    j.command(0,"arm");j.advance(3*j.hz);
    check(s.inhibit(true,false,false)=="request","missing optical request explanation");
    j.command(0,"lock");
    check(s.mode==Mode::seeker && s.lock_request && !s.radar,"radarless lock used a radar");
    j.command(0,"lock",0.);
    j.step();
    check(!s.lock_request,"optical mode silently re-locked");
}

SkinCell slab(int part,double begin,double end){
    SkinCell cell;
    for(int i=0;i<8;++i)cell.point[i]={i&1?.75:-.75,i&2?.55:-.55,i&4?end:begin};
    cell.fit(part);
    return cell;
}

void pressure_features(){
    // Unit work per angular sample in vacuum. The first equal-area ray
    // passes through the nominated point without an artificial opening.
    const auto layer=slab(Keel,0.,.74);
    int runs=0;
    for(int mirror:{-1,1})for(int feature:{1,2,3})for(int order:{0,1,2}){
        auto sheet=layer;
        // Relabel the three local axes, preserving all eight corners.
        for(int i=0;i<8;++i)sheet.point[i]=layer.point[((i<<order)|(i>>(3-order)))&7];
        sheet.fit(Keel);
        const Vec rim{feature>=2?.75*mirror:0.,feature==3?.55:0.,0.};
        const Vec dir=Vec{-.23*mirror,-.31,1.}.normalized();
        const double expected=feature==1?dir.z*dir.z:feature==2?1.-dir.y*dir.y:1.;
        for(double drift:{-1.e-14,0.,1.e-14}){
            auto body=std::make_unique<Structure>(airframe("F-20"));
            const auto origin=rim-dir*2.7+Vec{drift,-drift,0.};
            const auto pulse=body->burst({sheet},origin,dir,6.,384.,0.,dir,Spread::uniform);
            check(!pulse.samples.empty(),"missing incident face");
            const auto& first=pulse.samples.front();
            near((first.point-rim).length(),0.,1.e-9,"contact position changed");
            near(first.work,expected,1.e-10,"seam selected a single triangle");
            near(pulse.work+pulse.escaped+pulse.air_work,384.,1.e-8,"normal work was spent twice");
            ++runs;
        }
    }
    // Repeat the permutation with a real dry cell from each registered
    // fuselage. Use the largest central cell to avoid a degenerate tip.
    int models=0;
    for(const auto id:airframe_ids()){
        const auto& spec=airframe(id);
        auto stock=std::make_unique<Structure>(spec);
        const auto skin=collision_skin(*stock,{},0.);
        const auto size=[](const SkinCell& cell){
            const auto h=cell.bounds.half;
            return cell.bounds.part==Keel?h.x*h.y*h.z:0.;
        };
        const auto select=std::max_element(skin.begin(),skin.end(),[&](const auto& a,const auto& b){
            return size(a)<size(b);
        });
        check(select!=skin.end() && size(*select)>0.,"empty fuselage cell "+std::string(id));
        const auto arm=select->bounds.center-select->point[0];
        const Vec start=select->point[0]-arm;
        double reference=-1.;
        for(int order=0;order<3;++order){
            auto cell=*select;
            for(int i=0;i<8;++i)cell.point[i]=select->point[((i<<order)|(i>>(3-order)))&7];
            auto body=std::make_unique<Structure>(spec);
            const auto pulse=body->burst({cell},start,arm,arm.length()*4.,384.,0.,arm,Spread::uniform);
            check(!pulse.samples.empty(),"missed fuselage coupon "+std::string(id));
            near(pulse.work+pulse.escaped,384.,1.e-8,"fuselage pressure ledger");
            if(reference<0.)reference=pulse.work;
            else near(pulse.work,reference,1.e-8,"facet ordering on "+std::string(id));
        }
        ++models;
    }
    std::cout<<models<<" fuselage coupons, three cyclic axis orders each passed\n";
    std::cout<<runs<<" planes, creases and vertices: projection, mirror, ordering and energy passed\n";
}

void columns(){
    const Vec from{0.,0.,-1.},to{0.,0.,1.};
    // Overlap and duplicate a cell on purpose, leave an air gap, then
    // change the supporting section without changing the path.
    const std::vector<SkinCell> skin{slab(Nose,.24,.42),slab(Keel,-.33,-.17),slab(Keel,-.24,-.13),
                                     slab(Keel,-.24,-.13),slab(Keel,-.04,.04)};
    const auto spans=skin_spans(skin,from,to);
    check(spans.size()==3 && spans.front().part==Keel && spans.back().part==Nose,"loft seam or gap counted twice");
    near(spans[0].end_m-spans[0].start_m,.2,1.e-8,"wrong overlapping chord");
    near(spans[1].end_m-spans[1].start_m,.08,1.e-8,"gap charged as material");
    const auto back=skin_spans(skin,to,from);
    check(back.size()==3 && back.front().part==Nose,"reverse sweep changed layer order");
    for(int i=0;i<3;++i)near(spans[i].end_m+back[2-i].start_m,2.,1.e-8,"reverse chord");
    const auto clipped=skin_spans(skin,{0.,0.,-.21},{0.,0.,-.16});
    check(clipped.size()==1,"inside clip");
    near(clipped[0].end_m-clipped[0].start_m,.05,1.e-8,"outside segment did work");
    check(skin_spans(skin,from,from).empty(),"motionless chord");
    const Vec offset{.8,0.,0.};
    check(skin_spans(skin,from+offset,to+offset).empty(),"air chord");
    auto trial=[&](const std::vector<SkinCell>& layers,double work,double x=0.,double bore=.01){
        auto body=std::make_unique<Structure>(airframe("F-15C"));
        return cross_sections(*body,layers,from+Vec{x,0.,0.},to-Vec{x,0.,0.},bore,work,.102);
    };
    const std::vector<SkinCell> single{slab(Keel,-.1,.1)};
    auto straight=trial(single,1.e5),oblique=trial(single,1.e5,.46),mirror=trial(single,1.e5,-.46);
    auto depth=[](const Passage& run){
        double distance=0.;
        for(const auto& sample:run.samples)distance+=sample.travel_m;
        return distance;
    };
    check(!straight.samples.empty() && oblique.samples.size()>=2 && mirror.samples.size()==oblique.samples.size(),
          "oblique path must cross both half cells");
    near(depth(straight),.2,1.e-8,"straight chord");
    near(depth(oblique),.2*std::hypot(1.,.46),1.e-8,"slanted chord");
    near(depth(mirror),depth(oblique),1.e-8,"mirror chord");
    check(oblique.remaining_j<straight.remaining_j,"slant column had same length");
    near(mirror.remaining_j,oblique.remaining_j,1.e-7,"mirror work");
    near(mirror.samples[0].impulse.x,-oblique.samples[0].impulse.x,1.e-7,"mirror impulse");
    check(trial(single,1.e5,0.,.015).remaining_j<straight.remaining_j,"contact area ignored");
    const auto sheet=trial({slab(Keel,.065,.19)},1.e5);
    check(sheet.samples.size()==2 && sheet.samples.front().opening>0. &&
          sheet.samples.back().opening>0.,"thin material lost an exit");
    near(sheet.samples[0].point.z,.065,1.e-8,"thin entry on wrong face");
    near(sheet.samples[1].point.z,.19,1.e-8,"thin exit on wrong face");
    near(depth(sheet),.125,1.e-8,"thin chord paid twice");
    near(sheet.samples[0].work+sheet.samples[1].work+sheet.remaining_j,1.e5,1.e-8,"thin work ledger");
    const auto diff=trial({slab(Nose,-.1,.1)},1.e5);
    check(std::abs(diff.remaining_j-straight.remaining_j)>1.e-4,"support and materials ignored");
    const auto stop=trial(skin,.5);
    check(stop.samples.size()==1 && stop.remaining_j==0. && stop.last_m<spans.front().end_m,"spent body crossed empty space");
    const auto passage=trial(skin,1.e5);
    check(passage.samples.size()>=3 && passage.remaining_j>0. && passage.samples.back().part==Nose,
          "excess energy not carried to rear section");
    const auto through=trial({slab(Keel,-.9,.9)},1.e5);
    check(through.samples.size()>2,"a thick carrier charged all work to its first face");
    near(depth(through),1.8,1.e-8,"internal planes duplicated stock");
    check(through.samples.front().opening>0. && through.samples.back().opening>0.,"missing entry or exit face");
    for(size_t k=1;k+1<through.samples.size();++k){
        check(through.samples[k].work>0. && through.samples[k].opening==0.,"interior web shed a fictitious skin");
        check(through.samples[k-1].point.z<through.samples[k].point.z,"work applied out of order");
    }
    double work=0.,length=0.;
    Vec impulse{};
    for(const auto& sample:passage.samples){
        work+=sample.work;length+=sample.travel_m;impulse+=sample.impulse;
    }
    near(length,.46,1.e-8,"air gap consumed work");
    near(work+passage.remaining_j,1.e5,1.e-7,"contact work not conserved");
    near(impulse.z,std::sqrt(2.*.102)*(std::sqrt(1.e5)-std::sqrt(passage.remaining_j)),1.e-7,"momentum not conserved");
    std::cout<<"Section path "<<length<<" m, "<<work<<" J received, "<<passage.remaining_j<<" J left\n";
}

void fragmented_rounds(){
    const auto& type=gun_type(16);
    const auto& target=airframe("F-15C");
    const auto metal=section_material(target,Pylon0);
    const auto stock=RoundLoad{}.stock(type,metal);
    const double mass=type.projectile_kg;
    const double reduced=mass*.985; // exercise a measurable moving support
    const Vec axis{0.,0.,1.};
    const std::vector<SkinCell> sheet{slab(Keel,-.06,-.05)};
    const std::vector<SkinCell> solid{slab(Keel,-.7,.7),slab(Nose,.81,.85)};
    int runs=0;
    auto strike=[&](const std::vector<SkinCell>& cells,RoundKind kind,double speed,
                    double prior=0.,double pressure=101325.,double angle=0.,double offset=0.){
        ++runs;
        auto body=std::make_unique<Structure>(target);
        FlightState state;
        state.static_pressure_pa=pressure;
        const Vec from{offset-angle,0.,-1.},to{offset+angle,0.,1.};
        const auto along=(to-from).normalized();
        const auto contact=store_contact(cells,from,to,{},{},0.,false);
        auto hit=receive_store(*body,state,0.,cells,contact,Weapon::gun,16,along,along*speed,
                               reduced,false,{},{kind,prior});
        const auto& path=hit.contact;
        const auto& spread=hit.burst;
        const auto& wave=hit.round;
        double work=0.,heat=0.;
        Vec impulse{};
        for(const auto& sample:path.samples){work+=sample.work;impulse+=sample.impulse;}
        for(const auto& sample:spread.samples){
            check(sample.heat_j>=0. && sample.work>0.,"heat without work");
            heat+=sample.heat_j;
        }
        near(hit.kinetic_j,work+path.shell_j+path.remaining_j+path.carried_j,1.e-7,"projectile balance");
        near(spread.heat_j,heat,1.e-8,"unassigned heat");
        check(heat<=wave.medium.thermal_j+1.e-8 && path.shell_j<=stock.available_j-prior+1.e-8,"overspent shell");
        if(!path.fractured){
            check(!hit.source_j && !spread.mass && !heat && !path.carried_j && !wave.reserve_j,
                  "unopened round supplied fragments");
            return hit;
        }
        near(path.remaining_j,0.,0.,"fragmented round still flying");
        near(path.shell_j+prior,stock.available_j,1.e-7,"premature breakup");
        near((hit.origin-contact.surface.surface-along*path.last_m).length(),0.,1.e-8,"release at wrong face");
        near(spread.mass,mass,1.e-9,"fragment mass");
        near((along*(reduced*speed)-impulse-spread.emitted_momentum).length(),0.,1.e-8,"forward momentum");
        near(wave.reserve_j+path.carried_j,spread.work+spread.air_work+spread.escaped+
             wave.recoil_j+wave.medium.thermal_j,1.e-6,"fragment ledger");
        near(hit.source_j+wave.medium.thermal_j,wave.reserve_j,1.e-6,"extra incendiary energy");
        for(size_t i=0;i<spread.incident_j.size();++i)
            near(spread.incident_j[i],spread.absorbed_j[i]+spread.escaped_j[i]+spread.air_j[i],
                 1.e-6,"angular receipt");
        return hit;
    };
    const auto miss=strike(solid,RoundKind::standard,type.speed_mps,0.,101325.,0.,1.1);
    check(!miss.contact.fractured && miss.contact.samples.empty(),"miss triggered contact");
    const auto light=strike(sheet,RoundKind::standard,type.speed_mps);
    check(light.contact.shell_j>0. && !light.contact.fractured && light.contact.remaining_j>0.,"thin control");
    const auto slow=strike(solid,RoundKind::incendiary,12.);
    check(!slow.contact.fractured && slow.contact.remaining_j==0. && slow.contact.shell_j>0.,"low-work stop");
    const auto plain=strike(solid,RoundKind::solid,type.speed_mps);
    const auto cold=strike(solid,RoundKind::fragment,type.speed_mps);
    const auto hot=strike(solid,RoundKind::standard,type.speed_mps);
    const auto vacuum=strike(solid,RoundKind::incendiary,type.speed_mps,0.,0.);
    const auto worn=strike(solid,RoundKind::incendiary,type.speed_mps,light.contact.shell_j);
    check(plain.contact.remaining_j>0. && !plain.contact.shell_j,"solid control");
    check(hot.contact.fractured && cold.contact.fractured && !cold.burst.heat_j && hot.burst.heat_j>0.,
          "different thermal behaviour missing");
    near(hot.contact.last_m,cold.contact.last_m,1.e-9,"thermal preset changed mechanical contact");
    check(worn.contact.last_m<hot.contact.last_m,"earlier shell deformation forgotten");
    check(!vacuum.burst.air_work && hot.burst.air_work>0.,"air budget");
    const auto left=strike(solid,RoundKind::fragment,type.speed_mps,0.,101325.,-.3);
    const auto right=strike(solid,RoundKind::fragment,type.speed_mps,0.,101325.,.3);
    near(left.contact.last_m,right.contact.last_m,1.e-8,"mirrored stock traversal");
    near(left.origin.x,-right.origin.x,1.e-8,"mirrored release point");
    std::cout<<"Round contacts "<<runs<<" thin shell "<<light.contact.shell_j
             <<" J, cold/hot "<<cold.burst.work<<"/"<<hot.burst.work
             <<" J, rim "<<hot.burst.heat_j<<" J, thermal export "
             <<hot.round.medium.thermal_j-hot.burst.heat_j<<" J\n";
}

void carried_sections(const std::string& root){
    Terrain terrain(root+"/data/terrain/strait.acd");
    int tested=0;
    for(int rate:{30,120,540,720})for(int side:{0,1})for(bool lug_load:{false,true}){
        Mission m;
        m.aircraft="F-15C";m.scenario=Scenario::free;m.weather=Weather::clear;m.physics_hz=rate;
        World w(root+"/data/fdm",terrain,m);
        auto& a=w.at(0);
        auto& station=a.avionics.mounts[side];
        const auto model=station.store;
        const auto kg=station.weight_kg;
        check(model==Weapon::aim120c5 && kg>0.,"missing test store");
        const auto h=Avionics::envelope(model);
        auto skin=collision_skin(a.structure,a.flight,0.);
        std::array<int,3> present{};
        for(const auto& c:skin)if(c.bounds.part==Pylon0+side && c.store_band>=0)++present[c.store_band];
        check(present==std::array<int,3>{1,1,1},"three mounted sections not in posed skin");
        const Vec outside=station.location+Vec{2.*h.x,0.,0.};
        station.dent_store(a.spec,side,outside,5.e5,-2);
        check(!station.broken() && station.damage.strain[1]==0.,"off-store strike spent stock");
        const auto z=h.z*(side?.32:-.32);
        const Vec point=station.location+Vec{0.,-.3*h.y,z};
        station.dent_store(a.spec,side,point,2.e5,-1);
        check(station.damage.strain[1]==0.,"rail-only contact charged payload");
        a.absorb(Pylon0+side,point,{0.,1.,0.},5.);
        check(station.damage.strain[1]>0. && station.damage.strain[1]<1. &&
              !station.damage.strain[0] && !station.damage.strain[2],"light load spread to remote band");
        check(station.selectable(),"light load detached store");
        const auto before=a.flight.mass_kg-a.flight.fuel_kg;
        const auto slot_before=a.structure.part(Pylon0+side).mass;
        a.avionics.select_station(side);
        a.absorb(Pylon0+side,point,{0.,1.,0.},2.e5);
        check(station.broken() && !station.selectable() && station.attached(),"failed shell still selectable");
        if(lug_load){
            Structure::Bearing carried{};
            const auto load=a.structure.station_strength(side);
            for(int k=0;k<60 && !a.structure.part(Pylon0+side).detached;++k){
                carried={};
                a.structure.contact_limit(Pylon0+side,point,{0.,-2.*load,0.},carried,1./400.,1./60.);
            }
            check(carried.force.length()<=load+.01,"bearing exceeded capacity");
        }
        w.step();
        check(station.state==(lug_load?Rack::damaged:Rack::empty) && !station.attached() &&
              station.weight_kg==0. && a.avionics.rack!=side,"broken body left selectable mass");
        check(a.avionics.mounts[1-side].attached() && !a.avionics.mounts[1-side].broken(),"other side affected");
        if(!lug_load)near(slot_before-a.structure.part(Pylon0+side).mass,kg,1.e-6,"rail dry mass changed");
        near(before-a.flight.mass_kg+a.flight.fuel_kg,lug_load?slot_before:kg,.2,"aircraft inventory after split");
        const auto rail=std::find_if(w.debris.begin(),w.debris.end(),[&](const Debris& d){return d.part==Pylon0+side;});
        check((rail!=w.debris.end())==lug_load,"rack appeared without bearing failure");
        if(lug_load){
            check(rail->store==Weapon::none && rail->station<0,"broken store still on loose rack");
            near(rail->mass,slot_before-kg,1.e-6,"loose rack kept the missing payload");
        }
        double total=0.,first=0.,length=0.,kinetic=0.;
        int count=0;
        Vec momentum{};
        for(const auto& d:w.debris)if(d.store==model && d.station==side){
            check(d.store_hi>d.store_lo && d.mass>0.,"zero material shard");
            total+=d.mass;first+=d.source_center.z*d.mass;length+=d.store_hi-d.store_lo;
            momentum+=d.vel*d.mass;
            kinetic+=.5*d.mass*d.vel.squared();
            ++count;
        }
        check(count==2,"rupture did not make two owned sections");
        near(total,kg,1.e-6,"store duplicated or lost");
        near(first,0.,1.e-6,"split moved centroid");
        near(length,2.*h.z,1.e-6,"trim intervals overlap or leave gap");
        near(kinetic-.5*momentum.squared()/total,station.damage.separation_j,.01,"unfunded relative velocity");
        w.step();
        check(std::count_if(w.history.begin(),w.history.end(),[](const FlightEvent& e){
            return e.name=="store_break";
        })==1,"duplicate store separation");
        ++tested;
    }
    std::cout<<tested<<" mounted fractures, paired impulse and ownership passed\n";
}

void asymmetric_store(const std::string& root){
    Terrain terrain(root+"/data/terrain/strait.acd");
    Mission m;
    m.aircraft="MiG-29A";m.weather=Weather::clear;m.scenario=Scenario::free;
    auto& fit=m.fit.emplace();
    fit.fill(Weapon::none);
    fit[0]=fit[1]=Weapon::r27t;
    World w(root+"/data/fdm",terrain,m);
    auto& a=w.at(0);
    auto& mount=a.avionics.mounts[0];
    const auto type=mount.store;
    const auto arm=mount.location;
    const auto half=Avionics::envelope(type);
    const double nose=Avionics::nose(type),aft=2.*half.z-nose;
    check(type==Weapon::r27t && aft>nose+.2,"receiver change lost asymmetry");
    const auto skin=collision_skin(a.structure,a.flight,0.);
    double low=1.e5,high=-1.e5;
    for(const auto& cell:skin)if(cell.bounds.part==Pylon0 && cell.store_band>=0)
        for(const auto vertex:cell.point){
            low=std::min(low,vertex.z-arm.z);
            high=std::max(high,vertex.z-arm.z);
        }
    near(low,-nose,1.e-5,"nose offset");
    near(high,aft,1.e-5,"tail offset");
    const auto kg=mount.weight_kg;
    const auto strike=arm+Vec{0.,0.,(nose+aft)*.5};
    mount.dent_store(a.spec,0,strike,5.e5,-2);
    check(mount.broken(),"omitted aft section did not receive the contact");
    w.step();
    double moment=0.,mass=0.;
    int count=0;
    for(const auto& d:w.debris)if(d.store==type && d.station==0){
        if(d.source_center.z<0.)near(d.store_lo,-nose,1.e-6,"missing forward section");
        else near(d.store_hi,aft,1.e-6,"missing tail section");
        moment+=d.source_center.z*d.mass;
        mass+=d.mass;++count;
    }
    check(count==2,"lost or duplicated detached shell");
    near(mass,kg,1.e-6,"asymmetric mass");
    near(moment,0.,1.e-6,"asymmetric centre");
}

void dry_control(const std::string& root){
    Terrain terrain(root+"/data/terrain/strait.acd");
    Mission m;
    m.aircraft="F-20";m.assist=false;m.assist_level=0;m.loadout=3;
    m.weather=Weather::clear;m.physics_hz=live_physics_hz;
    m.test={TestConditions::Kind::ring,1250.,179.,0.,0.,1.,1.6,.85,245.,2};
    m.test.distance=117.;m.test.azimuth=-38.;m.test.elevation=14.;m.test.contact_only=true;
    m.fuel=0.;
    World w(root+"/data/fdm",terrain,m);
    const auto& frame=w.at(0);
    check(frame.flight.fuel_kg<1.e-5,"dry control not empty");
    w.advance(w.hz);
    bool contact=false;
    for(const auto& event:w.history){
        if(event.name=="direct")contact=event.deposited>0. && event.burst_work_j>0.;
        check(event.name!="fuel_flash" && event.name!="fire","burned fuel absent from the dry article");
    }
    check(contact,"empty-tank control never met the receiver");
    for(const auto& part:frame.structure.parts())check(part.fire==0.,"heat alone forced a sustained fire");
}

void entry_coordinates(const std::string& root){
    Terrain terrain(root+"/data/terrain/strait.acd");
    for(int hz:{30,120,540}){
        Mission m;
        m.aircraft="F-20";m.loadout=3;m.physics_hz=hz;m.scenario=Scenario::free;
        m.weather=Weather::clear;m.assist=false;m.assist_level=0;
        auto& t=m.test;
        t={TestConditions::Kind::cannon,1250.,179.,0.,0.,1.,.3,.28,715.,0};
        t.azimuth=-66.;t.elevation=9.;t.distance=157.5;t.gun_air=true;
        World w(root+"/data/fdm",terrain,m);
        auto& aircraft=w.at(0);
        bool seen=false;
        for(int j=0;j<hz&&!seen;++j){
            w.step();
            for(const auto& event:w.history){
                if(!event.metal || event.name!="direct")continue;
                const auto& r=*event.metal;
                const auto elapsed=(w.tick-event.tick-event.fraction)*w.step_dt;
                const auto lo=aircraft.frame().body(Vec::between(aircraft.geo(),event.point)+r.carrier*elapsed);
                const auto hi=lo+aircraft.frame().body(r.back);
                double entry=100.,exit=100.;
                for(int part=0;part<Pylon0;++part){
                    for(const auto& cut:aircraft.structure.openings(part)){
                        const auto point=aircraft.structure.material_point(part,cut.center);
                        entry=std::min(entry,(point-lo).length());
                        exit=std::min(exit,(point-hi).length());
                    }
                }
                std::cout<<"Surface test "<<hz<<" Hz: entry "<<entry<<" exit "<<exit<<" m\n";
                check(entry<.003 && exit<.003,"contact face and the paid opening separated");
                seen=true;
                break;
            }
        }
        check(seen,"missing surface test record");
    }
}

void bursts(const std::string& root){
    Terrain terrain(root+"/data/terrain/strait.acd");
    Mission m;
    m.aircraft="F-15C";m.scenario=Scenario::free;m.weather=Weather::clear;
    constexpr double budget=200000.;
    double first=-1.;
    for(auto model:{Weapon::aim120b,Weapon::aim9m,Weapon::mica,Weapon::r60,Weapon::r27}){
        World w(root+"/data/fdm",terrain,m);
        auto& s=w.at(0).structure;
        const auto effect=burst_fit(model);
        auto run=[&](double height){
            return s.burst({0.,height,0.},{1.,0.,0.},3.,budget,effect.ring,{},effect.distribution);
        };
        const auto clear=run(30.);
        check(clear.samples.empty() && clear.work==0. && !clear.contacts,"open space did work");
        const auto local=run(1.);
        check(local.work>0. && local.work<=budget && !local.samples.empty(),"burst outside finite work budget");
        double work=0.;
        for(const auto& sample:local.samples)work+=sample.work;
        near(work,local.work,1.e-6,"sample work added more than once");
        double allocated=0.,captured=0.;
        for(size_t j=0;j<local.incident_j.size();++j){
            check(local.absorbed_j[j]>=0. && local.absorbed_j[j]<=local.incident_j[j]+1.e-8,
                  "direction credited more work than issued");
            allocated+=local.incident_j[j];
            captured+=local.absorbed_j[j];
        }
        near(allocated,budget,1.e-6,"angular work changed input");
        near(captured,work,1.e-6,"display does not match receiver");
        if(first<0.)first=work;
        else check(std::abs(work-first)>1.e-3,"different distribution had no physical effect");
        if(!effect.ring)check(!local.contacts && local.first_axis.squared()==0.,"fragments drew rod sectors");
    }
}
}

int main(int argc,char** argv)try{
    motors();
    detector_benches();
    observations(argc>1?argv[1]:".");
    sight_frames();
    receiver_continuity(argc>1?argv[1]:".");
    ballistics();
    independent_feeds(argc>1?argv[1]:".");
    barrel_cycles();
    firing(argc>1?argv[1]:".");
    separation(argc>1?argv[1]:".");
    selection(argc>1?argv[1]:".");
    columns();
    pressure_features();
    fragmented_rounds();
    carried_sections(argc>1?argv[1]:".");
    asymmetric_store(argc>1?argv[1]:".");
    dry_control(argc>1?argv[1]:".");
    entry_coordinates(argc>1?argv[1]:".");
    bursts(argc>1?argv[1]:".");
    return 0;
}catch(const std::exception& error){
    std::cerr<<error.what()<<'\n';
    return 1;
}
