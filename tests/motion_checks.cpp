// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/motion.hpp>
#include <aircombat/bearing.hpp>
#include "../src/frame_jobs.hpp"
#include <cmath>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool condition,const char* label){
    if(!condition)throw std::runtime_error(label);
}
double energy(const Motion& a) {
    const Vec t=a.omega;
    return .5*(a.mass*a.velocity.squared()+a.inertia.dot({t.x*t.x,t.y*t.y,t.z*t.z}));
}
Vec momentum(const Motion& a){
    return a.basis.world({a.inertia.x*a.omega.x,a.inertia.y*a.omega.y,a.inertia.z*a.omega.z});
}
void retained_surfaces() {
    // Same geometric section and polar as the normal flight model. None of
    // these cases is tied to a scenario number or a scripted release time.
    for(const auto* name:{"F-20","MiG-29A","Tu-154","B737-800"}){
        const auto& spec=airframe(name);
        Structure aircraft(spec);
        const auto run=[&](Vec velocity,Vec spin,Vec wind,double density){
            Motion body;
            body.mass=spec.dry_mass;
            body.inertia={spec.inertia[1],spec.inertia[2],spec.inertia[0]};
            body.velocity=velocity;body.omega=spin;
            const auto initial=body;
            Structure::AirLoads flow;
            constexpr int divisions=3;
            for(int i=0;i<divisions;++i)
                surviving_airfoils(body,aircraft,flow,wind,density,fixed_dt/divisions);
            Vec force{},torque{};
            for(int id=0;id<part_count;++id){
                force+=flow.force[id];
                torque+=flow.moment[id]+(aircraft.part(id).center-body.mass_center).cross(flow.force[id]);
            }
            const auto impulse=body.basis.body(body.velocity-initial.velocity)*body.mass;
            const auto spin_change=body.omega-initial.omega;
            const Vec angular{spin_change.x*body.inertia.x,spin_change.y*body.inertia.y,spin_change.z*body.inertia.z};
            check((impulse-force*fixed_dt).length()<1.e-6,"surface impulse does not balance");
            check((angular-torque*fixed_dt).length()<1.e-6,"surface torque does not balance");
            check(energy(body)<=energy(initial)+wind.dot(body.velocity-initial.velocity)*body.mass+1.e-5,
                  "passive surface added energy relative to the air");
            return std::pair{force,torque};
        };
        const auto steady=run({0.,-6.,-160.},{},{},1.);
        check(steady.first.y>0. && std::abs(steady.second.z)<steady.first.y*1.e-7,"left/right lift mismatch");
        const auto thin=run({0.,-6.,-160.},{},{},.5);
        check(thin.first.y>steady.first.y*.47 && thin.first.y<steady.first.y*.53,"pressure does not track density");
        const auto reduced=run({0.,-3.,-80.},{},{},1.);
        check(reduced.first.y>steady.first.y*.23 && reduced.first.y<steady.first.y*.27,"dynamic pressure scaling");
        const auto coasting=run({8.,0.,1.},{},{8.,0.,1.},1.);
        check(coasting.first.squared()==0.,"force without relative flow");
        check(run({0.,0.,60.},{},{},1.).first.squared()==0.,"reversed section retained attached lift");
        check(run({0.,-6.,-160.},{},{},0.).first.squared()==0.,"surface force in vacuum");
        const auto left=run({0.,-3.,-150.},{0.,0.,.2},{},.9);
        const auto right=run({0.,-3.,-150.},{0.,0.,-.2},{},.9);
        check(left.second.z<0. && right.second.z>0.,"roll rate not damped by local incidence");
        check(std::abs(left.second.z+right.second.z)<.001*std::abs(left.second.z),"order-dependent roll response");
    }
}

void changed_datum(){
    // Hold the wind, shape, incidence and reference moment fixed while
    // moving the centre of mass. The change in torque is -delta CG x F.
    const auto& spec=airframe("B737-800");
    Structure frame(spec);
    FlightState reference{};
    reference.tas_mps=220.;
    reference.alpha_deg=3.;
    reference.qbar_pa=10000.;
    reference.mass_kg=55200.;
    reference.aero_normal_n=reference.qbar_pa*spec.area_m2*spec.plan.lift(3.);
    reference.aero_force={0.,reference.aero_normal_n,0.};
    auto run=[&](double aft){
        Motion body;
        body.mass=reference.mass_kg;
        body.inertia={spec.inertia[1],spec.inertia[2],spec.inertia[0]};
        body.mass_center.z=aft;
        body.velocity={0.,-220.*std::sin(3.*radians),-220.*std::cos(3.*radians)};
        const auto initial=energy(body);
        Structure::AirLoads loads;
        surviving_airfoils(body,frame,loads,{},2.*reference.qbar_pa/(220.*220.),fixed_dt,&reference);
        Vec force{},moment{};
        for(int i=0;i<part_count;++i){
            force+=loads.force[i];
            moment+=loads.moment[i]+(frame.part(i).center-body.mass_center).cross(loads.force[i]);
        }
        check(energy(body)<=initial,"remaining airfoils added energy");
        check(std::abs(moment.x-body.omega.x*body.inertia.x/fixed_dt)<1.e-4,"handover pitch impulse");
        return std::pair{force.y,moment.x};
    };
    const auto fwd=run(-1.),aft=run(1.);
    check(fwd.first>0. && std::abs(fwd.first-aft.first)<1.e-5,"CG changed steady incidence");
    check(fwd.second<0. && aft.second>0.,"pitch did not follow changed arm");
    check(std::abs(aft.second-fwd.second-2.*aft.first)<1.e-4,"incorrect moment reference");
}

void tail_balance(){
    const auto& spec=airframe("J-8I");
    auto trial=[&](int side){
        Structure s(spec);
        SystemsState sys{};
        sys.hydraulic={1.,1.};
        FlightState f{};
        f.mass_kg=spec.dry_mass;f.altitude_m=f.agl_m=2500.;
        const auto id=StabL+side;
        s.initialize_trim(-.2);
        const auto& part=s.part(id);
        const auto sign=side?1.:-1.;
        const Vec offset{sign*part.half.x*.45,part.half.y*.45,part.half.z*.45};
        for(int i=0;i<8 && !part.detached;++i){
            s.hit(id,{part.center+offset,{sign*.41,-.74,.38},2.,false,.71*part.half.length()});
            for(int j=0;j<30 && !part.detached;++j)s.update(f,sys,{});
        }
        check(s.part(id).detached && !s.part(StabL+1-side).detached,"one-sided tail separation");
        f.north_mps=f.tas_mps=185.;
        f.qbar_pa=14000.;f.alpha_deg=2.;
        Actuators a{};
        for(int i=0;i<96;++i){
            a={};a.pitch=.35;a.aero=s.effects().aero;
            s.aerodynamics(f,sys,{},a,{},0.);
        }
        const auto surviving=s.wing_state(1-side).elevator.angle;
        check(std::abs(a.pitch+surviving/.406)<1.e-7,"detached elevator retained control");
        check(a.aero.tail>0. && a.aero.tail<=.5,"one panel got two-panel authority");
        return a.aero.roll_delta;
    };
    const auto left=trial(0),right=trial(1);
    std::cout<<"Opposite stabilizers, roll coefficients "<<left<<" / "<<right<<"\n";
    check(left*right<0.,"remaining tail forces do not mirror");
}

void free_rotation(){
    Motion a;
    a.pos={26.,119.,1400.};a.mass=435.;
    a.omega={1.6,-1.15,.87};
    a.inertia={157.,283.,194.};
    const auto initial=momentum(a);
    const auto e=energy(a);
    for(int k=0;k<2400;++k)a.integrate(fixed_dt);
    check((momentum(a)-initial).length()<1.e-6,"torque-free drift of angular momentum");
    check(std::abs(energy(a)/e-1.)<.00004,"excessive rotational energy drift");
    const auto angles=a.attitude();
    const Frame basis(-angles.y/radians,angles.x/radians,-angles.z/radians);
    check((basis.right-a.basis.right).length()<1.e-9,"orientation round trip");
    for(double spin:{-.3,0.,.3}){
        a.omega={0.,0.,spin};a.basis=Frame(90.,-.5,0.);
        a.integrate(.2);
        check(std::abs(a.attitude().z-.2*spin)<1.e-6,"uncommanded rotation");
    }
    for(int hz:{120,480,720})for(double spin:{-18.,18.}){
        a.basis=Frame(0.,0.,0.);
        a.omega={0.,-spin,0.};
        a.mass_center={.415,-.27,1.733};
        const auto cg=a.basis.world(a.mass_center).added_to(a.pos);
        const auto start=momentum(a);
        for(int k=0;k<hz/2;++k)a.integrate(1./hz);
        const Frame expected(.5*spin/radians,0.,0.);
        check((a.basis.right-expected.right).length()<1.e-10 &&
              (momentum(a)-start).length()<1.e-6,"yaw spin changed across clocks");
        check(Vec::between(cg,a.basis.world(a.mass_center).added_to(a.pos)).length()<1.e-4,
              "off-axis spin displaced stationary mass centre");
    }
}

void bearing_balance(){
    const Vec torque{117.,-283.,149.};
    const std::array<Vec,5> seat{{{.2,-.3,.17},{.26,.4,-.13},{-.27,.4,-.16},
                                 {-.2,-.3,.17},{.2,-.3,.17}}};
    for(auto shift:{Vec{},Vec{16.8,-32.5,7.82}})for(int n:{3,4,5}){
        BearingCouple joint;
        for(int i=0;i<n;++i)joint.anchor(seat[i]+shift);
        joint.resolve(torque);
        Vec force{},moment{};
        for(int i=0;i<n;++i){
            const auto point=seat[i]+shift;
            const auto f=joint.reaction(point);
            force+=f;moment+=point.cross(f);
        }
        check(force.length()<1.e-9 && (moment-torque).length()<1.e-8,
              "bearing redistribution changed force or lost a moment");
    }
    BearingCouple hinge;
    hinge.anchor({0.,0.,1.});
    hinge.anchor({0.,0.,-1.});
    hinge.resolve({0.,0.,95.});
    check(hinge.reaction({0.,0.,1.}).squared()<1.e-10,"a pin line resisted free twist");
    hinge.resolve({0.,80.,0.});
    check(std::abs(hinge.reaction({0.,0.,1.}).x-40.)<1.e-9,"a pin line lost bending");
}

void airflow_limit(){
    // The full point response is the reference, including the rounding of
    // the normalized direction, for both free flow and momentum-limited drag.
    int limited=0,free=0;
    for(double kg:{.002,1.,34000.})for(double x:{-.1,.0,3.7,12.})
    for(double speed:{.001,13.,185.,550.})for(double h:{1./4320.,1./1080.,1./360.}){
        Motion body{{25.,119.,50.},Frame(49.,23.,-17.),{speed,-speed*.07,3.*speed},
                    {.13,.31,-.57},{kg*.6,kg*3.,kg*8.},kg,{.1,-.3,.45}};
        auto ref=body;
        const Vec point{x,.2,-.6},area{.09,1.2,.073},wind{.33,-.27,1.1};
        const Vec rel=ref.point_velocity(point)-wind;
        const Vec u=ref.basis.body(rel);
        const Vec impulse=ref.basis.world({-u.x*std::abs(u.x)*area.x,-u.y*std::abs(u.y)*area.y,
                                            -u.z*std::abs(u.z)*area.z})*(.5*1.19*h);
        const auto axis=impulse.normalized();
        const double bound=std::max(0.,-rel.dot(axis))/ref.inverse_mass(point,axis);
        if(bound<impulse.length())++limited;else ++free;
        ref.apply(point,axis*std::min(impulse.length(),bound));
        airflow(body,point,area,wind,1.19,h);
        check((body.velocity-ref.velocity).squared()==0. && (body.omega-ref.omega).squared()==0.,
              "airflow point impulse changed");
    }
    check(limited && free,"missing airflow limit regime");
}

void split_interval(){
    airflow_limit();
    Motion probe{{25.,119.,100.},Frame(0,0,0),{0.,8.,0.},{},{2.,2.,2.},7.};
    Motion target{{25.,119.,102.},Frame(0,0,0),{},{},{3.,3.,3.},12.};
    const auto slab=[](double lower,double upper,int id){
        SkinCell cell;
        const Shape shape{{0.,.5*(lower+upper),0.},{.15,.5*(upper-lower),.15},id};
        for(int i=0;i<8;++i)cell.point[i]=shape.corner(i);
        cell.fit(id);
        return cell;
    };
    const std::vector<SkinCell> actor{slab(-.1,.1,Nose)};
    // Equal-time contacts across multiple batches must keep their first
    // material and the same pressure duration, even when a worker is late.
    std::vector<SkinCell> dense(801,slab(-.1,.1,Tail));
    dense.front().fit(Keel);
    const auto serial=manifold(probe,actor,target,dense,.33);
    check(serial.size()==1 && serial[0].id_b==Keel,"ambiguous seam reference");
    for(unsigned workers:{1u,3u,7u,11u,15u}){
        FrameWorkers pool(workers);
        const auto hits=manifold(probe,actor,target,dense,.33,&pool);
        check(hits.size()==1 && hits[0].id_b==serial[0].id_b && hits[0].depth==serial[0].depth &&
              hits[0].duration_s==serial[0].duration_s && hits[0].fraction==serial[0].fraction,
              "parallel seam changed first contact");
        check(manifold(probe,actor,target,dense,.01,&pool).empty(),"early contact on a short sweep");
    }
    for(double shift:{0.,.03125,.0925}){
        auto moving=probe;
        moving.pos.alt+=8.*shift;
        for(int pieces:{1,2,4,8,16,32}){
            std::vector<SkinCell> panels;
            for(int i=0;i<pieces;++i)panels.push_back(slab(-.1+.2*i/pieces,-.1+.2*(i+1)/pieces,Tail));
            auto hits=manifold(moving,actor,target,panels,.33);
            check(hits.size()==1,"subdivision duplicated a material contact");
            check(std::abs(hits.front().fraction*.33+shift-.225)<1.e-8,"sweep start drifted");
            check(std::abs(hits.front().duration_s-.05)<1.e-8,"seam changed pressure duration");
        }
    }
    const std::vector<SkinCell> separated{slab(-.3,-.2,Tail),slab(.2,.3,Tail)};
    const auto split=manifold(probe,actor,target,separated,.4);
    check(!split.empty() && std::abs(split.front().duration_s-.0375)<1.e-8,"interval bridged a material gap");
    auto adjacent=slab(-.05,.1,Tail);
    for(auto& p:adjacent.point)p.x+=.06;
    adjacent.fit(Tail);
    const auto paths=manifold(probe,actor,target,{slab(-.1,-.05,Tail),adjacent},.33);
    check(!paths.empty() && std::abs(paths.front().duration_s-.03125)<1.e-8,
          "nearby parallel paths were mistaken for a subdivision seam");
}

void sliding_budget(){
    const Compaction law{3.e6,300.e6,.10};
    auto run=[&](double speed,double depth,double phase){
        Patch patch;
        patch.impulse={speed>0.?-1.:0.,2.,0.};
        patch.penetration=depth;
        patch.fraction=phase;
        const Vec initial{speed,-2.,0.};
        const auto final=initial+patch.impulse*.5;
        patch.measure(initial,final,{0.,1.,0.},law,.3,.001);
        const auto removed=initial.squared()-final.squared(); // m/2 = 1 kg
        check(std::abs(patch.material_work()+patch.friction_heat_j-removed)<1.e-10 &&
              patch.friction_heat_j>=0. && patch.friction_heat_j<=patch.slide_j,
              "sliding heat or crushing work double counted");
        return patch;
    };
    const auto flat=run(50.,0.,0.),deep=run(50.,.03,0.),late=run(50.,0.,.5);
    const auto straight=run(0.,0.,0.);
    check(straight.friction_heat_j==0. && flat.material_work()>straight.material_work(),
          "abrasion missing or applied at rest");
    check(flat.friction_heat_j>.8*flat.slide_j && late.material_work()<flat.material_work() &&
          deep.material_work()>flat.material_work() && deep.friction_heat_j==0.,
          "tangent heating and bulk ploughing did not separate");
    SurfaceWork readings;
    readings.sample(Tail,flat);readings.sample(Tail,deep);
    check(std::abs(readings.normal_j+readings.sliding_j-flat.dissipated-deep.dissipated)<1.e-9 &&
          readings.friction_heat_j==flat.friction_heat_j,"scrape sound lost dissipated work");
}

void rolling_contact(){
    // Both centres of mass are stationary. The off-axis material patch
    // closes the gap through rotation during the sweep, not at either
    // endpoint. Bounds must retain hits on either side of a group edge.
    Motion a{{25.,119.,100.},Frame(41.,-13.,27.),{},{0.,0.,2.},{100.,100.,100.},120.};
    auto b=a;
    b.omega={};
    b.pos=a.basis.world({0.,.24,0.}).added_to(a.pos);
    const auto pad=[](double span,int id){
        SkinCell cell;
        Shape box{{span,0.,0.},{.055,.035,.09},id};
        for(int k=0;k<8;++k)cell.point[k]=box.corner(k);
        cell.fit(id);
        return cell;
    };
    const auto wing=pad(2.,WingR),tail=pad(2.,StabR);
    constexpr double dt=.1;
    const auto exact=intersect(a,wing,b,tail,dt);
    check(exact && exact->fraction>0. && exact->fraction+exact->duration_s/dt<1.,
          "invalid moving test patch");
    std::vector<SkinCell> panels(37,pad(20.,Nose));
    for(int index:{0,11,12,23,24,36}){
        panels[index]=tail;
        const auto hits=manifold(a,{wing},b,panels,dt);
        check(hits.size()==1 && hits[0].id_b==StabR && hits[0].fraction==exact->fraction &&
              hits[0].duration_s==exact->duration_s,"swept bounds rejected or shifted a rotating face");
        panels[index]=pad(20.,Nose);
    }
    a.omega={};
    check(manifold(a,{wing},b,{tail},dt).empty(),"stationary gap closed without rotation");
}

void thin_edge(){
    const auto slab=[](double half){
        Shape box{{},{.70,half,.55},WingR};
        SkinCell cell;
        for(int j=0;j<8;++j)cell.point[j]=box.corner(j);
        cell.fit(WingR);
        cell.chord_bit=4;
        return cell;
    };
    const auto thin=slab(.032),thick=slab(.084);
    SkinCell block;
    const Shape target{{},{.4,.5,.2},Nose};
    for(int j=0;j<8;++j)block.point[j]=target.corner(j);
    block.fit(Nose);
    block.bearing_cell=26;
    for(int hz:{240,480,720}){
        const double dt=1./hz;
        Motion tube{{25.,119.,1300.},Frame(0,0,0),{},{},{1300.,1000.,1400.},2100.};
        Motion plate{Vec{0.,0.,-.85}.added_to(tube.pos),Frame(0,0,0),{0.,0.,148.},
                     {},{145.,186.,201.},430.};
        const auto line=intersect(plate,thin,tube,block,dt);
        const auto wide=intersect(plate,thick,tube,block,dt);
        const auto reversed=intersect(tube,block,plate,thin,dt);
        check(line && wide && reversed && line->face_b.stock==26 && reversed->face_a.stock==26,
              "thin edge missed the supporting cell");
        check(std::abs(line->fraction*dt*plate.velocity.z-.10)<1.e-6,"thin-edge sweep depends on step");
        const auto band=contact_band(*line,plate.velocity,.21,dt);
        const auto fat=contact_band(*wide,plate.velocity,.21,dt);
        const auto back=contact_band(*reversed,-plate.velocity,.21,dt);
        check(std::abs(band.width-.032)<1.e-8 && fat.width>band.width &&
              std::abs(back.area-band.area)<1.e-8,"edge thickness or reciprocity lost");
        auto broad=*line;
        broad.normal={0.,1.,0.};
        const auto flat=contact_band(broad,{0.,148.,0.},.21,dt);
        check(flat.area>fat.area && flat.radius<=.2100001,"broad-side strike treated as an edge");
        const auto slip=contact_band(*line,{34.,0.,148.},.21,dt);
        check(slip.area>band.area,"sliding distance disappeared from footprint");
        // Integrate the same sweep in either order. A local pressure
        // limit must never manufacture energy, momentum or a free kick.
        auto impact=[&](double slide,double speed){
            auto a=plate,b=tube;
            a.velocity={slide,0.,speed};
            const double start=energy(a)+energy(b);
            const Vec linear=a.velocity*a.mass+b.velocity*b.mass;
            const Vec rel=a.point_velocity(line->arm_a)-b.point_velocity(line->arm_b);
            const Vec j=exchange_impulse(a,b,*line,.04,.306,1900.);
            const Vec after=a.point_velocity(line->arm_a)-b.point_velocity(line->arm_b);
            const double work=start-energy(a)-energy(b);
            check((linear-a.velocity*a.mass-b.velocity*b.mass).length()<1.e-8,
                  "edge impulse lost momentum");
            check(work>=0. && std::abs(work-.5*j.dot(rel+after))<1.e-6,
                  "edge impulse and dissipated work disagree");
            return work;
        };
        check(impact(0.,0.)==0. && impact(0.,5.)<impact(0.,148.) && impact(0.,148.)<impact(34.,148.),
              "glancing, normal and sliding work did not diverge");
    }
}

void swept(){
    Shape tip{{.5,0.,0.},{.2,.053,.13},WingL};
    Shape tail{{-.4,0.,0.},{.1,.31,.15},FinL};
    Motion a{{25.,119.,900.},Frame(0,0,0),{0,0,360.},{},{52.,73.,49.},230.};
    Motion b{Vec{.9,0,2.2}.added_to(a.pos),Frame(0,0,0),{0,0,-345.},{},{63.,80.,52.},245.};
    const auto hit=intersect(a,tip,b,tail,fixed_dt);
    check(hit && hit->fraction>.3 && hit->fraction<.4,"high speed contact tunnel");
    check(hit->id_a==WingL && hit->id_b==FinL,"wrong touching surfaces");
    auto missed=b;
    missed.pos.alt+=.37;
    check(!intersect(a,tip,missed,tail,fixed_dt),"wing gap false positive");
    const auto e=energy(a)+energy(b);
    const auto p=a.velocity*a.mass+b.velocity*b.mass;
    const auto impulse=exchange_impulse(a,b,*hit,.091,.217);
    check(impulse.z>0 && a.omega.length()>0 && b.omega.length()>0,"lever arm omitted");
    check((a.velocity*a.mass+b.velocity*b.mass-p).length()<1.e-7,"momentum not conserved");
    check(energy(a)+energy(b)<e,"collision supplied energy");
    check(exchange_impulse(a,b,*hit,.091,.217).squared()<1.e-8,"double contact");
}
void worn_face(){
    Structure shell(airframe("B737-800"));
    const auto& body=shell.part(Keel);
    const auto at=MaterialGrid::point(body,5.5,.5,3.5);
    const int hole=MaterialGrid::at(body,at);
    const auto& grid=shell.volume(Keel);
    const double work=section_material(shell.spec(),Keel).specific_work()*body.mass/MaterialGrid::size;
    shell.crush(Keel,at,{},.035,work*2.);
    check(grid.strain[hole]>=1.f && grid.lost==1,"isolated surface opening");
    // A stale face in the same substep cannot continue to carry load.
    SkinCell stale;
    stale.bounds.part=Keel;
    stale.area=.07;stale.depth=.18;stale.bearing_cell=hole;
    Motion sample{{25.,119.,0.},Frame(0,0,0),{0.,-5.,0.},{},{240.,250.,260.},500.};
    MountReactions bearings{};
    check(ground_contact(sample,{},shell,stale,{},1./480.,bearings).impulse.squared()==0.,
          "an empty cell still supplied a support reaction");
    // The backing cell of an adjacent patch carries a corner over the
    // opening. The contact must stay local even with a small footprint.
    const auto skin=collision_skin(shell,{},0.);
    int next=-1;
    double distance=1.e30;
    for(const auto& cell:skin)if(cell.bounds.part==Keel && cell.bearing_cell>=0){
        const auto gap=(cell.bounds.center-at).squared();
        if(gap<distance){distance=gap;next=cell.bearing_cell;}
    }
    check(next>=0 && next!=hole,"damaged loft did not retain a supporting cell");
    const auto before=grid.strain;
    shell.crush(Keel,at,{},.035,1000.,-1,-1,next);
    check(grid.strain[next]>before[next] && grid.lost==1,"backing panel was not charged");
    for(int i=0;i<MaterialGrid::size;++i)if(i!=next)
        check(grid.strain[i]==before[i],"one contact was charged to multiple remote cells");
}

// Slices of a hull lie in series under the ground. One cell lost at the crown
// must not change what the belly bears on, or how far it can fold.
void stacked_slices(){
    for(const char* name:{"B737-800","J-10A","F-15C","H-6N"})for(int id:{int(Nose),int(Keel),int(Tail)}){
        struct Belly {double area=0.,depth=0.;};
        Structure shell(airframe(name));
        const auto belly=[&]{
            Belly b;
            for(const auto& cell:collision_skin(shell,{},0.))if(cell.bounds.part==id && cell.rotor<0)
                for(int k:{0,1,4,5})if(cell.outside(k)){b.area+=cell.area;b.depth+=cell.area*cell.depth;}
            b.depth/=b.area;
            return b;
        };
        const auto pierce=[&](double height){
            const auto at=MaterialGrid::point(shell.part(id),6.5,1.5,height);
            const int cell=MaterialGrid::at(shell.part(id),at);
            for(double work=100.;shell.volume(id).strain[cell]<1.f && work<1.e9;work*=1.3)shell.crush(id,at,{},.03,work);
            check(shell.volume(id).strain[cell]>=1.f,"no hole in the hull");
        };
        const auto whole=belly();
        pierce(3.5);
        const auto crown=belly();
        pierce(.5);
        const auto keel=belly();
        std::cout<<name<<" part "<<id<<" bears on "<<whole.area<<", "<<crown.area<<", "<<keel.area<<" m2, folds over "
                 <<whole.depth<<", "<<crown.depth<<", "<<keel.depth<<" m\n";
        check(std::abs(crown.area/whole.area-1.)<.002,"a hole in the crown changed the belly's bearing area");
        check(std::abs(crown.depth/whole.depth-1.)<.05,"a hole in the crown changed the depth of the belly");
        // The lowest cells of a tapered nose or tail lie outside the loft.
        if(id==Keel)check(keel.depth<crown.depth,"a hole in the belly left its depth");
    }
}

void slope_contact(){
    for(double grade:{-.3,-.08,0.,.08,.3})for(int hz:{120,360,480,720}){
        const Floor floor{17.,Vec{-grade,1.,0.}.normalized(),false};
        const Vec across{floor.normal.y,-floor.normal.x,0.};
        const auto next=floor.shifted(across*9.);
        check(std::abs(next.elevation-floor.elevation-9.*across.y)<1.e-10,"slope did not follow the moving origin");
        for(double sink:{.35,5.,32.})for(double speed:{-46.,-.15,.15,46.}){
            Motion body{{25.,119.,17.},Frame(0,0,0),across*speed-floor.normal*sink,{},{183.,267.,252.},510.};
            body.mass_center={.13,-.06,.09};
            const Vec local{-.75,-.5,.32};
            body.pos.alt-=floor.normal.dot(local)/floor.normal.y;
            const auto in=body.velocity;
            const double initial=energy(body);
            // A dense test block gives a coupled hard constraint. Change
            // only the contact slope, incoming motion or clock resolution.
            const auto patch=strike_floor(body,floor,local,.41,.28,1./hz,{3.e8,3.e8,.1});
            check((body.velocity*body.mass-in*body.mass-patch.impulse).length()<1.e-7,
                  "ground impulse and momentum disagree");
            const Vec velocity=body.point_velocity(local);
            check(std::abs(velocity.dot(floor.normal))<1.e-7,"support failed to arrest normal approach");
            check(velocity.dot(across)*speed>=-1.e-7,"friction reversed slope travel");
            check(std::abs(initial-energy(body)-patch.dissipated)<1.e-6 && patch.slide_j>=0. &&
                  patch.slide_j<=patch.dissipated && patch.dissipated>0.,"inclined contact work balance");
        }
    }
    const auto& spec=airframe("B737-800");
    Structure skin(spec);
    for(int id:{Keel,Nose,WingR,MotorR}){
        const auto alloy=section_material(spec,id);
        const auto crush=skin.compaction(id);
        check(crush.plateau_pa>0. && crush.plateau_pa<=crush.dense_pa &&
              std::abs(crush.dense_pa*crush.stroke_fraction-alloy.density*alloy.specific_work())<1.e-5,
              "material work, terminal strain and pressure disagree");
        Motion sample{{25.,119.,0.},Frame(0,0,0),{0.,-22.,0.},{},{200.,200.,200.},1200.};
        auto deep=sample;
        const double h=1./480.;
        deep.pos.alt-=.5;
        const auto touch=strike_floor(sample,{}, {},.003,.6,h,crush);
        const auto compressed=strike_floor(deep,{}, {},.003,.6,h,crush);
        check(compressed.impulse.y>touch.impulse.y &&
              std::abs(compressed.impulse.y/(h*.003*crush.dense_pa)-1.)<.001,
              "compaction exceeded or failed to develop the remaining metal strength");
    }
}

void slide(){
    Motion body{{25.,119.,4.5},Frame(0,0,0),{39.,-13.,5.},{},{160.,390.,350.},460.};
    Floor floor{4.,{0,1,0},false};
    const auto energy_in=energy(body);
    const auto contact=strike_floor(body,floor,{-1.,-.5,.7},.54,.37,.001);
    check(contact.impulse.y>0 && contact.impulse.x<0 && body.omega.z<0,"ground contact signs");
    check(energy(body)<energy_in,"friction did work on the body");
    SurfaceWork work;
    work.sample(WingL,contact);
    check(work.normal_j>0. && work.sliding_j>0. && work.speed_work>0.,"lost normal/sliding split");
    check(std::abs(energy_in-energy(body)-work.normal_j-work.sliding_j)<1.e-6,
          "sound measurement changed the mechanical energy");
    check(work.part==WingL && (work.point-contact.point).squared()<1.e-12,"contact source moved");
    // The same taper seen from both ends must have the same area
    // and available compression stroke.
    SkinCell tip,other;
    for(int k=0;k<8;++k){
        const double chord=(k&1)?.7:1.92;
        const double height=(k&1)?.044:.186;
        tip.point[k]={(k&1)?1.:0.,(k&2)?height:-height,(k&4)?chord:0.};
        other.point[k^1]=tip.point[k];
    }
    tip.fit(WingL);other.fit(WingR);
    check(std::abs(tip.area-other.area)<1.e-10 && std::abs(tip.depth-other.depth)<1.e-10,
          "mirrored taper changed crush stroke");
    auto coupon=[&](double gap,double pressure){
        Motion sample{{25.,119.,4.+gap},Frame(0,0,0),{0.,-4.,0.},{},{100.,100.,100.},200.};
        const auto before=energy(sample);
        const auto result=strike_floor(sample,floor,{},.034,.22,.002,{pressure,20.*pressure,.5});
        check(result.slide_j==0. && result.slide_mps==0.,"vertical compression generated abrasion");
        if(gap>0. && gap<.008)check(std::abs(result.fraction-gap/.008)<1.e-9,"lost in-step contact time");
        check(sample.velocity.y<=1.e-7 && energy(sample)<=before,"sheet rebound added energy");
        check(std::abs(before-energy(sample)-result.dissipated)<1.e-6,"indentation work ledger");
        return result.impulse.y;
    };
    const auto near=coupon(.004,1.e5);
    const auto full=coupon(.0,1.e5);
    check(coupon(.02,1.e5)==0. && near>0. && near<full &&
          full<coupon(-.044,1.e5) && full<coupon(.0,2.e5),"plastic contact order or compaction");
    auto fluid=body;
    fluid.velocity={13.,-3.,19.};fluid.omega={};
    fluid.pos.alt=3.8; floor.water=true;
    const auto load=strike_floor(fluid,floor,{},2.,.43,.001);
    check(load.wet && load.impulse.y>0 && fluid.velocity.z<19 && fluid.velocity.y<0,"water treated as ground");
    const double prior=energy(fluid);
    airflow(fluid,{1.,0,0},{1.,1.,1.},{},1.225,.2);
    check(energy(fluid)<prior,"airflow not dissipative");
}
}
int main(){
    try{retained_surfaces();changed_datum();tail_balance();free_rotation();bearing_balance();swept();thin_edge();split_interval();rolling_contact();worn_face();stacked_slices();slope_contact();slide();sliding_budget();}
    catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
