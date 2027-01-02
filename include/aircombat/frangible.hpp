// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/airfields.hpp>
#include <aircombat/motion.hpp>
#include <functional>
#include <map>
#include <memory>
#include <string>
#include <vector>

namespace aircombat {
// What stands beside a runway on supports that are made to give way: distance
// signs, edge lights, approach lights, glide path lamps and wind cones. Every support is a length of tube with
// a section and a material. It bends, yields and parts under the load that it
// carries, and what it carried goes on with the mass and the motion it has then.

// A section carries its flow stress until it has strained this far.
struct Stock {
    double density,young,shear,flow,strain;
};
// 6061-T6 and A356-T6 by the minimum values of the Aluminum Association, the
// flow stress halfway from yield to rupture. Glass fibre pultrusion breaks
// with hardly any plastic strain: typical values, not a certified laminate.
inline constexpr Stock wrought_aluminium{2700.,69.e9,26.e9,293.e6,.10};
inline constexpr Stock cast_aluminium{2680.,72.4e9,27.e9,200.e6,.035};
inline constexpr Stock glass_fibre{1900.,23.e9,3.5e9,240.e6,.002};
inline constexpr Stock mild_steel{7850.,205.e9,79.e9,330.e6,.22};

struct Section {
    double area=0.,bend=0.,second=0.,polar=0.; // m2, plastic modulus m3, m4, m4
    double outer=0.,wall=0.;
    double side=0.,leg=0.,leg_second=0.; // of a lattice: its width, and bend and second of one leg
    static Section tube(double outer,double wall);
    static Section box(double width,double height,double wall);
    // Four legs of this tube on a square of this side.
    static Section lattice(double side,double outer,double wall);
    // Without plastic strain.
    Section brittle()const;
    // Wall of a tube that carries this moment when all of it flows.
    static double wall_for(double outer,double moment,double flow);
    // Force that dents a tube to half its depth, after Wierzbicki and Suh 1988:
    // 16 m sqrt(2 pi/3 D/t w/D) with the plate moment m of its wall. Written
    // down without the paper at hand, see docs/approach-lights.md.
    double dent(const Stock&)const;
    // That force over the face of the tube.
    double hardness(const Stock&)const;
    // Depth at which it takes that force.
    double stroke(const Stock&)const;
    // Work at one place that cuts the member through.
    double sever(const Stock&)const;
};

// One length of a support between the centres of two pieces.
struct Joint {
    int a=-1,b=-1;        // pieces, -1 is the ground
    Vec at{};             // about the foot, axes of the strip
    int axis=1;           // along the member: 0 across the strip, 1 up
    Stock stock{};
    Section body{},neck{}; // the tube, and the section where it parts
    double length=1.;     // of tube between the centres
    double notch=.01;     // length of the neck along the member
    // State. Loads act on b, in the axes of a.
    Vec force{},moment{};
    double spent=0.;      // part of the strain to rupture that is used up
    double plastic_j=0.;
    bool parted=false;
    double axial_limit()const{return neck.area*stock.flow;}
    double shear_limit()const;
    double bend_limit()const{return neck.bend*stock.flow;}
    double twist_limit()const;
    // Load over capacity, 1 where the neck flows.
    double use()const;
    Vec stiffness()const; // along, across
    Vec turning()const;   // about the member, across
};

struct Piece {
    Motion body;          // pos is exact when a body comes near, see place
    Vec rest{},place{};   // centre of gravity about the foot
    std::vector<SkinCell> cells; // about the centre of gravity
    Vec middle{},half{};  // box around the cells
    double dent_n=0.,stroke_m=1.; // what its wall passes on at this depth, N
    double wall_pa=0.;
    double sever_j=1.e30; // work at one dent that cuts through
    struct Dent {Vec at;double work_j=0.;};
    std::vector<Dent> dents;
    bool tied=true;       // a chain of joints leads to the ground
    bool sunk=false;
    Vec was{},ahead{},above{}; // where it was when it last moved
    double across(Vec at)const; // half the width of the box at this point
};

class Fitting {
public:
    enum class Kind:int {board,rack,cone,edge,slope};
    Kind kind{};
    int strip=0,row=0;    // place in the tables, for the picture
    Geo foot{};
    Frame axes{0,0,0};    // right, up and back of the strip
    std::vector<Piece> pieces;
    std::vector<Joint> joints;
    bool disturbed=false,resting=false;

    static Fitting board();
    // Level of the lights above the ground at the left, the middle and the right.
    static Fitting rack(int half,double level,std::array<double,3> ground);
    static Fitting cone(const Stock& pole=glass_fibre);
    static Fitting edge();
    static Fitting slope(); // one of the four units of a PAPI
    void stand(Geo foot,double heading_deg);

    double mass()const;
    double height()const;
    // One contact of a moving body with one piece.
    struct Blow {
        const Crossing& hit;  // a is the body, b the piece
        Vec approach,after;   // of the body against the piece
        double closing,seconds;
        double across;        // half the width of what is struck, m
        Vec impulse{};        // on the body
        double work=0.,share=0.; // J, and the part for the body
    };
    struct Receiver {
        std::function<double(const Blow&)> limit; // N s, nothing for a rigid body
        std::function<double(const Blow&)> yield; // Pa, how the body shares the work
        std::function<void(const Blow&)> take;
        FrameWorkers* jobs=nullptr;
    };
    // An impulse in N s at a point about the foot, in the axes of the strip.
    void push(int piece,Vec at,Vec impulse);
    // Equal and opposite impulses between the body and the pieces.
    bool strike(Motion& body,const std::vector<SkinCell>& skin,double h,const Receiver&);
    bool strike(Motion& body,const std::vector<SkinCell>& skin,double h){return strike(body,skin,h,Receiver{});}
    struct Surroundings {
        std::function<Floor(Geo)> ground;
        std::function<std::pair<Vec,double>(Geo)> air; // wind and density
    };
    void advance(double h,const Surroundings&);
    void advance(double h){advance(h,Surroundings{});}
    // Ahead of the step of the world, which later adds only what is missing.
    void hasten(double h,const Surroundings& around){advance(h,around);ahead+=h;}
    double ahead=0.;

    // Where the work and the momentum went, for the checks.
    struct Ledger {
        double received_j=0.; // from bodies, without the crushing
        double crushed_j=0.;
        double plastic_j=0.,released_j=0.,damped_j=0.,ground_j=0.,air_j=0.;
        Vec received{},external{}; // impulses from bodies, and all others
    } ledger;
    Vec momentum()const;
    double kinetic()const;
    double elastic()const;
    double potential()const;
private:
    double step_=.001,damping_=0.,bending_=0.,quiet_=0.;
    void settle();        // stiffness has set the longest step
    void part(Joint&);
    void links(double h);
    Piece& add(Vec centre,double mass,Vec inertia,const Section& wall,const Stock& stock,std::vector<std::pair<Vec,Vec>> boxes,int part);
};

// All of them on the chart, and the ones that something has come near to.
class Fittings {
public:
    explicit Fittings(const std::string& guide);
    std::map<int,Fitting> active;
    // Places whose fitting may touch a body within this distance, built on demand.
    void near(Geo centre,double reach,std::vector<int>& out);
    void forget(); // drops the untouched ones when many have gathered
    void advance(double h,const Fitting::Surroundings&,bool early=false);
    int size()const;
    struct Site {
        Fitting::Kind kind;
        int strip,row;
        double along,across,foot; // in the strip, above its datum
        double height;            // above the foot
        double spread;            // to either side
        int half=0;
        double level=0.;
        std::array<double,3> ground{};
    };
    const Site& site(int index)const;
private:
    struct Table;
    std::shared_ptr<const Table> table_;
};
} // namespace aircombat
