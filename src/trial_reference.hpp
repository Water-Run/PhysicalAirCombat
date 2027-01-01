// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/store_flight.hpp>
#include <algorithm>
#include <cmath>
#include <memory>
#include <string>
#include <vector>

namespace aircombat {

// An optional rehearsal for the editor's *unguided* materials test.
// Run the same aircraft, with the same controls, without introducing a
// second object. The recorded displacement belongs only to this lab.
// It never receives a live contact, a target track or pilot input.
class TrialReference {
    std::unique_ptr<World> preview_;
    std::vector<Vec> recorded_;
    Frame axes_{0.,0.,0.};
    Geo reference_{};
    Vec velocity_{};
    Geo initial_{};
    Vec initial_velocity_{};
    std::string key_;
    // The runtime dispatches preview requests on the session thread.
    // Restore the caller's clock even on a failed load or interrupted run.
    struct Clock {
        int rate=physics_hz;
        ~Clock(){set_physics_hz(rate);}
    };
public:
    static constexpr size_t segments=48;
    void clear(){
        preview_.reset();
        recorded_.clear();
        key_.clear();
    }

    bool measure(const std::string& key,const Mission& m,const std::string& root,
                 Terrain& terrain,double duration){
        if(m.test.kind<TestConditions::Kind::cannon || m.test.crossing ||
           m.players!=1 || !m.participants.empty() || (m.airborne && !m.airborne->location) ||
           m.scenario!=Scenario::free || duration<=0. || duration>9.000001)return false;
        Clock previous;
        set_physics_hz(m.physics_hz);
        if(key_!=key || !preview_){
            clear();
            Mission blank=m;
            blank.test.kind=TestConditions::Kind::flight;
            auto rehearsal=std::make_unique<World>(root,terrain,blank);
            if(rehearsal->slots.size()!=1 || !rehearsal->objects.empty())return false;
            const auto& actor=rehearsal->at(0);
            axes_=Frame(actor.initial.heading_deg,0.,0.);
            reference_=actor.geo();
            velocity_=actor.velocity();
            initial_=reference_;
            initial_velocity_=velocity_;
            recorded_.push_back({});
            key_=key;
            preview_=std::move(rehearsal);
        }
        const auto count=std::size_t(std::ceil(duration*preview_->hz));
        while(recorded_.size()<=count){
            auto& actor=preview_->at(0);
            if(!actor.alive())return false;
            const int before=preview_->tick;
            preview_->step();
            if(preview_->tick!=before+1 || !actor.alive())return false;
            // Let a marker carried by the free-fall frame advance on the
            // same clock as the exercise. Observe the aircraft in that frame.
            reference_=free_fall(reference_,velocity_,preview_->step_dt);
            recorded_.push_back(axes_.body(Vec::between(reference_,actor.geo())));
        }
        return true;
    }

    Vec at(double seconds) const {
        const double cursor=std::clamp(seconds*preview_->hz,0.,double(recorded_.size()-1));
        const auto earlier=std::size_t(cursor);
        const auto later=std::min(earlier+1,recorded_.size()-1);
        return recorded_[earlier]+(recorded_[later]-recorded_[earlier])*(cursor-earlier);
    }

    struct AirTrack {
        std::array<Vec,segments+1> samples{};
        std::array<double,segments+1> loss{},wind{};
    };
    // Observe the centre sample forward in time. The marker and initial
    // speed remain the operator's choices. Air resistance never moves the
    // stand to force a contact and the live aircraft is never queried.
    AirTrack gun_track(const Mission& m,Terrain& terrain,const TestConditions::Path& path,bool run_in)const{
        AirTrack result;
        const Vec drift=run_in?at(path.duration):Vec{};
        Geo start=axes_.world(path.start).added_to(initial_);
        if(run_in)start=axes_.world(drift).added_to(start);
        Effector probe{0,0,-1,Weapon::gun,start,initial_velocity_+axes_.world(path.velocity)};
        probe.gun=m.test.gun;probe.test_body=true;
        auto reference=initial_;
        Vec v=initial_velocity_;
        const double step=preview_->step_dt;
        result.samples[0]=path.start+drift;
        Vec previous=result.samples[0];
        size_t next=1;
        for(size_t n=0;next<=segments;++n){
            const double elapsed=n*step;
            const double drag=probe.drag_j,wind=probe.wind_j;
            travel_round(probe,m,terrain,elapsed,step);
            reference=free_fall(reference,v,step);
            const auto current=axes_.body(Vec::between(reference,probe.pos))-
                (run_in?at(elapsed+step):Vec{});
            while(next<=segments && path.duration*next/segments<=elapsed+step+1.e-10){
                const double alpha=saturate((path.duration*next/segments-elapsed)/step);
                result.samples[next]=previous+(current-previous)*alpha;
                result.loss[next]=std::lerp(drag,probe.drag_j,alpha);
                result.wind[next]=std::lerp(wind,probe.wind_j,alpha);
                ++next;
            }
            previous=current;
        }
        return result;
    }

    // A rigid translation of the lab fixture before the first frame.
    // Hand-entered offsets, speeds and the spacing of the test samples
    // are untouched. After this, the normal simulation owns all movement.
    void place(World& trial,double duration) const {
        const auto translation=axes_.world(at(duration));
        for(auto& sample:trial.objects)
            if(sample.test_body)sample.pos=translation.added_to(sample.pos);
    }
};
} // namespace aircombat
