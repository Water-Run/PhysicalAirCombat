// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <aircombat/store_body.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/array.hpp>
#include <algorithm>
#include <cmath>

namespace godot {
// A stand-alone bench. No World, FDM, disk reads or command queue per
// frame. Each reader owns the same kind of state as one carried article.
class FlightDetector final:public RefCounted {
    GDCLASS(FlightDetector,RefCounted)
    aircombat::DetectorState sensor{};
    aircombat::DetectorPixels pixels{};
    const aircombat::ReceiverLayout* layout=nullptr;
protected:
    static void _bind_methods(){
        ClassDB::bind_method(D_METHOD("configure","type"), &FlightDetector::configure);
        ClassDB::bind_method(D_METHOD("observe","steps","spot","second","brightness","ambient","flags"), &FlightDetector::observe);
    }
public:
    Dictionary configure(int type){
        Dictionary out;
        layout=nullptr;sensor={};pixels={};
        if(type<=1 || type>=int(aircombat::Weapon::count))return out;
        const auto& profile=aircombat::receiver_layout(aircombat::Weapon(type));
        if(profile.pattern==aircombat::ReceiverLayout::none)return out;
        layout=&profile;
        out["pattern"]=int(layout->pattern);
        out["cooling"]=layout->cooling;
        out["grid"]=aircombat::detector_grid;
        out["core"]=layout->core;
        out["skirt"]=layout->skirt;
        out["battery"]=sensor.capacity_j;
        out["sink"]=sensor.cooling_j;
        out["period"]=sensor.step_s;
        Array bands;
        for(const auto& b:layout->bands)if(b.apertures)
            bands.push_back(Array::make(b.inner,b.outer,b.apertures,b.fraction,b.offset));
        out["bands"]=bands;
        Array units;
        for(const auto& part:aircombat::store_units)units.push_back(Array::make(part.start,part.stop,part.radius));
        out["units"]=units;
        out["radius"]=aircombat::Avionics::body_radius(aircombat::Weapon(type));
        return out;
    }

    Dictionary observe(int steps,Vector2 spot,Vector2 second,double brightness,double ambient,int flags){
        Dictionary out;
        if(!layout || steps<0 || steps>360 || !std::isfinite(brightness+ambient) ||
           !spot.is_finite() || !second.is_finite())return out;
        aircombat::DetectorField field;
        field.ambient=std::clamp(ambient,-90.,90.);
        field.powered=flags&1;field.cooler=flags&2;field.uncovered=flags&4;
        const double light=std::clamp(brightness,0.,1.);
        field.add(spot.x,spot.y,light);
        if(flags&8)field.add(second.x,second.y,light*.65);
        PackedVector2Array samples;
        samples.resize(steps);
        for(int i=0;i<steps;++i){
            sensor.step(*layout,field,i+1==steps?&pixels:nullptr);
            samples.set(i,Vector2(sensor.reading.transmitted,sensor.output));
        }
        if(!steps)sensor.reading=sensor.expose(*layout,field,&pixels);
        out["trace"]=samples;
        out["housing"]=sensor.housing;out["element"]=sensor.element;
        out["energy"]=sensor.energy;out["cold"]=sensor.cold_store;
        out["phase"]=sensor.phase;out["omega"]=sensor.angular_speed;
        out["watts"]=sensor.draw_w;out["used"]=sensor.spent_j;
        out["ambient"]=sensor.ambient_j;out["pumped"]=sensor.pumped_j;
        out["error"]=sensor.heat_error();
        out["input"]=sensor.reading.input;out["transmitted"]=sensor.reading.transmitted;
        out["output"]=sensor.output;out["gain"]=sensor.reading.gain;
        out["spot"]=Vector2(sensor.reading.x,sensor.reading.y);
        if(layout->pattern==aircombat::ReceiverLayout::imaging){
            PackedFloat64Array values;
            values.resize(aircombat::detector_grid*aircombat::detector_grid);
            std::copy(pixels.begin(),pixels.end(),values.ptrw());
            out["pixels"]=values;
        }
        return out;
    }
};
} // namespace godot
