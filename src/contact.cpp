// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/gear.hpp>
#include "aircraft/eagle.inc"
#include "aircraft/av90.inc"
#include <aircombat/shell.hpp>
#include <aircombat/motion.hpp>
#include "frame_jobs.hpp"
#include <algorithm>
#include <cmath>
#include <map>
#include <mutex>
#include <numbers>
#include <string>
#include <vector>

namespace aircombat {
namespace {
constexpr bool wing(int i){return i>=RootL && i<=WingR;}
using Corners=std::array<Vec,8>;
constexpr int edges[12][2]={{0,1},{2,3},{4,5},{6,7},{0,2},{1,3},{4,6},{5,7},{0,4},{1,5},{2,6},{3,7}};
constexpr int faces[6][4]={{0,1,3,2},{4,5,7,6},{0,4,6,2},{1,5,7,3},{0,4,5,1},{2,6,7,3}};
Vec rotate(Vec p,Vec axis,double angle){
    return p*std::cos(angle)+axis.cross(p)*std::sin(angle)+axis*(axis.dot(p)*(1.-std::cos(angle)));
}
Vec support(const Corners& hull,Vec direction) {
    double maximum=-1.e30;
    for(const auto& p:hull)maximum=std::max(maximum,p.dot(direction));
    Vec center;
    int n=0;
    for(const auto& p:hull)if(maximum-p.dot(direction)<.0002){center+=p;++n;}
    return center/double(n);
}
}

ShellProfile ShellProfile::lookup(const Airframe& spec,int id){
#include "aircraft/shells.inc"
    if(id==Nose || id==Keel || id==Tail)return {round_body(spec,id)};
    return {};
}
// Radius 1-u^p over a length in radii, with the middle moved by a share of
// the lost radius: the belly of a transport sweeps up to the tail, the crown
// comes down to the nose. Fitted to the measured outlines of A340, 737, An-22,
// Trident and Tu-154, to B-52 and H-6, and to the fighters. The barrels meet
// in front of and behind the wing box, where the production joints are.
std::span<const ShellProfile::Section> ShellProfile::round_body(const Airframe& spec,int id){
    using Barrels=std::array<std::vector<Section>,3>;
    static std::mutex gate;
    static std::map<std::string,Barrels,std::less<>> known;
    const std::scoped_lock lock(gate);
    auto found=known.find(spec.id);
    if(found==known.end()){
        // Swept fins and tail planes reach past the body. Measured outlines
        // end at 0.94 to 1 of the overall length.
        const double length=.97*spec.length_m,first=spec.nose_m<0.?spec.nose_m:-.587*spec.length_m,last=first+length;
        const double body=spec.body_radius();
        const auto& root=spec.plan.ribs[0];
        const double front=std::clamp(std::min(first+.333*length,root.leading-.1*body),first+.15*length,first+.6*length);
        const double rear=std::clamp(std::max(first+.76*length,root.trailing+.1*body),front+.15*length,first+.9*length);
        struct Taper {double length,power,share;};
        const bool fighter=spec.role==Role::fighter || spec.role==Role::attack || spec.role==Role::recon;
        const bool liner=spec.role==Role::liner || spec.role==Role::transport;
        const Taper bow=fighter?Taper{7.,2.5,-.4}:liner?Taper{3.2,2.9,-.35}:Taper{3.6,2.9,-.2};
        constexpr double tip=.08;
        Taper stern=fighter?Taper{3.,2.9,.1}:liner?Taper{7.,2.,.85}:Taper{7.,2.6,.3};
        if(spec.tail_end_m>0.)stern.share=spec.tail_end_m/(body-tip);
        const auto section=[&](double z){
            const bool ahead=z<.5*(first+last);
            const auto& taper=ahead?bow:stern;
            const double u=saturate(1.-(ahead?z-first:last-z)/(taper.length*body));
            Section s{z,std::max(tip,body*(1.-std::pow(u,taper.power))),0.,0.};
            double tall=s.half,middle=taper.share*(body-s.half);
            // A buried engine keeps the body around its case.
            for(int e=0;e<spec.engine_count;++e){
                const auto box=engine_box(spec,e);
                if(!box.buried || z<box.center.z-box.half.z || z>box.center.z+box.half.z+.02*length)continue;
                s.half=std::max(s.half,std::abs(box.center.x)+box.half.x);
                if(box.half.y>tall){tall=box.half.y;middle=box.center.y;}
            }
            s.low=middle-tall;s.high=middle+tall;
            return s;
        };
        Barrels made;
        const double ends[]{first,front,rear,last};
        constexpr int rows=13;
        for(int k=0;k<3;++k)for(int i=0;i<rows;++i){
            // Closer rows where the outline turns fastest.
            const double t=double(i)/(rows-1),w=k==0?t*t:k==2?1.-(1.-t)*(1.-t):t;
            made[k].push_back(section(std::lerp(ends[k],ends[k+1],w)));
        }
        found=known.emplace(spec.id,std::move(made)).first;
    }
    return found->second[id==Nose?0:id==Keel?1:2];
}
Vec ShellProfile::point(const Section& r,double u,double v)const{
    if(axis==Body){
        // Invert the signed-power ellipse used for each visual barrel.
        const double exponent=2./r.power;
        const double height=std::pow(std::max(0.,1.-std::pow(std::abs(u),exponent)),1./exponent);
        return origin+Vec{r.shift*side+r.half*u,.5*(r.low+r.high)+.5*(r.high-r.low)*v*height,r.station};
    }
    const double x=(u+1.)*.5;
    const double thickness=std::max(.015,(1.49*std::sqrt(x)-.63*x-1.758*x*x+
        1.421*x*x*x-.5075*x*x*x*x+.012)/.51);
    const double z=std::lerp(r.low,r.high,x);
    const double offset=r.half*v*thickness;
    if(axis==Horizontal)return origin+Vec{r.station*side,r.shift+offset,z};
    if(r.incline!=0.)
        return origin+Vec{r.shift*side+offset*std::cos(r.incline),r.station-side*offset*std::sin(r.incline),z};
    return origin+Vec{r.shift*side+offset,r.station,z};
}
void ShellProfile::bounds(Vec& center,Vec& half)const{
    Vec lo=point(rows.front(),0.,0.),hi=lo;
    for(const auto& row:rows)for(double u:{-1.,-.4,0.,1.})for(double sign:{-1.,1.}){
        const auto p=point(row,u,sign);
        lo={std::min(lo.x,p.x),std::min(lo.y,p.y),std::min(lo.z,p.z)};
        hi={std::max(hi.x,p.x),std::max(hi.y,p.y),std::max(hi.z,p.z)};
    }
    center=(lo+hi)*.5;half=(hi-lo)*.5;
}

void SkinCell::enclose(int id){
    Vec lo=point[0],hi=lo;
    for(const auto& p:point){
        lo={std::min(lo.x,p.x),std::min(lo.y,p.y),std::min(lo.z,p.z)};
        hi={std::max(hi.x,p.x),std::max(hi.y,p.y),std::max(hi.z,p.z)};
    }
    // Centre rounding can put both sides of a shared seam just outside
    // their own boxes (notably along long offset nacelle rows). Enclose
    // every actual corner in the broad phase, without padding the faces.
    const auto mid=(lo+hi)*.5;
    bounds={mid,{std::max(mid.x-lo.x,hi.x-mid.x),std::max(mid.y-lo.y,hi.y-mid.y),
                 std::max(mid.z-lo.z,hi.z-mid.z)},id};
}

void SkinCell::flatten(const Structure& structure){
    const int id=bounds.part;
    bool moved=false;
    for(int k=0;k<8;++k)if(stock[k]<MaterialGrid::size){
        crushed[k]=float(structure.flatten(id,stock[k],point[k]));
        moved|=crushed[k]>0.f;
    }
    if(moved)enclose(id);
}

void SkinCell::fit(int id){
    enclose(id);
    // Measure the midsurface on both ends of a taper. Choosing the
    // first edge made pressure depend on the direction of enumeration,
    // and treated one side of a curved fuselage as almost zero thickness.
    const auto a=(point[0]+point[2])*.5,b=(point[1]+point[3])*.5;
    const auto c=(point[4]+point[6])*.5,d=(point[5]+point[7])*.5;
    area=std::max(.0001,(d-a).cross(c-b).length()/16.);
    depth=0.;
    for(int k:{0,1,4,5})depth+=(point[k+2]-point[k]).length()*.125;
    depth=std::max(.012,depth);
}

namespace {
// Corners of a cell by side of its thickness, bit 1.
constexpr uint8_t low_face=0b00110011,high_face=0b11001100;

void contact_loft(std::vector<SkinCell>& cells,const ShellProfile& shell,
                  const Structure& structure,int id,Vec load={}){
    const auto& part=structure.part(id);
    const auto& damage=structure.volume(id);
    const auto& rows=shell.rows;
    // Sample both halves of every transverse material column when
    // damaged. Six strips put the sample exactly on a voxel boundary.
    // On a tapered barrel that leaves intact corner cells unrepresented
    // until the last patch vanishes and the inner frame suddenly appears.
    const int strips=shell.axis==ShellProfile::Body?(damage.lost?2*MaterialGrid::across:6):3;
    const bool tip=id==WingL || id==WingR;
    const auto& rail=structure.wing_state((id==StabR || id==FinR || id==WingR || id==RootR)?1:0);
    if(tip && rail.area_loss.back()>=.999)return;
    // A wheel pod and its suspension share one rigid bearing translation.
    // The surrounding wing skin still has the full chordwise deformation.
    const auto& spec=structure.spec();
    const bool pod=(id==RootL || id==RootR) && shell.axis==ShellProfile::Body &&
                   spec.plan.wheel_fairing(std::abs(shell.origin.x));
    const auto bearing=pod?rail.offset(spec.plan,{shell.origin.x,0.,spec.main_x_m}):Vec{};
    const bool tail=id==StabL || id==StabR;
    const bool fin=id==FinL || id==FinR;
    const bool split=fin || (tail && shell.elevator_sweep!=0.);
    const bool barrel=id<=Tail;
    Vec pin{},axis{};
    if(tail){
        pin=shell.tail_pin;
        pin.x*=shell.side;
        const double sweep=split?shell.elevator_sweep:shell.tail_sweep;
        axis=Vec{1.,shell.side*shell.tail_slope,shell.side*sweep}.normalized();
    }else if(fin){
        // The generator includes both bearings as section boundaries.
        const auto bearing=[&](double y){
            auto it=std::find_if(rows.begin(),rows.end(),[&](const auto& r){return r.station>=y;});
            const auto& r=it==rows.end()?rows.back():*it;
            return Vec{shell.side*r.shift,y,std::lerp(r.low,r.high,shell.rudder.x)};
        };
        pin=bearing(shell.rudder.y);
        axis=(bearing(shell.rudder.z)-pin).normalized();
    }
    auto hinge_fraction=[&](const ShellProfile::Section& r){
        const double t=fin?(r.station-pin.y)/axis.y:(r.station*shell.side-pin.x)/axis.x;
        return saturate((pin.z+t*axis.z-r.low)/(r.high-r.low));
    };
    auto pose=[&](Vec p,bool moving){
        auto q=(pod?p+bearing:structure.material_point(id,p))+load;
        if((id==MotorL || id==MotorR) && structure.spec().id=="F-15C" && p.z<eagle::cowl_pivot.z){
            const double lower=saturate((eagle::cowl_lipTop-p.y)/eagle::cowl_lipDepth);
            q.z+=eagle::cowl_lipSweep*lower*saturate((-2.89-p.z)/2.615);
            const auto anchor=eagle::cowl_pivot;
            q=anchor+rotate(q-anchor,{1,0,0},-structure.cowl(id-MotorL)*eagle::cowl_travel);
        }
        if(tail){
            if(moving)q=pin+rotate(q-pin,axis,rail.elevator.angle);
            if(const double incidence=structure.tail_incidence();incidence!=0.)
                q=shell.trim_pivot+rotate(q-shell.trim_pivot,{1,0,0},incidence);
            q.y+=structure.tail_displacement();
        }else if(fin){
            if(moving)q=pin+rotate(q-pin,axis,rail.rudder.angle);
            if(spec.tailplane_fins)q.y+=structure.tail_displacement();
        }
        return q;
    };
    for(size_t index=1;index<rows.size();++index){
        const auto& a=rows[index-1];const auto& b=rows[index];
        const auto length=std::max({part.half.x,part.half.y,part.half.z});
        const int divisions=damage.lost?std::clamp(int(std::ceil(6.*(b.station-a.station)/length)),1,12):1;
        // Split each active section at the straight hinge. Adjacent fixed
        // and moving cells may share a rest point, but not its deflection.
        const bool span=split && (fin?a.station>=shell.rudder.y && b.station<=shell.rudder.z:
                                     a.station>=std::abs(pin.x));
        const bool opening=fin && a.station>=shell.rudder_gap[0] && b.station<=shell.rudder_gap[1];
        const double cut_a=span?hinge_fraction(a):0.,cut_b=span?hinge_fraction(b):0.;
        // Neighbouring cells share a material edge. Evaluate its shape
        // once, before deciding if either side of a hinge has moved.
        constexpr int max_edges=2*MaterialGrid::across+1;
        constexpr int max_layers=4;
        const int layers=damage.lost?max_layers:1;
        struct Edge {Vec point,delta;};
        std::array<Edge,max_edges*(max_layers+1)> edges_at_station;
        for(int edge=0;edge<=strips;++edge){
            const double u=-1.+2.*edge/strips;
            const bool before_trailing=span && edge<strips;
            for(int layer=0;layer<=layers;++layer){
                const double v=-1.+2.*layer/layers;
                const auto l=shell.point(a,before_trailing?-1.+edge*cut_a:u,v);
                const auto r=shell.point(b,before_trailing?-1.+edge*cut_b:u,v);
                edges_at_station[edge*(layers+1)+layer]={l,r-l};
            }
        }
        // Neighbouring cells share deformed vertices. Keep two rows
        // while traversing this loft interval. The tag distinguishes
        // a moving control from the fixed side of the same hinge.
        constexpr int entries=2*max_edges*(max_layers+1);
        std::array<Vec,entries> posed;
        std::array<unsigned char,entries> generation{};
        for(int row=0;row<divisions;++row)for(int j=0;j<strips;++j){
            const bool leaf=span && j==strips-1;
            if(leaf && opening)continue;
            const auto first=cells.size();
            std::array<int,max_layers> layer_number{};
            std::array<Corners,max_layers> sound{}; // before the ground flattened them
            for(int layer=0;layer<layers;++layer){
                SkinCell cell;
                Vec center{};
                for(int bit=0;bit<8;++bit){
                    const int edge=j+(bit&1);
                    const auto& p=edges_at_station[edge*(layers+1)+layer+((bit>>1)&1)];
                    const double t=(row+((bit>>2)&1))/double(divisions);
                    cell.point[bit]=p.point+p.delta*t;
                    center+=cell.point[bit]*.125;
                }
                if(damage.lost){
                    const auto index=MaterialGrid::at(part,center);
                    if(damage.strain[index]>=1.f)continue;
                    if(!tip)cell.bearing_cell=index;
                }
                if(tip){
                    const auto& end=structure.spec().plan;
                    const auto& rib=end.ribs[end.count-1];
                    const double chord=saturate((center.z-rib.leading)/rib.chord());
                    if(rail.hole(span_cells-1,std::min(depth_cells-1,int(chord*depth_cells))))continue;
                }
                if(shell.axis!=ShellProfile::Body)cell.chord_bit=1;
                const bool moving=leaf || (tail && !split);
                if(barrel)for(int bit=0;bit<8;++bit)cell.stock[bit]=uint8_t(MaterialGrid::at(part,cell.point[bit]));
                for(int bit=0;bit<8;++bit){
                    const int station=row+((bit>>2)&1);
                    const int key=((j+(bit&1))*(layers+1)+layer+((bit>>1)&1))*2+(station&1);
                    const unsigned char tag=1+2*station+int(moving);
                    if(generation[key]!=tag){
                        generation[key]=tag;
                        posed[key]=pose(cell.point[bit],moving);
                    }
                    cell.point[bit]=posed[key];
                }
                cell.fit(id);
                layer_number[cells.size()-first]=layer;
                sound[cells.size()-first]=cell.point;
                if(barrel)cell.flatten(structure);
                cells.push_back(cell);
            }
            // Refinement of the damaged carrier adds internal faces.
            // A hole elsewhere must not quarter the bearing thickness
            // of an intact edge. Never bridge a missing layer.
            // Slices on top of each other fold in series. The ground presses
            // on the outer one and uses up the depth of them all.
            if(layers>1){
                for(size_t lo=first;lo<cells.size();){
                    size_t hi=lo+1;
                    while(hi<cells.size() && layer_number[hi-first]==layer_number[hi-first-1]+1)++hi;
                    SkinCell stack;
                    stack.point=sound[lo-first];
                    for(int bit:{2,3,6,7})stack.point[bit]=sound[hi-1-first][bit];
                    stack.fit(id);
                    for(size_t k=lo;k<hi;++k){
                        cells[k].layers=static_cast<uint8_t>(hi-lo);
                        cells[k].area=stack.area;cells[k].depth=stack.depth;
                        cells[k].buried=(k>lo?low_face:0)|(k+1<hi?high_face:0);
                    }
                    lo=hi;
                }
            }
        }
    }
}

// The box around an engine inside the body has corners that reach past the
// tapered skin. Its case ends at the frames around it, so the ground has to
// flatten these before it meets the engine. Frame depth is a fitted share of
// the section: 4 cm on a light fighter, 14 cm on a wide body.
Vec behind_frames(const Airframe& spec,Vec q){
    constexpr double frame=.07;
    for(int id:{Keel,Tail}){
        const auto shell=ShellProfile::lookup(spec,id);
        const auto& rows=shell.rows;
        if(rows.size()<2 || shell.axis!=ShellProfile::Body)continue;
        const double z=q.z-shell.origin.z;
        if(z<rows.front().station-1.e-6 || (z>rows.back().station && id==Keel))continue;
        size_t i=1;
        while(i+1<rows.size() && rows[i].station<z)++i;
        const auto& a=rows[i-1];
        const auto& b=rows[i];
        const double t=saturate((z-a.station)/(b.station-a.station));
        const double half=std::lerp(a.half,b.half,t),low=std::lerp(a.low,b.low,t),high=std::lerp(a.high,b.high,t);
        const double power=2./std::lerp(a.power,b.power,t);
        const Vec middle{shell.origin.x,shell.origin.y+.5*(low+high),q.z};
        const double x=std::abs(q.x-middle.x)/std::max(.01,half*(1.-frame));
        const double y=std::abs(q.y-middle.y)/std::max(.01,.5*(high-low)*(1.-frame));
        const double reach=std::pow(std::pow(x,power)+std::pow(y,power),1./power);
        return reach>1.?middle+(q-middle)/reach:q;
    }
    return q;
}

// Engines beside the centre barrel have a skin of their own.
bool within_body(const Airframe& spec,Vec q){return (behind_frames(spec,q)-q).squared()<1.e-12;}

// Each remaining core cell can carry a reaction even when the curved
// exterior above it has been stripped. Map uncovered stock into its
// original barrel cross-section. Waiting until *all* exterior contacts
// disappear would suddenly add the empty corners of a large box under
// the runway. A represented cell never receives another bearing patch,
// and the stock bears nothing while there is skin at its place.
void exposed_frames(std::vector<SkinCell>& cells,size_t first,const ShellProfile& shell,
                    const Structure& structure){
    const auto& part=structure.part(Keel);
    const auto& grid=structure.volume(Keel);
    std::array<bool,MaterialGrid::size> covered{};
    for(size_t i=first;i<cells.size();++i){
        const int index=cells[i].bearing_cell;
        if(index>=0)covered[index]=true;
    }
    const auto rest=[&](Vec q){
        const double u=std::clamp((q.x-part.center.x)/part.half.x,-1.,1.);
        const double v=std::clamp((q.y-part.center.y)/part.half.y,-1.,1.);
        const double z=q.z-shell.origin.z;
        const auto& rows=shell.rows;
        size_t i=1;
        while(i+1<rows.size() && rows[i].station<z-1.e-8)++i;
        const auto& a=rows[i-1];
        const auto& b=rows[i];
        const double t=saturate((z-a.station)/(b.station-a.station));
        const auto p=shell.point(a,u,v);
        return p+(shell.point(b,u,v)-p)*t;
    };
    constexpr int across=MaterialGrid::across;
    const int axis=MaterialGrid::axis(part.half);
    std::array<bool,MaterialGrid::size> skin{},bare{};
    for(int k=0;k<MaterialGrid::size;++k){
        const Vec middle=MaterialGrid::point(part,k/(across*across)+.5,k/across%across+.5,k%across+.5);
        skin[k]=grid.strain[MaterialGrid::at(part,rest(middle))]<1.f;
        bare[k]=!skin[k] && !covered[k] && grid.strain[k]<1.f;
    }
    // Cells on top of each other, by the order of oriented().
    const int step=axis==1?across*across:axis==0?across:1,top=axis==1?MaterialGrid::length:across;
    for(int k=0;k<MaterialGrid::size;++k){
        if(!bare[k])continue;
        const int level=k/step%top;
        const auto filled=[&](int l){return l>=0 && l<top && (skin[k+(l-level)*step] || bare[k+(l-level)*step]);};
        int lo=level,hi=level+1;
        while(filled(lo-1))--lo;
        while(filled(hi))++hi;
        auto& cell=cells.emplace_back();
        cell.bearing_cell=k;
        for(int bit=0;bit<8;++bit){
            const int i=k/(across*across)+((bit>>axis)&1);
            const int j=k/across%across+((bit>>((axis+1)%3))&1);
            const int l=k%across+((bit>>((axis+2)%3))&1);
            const auto sound=MaterialGrid::point(part,i,j,l);
            cell.stock[bit]=uint8_t(MaterialGrid::at(part,sound));
            cell.point[bit]=structure.material_point(Keel,rest(sound));
        }
        cell.fit(Keel);
        cell.flatten(structure);
        cell.depth*=hi-lo;
        cell.layers=static_cast<uint8_t>(hi-lo);
        cell.buried=(filled(level-1)?low_face:0)|(filled(level+1)?high_face:0);
    }
}
} // namespace

std::vector<SkinCell> collision_skin(const Structure& structure,const FlightState& f,double gear){
    const auto& spec=structure.spec();
    const auto& plan=spec.plan;
    std::vector<SkinCell> result,frame;
    result.reserve(576);
    for(int id=0;id<part_count;++id) {
        const auto& p=structure.part(id);
        if(!p.active || p.detached)continue;
        const auto shell=ShellProfile::lookup(spec,id);
        if(wing(id)){
            if(shell)contact_loft(result,shell,structure,id);
            const int side=(id-RootL)%2;
            const bool outer=id>=WingL;
            const auto& skin=structure.wing_state(side);
            const double xl=plan.ribs[outer?plan.division:0].span;
            const double xr=plan.ribs[outer?plan.count-1:plan.division].span;
            for(int k=0;k<ring_count-1;++k){
                const int strip_index=k+(outer?ring_count-1:0);
                const bool pierced=skin.area_loss[strip_index]>0.;
                const int divisions=pierced?5:1;
                const bool slot=plan.slot.split>0. && !outer;
                const int slices=pierced?depth_cells:slot?4:3;
                for(int row=0;row<divisions;++row)for(int strip=0;strip<slices;++strip){
                    if(pierced && skin.hole(strip_index*5+row,strip))continue;
                    auto& cell=result.emplace_back();
                    const double cuts[]={0.,.115,plan.hinge,slot?plan.slot.split:1.,1.};
                    const double lo=pierced?double(strip)/depth_cells:cuts[strip];
                    const double hi=pierced?double(strip+1)/depth_cells:cuts[strip+1];
                    const int panel=(lo+hi)*.5<.115?0:(lo+hi)*.5<plan.hinge?1:2;
                    const double cut=panel==0?.115:plan.hinge;
                    const double mid=std::lerp(xl,xr,(k+(row+.5)/divisions)/(ring_count-1.));
                    const double rot=panel==0?structure.leading_angle(side,mid):panel==1?0.:
                                     structure.trailing_angle(side,mid);
                    cell.interval=strip_index;cell.panel=panel;cell.chord_bit=4;
                    for(int bit=0;bit<8;++bit){
                        const double index=k+double(row+(bit&1))/divisions;
                        const double x=std::lerp(xl,xr,index/(ring_count-1.));
                        const auto rib=plan.at(x);
                        const double t=(bit&4)?hi:lo;
                        const double depth=panel==0?.57:panel==1?1.:.398;
                        auto chord=rib.point(side,t,(bit&2)?depth:-depth);
                        cell.point[bit]=structure.surface_point(side,chord,cut,rot,slot?.5*(lo+hi):0.);
                    }
                    cell.fit(id);
                }
            }
            // Raised panels project above the fixed skin of the wing.
            {
                const auto& set=structure.spoilers().data();
                for(int j=0;j<set.count;++j){
                    const auto& leaf=set.panel[j];
                    const double up=skin.spoiler[j].angle;
                    const auto mid=.5*(leaf.outer+leaf.inner);
                    if(up<.005 || mid<xl || mid>=xr)continue;
                    const int k=std::clamp(int((mid-xl)*(ring_count-1)/(xr-xl)),0,ring_count-2);
                    const int band=k+(outer?ring_count-1:0);
                    if(skin.area_loss[band]>.999)continue;
                    const auto base=[&](double x,double u){
                        const auto r=plan.at(x);
                        const double y=1.49*std::sqrt(u)-.63*u-1.758*u*u+1.421*u*u*u-.5075*u*u*u*u+.012;
                        const Vec pos=r.point(side,u,y);
                        return pos+skin.offset(plan,pos);
                    };
                    const auto pivot=base(leaf.inner,leaf.front);
                    const auto axis=(base(leaf.outer,leaf.front)-pivot).normalized()*(side?1.:-1.);
                    auto& panel=result.emplace_back();
                    panel.panel=1;panel.interval=band;panel.chord_bit=4;
                    for(int n=0;n<8;++n){
                        Vec local=base((n&1)?leaf.outer:leaf.inner,(n&4)?leaf.rear:leaf.front);
                        if(n&2)local.y+=.011;
                        panel.point[n]=pivot+rotate(local-pivot,axis,-up);
                    }
                    panel.fit(id);
                }
            }
            continue;
        }
        const bool wheel=gear_part_id(id);
        const auto leg=wheel?gear_index(id):0;
        const double travel=wheel&&f.leg_fraction[leg]>=0.?f.leg_fraction[leg]:gear;
        if(wheel && travel<.105)continue;
        double stroke=wheel?f.wheels[leg].compression_m:0.;
        const auto hinge=wheel?gear_pose(spec,leg,travel,stroke):GearPose{};
        const bool fuselage=id==Nose||id==Keel||id==Tail;
        const int count=fuselage || p.internal_engine?4:1;
        Vec load{};
        if(wing(p.parent)){
            const int side=(p.parent-RootL)%2;
            const auto* support=wheel?gear_leg(spec.id,leg):nullptr;
            if(support && support->support.active() && support->support.clearance>0.)
                load=structure.wing_state(side).offset(plan,support->pivot);
            else if(!support || !support->support.active())
                load=pylon(id)?structure.station_point(id-Pylon0)-spec.stations[id-Pylon0]:
                    structure.wing_state(side).offset(plan,p.center);
            // A deployed legacy truck reports the total compression in
            // body axes. Convert it to travel relative to its moving
            // bearing, as in the rig. Leave the unloaded wheel hanging
            // from the wing. A split suspension already measures locally.
            if(support && support->transverse_count && !support->support.active() &&
               travel>.995 && stroke>.0001)
                stroke=std::max(0.,stroke-load.y);
        }
        // An engine whose mounts have given way stands that much higher.
        if(engine(id))load+=structure.mount_open(id);
        if(pylon(id) && p.payload>0. && p.payload_half.z>0.){
            // Tapered store envelope under the rail. It shares its carrier's
            // deformation, attachment and load budget, not an extra mass.
            const auto half=p.payload_half;
            const auto base=spec.stations[id-Pylon0]+Vec{0.,0.,p.payload_center_z};
            const auto& stations=store_stations;
            const auto& widths=store_widths;
            for(int j=0;j<3;++j){
                auto& store=result.emplace_back();
                for(int k=0;k<8;++k){
                    const int end=j+(k>>2);
                    const Vec q{(k&1?1.:-1.)*half.x*widths[end],(k&2?1.:-1.)*half.y*widths[end],half.z*stations[end]};
                    store.point[k]=structure.material_point(id,base+q)+load;
                }
                store.store_band=static_cast<int8_t>(j);
                store.fit(id);
            }
        }
        const auto& grid=structure.volume(id);
        if(wheel && !grid.lost){
            // The ground solver uses one resultant per leg. Aircraft to
            // aircraft contact needs the actual offset tyre footprints,
            // including swivel, extension and steering about the axle.
            const auto* set=gear_leg(spec.id,leg);
            if(set && set->transverse_count){
                constexpr int slices=6;
                const double steering=hinge.swivel-f.wheels[leg].steer_rad;
                for(int row=0;row<set->axles;++row)for(int tyre=0;tyre<set->transverse_count;++tyre){
                    const double x=tyre_offset(*set,tyre);
                    for(int j=0;j<slices;++j){
                        auto& cell=result.emplace_back();
                        for(int bit=0;bit<8;++bit){
                            const double a=std::numbers::pi*((j+(bit>>2))/double(slices)-.5);
                            const Vec q{x+((bit&1)?.5:-.5)*set->width,
                                (bit&2?1.:-1.)*set->radius*std::cos(a),set->radius*std::sin(a)};
                            const auto rest=hinge.axle(*set,row)+rotate(q,{0.,1.,0.},steering);
                            cell.point[bit]=hinge.point(structure.material_point(id,rest),stroke)+load;
                        }
                        cell.fit(id);
                    }
                }
                // The detailed group already supplies its own tyre
                // patches. Its bounding box must not add a rigid foot.
                if(set->support.active())continue;
            }
        }
        if(shell){
            const auto start=result.size();
            contact_loft(result,shell,structure,id,load);
            if(!shell.sponson.empty())for(double sign:{-1.,1.})
                contact_loft(result,{shell.sponson,ShellProfile::Body,{sign*spec.main_y_m,0.,0.},sign},structure,id,load);
            if(!shell.dorsal_duct.empty())
                contact_loft(result,{shell.dorsal_duct,ShellProfile::Body},structure,id,load);
            if(!shell.ventral.empty()){
                contact_loft(result,{shell.ventral,ShellProfile::Upright},structure,id,load);
                if(std::abs(shell.ventral.front().shift)>1.e-6)
                    contact_loft(result,{shell.ventral,ShellProfile::Upright,{},-1.},structure,id,load);
            }
            if(id==Keel && grid.lost && shell.axis==ShellProfile::Body && shell.rows.size()>1){
                exposed_frames(result,start,shell,structure);
                continue;
            }
            // Keep an inner frame as a last contact surface for stripped
            // wrecks. The rectangular material grid extends beyond the
            // curved shell and must never replace one eroded nacelle
            // while other, measured exterior surfaces still bear load.
            if(start!=result.size() || !grid.lost)continue;
        }
        const bool inside=p.internal_engine && within_body(spec,p.center);
        if(grid.lost>0){
            // Greedy parallelepiped covering of the surviving voxels. The
            // narrow phase sees the actual gap, not a full parent AABB.
            std::array<bool,MaterialGrid::size> used{};
            auto intact=[&](int i,int j,int k){
                const auto n=MaterialGrid::index(i,j,k);
                return !used[n] && grid.strain[n]<1.f;
            };
            for(int i=0;i<12;i++)for(int j=0;j<4;j++)for(int k=0;k<4;k++){
                if(!intact(i,j,k))continue;
                int x=i+1,y=j+1,z=k+1;
                while(z<4 && intact(i,j,z))++z;
                auto strip=[&](int u,int v){
                    for(int a=k;a<z;a++)if(!intact(u,v,a))return false;
                    return true;
                };
                while(y<4 && strip(i,y))++y;
                auto plane=[&](int u){
                    for(int a=j;a<y;a++)if(!strip(u,a))return false;
                    return true;
                };
                while(x<12 && plane(x))++x;
                for(int a=i;a<x;a++)for(int b=j;b<y;b++)for(int c=k;c<z;c++)
                    used[MaterialGrid::index(a,b,c)]=true;
                auto& cell=(shell?frame:result).emplace_back();
                const int axis=MaterialGrid::axis(p.half);
                for(int bit=0;bit<8;bit++){
                    Vec q=MaterialGrid::point(p,bit&(1<<axis)?x:i,bit&(1<<((axis+1)%3))?y:j,
                                              bit&(1<<((axis+2)%3))?z:k);
                    auto location=structure.material_point(id,inside?behind_frames(spec,q):q)+load;
                    if(fuselage){
                        const double t=saturate(.5+.5*(q.z-p.center.z)/p.half.z);
                        const double scale=id==Nose?.114+.886*std::pow(t,.661):id==Tail?1.-.38*t:1.-.14*std::abs(2.*t-1.);
                        location.x*=scale;
                        location.y=p.center.y+(location.y-p.center.y)*scale;
                    }
                    if(wheel)location=hinge.point(location,stroke*saturate(-q.y/spec.gear_height_m));
                    if(id==StabL||id==StabR)location=p.center+rotate(location-p.center,{1.,0.,0.},structure.wing_state(id-StabL).elevator.angle);
                    if(id==FinL||id==FinR){
                        const Vec pin=p.center+Vec{0.,0.,.38*p.half.z};
                        if(q.z>pin.z)location=pin+rotate(location-pin,{0.,1.,0.},structure.wing_state(id-FinL).rudder.angle);
                    }
                    cell.point[bit]=location;
                }
                cell.fit(id);
            }
            continue;
        }
        const Shape nominal{p.center,p.half,id};
        for(int j=0;j<count;++j){
            auto& cell=result.emplace_back();
            for(int bit=0;bit<8;++bit){
                const double t=(j+(bit>>2))/double(count);
                const int pair=bit&3;
                const auto start=nominal.corner(pair),end=nominal.corner(pair+4);
                const auto rest=start+(end-start)*t;
                auto point=structure.material_point(id,inside?behind_frames(spec,rest):rest)+load;
                if(fuselage) {
                    const double scale=id==Nose?.114+.886*std::pow(t,.661):id==Tail?1.-.38*t:1.-.14*std::abs(2.*t-1.);
                    point.x*=scale;
                    point.y=p.center.y+(point.y-p.center.y)*scale;
                }
                if(wheel)point=hinge.point(point,stroke*saturate(-point.y/spec.gear_height_m));
                if(id==StabL || id==StabR){
                    const auto& surface=structure.wing_state(id-StabL);
                    point=p.center+rotate(point-p.center,{1.,0.,0.},surface.elevator.angle);
                }
                if(id==FinL||id==FinR){
                    const double hinge=p.center.z+p.half.z*.38;
                    if(point.z>hinge){
                        const Vec joint{p.center.x,p.center.y,hinge};
                        point=joint+rotate(point-joint,{0.,1.,0.},structure.wing_state(id-FinL).rudder.angle);
                    }
                }
                cell.point[bit]=point;
            }
            cell.fit(id);
        }
    }
    if(spec.id=="F-15C" && !structure.part(Keel).detached && structure.brake()>.001){
        // Tessellate the moving crown at contact resolution. The force
        // currently goes to the keel, as there is no separate fracture ID.
        for(int span=0;span<4;++span)for(int row=0;row<6;++row){
            auto& panel=result.emplace_back();
            for(int bit=0;bit<8;++bit){
                const double t=(row+(bit>>2))/6.;
                const double width=.58+.066*std::sin(std::numbers::pi*t)-.029*t;
                const double x=width*(.5*(span+(bit&1))-1.);
                const double h=.052-eagle::dorsal_fall*t-eagle::dorsal_sag*std::sin(std::numbers::pi*t)-(.445-.096*t)*x*x;
                const Vec local{x,h-(bit&2?0.:.06),eagle::dorsal_length*t};
                panel.point[bit]=structure.material_point(Keel,eagle::dorsal_pivot)+
                    rotate(local,{1.,0.,0.},-eagle::dorsal_travel*structure.brake());
            }
            panel.fit(Keel);
        }
    }
    for(int i=0;i<spec.engine_count;++i){
        const auto& motor=spec.units[i];
        const auto& mount=structure.part(engine_part(i));
        if(mount.detached || motor.blades<1 || motor.diameter<.1)continue;
        const double r=motor.diameter*.5;
        Vec origin=motor.point;
        if(wing(mount.parent))origin+=structure.wing_state((mount.parent-RootL)%2).offset(plan,origin);
        if(motor.paired){
            const int count=motor.blades/2;
            for(int row=0;row<2;++row){
                const double sign=row?-1.:1.;
                const auto hub=origin+Vec{0.,0.,-.5*sign*av90::gap};
                for(int blade=0;blade<count;++blade){
                    const auto tip=structure.blade_tip(i,row*count+blade);
                    const double angle=sign*f.engines[i].prop_angle+
                        (2.*blade+row)*std::numbers::pi/count;
                    const double c=std::cos(angle),s=std::sin(angle);
                    // SkinCell::fit pairs the thickness vertices on bit 1
                    // when it integrates patch area. Bit 0 is radial and
                    // bit 2 is chord, matching the main wing convention.
                    Corners points{};
                    for(size_t k=0;k<std::size(av90::span);++k){
                        const auto& p=av90::span[k];
                        if(p.radius>tip)break;
                        const double twist=sign*radians*(f.engines[i].blade_deg+p.twist);
                        const double ct=std::cos(twist),st=std::sin(twist);
                        for(int bit=0;bit<8;bit+=2){
                            const double chord=(bit&4?.5:-.5)*p.chord+sign*p.sweep;
                            const double depth=(bit&2?.5:-.5)*p.chord*p.thickness;
                            const double x=r*p.radius,y=ct*chord-st*depth;
                            points[bit]=points[bit+1];
                            points[bit+1]=hub+Vec{c*x-s*y,s*x+c*y,st*chord+ct*depth};
                        }
                        if(k){
                            auto& cell=result.emplace_back();
                            cell.chord_bit=4;
                            cell.rotor=i;cell.blade=row*count+blade;cell.segment=int(k)-1;
                            cell.point=points;
                            cell.fit(engine_part(i));
                        }
                    }
                }
            }
            continue;
        }
        for(int blade=0;blade<motor.blades;++blade){
            auto& cell=result.emplace_back();
            const auto angle=f.engines[i].prop_angle+2.*std::numbers::pi*blade/motor.blades;
            for(int bit=0;bit<8;++bit){
                const double half=(bit&1)?.034:.061;
                const Vec offset{(bit&1)?r:.136*r,((bit&2)?half:-half)*r,(bit&4)?.032:-.032};
                cell.point[bit]=origin+rotate(offset,{0.,0.,1.},angle);
            }
            cell.fit(engine_part(i));
        }
    }
    if(result.empty())return frame;
    return result;
}

namespace {
BearingFace bearing_face(const SkinCell& patch,const Motion& body,Vec point){
    BearingFace result{{},patch.bearing_cell};
    const int chord=patch.chord_bit;
    if(chord==0)return result;
    // Thickness is bit 1. For a wing bit 2 follows the chord, whereas
    // a lofted tail uses bit 0. Interpolate in the actual deformed cell
    // so a swept or deflected edge does not inherit the root thickness.
    const auto& v=patch.point;
    const int span=chord^5;
    const auto mid=[&](int i){return (v[i]+v[i|2])*.5;};
    const auto along=[](Vec x,Vec a,Vec b){
        const Vec d=b-a;
        return saturate((x-a).dot(d)/std::max(1.e-12,d.squared()));
    };
    const double s=along(point,mid(0),mid(span));
    const auto blend=[&](int i){return mid(i)*(1.-s)+mid(i|span)*s;};
    const double c=along(point,blend(0),blend(chord));
    const auto depth=[&](int i){
        return (v[i|2]-v[i])*(1.-s)+(v[i|2|span]-v[i|span])*s;
    };
    result.thickness=body.basis.world(depth(0)*(1.-c)+depth(chord)*c)*(.5*patch.layers);
    return result;
}
}

ContactBand contact_band(const Crossing& hit,Vec relative,double radius,double dt){
    // The edge sweeps a narrow strip. A broad-side strike occupies the
    // full circular footprint. Slip changes the swept area, never the
    // available energy, which is measured after impulse exchange.
    const auto n=hit.normal;
    double width=radius;
    for(const auto& f:{hit.face_a,hit.face_b}){
        const double h=f.thickness.length();
        if(h<=1.e-8 || h>=radius)continue;
        const double cosine=std::clamp(f.thickness.dot(n)/h,-1.,1.);
        const double projected=std::sqrt(h*h+(radius*radius-h*h)*cosine*cosine);
        width=std::min(width,projected);
    }
    const auto slip=(relative-n*relative.dot(n)).length();
    const double sweep=slip*std::max(0.,dt);
    const double area=width*(std::numbers::pi*radius+2.*sweep);
    // Spread the work on the instantaneous area only. Adjacent substeps
    // move this patch along the path, so inflating its radius by travelled
    // distance here would smear the same sweep a second time.
    return {std::sqrt(width*radius),area,width};
}

std::optional<Crossing> intersect(const Motion& a,const SkinCell& x,const Motion& b,const SkinCell& y,double dt) {
    const auto& ax=x.bounds;const auto& by=y.bounds;
    const auto offset=Vec::between(a.pos,b.pos);
    const auto delta=offset+b.basis.world(by.center)-a.basis.world(ax.center);
    const auto velocity=b.point_velocity(by.center)-a.point_velocity(ax.center);
    const double reach=ax.half.length()+by.half.length()+velocity.length()*dt;
    if(delta.squared()>reach*reach)return {};
    Corners lhs{},rhs{};
    for(int i=0;i<8;++i){
        lhs[i]=a.basis.world(x.point[i]);
        rhs[i]=offset+b.basis.world(y.point[i]);
    }
    double begin=0.,end=dt,depth=1.e20;
    Vec normal{},enter{};
    auto separates=[&](Vec axis){
        if(axis.squared()<1.e-14)return false;
        axis=axis.normalized();
        double lo_a=1.e20,lo_b=1.e20,hi_a=-1.e20,hi_b=-1.e20;
        for(int i=0;i<8;++i) {
            const auto u=axis.dot(lhs[i]),v=axis.dot(rhs[i]);
            lo_a=std::min(lo_a,u);hi_a=std::max(hi_a,u);
            lo_b=std::min(lo_b,v);hi_b=std::max(hi_b,v);
        }
        const auto rate=axis.dot(velocity);
        const double d0=lo_a-hi_b,d1=hi_a-lo_b;
        if(std::min(-d0,d1)<depth){
            depth=std::min(-d0,d1);
            normal=d1<-d0?axis:-axis;
        }
        if(std::abs(rate)<1.e-8)return d0>0.||d1<0.;
        double start=d0/rate,stop=d1/rate;
        if(start>stop)std::swap(start,stop);
        if(start>begin){begin=start;enter=rate<0.?axis:-axis;}
        end=std::min(end,stop);
        return end<begin;
    };
    // The cells are tapered and may be twisted. Evaluate both triangles
    // on each non-planar face, then every edge/edge candidate normal.
    for(const auto *h:{&lhs,&rhs})for(const auto& face:faces){
        const auto pt=(*h)[face[0]];
        const auto u=(*h)[face[1]]-pt,v=(*h)[face[2]]-pt,w=(*h)[face[3]]-pt;
        if(separates(u.cross(v)) || separates(v.cross(w)))return {};
    }
    for(const auto& ei:edges){
        const auto xdir=lhs[ei[1]]-lhs[ei[0]];
        for(const auto& ej:edges)if(separates(xdir.cross(rhs[ej[1]]-rhs[ej[0]])))return {};
    }
    if(begin>0.)normal=enter;
    const auto shift=velocity*begin;
    const auto xhit=support(lhs,normal),yhit=support(rhs,-normal)+shift;
    // Project the smaller support into the common patch. Refining the
    // tangent coordinates avoids placing the impulse at the centre of a
    // large flat target when a narrow winglet touches one end of it.
    Vec common=(xhit+yhit)*.5;
    for(int n=0;n<3;++n){
        const auto project=[](Vec p,const Motion& m,const Shape& box){
            const auto q=m.basis.body(p)-box.center;
            return m.basis.world(box.center+Vec{std::clamp(q.x,-box.half.x,box.half.x),
                std::clamp(q.y,-box.half.y,box.half.y),std::clamp(q.z,-box.half.z,box.half.z)});
        };
        const auto p=project(common,a,ax);
        const auto q=project(common-offset-shift,b,by)+offset+shift;
        const auto direction=(p+q)*.5-common;
        common+=direction-normal*normal.dot(direction);
    }
    const auto arm_a=a.basis.body(common),arm_b=b.basis.body(common-offset-shift);
    return Crossing{begin/std::max(1.e-9,dt),std::max(0.,depth),normal,arm_a,arm_b,
                    ax.part,by.part,x.interval,y.interval,x.panel,y.panel,std::max(0.,end-begin),
                    bearing_face(x,a,arm_a),bearing_face(y,b,arm_b)};
}

namespace {
struct SweptBounds {
    Vec lo,hi;
    static SweptBounds of(const Motion& body,const Shape& shape,Vec offset,double dt){
        const auto& axes=body.basis;
        const auto extent=[](Vec axis){return Vec{std::abs(axis.x),std::abs(axis.y),std::abs(axis.z)};};
        const auto radius=extent(axes.right)*shape.half.x+extent(axes.up)*shape.half.y+
                          extent(axes.back)*shape.half.z;
        // intersect() uses a linear sweep at the same point velocity.
        // Bound the full path, including rotation about an offset CG.
        const auto travel=body.point_velocity(shape.center)*(.5*dt);
        const auto center=offset+axes.world(shape.center)+travel;
        const auto half=radius+extent(travel)+Vec{1.e-8,1.e-8,1.e-8};
        return {center-half,center+half};
    }
    void include(const SweptBounds& b){
        lo={std::min(lo.x,b.lo.x),std::min(lo.y,b.lo.y),std::min(lo.z,b.lo.z)};
        hi={std::max(hi.x,b.hi.x),std::max(hi.y,b.hi.y),std::max(hi.z,b.hi.z)};
    }
    bool overlaps(const SweptBounds& b)const{
        return hi.x>=b.lo.x && lo.x<=b.hi.x && hi.y>=b.lo.y && lo.y<=b.hi.y &&
               hi.z>=b.lo.z && lo.z<=b.hi.z;
    }
};
}

std::vector<Crossing> manifold(const Motion& a,const std::vector<SkinCell>& x,
                              const Motion& b,const std::vector<SkinCell>& y,double dt,FrameWorkers* jobs){
    std::vector<Crossing> contacts;
    if(x.empty() || y.empty())return contacts;
    const auto gap=Vec::between(a.pos,b.pos);
    // Adjacent patches of the same loft are usually close in space.
    // Keep the original traversal order for simultaneous hits and seam
    // reduction. Every candidate still passes the exact face/edge sweep.
    constexpr size_t group=12;
    std::vector<SweptBounds> patches,groups;
    patches.reserve(y.size());
    groups.reserve((y.size()+group-1)/group);
    for(const auto& pb:y){
        const auto bounds=SweptBounds::of(b,pb.bounds,gap,dt);
        if(patches.size()%group==0)groups.push_back(bounds);
        else groups.back().include(bounds);
        patches.push_back(bounds);
    }
    // Broad phase retains the original traversal order. Only distribute
    // independent face sweeps, never the coupled pressure/impulse solve.
    struct Pair {const SkinCell *a,*b;};
    std::vector<Pair> candidates;
    auto test=[&](Pair pair,std::vector<Crossing>& out){
        const auto hit=intersect(a,*pair.a,b,*pair.b,dt);
        if(!hit)return;
        const auto closing=a.point_velocity(hit->arm_a)-b.point_velocity(hit->arm_b);
        if(closing.dot(hit->normal)>.004)out.push_back(*hit);
    };
    const bool parallel=jobs && jobs->size();
    for(const auto& pa:x){
        const auto bounds=SweptBounds::of(a,pa.bounds,{},dt);
        for(size_t j=0;j<groups.size();++j){
            if(!bounds.overlaps(groups[j]))continue;
            const auto last=std::min((j+1)*group,y.size());
            for(size_t k=j*group;k<last;++k){
                if(!bounds.overlaps(patches[k]))continue;
                if(parallel)candidates.push_back({&pa,&y[k]});
                else test({&pa,&y[k]},contacts);
            }
        }
    }
    constexpr size_t grain=48;
    if(candidates.size()<2*grain){
        for(auto pair:candidates)test(pair,contacts);
    }else{
        // Batches can finish in any order. Concatenating in index order
        // preserves ties in the stable sort and therefore seam ownership.
        struct alignas(64) Batch {std::vector<Crossing> hits;};
        std::vector<Batch> batches((candidates.size()+grain-1)/grain);
        jobs->for_each(unsigned(batches.size()),[&](unsigned i){
            const auto end=std::min(candidates.size(),(i+1)*grain);
            for(size_t k=i*grain;k<end;++k)test(candidates[k],batches[i].hits);
        });
        for(auto& batch:batches)contacts.insert(contacts.end(),batch.hits.begin(),batch.hits.end());
    }
    std::stable_sort(contacts.begin(),contacts.end(),[](const Crossing& a,const Crossing& b){
        if(a.fraction==b.fraction)return a.depth>b.depth;
        return a.fraction<b.fraction;
    });
    std::vector<Crossing> reduced;
    // Only the first layer shares load at this instant. Keep spatially
    // distinct contacts on the same module, discard duplicated seam faces.
    for(const auto& hit:contacts){
        bool duplicate=false;
        for(auto& previous:reduced){
            if((previous.arm_a-hit.arm_a).squared()>=.16 || previous.normal.dot(hit.normal)<=.89)continue;
            // The proximity test above suppresses redundant bearing points.
            // Joining durations requires stricter evidence: the very same
            // material path and normal, with no physical gap between cells.
            const double lag=(hit.fraction-previous.fraction)*dt;
            const auto across=[&](Vec offset){return offset.cross(previous.normal).squared();};
            if(previous.id_a==hit.id_a && previous.id_b==hit.id_b &&
               previous.normal.dot(hit.normal)>1.-1.e-8 && lag<=previous.duration_s+1.e-10 &&
               across(a.basis.world(hit.arm_a-previous.arm_a))<4.e-8 &&
               across(b.basis.world(hit.arm_b-previous.arm_b))<4.e-8)
                previous.duration_s=std::max(previous.duration_s,lag+hit.duration_s);
            duplicate=true;
            break;
        }
        // Later hits can extend an existing interval. Admit a new one
        // only in the current surface layer, as for the intact shell.
        if(!duplicate && reduced.size()<8 && hit.fraction<=contacts.front().fraction+.12)
            reduced.push_back(hit);
    }
    return reduced;
}
} // namespace aircombat
