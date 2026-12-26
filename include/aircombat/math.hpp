// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <aircombat/terrain.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {

inline constexpr double radians = std::numbers::pi/180.;
inline constexpr double gravity = 9.80665;
inline double saturate(double x) { return std::clamp(x,0.,1.); }

// Body vectors: right, up, aft. World vectors: east, up, south.
// Both are right-handed. Only the JSBSim adapter handles NED/FRD conversion.
struct Vec {
    double x=0,y=0,z=0;
    constexpr Vec operator+(Vec v) const {return {x+v.x,y+v.y,z+v.z};}
    constexpr Vec operator-(Vec v) const {return {x-v.x,y-v.y,z-v.z};}
    constexpr Vec operator-() const {return {-x,-y,-z};}
    constexpr Vec operator*(double a) const {return {x*a,y*a,z*a};}
    constexpr Vec operator/(double a) const {return {x/a,y/a,z/a};}
    Vec& operator+=(Vec v) {return *this=*this+v;}
    Vec& operator-=(Vec v) {return *this=*this-v;}
    Vec& operator*=(double a) {return *this=*this*a;}
    double dot(Vec v) const {return x*v.x+y*v.y+z*v.z;}
    Vec cross(Vec v) const {return {y*v.z-z*v.y,z*v.x-x*v.z,x*v.y-y*v.x};}
    double squared() const {return dot(*this);}
    double length() const {return std::sqrt(squared());}
    Vec normalized() const {const auto l=length();return l>1e-8 ? *this/l : Vec{};}
    bool finite() const {return std::isfinite(x)&&std::isfinite(y)&&std::isfinite(z);}
    Geo added_to(const Geo& g) const {return offset(g,{x,-z,y});}
    static Vec between(const Geo& from,const Geo& to) {
        const auto d=relative(from,to);
        return {d.east,d.up,-d.north};
    }
};

struct Frame {
    Vec right,up,back;
    Frame(double heading,double pitch,double roll) {
        const double h=heading*radians,p=pitch*radians,r=roll*radians;
        const double ch=std::cos(h),sh=std::sin(h),cp=std::cos(p),sp=std::sin(p);
        const Vec lateral{ch,0,sh}, vertical{-sh*sp,cp,ch*sp};
        right=lateral*std::cos(r)-vertical*std::sin(r);
        up=lateral*std::sin(r)+vertical*std::cos(r);
        back={-sh*cp,-sp,ch*cp};
    }
    Vec world(Vec v) const {return right*v.x+up*v.y+back*v.z;}
    Vec body(Vec v) const {return {right.dot(v),up.dot(v),back.dot(v)};}
};
} // namespace aircombat
