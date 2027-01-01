// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <random>
#include <numbers>
#include <stdexcept>
#include <string>

namespace aircombat {
namespace {
// Integral of a circular tear clipped by a rectangular wall. This is a
// shared portion of the removed sheet, not an additional work or mass sink.
double quadrant(double x,double y,double radius){
    const double a=std::min(radius,std::abs(x));
    const double b=std::min(radius,std::abs(y));
    const double r2=radius*radius;
    const double flat=std::min(a,std::sqrt(std::max(0.,r2-b*b)));
    const auto area=[&](double p){
        return .5*(p*std::sqrt(std::max(0.,r2-p*p))+r2*std::asin(p/radius));
    };
    return std::copysign(flat*b+area(a)-area(flat),x*y);
}

TankAperture wet_wall(Vec center,Vec half,int tank,const Structure::Opening& cut,unsigned walls=~0u){
    const auto d=cut.center-center;
    const double h[]{half.x,half.y,half.z};
    const double p[]{d.x,d.y,d.z};
    TankAperture result{tank,{},0.};
    // Project the local spherical opening onto each face. The same torn
    // material cannot be charged twice where faces meet at a corner.
    for(int i=0;i<3;++i){
        const double gap=std::abs(p[i])-h[i];
        if(std::abs(gap)>=cut.radius || !(walls>>(2*i+(p[i]>0.)) & 1u))continue;
        const double r=std::sqrt(cut.radius*cut.radius-gap*gap);
        const int j=(i+1)%3,k=(i+2)%3;
        if(std::abs(p[j])>=h[j]+r || std::abs(p[k])>=h[k]+r)continue;
        const double x0=-h[j]-p[j],x1=h[j]-p[j],y0=-h[k]-p[k],y1=h[k]-p[k];
        const double area=quadrant(x1,y1,r)-quadrant(x1,y0,r)-quadrant(x0,y1,r)+quadrant(x0,y0,r);
        if(area<=result.area_m2 || area<1.e-10)continue;
        // The pressure head is sampled at the centre of the clipped bounds.
        double point[3]{};
        point[i]=std::copysign(h[i],p[i]);
        for(int axis:{j,k})point[axis]=.5*(std::max(-h[axis],p[axis]-r)+std::min(h[axis],p[axis]+r));
        result.offset={point[0],point[1],point[2]};
        result.area_m2=std::min(area,std::numbers::pi*r*r);
    }
    return result;
}

// Signed area swept out from a circular tear's centre to a triangle edge.
// Split the edge at the circle. The inner pieces contribute triangles and
// the outer pieces contribute sectors. Shared edges cancel on a flat wall.
double clipped_edge(Vec a,Vec b,Vec normal,double r2){
    const Vec d=b-a;
    const double aa=d.squared(),ab=a.dot(d);
    if(aa<1.e-20)return 0.;
    double cuts[4]{0.};
    int count=1;
    const double discr=ab*ab-aa*(a.squared()-r2);
    if(discr>0.){
        const double root=std::sqrt(discr);
        for(double t:{(-ab-root)/aa,(-ab+root)/aa})if(t>0. && t<1.)cuts[count++]=t;
    }
    cuts[count++]=1.;
    double sum=0.;
    for(int i=1;i<count;++i){
        const Vec p=a+d*cuts[i-1],q=a+d*cuts[i];
        const double twice=normal.dot(p.cross(q));
        sum+=(p+q).squared()<=4.*r2?twice:r2*std::atan2(twice,p.dot(q));
    }
    return .5*sum;
}

TankAperture chamber_wall(const FuelCell& cell,const Structure::Opening& cut){
    if(!cell.face_count)return wet_wall(cell.center,cell.half,2,cut,cell.walls);
    TankAperture port{2,{},0.};
    const auto d=cut.center-cell.center;
    const double r=cut.radius;
    if(std::abs(d.x)>cell.half.x+r || std::abs(d.y)>cell.half.y+r || std::abs(d.z)>cell.half.z+r)return port;
    const auto points=cell.vertices();
    Vec weighted{};
    for(const auto f:cell.faces()){
        const Vec a=points[f.a].xyz()-cut.center,b=points[f.b].xyz()-cut.center,c=points[f.c].xyz()-cut.center;
        const auto apart=[r](double x,double y,double z){return (x>r && y>r && z>r) || (x<-r && y<-r && z<-r);};
        if(apart(a.x,b.x,c.x)||apart(a.y,b.y,c.y)||apart(a.z,b.z,c.z))continue;
        const Vec cross=(b-a).cross(c-a);
        const double length=cross.length();
        if(length<1.e-12)continue;
        const Vec n=cross/length;
        const double height=n.dot(a),radius2=r*r-height*height;
        if(radius2<=0.)continue;
        const Vec foot=n*height;
        const double area=clipped_edge(a-foot,b-foot,n,radius2)+clipped_edge(b-foot,c-foot,n,radius2)
                         +clipped_edge(c-foot,a-foot,n,radius2);
        if(area<1.e-10)continue;
        // Clip the head sample to the facet as well. A hole near a bend
        // can intersect both surfaces without reaching either centroid.
        Vec sample=foot;
        double distance=1.e30;
        const auto edge=[&](Vec u,Vec v){
            const auto e=v-u;
            if(e.cross(foot-u).dot(n)>=0.)return;
            const Vec q=u+e*saturate(e.dot(foot-u)/e.squared());
            if(q.squared()<distance){distance=q.squared();sample=q;}
        };
        edge(a,b);edge(b,c);edge(c,a);
        port.area_m2+=area;
        weighted+=sample*area;
    }
    if(port.area_m2>0.)port.offset=d+weighted/port.area_m2;
    port.area_m2=std::min(port.area_m2,std::numbers::pi*r*r);
    return port;
}

constexpr Installation catalog[]={
#include "aircraft/installations.inc"
};
#include "aircraft/tanks.inc"
#include "aircraft/fuel_walls.inc"
}
std::span<const FuelVertex> FuelCell::vertices()const{
    return {wet_points+first_vertex,std::size_t(vertex_count)};
}
std::span<const FuelTriangle> FuelCell::faces()const{
    return {wet_faces+first_face,std::size_t(face_count)};
}
bool FuelCell::contains(Vec p)const{
    const auto d=p-center;
    if(std::abs(d.x)>half.x+1.e-7 || std::abs(d.y)>half.y+1.e-7 || std::abs(d.z)>half.z+1.e-7)return false;
    if(!face_count)return true;
    const auto points=vertices();
    // Off-axis ray avoids coincident edges on the flat end ribs.
    constexpr Vec ray{1.,.473231,.217539};
    bool odd=false;
    for(const auto f:faces()){
        const Vec a=points[f.a].xyz(),ab=points[f.b].xyz()-a,ac=points[f.c].xyz()-a;
        const auto cross=ray.cross(ac);
        const double det=ab.dot(cross);
        if(std::abs(det)<1.e-15)continue;
        const Vec q=p-a;
        const double u=q.dot(cross)/det;
        if(u<0. || u>1.)continue;
        const Vec perp=q.cross(ab);
        const double v=ray.dot(perp)/det;
        if(v<0. || u+v>1.)continue;
        const double t=ac.dot(perp)/det;
        if(std::abs(t)<1.e-7)return true;
        if(t>0.)odd=!odd;
    }
    return odd;
}
double FuelCell::volume_inside(Vec at,Vec size) const{
    const auto d=at-center;
    const auto width=[](double delta,double a,double b){
        return std::max(0.,std::min(a+b-std::abs(delta),2.*std::min(a,b)));
    };
    const double broad=width(d.x,half.x,size.x)*width(d.y,half.y,size.y)*width(d.z,half.z,size.z);
    if(broad<=0. || !face_count)return broad;
    if(std::abs(d.x)+half.x<=size.x && std::abs(d.y)+half.y<=size.y &&
       std::abs(d.z)+half.z<=size.z)return volume_m3;
    // The vertical flux of clamp(y-bottom,0,height) equals the volume
    // inside the material tile. Clip x/z first, then integrate the two
    // positive ramps. This retains holes and re-entrant walls exactly.
    struct Patch {
        std::array<Vec,10> points;
        int n;
        Patch clip(double Vec::*axis,double bound,int sign) const {
            Patch out{{},0};
            for(int i=0;i<n;++i){
                const auto a=points[i?i-1:n-1],b=points[i];
                const double da=(a.*axis-bound)*sign,db=(b.*axis-bound)*sign;
                if((da<0. && db>0.) || (da>0. && db<0.))
                    out.points[out.n++]=a+(b-a)*(da/(da-db));
                if(db>=0.)out.points[out.n++]=b;
            }
            return out;
        }
        double ramp(double y) const {
            const auto wet=clip(&Vec::y,y,1);
            double result=0.;
            for(int i=2;i<wet.n;++i){
                const auto a=wet.points[0],b=wet.points[i-1],c=wet.points[i];
                result+=(b-a).cross(c-a).y*(a.y+b.y+c.y-3.*y);
            }
            return result/6.;
        }
    };
    const auto v=vertices();
    double result=0.;
    for(const auto face:faces()){
        const auto a=v[face.a].xyz()-at,b=v[face.b].xyz()-at,c=v[face.c].xyz()-at;
        if(std::max({a.y,b.y,c.y})<=-size.y ||
           std::min({a.x,b.x,c.x})>=size.x || std::max({a.x,b.x,c.x})<=-size.x ||
           std::min({a.z,b.z,c.z})>=size.z || std::max({a.z,b.z,c.z})<=-size.z)continue;
        const auto tile=Patch{{a,b,c},3}.clip(&Vec::x,-size.x,1).clip(&Vec::x,size.x,-1)
                                         .clip(&Vec::z,-size.z,1).clip(&Vec::z,size.z,-1);
        result+=tile.ramp(-size.y)-tile.ramp(size.y);
    }
    return std::clamp(result,0.,std::min(broad,volume_m3));
}

std::span<const FuelCell> FuelTanks::cells() const {
    return {aircombat::cells+first,std::size_t(count)};
}
std::span<const FuelBay> FuelTanks::bays() const {
    return {aircombat::bays+first_bay,std::size_t(bay_count)};
}
std::span<const WetPanel> FuelTanks::panels() const {
    return {wet_panels+first_panel,std::size_t(panel_count)};
}
bool WetPanel::vertical_cut(double span,double z,double& bottom,double& top)const{
    // Lies entirely within a single local wing section. Intersect the
    // de-cambered drawing at the pierced station rather than extending
    // the section's maximum height to both spars.
    const auto v=wall.vertices();
    bottom=1.e9;top=-1.e9;
    for(const auto f:wall.faces()){
        const auto a=v[f.a].xyz(),b=v[f.b].xyz()-a,c=v[f.c].xyz()-a;
        const double area=b.x*c.z-b.z*c.x;
        if(std::abs(area)<1.e-15)continue;
        const double u=((span-a.x)*c.z-(z-a.z)*c.x)/area;
        const double w=((z-a.z)*b.x-(span-a.x)*b.z)/area;
        if(u< -1.e-7 || w< -1.e-7 || u+w>1.+1.e-7)continue;
        const double y=a.y+u*b.y+w*c.y;
        top=std::max(top,y);bottom=std::min(bottom,y);
    }
    return top>bottom;
}
std::array<double,3> FuelTanks::fill(double fraction) const {
    fraction=saturate(fraction);
    if(tank[2].hold>0.){
        const double minimum=tank[2].hold*tank[2].share;
        const double side=std::clamp(.5*(fraction-minimum),0.,tank[0].share);
        const double level=side/tank[0].share;
        return {level,level,saturate((fraction-2.*side)/tank[2].share)};
    }
    if(receiver.share>0.){
        const double primary=tank[2].share*receiver.share;
        if(receiver.overload){
            const double standard=1.-tank[2].share+primary;
            const double level=saturate(fraction/standard);
            const double body=(level*primary+std::max(0.,fraction-standard))/tank[2].share;
            return {level,level,saturate(body)};
        }
        const double donors=saturate((fraction-primary)/(1.-primary));
        const double body=saturate(fraction/primary)*receiver.share+donors*(1.-receiver.share);
        return {donors,donors,body};
    }
    std::array<double,3> level{};
    double left=fraction;
    for(int order=3;order>0;--order){
        double room=0.;
        for(const auto& t:tank)if(t.order==order)room+=t.share;
        if(room<=0.)continue;
        const double used=std::min(left,room);
        for(int i=0;i<3;++i)if(tank[i].order==order && tank[i].share>0.)level[i]=saturate(used/room);
        left-=used;
    }
    return level;
}
const FuelTanks& fuel_tanks(const Airframe& spec){
    for(const auto& entry:layouts)if(entry.model==spec.id)return entry;
    throw std::invalid_argument("Missing fuel tanks: "+std::string(spec.id));
}
std::array<double,3> fuel_load(const Airframe& spec,double fuel_kg){
    const auto& tanks=fuel_tanks(spec);
    const auto& t=tanks.tank;
    const auto level=tanks.fill(fuel_kg/spec.fuel_capacity_kg);
    std::array<double,3> kg;
    for(int i=0;i<3;++i)kg[i]=level[i]*t[i].share*spec.fuel_capacity_kg;
    return kg;
}
double loaded_center(const Airframe& spec,double fuel_kg){
    const auto& tanks=fuel_tanks(spec);
    const auto kg=fuel_load(spec,fuel_kg);
    double moment=spec.dry_mass*spec.mass_x_m;
    for(int i=0;i<3;++i)moment+=kg[i]*tanks.tank[i].center.z;
    for(int i=0;i<2;++i)moment+=kg[i]*tanks.wing_shift(i,spec.fuel_capacity_kg*tanks.tank[i].share,kg[i]).z;
    moment+=kg[2]*tanks.initial_shift(spec.fuel_capacity_kg*tanks.tank[2].share,kg[2]).z;
    return moment/(spec.dry_mass+fuel_kg);
}
const Installation* installation(std::string_view aircraft,std::string_view name){
    for(const auto& i:catalog)if(i.model==aircraft && i.key==name)return &i;
    return nullptr;
}

void Structure::outfit(){
    for(const auto& i:catalog)if(spec_.id==i.model)equipment_.push_back({&i});
    fit_hydraulics();
    fit_engine_runs();
}

// The aircraft data provides ribs, hinge travel and some valve positions,
// not survey data for the tubing. Fit two separated longitudinal runs,
// each feeding its own wing behind the box and ahead of the hinge. In
// motion each span still follows the same material map as the skin.
void Structure::fit_hydraulics(){
    const auto& plan=spec_.plan;
    if(plan.count<2 || plan.division<=0 || plan.division>=plan.count)return;
    const auto& keel=parts_[Keel];
    const auto& tail=parts_[Tail];
    const double root=plan.ribs[0].span,seam=plan.ribs[plan.division].span;
    const double tip=plan.ribs[plan.count-1].span;
    const auto& roll=ailerons_.data();
    const double end=roll.count?std::lerp(roll.segment[roll.count-1].inner,roll.segment[roll.count-1].outer,.58):std::lerp(seam,tip,.58);
    // Constant design flow velocity, matching the installed pump scaling.
    const double bore=.0052*std::sqrt(hydraulic_scale(spec_));
    for(int side=0;side<2;++side){
        auto add=[&](int parent,Vec a,Vec b){
            if((b-a).squared()>1.e-10)
                hydraulic_runs_.push_back({side,parent,a,b,bore,.00042+.083*bore});
        };
        const auto aft=[&](double span){return plan.at(span).point(side,plan.hinge-.058,-.44);};
        const auto* valve=installation(spec_.id,side?"hydraulic2":"hydraulic1");
        const double sign=side?1.:-1.;
        const auto join=valve?valve->center:aft(root);
        const double x=sign*.46*std::min(root,keel.half.x);
        const Vec trunk{x,keel.center.y-.48*keel.half.y,join.z};
        const Vec joint{x,tail.center.y-.48*tail.half.y,tail.center.z-tail.half.z};
        const Vec boundary{sign*root,join.y,join.z};
        add(Keel,trunk,boundary);
        add(RootL+side,boundary,join);
        add(Keel,trunk,joint);
        add(Tail,joint,{x,tail.center.y-.41*tail.half.y,tail.center.z+.56*tail.half.z});
        double station=std::clamp(std::abs(join.x),root,seam);
        add(RootL+side,join,aft(station));
        // Split at both taper changes and the flex solver's stations.
        // A long line cannot cut across a bent wing as a rigid chord.
        for(int i=1;i<plan.count && station<end;++i){
            const double next=std::min(plan.ribs[i].span,end);
            if(next<=station)continue;
            const bool outer=next>seam;
            const int id=(outer?WingL:RootL)+side;
            for(int j=1;j<ring_count-1;++j){
                const auto x=std::lerp(outer?seam:root,outer?tip:seam,j/double(ring_count-1));
                if(x>station && x<next){add(id,aft(station),aft(x));station=x;}
            }
            add(id,aft(station),aft(next));
            station=next;
        }
    }
}

// A contact is a finite patch. Its centre can miss the tube axis yet
// tear a wall. Test the swept material position before sharing local work.
// A bend may hit two adjacent segments; count only one patch per circuit.
double Structure::damage_lines(int id,Vec hit,double radius,double work,double weights){
    if(id!=Keel && id!=Tail && (id<RootL || id>WingR))return weights;
    struct Patch {Vec point;double area{},share{},radius{},wall{};};
    std::array<Patch,2> patch{};
    constexpr auto pi=std::numbers::pi;
    const double contact=pi*radius*radius;
    for(const auto& run:hydraulic_runs_)if(run.carrier==id){
        const Vec a=material_point(id,run.start),v=material_point(id,run.end)-a;
        const double u=saturate((hit-a).dot(v)/std::max(1.e-12,v.squared()));
        const double distance=(hit-a-v*u).length();
        const double gap=distance-(run.radius+.5*run.wall);
        if(std::abs(gap)>=radius)continue;
        const double width=std::sqrt(radius*radius-gap*gap);
        const double overlap=std::min(pi*width*width,4.*width*(run.radius+run.wall));
        auto& p=patch[run.circuit];
        if(overlap>p.area)p={run.start+(run.end-run.start)*u,overlap,overlap/contact,run.radius,run.wall};
    }
    weights+=patch[0].share+patch[1].share;
    // Equivalent metallic line stock follows the fuselage alloy, even in
    // a composite wing. A parabolic work density across the contact has
    // twice the mean at its centre. Only the portion above fracture opens.
    const auto metal=section_material(spec_,Keel);
    for(int i=0;i<2;++i){
        const auto& p=patch[i];
        if(p.area<=0. || p.share<=0.)continue;
        const double assigned=.28*work*p.share/weights;
        const double cost=metal.specific_work()*metal.density*p.wall;
        const double area=p.area*saturate(1.-cost*p.area/(2.*assigned));
        if(area<=0.)continue;
        Opening next{p.point,std::min(p.radius,std::sqrt(area/pi))};
        auto& tears=line_tears_[i];
        const auto found=std::find_if(tears.begin(),tears.end(),[&](const Opening& old){
            const double reach=old.radius+next.radius;
            return (old.center-next.center).squared()<reach*reach;
        });
        // Re-contacting an open cut does not duplicate its area.
        if(found==tears.end())tears.push_back(next);
        else if(next.radius>found->radius)*found=next;
        double total=0.;
        for(const auto& tear:tears)total+=tear.radius*tear.radius;
        if(total>=p.radius*p.radius)tears.assign(1,{next.center,p.radius});
    }
    return weights;
}
void Structure::reliability(unsigned seed,int mode) {
    const double exposure_per_hour[]={0.,.000044,.92,24.};
    hazard_rate_=exposure_per_hour[std::clamp(mode,0,3)]/3600.;
    std::mt19937 gen(seed);
    for(auto& unit:equipment_){
        const double draw=(double(gen())+.5)/4294967296.;
        unit.threshold=-std::log(draw);
    }
}
void Structure::damage_equipment(int id,Vec hit,double radius,double work){
    if(work<1.)return;
    work-=damage_engine_runs(id,hit,radius,work);
    const auto& part=parts_[id];
    const auto matter=section_material(spec_,id);
    // Nearby installations share a bounded fraction of the local plastic
    // work. Their mass is included in their parent, not added a second time.
    double denominator=1.;
    auto weight=[&](const Installation& item){
        const auto d=hit-material_point(id,item.center);
        const Vec gap{std::max(0.,std::abs(d.x)-item.half.x),std::max(0.,std::abs(d.y)-item.half.y),
                      std::max(0.,std::abs(d.z)-item.half.z)};
        const double range=radius+std::min(.13,item.half.length()*.36);
        return 1./std::pow(1.+gap.squared()/(range*range),2.);
    };
    for(const auto& item:equipment_)if(item.fit->carrier==id)denominator+=weight(*item.fit);
    denominator=damage_lines(id,hit,radius,work,denominator);
    for(auto& item:equipment_)if(item.fit->carrier==id){
        const auto& fit=*item.fit;
        const auto h=fit.half;
        const double mass=fit.mass_kg>0.?fit.mass_kg:std::max(.8,std::min(part.mass*.22,8.*h.x*h.y*h.z*485.));
        const double ductile=fit.key.starts_with("tank")?.24:fit.key.starts_with("hydraulic")?.63:.45;
        double budget=.28*work*weight(fit)/denominator;
        if(fit.bolt_m>0.){
            // Shearing a fastener consumes a share of the case's contact
            // work. A near miss to one support cannot break the other three.
            const double r=.5*fit.bolt_m;
            const double area=std::numbers::pi*r*r;
            const double capacity=area*220.e6*(.24*fit.bolt_m);
            const double per_pin=budget*std::min(.25,r*r/std::max(1.e-14,radius*radius));
            for(int i=0;i<4;++i){
                const Vec pin=material_point(id,fit.feet[i]);
                Vec bearing=pin;
                if(fit.wet_mount()){
                    const auto post=material_point(id,fit.sockets[i])-pin;
                    bearing+=post*saturate((hit-pin).dot(post)/std::max(post.squared(),1.e-12));
                }
                const double distance=(bearing-hit).length();
                const double cover=saturate((radius+r-distance)/(2.*r));
                const double lost=std::min(item.fasteners[i],cover*per_pin/capacity);
                item.fasteners[i]-=lost;
                budget-=lost*capacity;
            }
        }
        item.health=saturate(item.health-std::max(0.,budget)/(mass*matter.specific_work()*ductile));
        if(item.attachment()<=0.)item.health=0.;
    }
}
void Structure::age_equipment(const FlightState&) {
    for(auto& item:equipment_){
        const auto& mount=parts_[item.fit->carrier];
        if(mount.detached){item.health=0.;item.fasteners.fill(0.);continue;}
        if(item.health<=0.)continue;
        if(item.fit->bolt_m>0.){
            const double d=item.fit->bolt_m;
            const double resistance=std::numbers::pi*d*d*item.attachment()*220.e6;
            const double demand=item.fit->mass_kg*gravity*mount.load_factor;
            if(demand>resistance){
                item.fasteners.fill(0.);
                item.health=0.;
                continue;
            }
        }
        const double stress=std::min(4.,mount.stress);
        const double over=std::max(0.,mount.load_factor-1.);
        item.health=saturate(item.health-fixed_dt*(.064*mount.fire*mount.fire+
             .018*std::max(0.,stress-1.)));
        if(hazard_rate_<=0.)continue;
        const double severity=1.+stress*stress+5.*mount.fatigue+12.*mount.fire+over*over;
        item.exposure+=fixed_dt*hazard_rate_*severity;
        if(item.exposure>=item.threshold)item.health=0.;
    }
}

// The body tank fills its cells in the hull and, on a wing with a centre
// tank, the root bays of the wing box. Each cell keeps its own level.
void Structure::route_body_tank(){
    const auto& tanks=fuel_tanks(spec_);
    for(const auto& bay:tanks.bays())if(bay.tank==2)for(int side=0;side<2;++side)
        if(!parts_[RootL+side].detached)route_wet_box(side,bay);
    const auto cells=tanks.cells();
    for(const auto& cell:cells){
        if(parts_[cell.carrier].detached)continue;
        for(const auto& cut:openings_[cell.carrier]){
            auto port=chamber_wall(cell,cut);
            if(port.area_m2<=0.)continue;
            port.bay_center=cell.center;
            port.bay_half=cell.half;
            port.connected=true;
            port.chamber=int(&cell-cells.data());
            effects_.apertures.push_back(port);
        }
    }
}

void Structure::route_equipment(){
    route_engine_runs();
    if(!terminal_){
        // The pump sees a single equivalent feed section. A detached
        // carrier leaves an open end at its last connected neighbour.
        auto& area=effects_.hydraulic_opening_m2;
        for(int i=0;i<2;++i)for(const auto& cut:line_tears_[i])
            area[i]+=std::numbers::pi*cut.radius*cut.radius;
        for(const auto& run:hydraulic_runs_){
            auto& a=area[run.circuit];
            a=parts_[run.carrier].detached?run.section():std::min(a,run.section());
        }
    }
    for(const auto& unit:equipment_){
        const auto& fit=*unit.fit;
        const double h=terminal_||parts_[fit.carrier].detached?0.:unit.health;
        const auto name=fit.key;
        if(fit.chamber>=0 && std::size_t(fit.chamber)<effects_.transfer_health.size())
            effects_.transfer_health[fit.chamber]=h;
        else if(name=="radar")effects_.radar_health=h;
        else if(name=="irst")effects_.infrared_health=h;
        else if(name=="battery")effects_.battery_path[0]=h;
        else if(name=="battery2" || name=="battery3")effects_.battery_path[name.back()-'1']=h;
        else if(name=="power")effects_.distribution=h;
        else if(name.starts_with("hydraulic"))effects_.hydro_health[name.back()-'1']*=h;
        else if(name.starts_with("generator")){
            if(fit.drives)effects_.generator_health[name.back()-'1']=h;
            else for(int i=0;i<spec_.engine_count;++i)if(engine_part(i)==fit.carrier)
                effects_.generator_health[i]=h;
        }
        else if(name.starts_with("tank")){
            const int tank=name.back()-'1';
            effects_.fuel_path[tank]=h;
            // Feed hardware and an open wall fail independently. The
            // lumped structural leak is only for airframes without a fit.
            effects_.leak_kg_s[tank]=0.;
            if(terminal_)continue;
            if(tank==2){
                route_body_tank();
                continue;
            }
            if(parts_[fit.carrier].detached)continue;
            const auto old=effects_.apertures.size();
            const auto& layout=fuel_tanks(spec_);
            for(const auto& bay:layout.bays())if(bay.tank==0)route_wet_box(tank,bay);
            for(const auto& panel:layout.panels()){
                if(panel.style==WetPanel::flap){
                    route_wet_box(tank,{0,panel.inner,panel.outer,panel.front,panel.back,0.},&panel);
                }else if(panel.style==WetPanel::fixed && !parts_[WingL+tank].detached){
                    for(auto cut:openings_[WingL+tank]){
                        if(!tank)cut.center.x=-cut.center.x;
                        auto port=chamber_wall(panel.wall,cut);
                        if(port.area_m2<=0.)continue;
                        if(!tank)port.offset.x=-port.offset.x;
                        port.bay_center=panel.center(tank);
                        port.bay_half=panel.wall.half;
                        port.panel=int(&panel-layout.panels().data());
                        port.side=port.tank=tank;
                        effects_.apertures.push_back(port);
                    }
                }
            }
            if(effects_.apertures.size()>old)continue;
            for(const auto& cut:openings_[fit.carrier]){
                auto port=wet_wall(fit.center,fit.half,tank,cut);
                if(port.area_m2>0.)effects_.apertures.push_back(port);
            }
        }
    }
}
} // namespace aircombat
