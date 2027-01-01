// SPDX-License-Identifier: GPL-3.0-or-later
// What stands on the strip of every runway and beside every taxi lane. The
// distances are those of tools/airfield_clearance.py, which names the source.
#include "../src/shards.hpp"
#include <aircombat/airfields.hpp>
#include <aircombat/motion.hpp>
#include <aircombat/scenery.hpp>
#include <aircombat/terrain.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <fstream>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
using namespace aircombat;
using Json=nlohmann::json;
using P=std::array<double,2>; // across to the right, along

void check(bool ok,const std::string& why){if(!ok)throw std::runtime_error(why);}

// ICAO Annex 14, 1.6, 3.4.2, 3.4.3, 3.4.8 and Table 3-1, columns 11 and 13.
int number(const Runway& r){return r.length_m<800.?1:r.length_m<1200.?2:r.length_m<1800.?3:4;}
double strip(const Runway& r){return number(r)>2?140.:70.;}
double graded(const Runway& r){return number(r)>2?75.:40.;}
constexpr double beyond=60.;
double wing(double width,bool stand){
    return width<30.?(stand?16.5:20.):width<45.?(stand?22.5:26.):width<60.?(stand?40.:43.5):stand?47.5:51.;
}
// What reaches no higher than this above the strip is flush with it.
constexpr double flush=.3;

double cross(P a,P b,P c){return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0]);}
std::vector<P> hull(std::vector<P> p){
    std::sort(p.begin(),p.end());
    std::vector<P> out;
    for(int turn=0;turn<2;++turn){
        const auto first=out.size();
        for(const auto& q:p){
            while(out.size()>=first+2 && cross(out[out.size()-2],out.back(),q)<=0.)out.pop_back();
            out.push_back(q);
        }
        out.pop_back();
        std::reverse(p.begin(),p.end());
    }
    return out;
}
// Area of a convex plan inside the rectangle of a strip.
double inside(std::vector<P> p,double half,double length){
    const double limit[4]={-half,half,-beyond,length+beyond};
    for(int k=0;k<4 && !p.empty();++k){
        const double way=k%2?-1.:1.;
        std::vector<P> kept;
        for(std::size_t i=0;i<p.size();++i){
            const P a=p[i],b=p[(i+1)%p.size()];
            const double d=way*(a[k/2]-limit[k]),e=way*(b[k/2]-limit[k]);
            if(d>=0.)kept.push_back(a);
            if((d>=0.)!=(e>=0.))kept.push_back({a[0]+(b[0]-a[0])*d/(d-e),a[1]+(b[1]-a[1])*d/(d-e)});
        }
        p=std::move(kept);
    }
    double area=0.;
    for(std::size_t i=0;i<p.size();++i){
        const P a=p[i],b=p[(i+1)%p.size()];
        area+=.5*(a[0]*b[1]-b[0]*a[1]);
    }
    return std::abs(area);
}
// Whether an outline of any shape goes round a point.
bool around(const std::vector<P>& ring,P p){
    bool in=false;
    for(std::size_t i=0,j=ring.size()-1;i<ring.size();j=i++){
        const P a=ring[i],b=ring[j];
        if((a[1]>p[1])!=(b[1]>p[1]) && p[0]<(b[0]-a[0])*(p[1]-a[1])/(b[1]-a[1])+a[0])in=!in;
    }
    return in;
}
// Distance of a convex plan from a length of centre line, to either side. The
// strip of a taxiway has square ends: a lane may lead up to a terminal.
double apart(const std::vector<P>& p,P a,P b){
    const double x=b[0]-a[0],y=b[1]-a[1],n=std::hypot(x,y);
    if(n<.01)return 1.e9;
    double low=1.e9,high=-1.e9;
    const auto note=[&](P q){
        const double side=((q[0]-a[0])*y-(q[1]-a[1])*x)/n;
        low=std::min(low,side);high=std::max(high,side);
    };
    const auto along=[&](P q){return ((q[0]-a[0])*x+(q[1]-a[1])*y)/n;};
    for(std::size_t i=0;i<p.size();++i){
        const P c=p[i],d=p[(i+1)%p.size()];
        const double u=along(c),v=along(d);
        if(u>=0. && u<=n)note(c);
        for(const double end:{0.,n})if((u-end)*(v-end)<0.){
            const double t=(end-u)/(v-u);
            note({c[0]+(d[0]-c[0])*t,c[1]+(d[1]-c[1])*t});
        }
    }
    if(low>high)return 1.e9;
    return low>0.?low:high<0.?-high:0.;
}

struct Box {
    std::vector<P> plan;
    double left=1.e9,right=-1.e9,back=1.e9,front=-1.e9,low=1.e9,top=-1.e9;
    int part=0;
    bool civic=false,moving=false;
};
// Corners are given from a point of the runway's own tangent plane.
Box box(const std::array<Vec,8>& corners,Vec from,double heading,int part){
    const double sn=std::sin(heading),cs=std::cos(heading);
    Box out;
    for(const auto& corner:corners){
        const Vec p=corner+from;
        const double across=p.x*cs+p.z*sn,along=p.x*sn-p.z*cs;
        out.plan.push_back({across,along});
        out.left=std::min(out.left,across);out.right=std::max(out.right,across);
        out.back=std::min(out.back,along);out.front=std::max(out.front,along);
        out.low=std::min(out.low,double(p.y));out.top=std::max(out.top,double(p.y));
    }
    out.plan=hull(std::move(out.plan));
    out.part=part;
    return out;
}
bool same(const Box& a,const Box& b){
    return std::abs(a.left-b.left)<.6 && std::abs(a.right-b.right)<.6 && std::abs(a.back-b.back)<.6
        && std::abs(a.front-b.front)<.6;
}
std::string place(const Box& b){
    const auto n=[](double v){return std::to_string(int(std::lround(v)));};
    return n(b.left)+".."+n(b.right)+" m across, "+n(b.back)+".."+n(b.front)+" m along, "+n(b.top)+" m high";
}

// Houses of the public map that do stand on the graded part of a strip. Each
// was compared with the footprint there. The edge of the runway and the width
// agree with the published ones, so neither the house nor the strip is moved.
struct Mapped {const char* field;double across,along;const char* way;};
constexpr Mapped mapped[]={
    {"RCLY",-45.4,-43.5,"w535275937"},
    {"RCLY",-45.5,324.7,"w535275952"},
    {"RCLY",-43.4,652.1,"w535274685"},
    {"VHSK",-68.1,19.8,"w831769381"}, // the public toilet of a village
};
}

int main(int argc,char** argv)try{
    const std::string root=argc>1?argv[1]:"data",city=root+"/city/";
    const bool list=argc>2;
    Terrain ground(root+"/terrain/strait.acd");
    Scenery scene(root+"/fdm",1,ground.city());
    const auto sites=Json::parse(std::ifstream(city+"landmarks.json")).at("sites");
    std::vector<std::ifstream> shards;
    for(const auto& path:detail::shard_paths(city,"landmarks.lmk"))shards.emplace_back(path,std::ios::binary);
    std::map<std::string,std::vector<std::vector<P>>> halls;
    const auto plans=Json::parse(std::ifstream(root+"/../tools/airfield_plans.json")).at("strips");
    for(const auto& [key,plan]:plans.items())
        if(plan.contains("halls"))for(const auto& hall:plan.at("halls")){
            const auto v=hall.at("footprint").get<std::vector<double>>();
            auto& ring=halls[key].emplace_back();
            for(std::size_t i=0;i+1<v.size();i+=2)ring.push_back({v[i+1],v[i]});
        }
    const auto places=Json::parse(std::ifstream(root+"/airfield-guide/wind-cones.json"));
    std::map<std::string,int> banded;
    int cones=0;
    double wake=10.,uneven=0.,sunk=0.;
    int faults=0,lanes=0,houses=0,terminals=0,rolling=0,signs=0;
    const auto fault=[&](const std::string& text){++faults;std::cout<<"FAULT "<<text<<'\n';};
    std::set<std::string> seen;
    double tightest=1.e9;
    for(const auto& r:runways()){
        const std::string airport(r.airport),name=airport+"-"+std::string(r.number);
        const double heading=r.heading_deg*std::numbers::pi/180.,length=r.length_m,reach=strip(r)+60.;
        std::vector<Box> boxes;
        // The terminals and their aprons, with what stands there on wheels.
        struct Lane {std::vector<P> way;bool stand;};
        std::vector<Lane> ways;
        std::vector<std::vector<P>> paved;
        for(const auto& site:sites){
            const Geo origin{site.at("lat"),site.at("lon"),site.at("base")};
            if(std::abs(origin.lat-r.threshold.lat)>.09 || std::abs(origin.lon-r.threshold.lon)>.09)continue;
            const Vec from=Vec::between(r.threshold,origin);
            const auto count=site.at("solids").at(1).get<std::size_t>();
            std::vector<char> moves(count,0);
            for(const char* kind:{"moving","parked"})if(site.contains(kind))for(const auto& run:site.at(kind))
                for(std::size_t i=0;i<run.at(1).get<std::size_t>();++i)moves.at(run.at(0).get<std::size_t>()+i)=1;
            auto& file=shards.at(site.value("part",0U));
            file.seekg(site.at("solids").at(0).get<std::streamoff>());
            for(std::size_t i=0;i<count;++i){
                std::array<float,24> v;
                check(bool(file.read(reinterpret_cast<char*>(v.data()),sizeof v)),"short archive");
                std::array<Vec,8> corners;
                for(int k=0;k<8;++k)corners[k]={v[k*3],v[k*3+1],v[k*3+2]};
                auto b=box(corners,from,heading,int(SolidKind::footprint));
                b.civic=true;b.moving=moves[i];
                boxes.push_back(std::move(b));
            }
            const auto level=[&](double x,double z)->P{
                const Vec p=from+Vec{x,0.,z};
                return {p.x*std::cos(heading)+p.z*std::sin(heading),p.x*std::sin(heading)-p.z*std::cos(heading)};
            };
            if(airport!="YIXU")for(const auto& area:site.at("clear")){
                auto& ring=paved.emplace_back();
                for(const auto& p:area)ring.push_back(level(p.at(0),p.at(1)));
            }
            if(site.contains("lanes"))for(const auto& lane:site.at("lanes")){
                auto& next=ways.emplace_back();
                next.stand=lane.at(0).get<int>();
                for(std::size_t i=1;i+1<lane.size();i+=2)next.way.push_back(level(lane.at(i),lane.at(i+1)));
            }
        }
        if(airport=="YIXU"){
            // The lane, its links and the apron of the training yard, as pavement.gdshader paints them.
            const double entry=std::clamp(.035*length,61.,93.);
            ways.push_back({{{133.,entry},{133.,length-entry}},false});
            for(int k=0;k<5;++k){
                const double u=entry+(length-2.*entry)*.25*k;
                ways.push_back({{{.5*r.width_m,u},{133.,u}},false});
            }
        }
        const auto civic=boxes.size();
        // Everything that stops an aircraft there, whatever archive it is from.
        std::set<std::array<int,6>> once;
        std::vector<SkinCell> cells;
        const auto take=[&](double at){
            for(const auto& cell:cells){
                auto b=box(cell.point,{at*std::sin(heading),0.,-at*std::cos(heading)},heading,cell.bounds.part);
                if(b.plan.size()<3)continue;
                const auto n=[](double v){return int(std::lround(v*5.));};
                if(!once.insert({b.part,n(b.left),n(b.right),n(b.back),n(b.front),n(b.top)}).second)continue;
                if(b.part==int(SolidKind::footprint) && std::any_of(boxes.begin(),boxes.begin()+std::ptrdiff_t(civic),
                    [&](const Box& a){return same(a,b);}))continue;
                boxes.push_back(std::move(b));
            }
        };
        cells=Scenery::airport(r);
        take(0.);
        for(double at=-200.;at<length+300.;at+=250.){
            auto p=r.point(at);
            p.alt=r.threshold.alt;
            scene.nearby(p,reach+160.,cells);
            std::erase_if(cells,[](const SkinCell& c){
                return c.bounds.part==int(SolidKind::sign) || c.bounds.part==int(SolidKind::hangar);});
            take(at);
        }
        const double gap=graded(r),all=strip(r);
        // The runways of one field share its lanes.
        double widest=0.;
        for(const auto& other:runways())if(other.airport==r.airport)widest=std::max(widest,other.width_m);
        for(const auto& b:boxes){
            if(b.top<flush)continue;
            const auto kind=SolidKind(b.part);
            if(inside(b.plan,all,length)>.05){
                const bool near=inside(b.plan,gap,length)>.05;
                if(list)std::cout<<name<<(near?" graded ":" strip ")<<b.part<<(b.civic?" civic ":" ")<<(b.moving?"moving ":"")<<place(b)<<'\n';
                const double across=.5*(b.left+b.right),along=.5*(b.back+b.front);
                // The distance signs belong there. sign_clearance holds them to their own standard.
                if(kind==SolidKind::sign){
                    if(along<0. || along>length)fault(name+" has a panel on its strip, "+place(b));
                }else if(b.moving){
                    ++rolling;
                    if(near)fault(name+" has a vehicle on the graded strip, "+place(b));
                }else if(b.civic){
                    // Only the hall itself may come nearer, and only where it was mapped.
                    bool hall=false;
                    if(halls.contains(name))for(const auto& ring:halls.at(name)){
                        double x0=1.e9,x1=-1.e9,y0=1.e9,y1=-1.e9;
                        for(const auto& p:ring){x0=std::min(x0,p[0]);x1=std::max(x1,p[0]);y0=std::min(y0,p[1]);y1=std::max(y1,p[1]);}
                        hall|=b.left>x0-3.5 && b.right<x1+3.5 && b.back>y0-3.5 && b.front<y1+3.5;
                    }
                    if(near || !hall)fault(name+" has a fitted structure on its strip, "+place(b));
                    else ++terminals;
                }else if(kind==SolidKind::infill || kind==SolidKind::light || kind==SolidKind::tower || kind==SolidKind::hangar){
                    fault(name+" has an estimated structure on its strip, "+place(b));
                }else if(near){
                    const auto known=std::find_if(std::begin(mapped),std::end(mapped),[&](const Mapped& m){
                        return airport==m.field && std::hypot(across-m.across,along-m.along)<3.;});
                    if(known==std::end(mapped))fault(name+" has something on the graded strip, "+place(b));
                    else seen.insert(known->way);
                }else ++houses;
            }
            if(kind==SolidKind::sign){
                // The barrier of the training yard stands behind its end.
                if(const double along=.5*(b.back+b.front);along<0. || along>length)continue;
                ++signs;
                const double across=.5*(b.left+b.right),along=.5*(b.back+b.front);
                // Annex 14, table 5-5: 11 m from the edge of a taxiway, whose half width is 10 m at most.
                for(const auto& lane:ways)for(std::size_t i=1;i<lane.way.size();++i)
                    if(const double d=apart(b.plan,lane.way[i-1],lane.way[i]);d<20.9)
                        fault(name+" has a distance sign "+std::to_string(d)+" m from a taxi lane, "+place(b));
                for(const auto& ring:paved)if(around(ring,{across,along}) || around(ring,{b.left,along}) || around(ring,{b.right,along}))
                    fault(name+" has a distance sign on an apron, "+place(b));
                for(const auto& a:boxes)if(a.part!=b.part && a.top>=flush && a.left<b.right+1. && a.right>b.left-1. && a.back<b.front+1. && a.front>b.back-1.)
                    fault(name+" has a distance sign in something, "+place(a));
                const auto p=r.point(along,across);
                const double off=std::abs(ground.surface(p.lat,p.lon)-r.threshold.alt);
                sunk=std::max(sunk,off);
                if(off>.3)fault(name+" has a distance sign "+std::to_string(off)+" m off the ground, "+place(b));
                continue;
            }
            // Vehicles and parked aircraft belong between the stands, not beside a taxiway.
            for(const auto& lane:ways)if(!(b.moving && lane.stand))for(std::size_t i=1;i<lane.way.size();++i){
                const double least=wing(widest,lane.stand),d=apart(b.plan,lane.way[i-1],lane.way[i]);
                if(d>=least){if(!lane.stand)tightest=std::min(tightest,d-least);continue;}
                // Another airport's runway cannot share a lane, but two runways of one do.
                fault(name+(lane.stand?" stand lane":" taxiway")+" passes "+std::to_string(d)+" m from "+(b.moving?"a vehicle, ":"a structure, ")+std::to_string(b.part)+(b.civic?" civic ":" ")+place(b));
            }
        }
        lanes+=int(ways.size());
        // Wind direction indicators, 5.1.1: off the graded ground of every
        // strip, clear of the lanes and out of the wake of what stands around.
        for(const auto& cone:places.at(name)){
            const double along=cone.at("at").at(0),across=cone.at("at").at(1);
            const auto level=cone.at("ground").get<std::vector<double>>();
            const bool band=level.size()==9;
            const double foot=band?7.5:1.;
            ++cones;banded[airport]+=band;
            const std::string where=name+" wind cone at "+std::to_string(int(along))+", "+std::to_string(int(across));
            if(std::abs(across)-foot<gap)fault(where+" stands on the graded strip");
            std::vector<P> plan;
            for(int k=0;k<16;++k)plan.push_back({across+foot*std::cos(k*std::numbers::pi/8.),along+foot*std::sin(k*std::numbers::pi/8.)});
            plan=hull(std::move(plan));
            for(const auto& lane:ways)for(std::size_t i=1;i<lane.way.size();++i)
                if(const double d=apart(hull({{across-.1,along-.1},{across+.1,along-.1},{across-.1,along+.1},{across+.1,along+.1}}),lane.way[i-1],lane.way[i]);d<wing(widest,lane.stand))
                    fault(where+" is "+std::to_string(d)+" m from a lane");
            for(const auto& other:runways()){
                if(&other==&r)continue;
                const Vec p=Vec::between(other.threshold,r.point(along,across));
                if(std::hypot(p.x,p.z)>6000.)continue;
                const double turn=other.heading_deg*std::numbers::pi/180.,u=p.x*std::sin(turn)-p.z*std::cos(turn),v=p.x*std::cos(turn)+p.z*std::sin(turn);
                if(std::abs(v)-foot<graded(other) && u>-beyond && u<other.length_m+beyond)fault(where+" stands on the strip of another runway");
            }
            for(std::size_t k=0;k<level.size();++k){
                const double t=(double(k)-1.)*std::numbers::pi/4.,out=k?foot:0.;
                const auto p=r.point(along+out*std::cos(t),across+out*std::sin(t));
                const double off=std::abs(ground.surface(p.lat,p.lon)-r.threshold.alt-level[k]);
                uneven=std::max(uneven,off);
                if(off>.12)fault(where+" is "+std::to_string(off)+" m off the ground");
            }
            for(const auto& b:boxes){
                if(b.moving || b.part==int(SolidKind::sign))continue;
                double d=1.e9;
                for(std::size_t i=0;i<b.plan.size();++i){
                    const P a=b.plan[i],c=b.plan[(i+1)%b.plan.size()];
                    const double x=c[0]-a[0],y=c[1]-a[1],n=x*x+y*y,t=n>0.?std::clamp(((across-a[0])*x+(along-a[1])*y)/n,0.,1.):0.;
                    d=std::min(d,std::hypot(across-a[0]-t*x,along-a[1]-t*y));
                }
                const double height=b.top-level[0];
                if(height<flush)continue;
                if(d<foot)fault(where+" stands in something, "+place(b));
                if(height<2.5)continue;
                wake=std::min(wake,d/height);
                if(d<5.*height)fault(where+" is only "+std::to_string(d/height)+" heights from "+place(b));
            }
        }
    }
    for(const auto& r:runways())if(!banded[std::string(r.airport)])fault(std::string(r.airport)+" has no wind cone with a band");
    for(const auto& m:mapped)if(!seen.contains(m.way))fault(std::string(m.way)+" is no longer on a strip");
    // Controls: what these checks are for. An estimated house as it stood 61 m
    // from the centre line of Shenzhen 15, and a mast 20 m from the yard's lane.
    const auto post=[](double x,double half){return hull({{x-half,-half},{x+half,-half},{x-half,half},{x+half,half}});};
    check(inside(post(61.,9.),75.,3400.)>300.,"the check cannot see a house");
    check(std::abs(apart(post(153.,.1),{133.,-50.},{133.,50.})-19.9)<1.e-6,"the check cannot see a mast");
    check(apart(post(133.,5.),{133.,-50.},{133.,50.})==0.,"the check cannot see a house on a lane");
    check(around({{0.,0.},{9.,0.},{9.,9.},{5.,4.},{0.,9.}},{2.,3.}) && !around({{0.,0.},{9.,0.},{9.,9.},{5.,4.},{0.,9.}},{5.,8.}),"the check cannot see an apron");
    std::cout<<runways().size()<<" strips and "<<lanes<<" lanes. On the strips: "<<seen.size()<<" mapped houses on the graded part and "
             <<houses<<" beyond it, "<<terminals<<" parts of mapped halls, "<<rolling<<" vehicles. Least spare distance of a taxiway "
             <<tightest<<" m. "<<signs<<" distance signs within "<<sunk<<" m of the ground. "<<cones<<" wind cones at "<<banded.size()<<" aerodromes, at least "<<wake<<" heights from anything and within "
             <<uneven<<" m of the ground. Faults "<<faults<<'\n';
    return faults?1:0;
}catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
