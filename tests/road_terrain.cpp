// SPDX-License-Identifier: GPL-3.0-or-later
// Standalone offline audit. Input produced by tests/road_terrain.py.
// All metre measurements refer to the installed simulation grid.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <iostream>
#include <limits>
#include <string>
#include <vector>
#ifdef _OPENMP
#include <omp.h>
#endif

namespace {
constexpr double rad=3.14159265358979323846/180.;
struct XZ {
    double x,z;
    XZ operator+(XZ b)const{return{x+b.x,z+b.z};}
    XZ operator-(XZ b)const{return{x-b.x,z-b.z};}
    XZ operator*(double k)const{return{x*k,z*k};}
    double dot(XZ b)const{return x*b.x+z*b.z;}
    double norm2()const{return dot(*this);}
    double norm()const{return std::sqrt(norm2());}
    double det(XZ b)const{return x*b.z-z*b.x;}
    double box()const{return std::max(std::abs(x),std::abs(z));}
};
double blend(double x){
    x=std::clamp(x,0.,1.);
    return x*x*(3.-2.*x);
}
double mod(double x,double a){return x-a*std::floor(x/a);}
XZ mod(XZ p,double w){return {mod(p.x,w),mod(p.z,w)};}

struct Face { float p[8],top[2],ground[2]; };
struct Tile {
    char name[24];
    double lat,lon,east,north;
    std::vector<Face> lanes;
};
struct View { double x,z,agl,grid,rim; bool snap=false; };
constexpr View shots[]={
    {124.,-73.,180.,8.,80.},   // local
    {-534.,195.,462.,8.,80.},  // first morph
    {638.,-112.,531.,8.,80.},  // 8 -> 16
    {132.,-56.,220.,16.,48.},  // low detail
    {-759.,120.,694.,16.,48.}, // low detail seam
    {9160.,3189.,12500.,8.,80.}, // cruise
    {2457.,-3045.,8270.,16.,48.}, // lower-detail 64 -> 128
    {-99.,53.,35.,8.,80.},      // shallow shoulder
    {-1812.,399.,3480.,8.,80.}, // medium range
    {124.,-73.,180.,8.,80.,true}, // same site, flight anchor snapped to 512 m
    {-534.,195.,462.,16.,48.,true}
};
struct Plane {
    double y;
    XZ grad;
    bool found;
    XZ base{},u{},v{};
    bool contains(XZ p)const{
        const XZ d=p-base;
        const double inv=1./u.det(v);
        const double a=d.det(v)*inv,b=u.det(d)*inv;
        return a>=0.&&b>=0.&&a+b<=1.;
    }
};
std::vector<float> raster;
int west=115,south=21,columns=9001,rows=7201;
struct Grid {
    double lat,lon,sx,sz,shift;
    XZ phase;
    View view;
    XZ centre,eye_offset{};
    Grid(const Tile& tile,const Face& f,View v):view(v){
        double x=.25*(f.p[0]+f.p[2]+f.p[4]+f.p[6]);
        double z=.25*(f.p[1]+f.p[3]+f.p[5]+f.p[7]);
        lat=tile.lat-(z-v.z)/tile.north;
        lon=tile.lon+(x-v.x)/tile.east;
        const double camera_lat=lat,camera_lon=lon;
        if(v.snap){
            lat=26.-std::round((26.-lat)*110790./512.)*512./110790.;
            lon=119.+std::round((lon-119.)*100120./512.)*512./100120.;
        }
        const double r=lat*rad;
        const double phi=std::sin(r),q=1.-.00669437999014*phi*phi;
        const double scale=6378137.*rad/std::sqrt(q);
        sx=scale*std::cos(r);
        sz=scale*(1.-.00669437999014)/q;
        shift=std::tan(r)*.5*rad/sz;
        eye_offset={(camera_lon-lon)*sx,(lat-camera_lat)*sz};
        eye_offset.x+=eye_offset.x*eye_offset.z*shift;
        phase=mod({(lon-119.)*100120.,(26.-lat)*110790.},65536.);
        centre={(tile.lon-lon)*sx,(lat-tile.lat)*sz};
    }
    XZ at(const Tile&t,const Face&f,int i)const{
        XZ p=centre+XZ{f.p[2*i]*sx/t.east,f.p[2*i+1]*sz/t.north};
        p.x+=p.x*p.z*shift;
        return p;
    }
    double height(XZ p)const{
        const double x=std::clamp((lon-west+p.x*(1.-p.z*shift)/sx)*900.,0.,columns-1.001);
        const double z=std::clamp((lat-south-p.z/sz)*900.,0.,rows-1.001);
        const int i=int(x),j=int(z);
        const float* a=raster.data()+columns*j+i;
        const double h0=a[0]+(x-i)*(a[1]-a[0]);
        const double h1=a[columns]+(x-i)*(a[columns+1]-a[columns]);
        return std::max(0.,h0+(z-j)*(h1-h0));
    }
    double level(XZ p)const{return height(p)-p.norm2()/12742000.;}
    double width(XZ p)const{
        double s=view.grid;
        while((p+mod(phase,2.*s)).box()>view.rim*s)s*=2.;
        return s;
    }
    XZ corner(int i,int j,double s)const{
        const double motion=s*blend((std::max(std::abs(i),std::abs(j))/view.rim-.735)/.265);
        return {i*s-mod(phase.x,s)-((i+int(phase.x/s))&1)*motion,
                j*s-mod(phase.z,s)-((j+int(phase.z/s))&1)*motion};
    }
    Plane plane(XZ p)const{
        const double s=width(p);
        const XZ q=(p+mod(phase,s))*(1./s);
        const int x=int(std::floor(q.x)),z=int(std::floor(q.z));
        auto eval=[&](XZ a,XZ b,XZ c)->Plane {
            const XZ u=b-a,v=c-a;
            const double ha=level(a),b1=level(b)-ha,c1=level(c)-ha;
            XZ g=XZ{v.z*b1-u.z*c1,u.x*c1-v.x*b1}*(1./u.det(v));
            return {ha+g.dot(p-a),g,true,a,u,v};
        };
        if(std::max(std::abs(x),std::abs(z))+1.<=.735*view.rim){
            const XZ a=XZ{x*s,z*s}-mod(phase,s);
            const XZ b=a+XZ{s,0.},c=a+XZ{0.,s};
            return eval(q.x-x+q.z-z<=1.?a:a+XZ{s,s},b,c);
        }
        // Independent enumeration of both terrain triangles in each
        // possible cell. Check the actual displaced vertices and axes.
        for(int j=z;j<=z+1;++j)for(int i=x;i<=x+1;++i){
            if(i< -view.rim||j< -view.rim||i>=view.rim||j>=view.rim)continue;
            const XZ a=corner(i,j,s),b=corner(i+1,j,s),c=corner(i,j+1,s),d=corner(i+1,j+1,s);
            for(auto v:{a,d}){
                const XZ e=b-v,t=c-v,ray=p-v;
                const double area=e.det(t);
                if(std::abs(area)<1.e-10*s*s)continue;
                const double x1=ray.det(t)/area,y1=e.det(ray)/area;
                if(x1>=-1.e-7&&y1>=-1.e-7&&x1+y1<=1.0000001)return eval(v,b,c);
            }
        }
        return {level(p),{},false};
    }
    std::array<double,2> old(XZ p,double width)const{
        const XZ uv=mod(p+phase,width)*(1./width);
        const XZ origin=p-uv*width;
        const double a=height(origin),b=height(origin+XZ{width,0.});
        const double c=height(origin+XZ{0.,width}),d=height(origin+XZ{width,width});
        const double v=a+(b-a)*uv.x+(c-a)*uv.z+(a-b-c+d)*std::max(0.,uv.x+uv.z-1.);
        const double g=std::max({std::abs(a-b),std::abs(a-c),std::abs(d-b),std::abs(d-c)})/width;
        return {v,g};
    }
    double old_corner(XZ p,double ground,double y)const{
        double s=view.grid;
        while(p.box()>view.rim*s)s*=2.;
        auto t=blend((p.box()/(s*view.rim)-.735)/.265);
        auto a=old(p,s),b=t>0.?old(p,s*2.):a;
        const double grade=a[1]+t*(b[1]-a[1]);
        const double landing=1.-blend((y-ground-.94)/1.8);
        const double lift=.066+std::min(1.35,std::max(0.,p.norm()-128.)*.000154)+
             landing*blend((grade-.02)/.14)*.29*blend((p.norm()-10.)/26.);
        return y+landing*(a[0]+t*(b[0]-a[0])-ground)+lift-p.norm2()/12742000.;
    }
};
struct Count {
    uint64_t crossings{},far_probe{},excess{},blocked{},faces{},before{},after{},incomplete{},samples{},hidden{},under{},bridge{},skipped{};
    double visible_gap{},old_gap{},new_gap{},upper{};
    void add(const Count& q){
        faces+=q.faces;before+=q.before;after+=q.after;incomplete+=q.incomplete;samples+=q.samples;
        hidden+=q.hidden;under+=q.under;bridge+=q.bridge;skipped+=q.skipped;
        blocked+=q.blocked;
        visible_gap=std::max(visible_gap,q.visible_gap);
        crossings+=q.crossings;far_probe+=q.far_probe;excess+=q.excess;
        old_gap=std::max(old_gap,q.old_gap);new_gap=std::max(new_gap,q.new_gap);
        upper=std::max(upper,q.upper);
    }
    void print(std::ostream& o)const{
        o<<faces<<','<<samples<<','<<before<<','<<after<<','<<under<<','<<hidden<<','<<skipped<<','<<bridge<<','<<incomplete<<','<<old_gap<<','<<new_gap<<','<<upper<<','<<blocked<<','<<visible_gap<<','<<crossings<<','<<far_probe<<','<<excess;
    }
};
struct Point {XZ p;double old_y,y,relative,landing;};
Point interpolate(Point a,Point b,double t){
    return {a.p+(b.p-a.p)*t,a.old_y+t*(b.old_y-a.old_y),a.y+t*(b.y-a.y),
            a.relative+t*(b.relative-a.relative),a.landing+t*(b.landing-a.landing)};
}
Count audit(const Tile& region,const Face& face,View view,int steps){
    const Grid grid(region,face,view);
    Point p[4];
    Count stat{};
    stat.faces=1;
    for(int i=0;i<4;++i){
        XZ q=grid.at(region,face,i);
        auto plane=grid.plane(q);
        const double solid=face.top[i/2]-q.norm2()/12742000.;
        double relative=face.top[i/2]-face.ground[i/2];
        double landing=1.-blend((relative-.94)/1.8);
        p[i]={q,grid.old_corner(q,face.ground[i/2],face.top[i/2]),
             solid+landing*(plane.y+relative-solid)+.066,relative,landing};
        if(!plane.found)++stat.incomplete;
    }
    const double eye=.5*(face.ground[0]+face.ground[1])+view.agl;
    auto sample=[&](const Point& a){
        ++stat.samples;
        auto plane=grid.plane(a.p);
        if(!plane.found){++stat.incomplete;return;}
        const double old=plane.y-a.old_y;
        if(old>.002)++stat.under,stat.before=1;
        stat.old_gap=std::max(stat.old_gap,old);
        auto q=a.p;
        const auto ray=a.p-grid.eye_offset;
        const double dy=a.y-eye;
        double h=a.y;
        if(a.landing<=.001 && plane.y-h>.002)++stat.bridge;
        double shift=0.;
        const double travel=std::max(.001,ray.norm());
        const double limit=std::min(.97,std::max(.18,14.0*grid.width(a.p)/travel));
        double lo=-limit,hi=limit;
        for(int iteration=0;iteration<steps;++iteration){
            const double error=plane.y+.066-h;
            if(std::abs(error)<=.002 || (!iteration&&error<0.&&std::abs(a.relative)>.001))break;
            const double denom=plane.grad.dot(ray)-dy;
            if(denom<=.0001){++stat.skipped;return;}
            if(error>0.)lo=shift;else hi=shift;
            const double advance=std::clamp(error/denom,-.081*limit,.081*limit);
            double next=shift+advance;
            if(next<=lo || next>=hi)next=.5*(lo+hi);
            const bool exact=std::abs(next-(shift+error/denom))<.0000005;
            const double side=std::abs(next-shift)*travel;
            shift=next;
            q=a.p-ray*shift;
            h=a.y-shift*dy;
            const bool stop=exact&&plane.contains(q);
            plane=grid.plane(q);
            if(!plane.found){++stat.incomplete;return;}
            if(side<.009||stop)break;
            ++stat.crossings;
        }
        if(std::abs(shift)>.10)++stat.far_probe;
        if(std::abs(shift)>.50)++stat.excess;
        const double gap=plane.y-h;
        if(gap>.002){
            ++stat.hidden;
            stat.after=1;
            // Classify remaining candidates using a second, geometric
            // line-of-sight test to the intended pavement sample itself.
            // This never writes a depth value or masks a bad sample.
            const double target=grid.plane(a.p).y+.066;
            const int n=std::max(8,int(std::ceil(ray.norm()*.5)));
            bool blocked=false;
            for(int i=1;i<n;++i){
                const double t=double(i)/n;
                auto at=grid.plane(a.p-ray*t);
                if(at.y>target+(eye-target)*t+.005){blocked=true;break;}
            }
            if(blocked)++stat.blocked;
            else stat.visible_gap=std::max(stat.visible_gap,gap);
        }
        stat.new_gap=std::max(stat.new_gap,gap);
        if(std::abs(a.relative)<=.001)stat.upper=std::max(stat.upper,-gap);
    };
    // Two quarters and midpoint of each edge plus three diagonal
    // samples. Each run also checks all four vertices at construction.
    for(int i=0;i<4;++i)sample(p[i]);
    for(double t:{.25,.5,.75}){
        sample(interpolate(p[0],p[3],t));
        sample(interpolate(p[1],p[2],t));
        sample(interpolate(p[0],p[2],t));
    }
    return stat;
}
template<class T> void read(std::ifstream& f,T* p,std::size_t n){
    if(!f.read(reinterpret_cast<char*>(p),std::streamsize(n*sizeof(T))))throw std::runtime_error("Truncated probe input");
}
}

int main(int argc,char** argv){
    if(argc<6){std::cerr<<"usage: road_audit input output.csv first_view last_view iterations [threads [district]]\n";return 2;}
#ifdef _OPENMP
    omp_set_num_threads(argc>6?std::stoi(argv[6]):3);
#endif
    const int iterations=std::stoi(argv[5]);
    std::ifstream file(argv[1],std::ios::binary);
    std::ofstream out(argv[2]);
    uint32_t header[2];read(file,header,2);
    if(!std::memcmp(header,"CR02",4)){
        uint32_t bounds[4];read(file,bounds,4);
        if((bounds[0]!=113 && bounds[0]!=115) || bounds[1]!=21 ||
           bounds[2]!=125-bounds[0] || bounds[3]!=8)return 2;
        west=int(bounds[0]);south=int(bounds[1]);
        columns=int(bounds[2])*900+1;rows=int(bounds[3])*900+1;
    }else if(std::memcmp(header,"CR01",4))return 2;
    raster.resize(std::size_t(columns)*rows);
    read(file,raster.data(),raster.size());
    const int first=std::stoi(argv[3]),last=std::stoi(argv[4]);
    if(first<0||first>last||last>=int(std::size(shots)))return 2;
    if(!out||iterations<=0||iterations>64)return 2;
    out<<"scene,zone,faces,samples,old_faces,new_faces,old_below,new_below,backward,solid_below,no_cell,max_old_m,max_new_m,max_above_m,blocked,max_exposed_m,resamples,wide,very_wide\n";
    std::array<Count,std::size(shots)> totals{};
    constexpr size_t chunk=1024;
    // Keep only one district resident, including when the pack contains
    // all 16 million road faces. Chunks share a single immutable raster.
    for(unsigned j=0;j<header[1];++j){
        Tile t{};
        read(file,t.name,24);
        uint32_t n;read(file,&n,1);
        read(file,&t.lat,1);read(file,&t.lon,1);read(file,&t.east,1);read(file,&t.north,1);
        if(n>5000000u||t.name[23]||t.east<80000||t.north<90000)return 2;
        if(argc>7&&std::strcmp(t.name,argv[7])){
            file.seekg(std::streamoff(n)*sizeof(Face),std::ios::cur);
            continue;
        }
        t.lanes.resize(n);read(file,t.lanes.data(),n);
        const int blocks=int((n+chunk-1)/chunk);
        std::vector<Count> batch(blocks*std::size(shots));
#pragma omp parallel for schedule(dynamic,1)
        for(int job=first*blocks;job<(last+1)*blocks;++job){
            const size_t from=size_t(job%blocks)*chunk;
            const size_t to=std::min(from+chunk,t.lanes.size());
            Count local{};
            for(size_t k=from;k<to;++k)local.add(audit(t,t.lanes[k],shots[job/blocks],iterations));
            batch[job]=local;
        }
        for(int i=first;i<=last;++i){
            Count zone{};
            for(int k=0;k<blocks;++k)zone.add(batch[i*blocks+k]);
            out<<i<<','<<t.name<<',';zone.print(out);out<<'\n';
            totals[i].add(zone);
        }
        if(j%100==0)std::cerr<<j<<" of "<<header[1]<<" districts\n";
    }
    if(!out||!totals[first].faces)return 2;
    bool failed=false;
    for(int i=first;i<=last;++i){
        const auto& t=totals[i];
        if(t.incomplete||t.samples!=t.faces*13u||t.hidden>t.blocked)failed=true;
        std::cout<<i<<',';t.print(std::cout);std::cout<<std::endl;
    }
    return failed?1:0;
}
