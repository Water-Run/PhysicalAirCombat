// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/math.hpp>

namespace aircombat {

// Minimum-norm reactions for a pure couple on the surviving attachments.
// At each anchor r from the centroid the reaction is q cross r. Their sum
// is zero and their moments sum to I q with I = sum(|r|² 1 - r r^T).
// Use unit weights, one per tie, including coincident ties at one fitting.
class BearingCouple {
    Vec center_{},diagonal_{},off_{},q_{};
    unsigned count_=0;
public:
    void anchor(Vec point){
        const Vec r=point-center_;
        const double w=double(count_)/(count_+1.);
        ++count_;
        center_+=r/double(count_);
        const auto [x,y,z]=r;
        diagonal_+=Vec{y*y+z*z,x*x+z*z,x*x+y*y}*w;
        off_-=Vec{x*y,x*z,y*z}*w;
    }

    void resolve(Vec moment){
        const auto [x,y,z]=diagonal_;
        const auto [u,v,w]=off_;
        const double a=y*z-w*w,b=v*w-u*z,c=u*w-y*v;
        const double d=x*z-v*v,e=u*v-x*w,f=x*y-u*u;
        const double det=x*a+u*b+v*c;
        const double trace=x+y+z;
        if(det<=1.e-10*trace*trace*trace){
            // A single line can transmit no couple around its own axis.
            // Its other two principal moments are equal. A point cannot
            // support any moment, irrespective of the number of ties.
            q_=trace>1.e-14?moment*(2./trace):Vec{};
            return;
        }
        const auto [i,j,k]=moment;
        q_=Vec{a*i+b*j+c*k,b*i+d*j+e*k,c*i+e*j+f*k}/det;
    }
    Vec center() const {return center_;}
    Vec reaction(Vec point) const {return q_.cross(point-center_);}
};
} // namespace aircombat
