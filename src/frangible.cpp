// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/frangible.hpp>
#include <aircombat/scenery.hpp>
#include <json.hpp>
#include <algorithm>
#include <cmath>
#include <fstream>
#include <mutex>
#include <numbers>
#include <stdexcept>
#include <unordered_map>

namespace aircombat {
namespace {
constexpr double pi=std::numbers::pi;
const double root3=std::sqrt(3.);
// Kelvin-Voigt damping of a bolted frame: one hundredth of critical at 10 Hz.
// The fastest modes get no more than an explicit step can follow.
constexpr double damping_s=3.e-4,bending_s=2.e-3; // 3 % at 5 Hz in bending
constexpr double longest_step=1.e-3;

Vec over(Vec a,Vec b){return {a.x/b.x,a.y/b.y,a.z/b.z};}
double part_of(Vec v,int axis){return axis==0?v.x:axis==1?v.y:v.z;}
Vec unit(int axis){return {axis==0?1.:0.,axis==1?1.:0.,axis==2?1.:0.};}
// A diagonal tensor about the member times a vector.
Vec along_across(Vec v,int axis,double along,double across){
    return v*across+unit(axis)*(part_of(v,axis)*(along-across));
}
// What is fixed together in one piece: boxes of known mass.
struct Load {
    double kg=0.;
    Vec first{};
    std::vector<std::pair<double,std::pair<Vec,Vec>>> items;
    void add(double mass,Vec centre,Vec size){
        kg+=mass;first+=centre*mass;
        items.push_back({mass,{centre,size*.5}});
    }
    Vec centre()const{return first/kg;}
    Vec tensor()const{
        Vec sum{};
        for(const auto& [m,box]:items)
            sum+=Motion::box_tensor(m,box.second)+Motion::box_tensor(3.*m,box.first-centre());
        return sum;
    }
};
} // namespace

Section Section::tube(double outer,double wall){
    const double d=outer-2.*wall;
    Section s;
    s.area=.25*pi*(outer*outer-d*d);
    s.bend=(outer*outer*outer-d*d*d)/6.;
    s.second=pi/64.*(std::pow(outer,4)-std::pow(d,4));
    s.polar=2.*s.second;
    s.outer=outer;s.wall=wall;
    return s;
}
Section Section::box(double w,double h,double t){
    const double a=w-2.*t,b=h-2.*t;
    Section s;
    s.area=w*h-a*b;
    s.bend=.25*std::min(w*h*h-a*b*b,h*w*w-b*a*a);
    s.second=std::min(w*h*h*h-a*b*b*b,h*w*w*w-b*a*a*a)/12.;
    s.polar=2.*std::pow((w-t)*(h-t),2)*t/(w+h-2.*t);
    s.outer=.5*(w+h);s.wall=t;
    return s;
}
Section Section::lattice(double side,double outer,double wall){
    Section s=tube(outer,wall);
    s.leg=s.second/(.5*outer);s.leg_second=s.second;s.side=side;
    s.bend=2.*s.area*side;
    s.second=s.area*side*side;
    s.polar=s.second;
    s.area*=4.;
    return s;
}
Section Section::brittle()const{
    // Breaks as soon as the outer fibre has its strength.
    Section s=*this;
    if(side<=0.)s.bend=second/(.5*outer);
    return s;
}
double Section::wall_for(double outer,double moment,double flow){
    const double inner=outer*outer*outer-6.*moment/flow;
    if(inner<=0.)throw std::invalid_argument("No tube of this diameter carries the moment");
    return .5*(outer-std::cbrt(inner));
}
double Section::dent(const Stock& m)const{
    // The first two legs of a lattice break between its braces, fixed at both ends.
    if(side>0.)return 2.*8.*m.flow*leg/side;
    return 4.*m.flow*wall*wall*std::sqrt(pi/3.*outer/wall);
}
double Section::hardness(const Stock& m)const{
    return dent(m)/(outer*outer*(side>0.?2.:1.));
}
double Section::stroke(const Stock& m)const{
    // The load grows with the root of the depth, so two thirds of it over the
    // stroke is the work.
    return side>0.?1.5*sever(m)/dent(m):.5*outer;
}
double Section::sever(const Stock& m)const{
    // Energy of four legs at their breaking moment. They do not yield.
    if(side>0.)return 4.*std::pow(m.flow*leg,2)*side/(6.*m.young*leg_second);
    // A ductile wall folds flat first. A brittle one cracks early on that way.
    return dent(m)*outer*std::min(1.,m.strain/.1);
}

double Joint::shear_limit()const{
    // Braces of a third of the stock of the legs, at 45 degrees, in two faces.
    if(neck.side>0.)return .118*neck.area*stock.flow;
    return 2./pi*neck.area*stock.flow/root3;
}
double Joint::twist_limit()const{
    if(neck.side>0.)return shear_limit()*neck.side;
    return neck.area*.5*(neck.outer-neck.wall)*stock.flow/root3;
}
double Joint::use()const{
    const double n=part_of(force,axis),t=part_of(moment,axis);
    const double v2=force.squared()-n*n,b2=moment.squared()-t*t;
    const auto square=[](double x){return x*x;};
    return std::sqrt(square(n/axial_limit())+std::max(0.,v2)/square(shear_limit())+
                     square(t/twist_limit())+std::max(0.,b2)/square(bend_limit()));
}
Vec Joint::stiffness()const{
    return {stock.young*body.area/length,stock.shear*.5*body.area/length,0.};
}
Vec Joint::turning()const{
    return {stock.shear*body.polar/length,stock.young*body.second/length,0.};
}

Piece& Fitting::add(Vec centre,double mass,Vec inertia,const Section& wall,const Stock& stock,
                    std::vector<std::pair<Vec,Vec>> boxes,int part){
    auto& p=pieces.emplace_back();
    p.rest=centre;
    p.body.mass=mass;p.body.inertia=inertia;
    p.dent_n=wall.dent(stock);p.stroke_m=wall.stroke(stock);p.sever_j=wall.sever(stock);p.wall_pa=wall.hardness(stock);
    Vec lo{1.e9,1.e9,1.e9},hi=-lo;
    for(const auto& [at,size]:boxes){
        auto& cell=p.cells.emplace_back();
        const Shape cube{at-centre,size*.5,part};
        for(int i=0;i<8;++i){
            const Vec q=cell.point[i]=cube.corner(i);
            lo={std::min(lo.x,q.x),std::min(lo.y,q.y),std::min(lo.z,q.z)};
            hi={std::max(hi.x,q.x),std::max(hi.y,q.y),std::max(hi.z,q.z)};
        }
        cell.fit(part);
    }
    p.middle=(lo+hi)*.5;p.half=(hi-lo)*.5;
    return p;
}

Fitting Fitting::board(){
    // native/airfield.gd draws the boxes made here: 4.09 by 1.05 m, centre 0.94 m up, on two
    // legs 3.04 m apart. Faces of 3 mm polycarbonate in an aluminium case, and
    // 12 kg for the frame inside, the lamps and the cable: an estimate, as no
    // maker gives the weight of a panel of this size. The case is 1.5 mm because
    // one of 2 mm takes 66 kN at 50 km/h, over the 58 kN of AC 150/5220-23A.
    // That limit sets the thickness here, so it does not confirm the panel.
    constexpr double width=4.09,height=1.05,deep=.189,level=.94,neck=.05,apart=1.52,sheet=.0015;
    Fitting f;
    f.kind=Kind::board;
    Load load;
    const Vec centre{0.,level,0.};
    for(const double z:{-.5,.5})load.add(width*height*.003*1200.,centre+Vec{0.,0.,z*deep},{width,height,.003});
    load.add(2.*(width+height)*deep*sheet*wrought_aluminium.density,centre,{width,height,deep});
    load.add(12.,centre,{width*.8,height*.6,deep*.5});
    Joint leg;
    leg.stock=wrought_aluminium;
    leg.body=Section::tube(.127,.0035);
    // FAA AC 150/5345-44L, 3.2.5: the legs hold 6.21 kPa on the panel and part
    // before 8.96 kPa. The neck carries the mean of the two.
    const double moment=.5*(6.21e3+8.96e3)*width*height*(level-neck)*.5;
    leg.neck=Section::tube(.127,Section::wall_for(.127,moment,leg.stock.flow));
    const double length=level-.5*height-neck;
    leg.length=length;leg.notch=.006;
    std::vector<std::pair<Vec,Vec>> boxes{{centre,{width,height,deep}}};
    for(const double x:{-apart,apart}){
        const Vec at{x,neck+.5*length,0.};
        load.add(leg.body.area*length*leg.stock.density,at,{.127,length,.127});
        boxes.push_back({at,{.127,length,.127}});
        leg.b=0;leg.at={x,neck,0.};
        f.joints.push_back(leg);
    }
    const auto shell=Section::tube(deep,sheet);
    f.add(load.centre(),load.kg,load.tensor(),shell,leg.stock,std::move(boxes),int(SolidKind::sign));
    return f;
}

Fitting Fitting::rack(int half,double level,std::array<double,3> ground){
    // Lights 2.17 m apart on one bar. Heights are above the ground in the middle.
    constexpr double pitch=2.17,lamp_kg=3.,above=.06; // AC 150/5345-45C, 3.6 and 3.9 note
    Fitting f;
    f.kind=Kind::rack;
    const int count=2*half+1;
    const double top=level-ground[1];
    const auto floor=[&](int k){
        const double s=double(k)/half;
        return std::lerp(ground[1],s<0.?ground[0]:ground[2],std::abs(s))-ground[1];
    };
    const double tallest=level-std::min({ground[0],ground[1],ground[2]});
    const auto bar=Section::box(.126,.165,.002);
    Joint post;
    post.stock=glass_fibre;
    double per_metre=0.,wide=0.,longest=1.5;
    const bool conduit=tallest<=1.,lattice=tallest>5.5;
    if(conduit){
        // Two inch conduit in a cast coupling that holds 203 N m and parts
        // before 678 N m, AC 150/5345-46F, 3.4.2.1.
        post.stock=cast_aluminium;
        wide=.0603;
        post.body=Section::tube(wide,.004);
        post.neck=Section::tube(wide,Section::wall_for(wide,.5*(203.+678.),post.stock.flow));
        post.notch=.006;
        per_metre=2.2;
    }else if(!lattice){
        // Poles of glass fibre without a coupling. Walls by the published
        // weights of Exel: 6.7 kg at 2 m, 18.1 kg at 4 m, with base and light.
        wide=tallest<=2.6?.086:.106;
        post.body=post.neck=Section::tube(wide,tallest<=2.6?.0027:.0045).brittle();
        post.notch=wide;
        per_metre=post.body.area*post.stock.density;
    }else{
        // 53 kg at 5 m and 113 kg at 12 m, the same source. Three fifths of
        // that in four legs, the rest in braces and cable: an estimate.
        wide=.5;longest=1.;
        post.body=post.neck=Section::lattice(wide-.04,.040,.006);
        post.notch=.04;
        per_metre=(113.-53.)/7.;
    }
    const double beneath=top-.163-.063;
    std::vector<int> bars(static_cast<std::size_t>(count));
    for(int k=-half;k<=half;++k){
        Load load;
        const double x=k*pitch,reach=pitch*half+.135;
        const double from=std::max(x-.5*pitch,-reach),to=std::min(x+.5*pitch,reach);
        const Vec beam{.5*(from+to),top-.163,0.},size{to-from,.126,.165},head{x,top-.067,0.},lamp{.266,.19,.26};
        load.add(bar.area*(to-from)*wrought_aluminium.density,beam,size);
        load.add(lamp_kg,head,lamp);
        std::vector<std::pair<Vec,Vec>> boxes{{beam,size},{head,lamp}};
        const double low=floor(k)+above;
        if(conduit){
            const Vec at{x,.5*(low+beneath),0.},tube{wide,beneath-low,wide};
            load.add(per_metre*(beneath-low),at,tube);
            boxes.push_back({at,tube});
        }
        bars[std::size_t(k+half)]=int(f.pieces.size());
        f.add(load.centre(),load.kg,load.tensor(),bar,wrought_aluminium,
              std::move(boxes),int(SolidKind::light));
    }
    for(int k=-half;k<half;++k){
        Joint splice;
        splice.stock=wrought_aluminium;
        splice.body=splice.neck=bar;
        splice.axis=0;splice.length=pitch;splice.notch=bar.outer;
        splice.a=bars[std::size_t(k+half)];splice.b=splice.a+1;
        splice.at={(k+.5)*pitch,top-.163,0.};
        f.joints.push_back(splice);
    }
    for(int k=-half;k<=half;++k){
        // A lattice mast carries three to five lights.
        if(lattice && (half==1?k!=0:k%2!=0))continue;
        const double low=floor(k)+above,x=k*pitch;
        const int crown=bars[std::size_t(k+half)];
        post.a=-1;
        if(conduit){
            post.b=crown;post.at={x,low,0.};post.length=beneath-low;
            f.joints.push_back(post);
            continue;
        }
        const int parts=std::max(1,int(std::ceil((beneath-low)/longest)));
        const double size=(beneath-low)/parts;
        for(int i=0;i<=parts;++i){
            post.at={x,low+i*size,0.};
            post.length=i==0 || i==parts?.5*size+.05:size;
            if(i<parts){
                const Vec at{x,low+(i+.5)*size,0.},tube{wide,size,wide};
                Load load;
                // The stock of a tube is at its wall.
                load.add(per_metre*size,at,{wide*1.2,size,wide*1.2});
                f.add(at,load.kg,load.tensor(),post.body,post.stock,{{at,tube}},int(SolidKind::light));
            }
            post.b=i<parts?int(f.pieces.size())-1:crown;
            f.joints.push_back(post);
            post.a=post.b;
        }
    }
    return f;
}

Fitting Fitting::cone(const Stock& pole){
    // native/wind_cones.gd draws the same: a pole of 114 mm to 5.3 m, the
    // swivel above it and four lights on arms. It stands on the strip, where
    // Annex 14, 9.9, wants nothing that does not break. Exel makes its wind
    // cone masts for that place of glass fibre, as lattices tested to AC
    // 150/5345-45C; here the same material is one tube, and its wall is an
    // estimate. An aluminium pole with a neck for 1.5 times the 4,340 N m of AC
    // 150/5345-27F takes 105 kN at 50 km/h and would not do.
    constexpr double outer=.114,foot=.05,bend=2.9,swivel=5.3,reach=1.55;
    Fitting f;
    f.kind=Kind::cone;
    Joint j;
    j.stock=pole;
    j.body=Section::tube(outer,.0045);
    if(pole.strain<.01)j.body=j.body.brittle();
    const double whole=j.body.area*pole.density;
    const auto wall=j.body;
    for(const auto& [from,to]:{std::pair{foot,bend},std::pair{bend,swivel}}){
        const Vec at{0.,.5*(from+to),0.},size{outer,to-from,outer};
        Load load;
        load.add(whole*(to-from),at,{outer*1.2,to-from,outer*1.2});
        f.add(at,load.kg,load.tensor(),wall,pole,{{at,size}},int(SolidKind::light));
    }
    // A published set of this size weighs 95 kg with a steel pole, hinge and
    // anchors. 25 kg of that for swivel, hoops, cloth, arms and lights: an estimate.
    Load head;
    std::vector<std::pair<Vec,Vec>> boxes;
    const Vec shaft{0.,.5*(swivel+6.8),0.};
    head.add(6.,shaft,{.06,6.8-swivel,.06});
    head.add(8.,{0.,swivel,0.},{.9,.9,.9});
    boxes.push_back({shaft,{.06,6.8-swivel,.06}});
    for(int k=0;k<4;++k){
        const double turn=2.*pi*(k+.5)/4.,c=std::cos(turn),s=std::sin(turn);
        const Vec lamp{reach*c,6.75-.015,reach*s};
        head.add(1.25,lamp,{.19,.15,.19});
        head.add(1.5,{.5*reach*c,6.8,.5*reach*s},{reach*std::abs(c),.04,reach*std::abs(s)});
        boxes.push_back({lamp,{.19,.15,.19}});
        // The arm in three short boxes along its slant.
        for(const double r:{.3,.75,1.2})boxes.push_back({{r*c,6.8,r*s},{.45*std::abs(c),.04,.45*std::abs(s)}});
    }
    const auto stem=Section::tube(.06,.004);
    f.add(head.centre(),head.kg,head.tensor(),stem,wrought_aluminium,std::move(boxes),int(SolidKind::light));
    j.neck=j.body;j.notch=outer;
    j.a=-1;j.b=0;j.at={0.,foot,0.};j.length=.5*(bend-foot);
    f.joints.push_back(j);
    j.a=0;j.b=1;j.at={0.,bend,0.};j.length=.5*(swivel-foot);
    f.joints.push_back(j);
    j.stock=wrought_aluminium;
    j.body=j.neck=stem;j.notch=.06;
    j.a=1;j.b=2;j.at={0.,swivel,0.};j.length=.5*(6.8-swivel);
    f.joints.push_back(j);
    return f;
}

namespace {
// Two inch conduit in a cast coupling that holds 203 N m and parts before
// 678 N m, AC 150/5345-46E, 3.4.2.1, the mean of the two. Edge lights and, by
// AC 150/5345-28H, 3.2.3.1 and 4.7, the legs of a PAPI stand on the same one.
Joint coupling(){
    Joint j;
    j.stock=cast_aluminium;
    j.body=Section::tube(.0603,.004);
    j.neck=Section::tube(.0603,Section::wall_for(.0603,.5*(203.+678.),j.stock.flow));
    j.notch=.006;
    return j;
}
}

Fitting Fitting::edge(){
    // 0.27 m high, where the same circular allows 0.356 m. The stem is an
    // aluminium conduit, the head 2.5 kg of casting, glass and lamp: an
    // estimate. The coupling sits 30 mm up, no more than 38 mm is allowed.
    constexpr double low=.03,top=.1765,head=.091,wide=.121;
    Fitting f;
    f.kind=Kind::edge;
    Joint j=coupling();
    j.b=0;j.at={0.,low,0.};j.length=top-low;
    Load load;
    const Vec stem{0.,.5*(low+top),0.},tube{.0603,top-low,.0603},lamp{0.,top+.5*head,0.},size{wide,head,wide};
    load.add(j.body.area*(top-low)*wrought_aluminium.density,stem,tube);
    load.add(2.5,lamp,size);
    f.add(load.centre(),load.kg,load.tensor(),j.body,wrought_aluminium,{{stem,tube},{lamp,size}},int(SolidKind::light));
    f.joints.push_back(j);
    return f;
}

Fitting Fitting::slope(){
    // A light unit weighs 45 kg at most and is no higher than 1 m, AC
    // 150/5345-28H, 3.2.2. 35 kg, 1 m wide and deep, and a case of 2 mm are
    // estimates. Three legs, the least that 3.2.3.1 allows, two in front.
    constexpr double wide=1.,tall=.34,deep=.96,low=.05,top=.49,sheet=.002;
    Fitting f;
    f.kind=Kind::slope;
    Joint j=coupling();
    Load load;
    const Vec centre{0.,top+.5*tall,0.},size{wide,tall,deep};
    load.add(35.,centre,size);
    std::vector<std::pair<Vec,Vec>> boxes{{centre,size}};
    j.b=0;j.length=top-low;
    for(const Vec at:{Vec{-.38,low,.36},Vec{.38,low,.36},Vec{0.,low,-.36}}){
        const Vec middle{at.x,.5*(low+top),at.z},tube{.0603,top-low,.0603};
        load.add(j.body.area*(top-low)*wrought_aluminium.density,middle,tube);
        boxes.push_back({middle,tube});
        j.at=at;
        f.joints.push_back(j);
    }
    f.add(load.centre(),load.kg,load.tensor(),Section::tube(tall,sheet),wrought_aluminium,std::move(boxes),int(SolidKind::light));
    return f;
}

void Fitting::stand(Geo at,double heading_deg){
    foot=at;
    axes=Frame(heading_deg,0.,0.);
    for(auto& p:pieces){
        p.body.basis=axes;
        p.body.velocity=p.body.omega={};
        p.place=axes.world(p.rest);
        p.body.pos=p.place.added_to(foot);
    }
    settle();
}
double Fitting::mass()const{
    double kg=0.;
    for(const auto& p:pieces)kg+=p.body.mass;
    return kg;
}
double Fitting::height()const{
    double top=0.;
    for(const auto& p:pieces)top=std::max(top,p.rest.y+p.middle.y+p.half.y);
    return top;
}
Vec Fitting::momentum()const{
    Vec sum{};
    for(const auto& p:pieces)sum+=p.body.velocity*p.body.mass;
    return sum;
}
double Fitting::kinetic()const{
    double sum=0.;
    for(const auto& p:pieces)sum+=p.body.kinetic_energy();
    return sum;
}
double Fitting::potential()const{
    double sum=0.;
    for(const auto& p:pieces)sum+=p.body.mass*gravity*(p.place.y-p.rest.y);
    return sum;
}
namespace {
double stored(const Joint& j){
    const auto k=j.stiffness(),c=j.turning();
    return .5*(j.force.dot(along_across(j.force,j.axis,1./k.x,1./k.y))+
               j.moment.dot(along_across(j.moment,j.axis,1./c.x,1./c.y)));
}
}
double Fitting::elastic()const{
    double sum=0.;
    for(const auto& j:joints)if(!j.parted)sum+=stored(j);
    return sum;
}

void Fitting::settle(){
    for(auto& p:pieces)p.tied=false;
    for(bool again=true;again;){
        again=false;
        for(const auto& j:joints){
            if(j.parted)continue;
            const bool a=j.a<0 || pieces[j.a].tied;
            if(a && !pieces[j.b].tied)pieces[j.b].tied=again=true;
            else if(!a && pieces[j.b].tied)pieces[j.a].tied=again=true;
        }
    }
    // No mode is faster than twice the sum of the springs at one piece over
    // its own mass and moments. An explicit step is stable up to 2/omega.
    std::vector<Vec> shift(pieces.size()),turn(pieces.size()),bend(pieces.size());
    for(const auto& j:joints){
        if(j.parted)continue;
        const auto k=j.stiffness(),c=j.turning();
        const double most=std::max(k.x,k.y);
        for(const int i:{j.a,j.b})if(i>=0){
            const Vec r=j.at-pieces[i].rest;
            shift[i]+=Vec{most,most,most};
            bend[i]+=along_across({1.,1.,1.},j.axis,c.x,c.y);
            turn[i]+=along_across({1.,1.,1.},j.axis,c.x,c.y)+
                Vec{r.squared()-r.x*r.x,r.squared()-r.y*r.y,r.squared()-r.z*r.z}*most;
        }
    }
    double fastest=0.,bending=0.;
    for(std::size_t i=0;i<pieces.size();++i){
        const auto& body=pieces[i].body;
        const Vec w=over(turn[i],body.inertia);
        fastest=std::max(fastest,2.*(shift[i].x/body.mass+std::max({w.x,w.y,w.z})));
        const Vec v=over(bend[i],body.inertia);
        bending=std::max(bending,2.*std::max({v.x,v.y,v.z}));
    }
    const double omega=std::sqrt(fastest);
    step_=std::min(longest_step,.3/std::max(1.,omega));
    damping_=std::min(damping_s,.3/std::max(1.,omega));
    bending_=std::clamp(.3/(std::max(1.,bending)*step_),damping_,bending_s);
}
void Fitting::part(Joint& j){
    ledger.released_j+=stored(j);
    j.parted=true;
    j.force=j.moment={};
    settle();
}

void Fitting::links(double h){
    // All of them see the speeds at the start of the step. One after another,
    // each would work on the kick of the last, and that feeds the vibration.
    struct Pull {Vec push,couple,ra,rb,slip,turn,damper,brake;};
    static thread_local std::vector<Pull> pulls;
    pulls.assign(joints.size(),{});
    const auto relative=[&](const Joint& j,const Frame& frame,Vec ra,Vec rb,Vec& turn){
        const auto& b=pieces[j.b].body;
        const Vec wb=b.basis.world(b.omega);
        if(j.a<0){turn=frame.body(wb);return frame.body(b.velocity+wb.cross(rb));}
        const auto& a=pieces[j.a].body;
        const Vec wa=a.basis.world(a.omega);
        turn=frame.body(wb-wa);
        return frame.body(b.velocity+wb.cross(rb)-a.velocity-wa.cross(ra));
    };
    for(std::size_t i=0;i<joints.size();++i){
        auto& j=joints[i];
        if(j.parted)continue;
        auto& q=pulls[i];
        const auto& b=pieces[j.b];
        const auto* a=j.a<0?nullptr:&pieces[j.a];
        const Frame& frame=a?a->body.basis:axes;
        const Vec pb=b.place+b.body.basis.world(j.at-b.rest);
        const Vec pa=a?a->place+frame.world(j.at-a->rest):axes.world(j.at);
        // The pair acts at one point, so that no moment appears from nowhere.
        const Vec p=(pa+pb)*.5;
        q.rb=p-b.place;
        if(a)q.ra=p-a->place;
        q.slip=relative(j,frame,q.ra,q.rb,q.turn);
        const auto k=j.stiffness(),c=j.turning();
        const Vec pull=along_across(q.slip,j.axis,k.x,k.y),twist=along_across(q.turn,j.axis,c.x,c.y);
        j.force-=pull*h;
        j.moment-=twist*h;
        if(const double use=j.use();use>1.){
            // The neck flows. What the springs give up is its plastic travel.
            const double keep=1./use;
            const Vec df=j.force*(1.-keep),dm=j.moment*(1.-keep);
            j.force*=keep;j.moment*=keep;
            const Vec slid=along_across(df,j.axis,1./k.x,1./k.y),bent=along_across(dm,j.axis,1./c.x,1./c.y);
            const double work=j.force.dot(slid)+j.moment.dot(bent);
            j.plastic_j+=work;
            ledger.plastic_j+=work;
            const double limit=j.stock.strain*j.notch,radius=.5*(j.neck.outer+j.neck.side);
            const double n=part_of(slid,j.axis),t=part_of(bent,j.axis);
            const double stretch=(std::abs(n)+radius*std::sqrt(std::max(0.,bent.squared()-t*t)))/limit;
            const double shear=(std::sqrt(std::max(0.,slid.squared()-n*n))+radius*std::abs(t))/(limit*root3);
            j.spent+=std::hypot(stretch,shear);
        }else{
            q.damper=pull*damping_;q.brake=twist*bending_;
        }
        q.push=frame.world(j.force-q.damper)*h;
        q.couple=frame.world(j.moment-q.brake)*h;
    }
    for(std::size_t i=0;i<joints.size();++i){
        const auto& j=joints[i];
        if(j.parted)continue;
        const auto& q=pulls[i];
        auto& b=pieces[j.b].body;
        b.velocity+=q.push/b.mass;
        b.omega+=over(b.basis.body(q.rb.cross(q.push)+q.couple),b.inertia);
        if(j.a<0){ledger.external+=q.push;continue;}
        auto& a=pieces[j.a].body;
        a.velocity-=q.push/a.mass;
        a.omega-=over(a.basis.body(q.ra.cross(q.push)+q.couple),a.inertia);
    }
    bool snapped=false;
    for(std::size_t i=0;i<joints.size();++i){
        auto& j=joints[i];
        if(j.parted)continue;
        const auto& q=pulls[i];
        if(q.damper.squared()>0. || q.brake.squared()>0.){
            // The work of an impulse is that over the mean of the two speeds.
            Vec turn{};
            const Vec slip=relative(j,j.a<0?axes:pieces[j.a].body.basis,q.ra,q.rb,turn);
            ledger.damped_j+=.5*h*(q.damper.dot(q.slip+slip)+q.brake.dot(q.turn+turn));
        }
        snapped|=j.spent>=1.;
    }
    if(snapped)for(auto& j:joints)if(!j.parted && j.spent>=1.)part(j);
}

void Fitting::push(int piece,Vec at,Vec impulse){
    auto& p=pieces.at(std::size_t(piece));
    const Vec arm=p.body.basis.body(axes.world(at)-p.place),j=axes.world(impulse);
    const Vec before=p.body.point_velocity(arm);
    p.body.apply(arm,j);
    ledger.received+=j;
    ledger.received_j+=.5*j.dot(before+p.body.point_velocity(arm));
    disturbed=true;resting=false;quiet_=0.;
}
double Piece::across(Vec at)const{
    double least=half.length();
    for(const auto& cell:cells){
        const Vec d=at-cell.bounds.center,h=cell.bounds.half;
        if(std::max({std::abs(d.x)-h.x,std::abs(d.y)-h.y,std::abs(d.z)-h.z})>.01)continue;
        // The middle one of the three half sides.
        least=std::min(least,std::max(std::min(h.x,h.y),std::min(std::max(h.x,h.y),h.z)));
    }
    return least;
}

bool Fitting::strike(Motion& body,const std::vector<SkinCell>& skin,double h,const Receiver& receiver){
    double reach=0.;
    for(const auto& cell:skin)reach=std::max(reach,cell.bounds.center.length()+cell.bounds.half.length());
    bool any=false;
    for(std::size_t i=0;i<pieces.size();++i){
        auto& p=pieces[i];
        const Vec gap=p.place+p.body.basis.world(p.middle)-Vec::between(foot,body.pos);
        const double spin=body.omega.length()*reach+p.body.omega.length()*p.half.length();
        const double near=reach+p.half.length()+((body.velocity-p.body.velocity).length()+spin)*h;
        if(gap.squared()>near*near)continue;
        p.body.pos=p.place.added_to(foot);
        // The wall gives way with the root of the depth already pressed in there.
        const double full=2./3.*p.dent_n*p.stroke_m,deepest=p.stroke_m*std::min(2.,std::pow(p.sever_j/full,2./3.));
        for(const auto& hit:manifold(body,skin,p.body,p.cells,h,receiver.jobs)){
            const Vec before=p.body.point_velocity(hit.arm_b),approach=body.point_velocity(hit.arm_a)-before;
            const double closing=approach.dot(hit.normal);
            if(hit.fraction>1. || closing<=.01)continue;
            Blow blow{hit,approach,{},closing,std::min(h*(1.-hit.fraction),hit.duration_s),p.across(hit.arm_b)};
            auto spot=std::find_if(p.dents.begin(),p.dents.end(),[&](const Piece::Dent& d){return (d.at-hit.arm_b).squared()<.16;});
            if(spot==p.dents.end())spot=p.dents.insert(spot,{hit.arm_b});
            const double from=std::min(deepest,p.stroke_m*std::pow(spot->work_j/full,2./3.)),to=std::min(deepest,from+closing*blow.seconds);
            const double wall=to>from+1.e-9?full*(std::pow(to/p.stroke_m,1.5)-std::pow(from/p.stroke_m,1.5))/(to-from):p.dent_n*std::sqrt(to/p.stroke_m);
            double most=wall*blow.seconds;
            if(receiver.limit)most=std::min(most,receiver.limit(blow));
            if(most<=0.)continue;
            const Vec push=exchange_impulse(body,p.body,hit,.04,.294,most);
            if(push.squared()<1.e-12)continue;
            const Vec moved=p.body.point_velocity(hit.arm_b);
            blow.impulse=-push;
            blow.after=body.point_velocity(hit.arm_a)-moved;
            blow.work=std::max(0.,.5*push.dot(blow.approach+blow.after));
            if(receiver.yield){
                // The softer wall gives way more.
                blow.share=blow.work*p.wall_pa/(p.wall_pa+std::max(1.,receiver.yield(blow)));
            }
            ledger.received+=push;
            ledger.received_j+=.5*push.dot(before+moved);
            ledger.crushed_j+=blow.work-blow.share;
            spot->work_j+=blow.work-blow.share;
            any=disturbed=true;
            resting=false;quiet_=0.;
            if(receiver.take)receiver.take(blow);
            if(spot->work_j<p.sever_j)continue;
            // Cut through. What is behind is whole, and a member parts at the
            // joint next to the blow. A panel has a hole and stays on its legs.
            spot->work_j=0.;
            if(kind==Kind::board || kind==Kind::slope)continue;
            Joint* next=nullptr;
            double least=1.e9;
            for(auto& j:joints)if(!j.parted && (j.a==int(i) || j.b==int(i))){
                const double d=(j.at-p.rest-hit.arm_b).squared();
                if(d<least){least=d;next=&j;}
            }
            if(next)part(*next);
        }
    }
    return any;
}

void Fitting::advance(double h,const Surroundings& around){
    if(!disturbed || resting)return;
    const int steps=std::max(1,int(std::ceil(h/step_-1.e-9)));
    const double dt=h/steps;
    struct Below {bool close=false;Floor floor{};Vec from{};};
    std::vector<Below> below(pieces.size());
    for(std::size_t i=0;i<pieces.size();++i){
        auto& p=pieces[i];
        const double reach=p.middle.length()+p.half.length();
        p.body.pos=p.place.added_to(foot);
        if(around.ground && p.place.y<reach+p.body.velocity.length()*h+2.){
            below[i]={true,around.ground(p.body.pos),p.place};
        }
        if(around.air && !p.tied){
            const auto [wind,density]=around.air(p.body.pos);
            const double had=p.body.kinetic_energy();
            const Vec moved=p.body.velocity*p.body.mass;
            const Vec area{p.half.y*p.half.z*.5,p.half.x*p.half.z*.5,p.half.x*p.half.y*.5};
            for(int k=0;k<8;++k)airflow(p.body,Shape{p.middle,p.half,0}.corner(k),area,wind,density,h);
            ledger.air_j+=had-p.body.kinetic_energy();
            ledger.external+=p.body.velocity*p.body.mass-moved;
        }
    }
    for(int n=0;n<steps;++n){
        links(dt);
        for(std::size_t i=0;i<pieces.size();++i){
            auto& p=pieces[i];
            if(p.sunk)continue;
            p.body.velocity.y-=gravity*dt;
            ledger.external.y-=p.body.mass*gravity*dt;
            if(below[i].close){
                const auto floor=below[i].floor.shifted(p.place-below[i].from);
                p.body.pos.alt=foot.alt+p.place.y;
                if(floor.water){
                    // Open tubes and frames of metal fill and go down.
                    const double under=floor.elevation-p.body.pos.alt;
                    if(under>2.+p.half.length() && !p.tied){
                        ledger.ground_j+=p.body.kinetic_energy();
                        ledger.external-=p.body.velocity*p.body.mass;
                        p.body.velocity=p.body.omega={};
                        p.sunk=true;
                    }else if(under>0.){
                        const double had=p.body.kinetic_energy();
                        const Vec moved=p.body.velocity*p.body.mass;
                        const Vec area{p.half.y*p.half.z*.5,p.half.x*p.half.z*.5,p.half.x*p.half.y*.5};
                        for(int k=0;k<8;++k)airflow(p.body,Shape{p.middle,p.half,0}.corner(k),area,{},1000.,dt);
                        ledger.ground_j+=had-p.body.kinetic_energy();
                        ledger.external+=p.body.velocity*p.body.mass-moved;
                    }
                }else for(int k=0;k<8;++k){
                    const auto patch=strike_floor(p.body,floor,Shape{p.middle,p.half,0}.corner((k+n)%8),
                                                  p.half.x*p.half.z*.47,p.half.y*1.2,dt);
                    ledger.external+=patch.impulse;
                    ledger.ground_j+=patch.dissipated;
                }
            }
            p.place+=p.body.velocity*dt;
            p.body.turn(dt);
        }
    }
    double liveliest=0.;
    for(auto& p:pieces){
        p.body.pos=p.place.added_to(foot);
        if(!p.sunk)liveliest=std::max(liveliest,p.body.velocity.length()+p.body.omega.length()*p.half.length());
    }
    // At rest when nothing has gone anywhere for half a second. The contact
    // with the ground goes on shivering by some millimetres a second.
    quiet_=liveliest<.2?quiet_+h:0.;
    if(quiet_<=0.)return;
    bool moved=quiet_<=h;
    for(const auto& p:pieces)moved|=(p.place-p.was).squared()>1.e-4 || p.body.basis.body(p.ahead).z<.9999 || p.body.basis.body(p.above).y<.9999;
    if(moved){
        quiet_=h;
        for(auto& p:pieces){p.was=p.place;p.ahead=p.body.basis.world({0.,0.,1.});p.above=p.body.basis.world({0.,1.,0.});}
    }else if(quiet_>.5){
        resting=true;
        for(auto& p:pieces){
            ledger.ground_j+=p.body.kinetic_energy();
            ledger.external-=p.body.velocity*p.body.mass;
            p.body.velocity=p.body.omega={};
        }
    }
}

namespace {
// native/airfield.gd puts the same lights at the same places.
constexpr double edge_pitch_m=52.,edge_offset_m=1.43,slope_offset_m=15.8,slope_pitch_m=9.;
}
struct Fittings::Table {
    struct Strip {
        std::vector<int> sites; // in the order of their places along the strip
        double reach=0.;        // of the largest of them about its middle
        double south=90.,north=-90.,west=180.,east=-180.;
    };
    std::vector<Site> sites;
    std::vector<Strip> strips;
    explicit Table(const std::string& guide){
        const auto read=[&](const char* name){
            std::ifstream in(guide+name);
            return in?nlohmann::json::parse(in):nlohmann::json::object();
        };
        const auto approach=read("approach.json"),cones=read("wind-cones.json");
        strips.resize(runways().size());
        for(int i=0;i<int(strips.size());++i){
            const auto& r=runways()[i];
            auto& strip=strips[i];
            const auto add=[&](Site s){
                s.strip=i;
                const auto at=r.point(s.along,s.across);
                strip.south=std::min(strip.south,at.lat);strip.north=std::max(strip.north,at.lat);
                strip.west=std::min(strip.west,at.lon);strip.east=std::max(strip.east,at.lon);
                strip.sites.push_back(int(sites.size()));
                strip.reach=std::max(strip.reach,std::hypot(s.spread,.5*s.height));
                sites.push_back(s);
            };
            if(const auto* signs=distance_signs(r))for(int k=0;k<5;++k)
                add({Fitting::Kind::board,i,k,signs->at[k],signs->side*(.5*r.width_m+sign_offset_m),0.,1.47,2.05});
            const std::string key=std::string(r.airport)+"-"+std::string(r.number);
            if(approach.contains(key)){
                int end=0;
                for(const auto& profile:approach.at(key)){
                    int k=0;
                    for(const auto& row:profile.at("rows")){
                        Site s{Fitting::Kind::rack,i,1000*end+k++,0.,0.,row.at(4).get<double>(),0.,0.};
                        const double out=row.at(0).get<double>();
                        s.along=end?r.length_m+out:-out;
                        s.half=row.at(1).get<int>();
                        s.level=row.at(2).get<double>();
                        for(int side=0;side<3;++side)s.ground[side]=row.at(3+side).get<double>();
                        if(s.half<1 || s.half>40 || s.level<=s.foot)throw std::runtime_error("Invalid approach light row at "+key);
                        s.height=s.level-s.foot+.1;s.spread=2.17*s.half+.2;
                        add(s);
                    }
                    ++end;
                }
            }
            if(cones.contains(key)){
                int k=0;
                for(const auto& cone:cones.at(key))
                    add({Fitting::Kind::cone,i,k++,cone.at("at").at(0).get<double>(),cone.at("at").at(1).get<double>(),
                         cone.at("ground").at(0).get<double>(),6.85,1.65});
            }
            // Edge lights 1.43 m outside the edge, about 52 m apart.
            const int count=int(r.length_m/edge_pitch_m);
            for(int k=0;k<=count;++k)for(const int side:{0,1})
                add({Fitting::Kind::edge,i,2*k+side,r.length_m*k/count,(side?1.:-1.)*(.5*r.width_m+edge_offset_m),0.,.27,.09});
            // Four PAPI units to the left of each approach.
            for(const int end:{0,1})for(int k=0;k<4;++k){
                const double out=std::min(326.,r.length_m*.21),across=.5*r.width_m+slope_offset_m+k*slope_pitch_m;
                add({Fitting::Kind::slope,i,4*end+k,end?r.length_m-out:out,end?across:-across,0.,.83,.7});
            }
            std::ranges::stable_sort(strip.sites,{},[&](int k){return sites[std::size_t(k)].along;});
        }
    }
};

Fittings::Fittings(const std::string& guide){
    // The tables never change, and every world of a process reads the same ones.
    static std::mutex guard;
    static std::unordered_map<std::string,std::shared_ptr<const Table>> known;
    std::lock_guard lock(guard);
    auto& entry=known[guide];
    if(!entry)entry=std::make_shared<const Table>(guide);
    table_=entry;
}
int Fittings::size()const{return int(table_->sites.size());}
const Fittings::Site& Fittings::site(int index)const{return table_->sites.at(std::size_t(index));}

void Fittings::near(Geo centre,double reach,std::vector<int>& out){
    out.clear();
    const double margin=reach/95000.;
    for(std::size_t i=0;i<table_->strips.size();++i){
        const auto& strip=table_->strips[i];
        if(strip.sites.empty() || centre.lat<strip.south-margin || centre.lat>strip.north+margin ||
           centre.lon<strip.west-margin || centre.lon>strip.east+margin)continue;
        const auto& r=runways()[i];
        const auto p=r.position(centre);
        const auto along=[&](int k){return table_->sites[std::size_t(k)].along;};
        const std::size_t first=out.size();
        const double far=reach+strip.reach;
        for(auto at=std::ranges::lower_bound(strip.sites,p.north-far,{},along);at!=strip.sites.end() && along(*at)<=p.north+far;++at){
            const int k=*at;
            const auto& s=table_->sites[std::size_t(k)];
            const double all=reach+std::hypot(s.spread,.5*s.height);
            const double x=p.east-s.across,z=p.north-s.along,y=p.up-s.foot-.5*s.height;
            if(x*x+y*y+z*z>all*all)continue;
            out.push_back(k);
            if(active.contains(k))continue;
            auto f=s.kind==Fitting::Kind::board?Fitting::board():
                   s.kind==Fitting::Kind::edge?Fitting::edge():
                   s.kind==Fitting::Kind::slope?Fitting::slope():
                   s.kind==Fitting::Kind::rack?Fitting::rack(s.half,s.level,s.ground):Fitting::cone();
            f.strip=s.strip;f.row=s.row;
            f.stand(r.point(s.along,s.across,s.foot),r.heading_deg);
            active.emplace(k,std::move(f));
        }
        std::ranges::sort(out.begin()+std::ptrdiff_t(first),out.end());
    }
    // Something knocked off its place may lie near while its place is not.
    for(const auto& [k,f]:active)if(f.disturbed && std::find(out.begin(),out.end(),k)==out.end())
        for(const auto& p:f.pieces){
            const double all=reach+p.middle.length()+p.half.length();
            if(Vec::between(centre,p.body.pos).squared()>all*all)continue;
            out.push_back(k);
            break;
        }
}
void Fittings::forget(){
    // An untouched fitting has no state of its own. Building it again gives the same one.
    const auto untouched=[](const auto& f){return !f.second.disturbed;};
    if(std::count_if(active.begin(),active.end(),untouched)>32)std::erase_if(active,untouched);
}
void Fittings::advance(double h,const Fitting::Surroundings& around,bool early){
    for(auto& [k,f]:active){
        if(early){f.hasten(h,around);continue;}
        const double left=h-f.ahead;
        f.ahead=0.;
        if(left>1.e-9)f.advance(left,around);
    }
}
} // namespace aircombat
