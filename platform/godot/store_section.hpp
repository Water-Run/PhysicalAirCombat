// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <limits>
#include <numbers>
#include <vector>

namespace godot {
// Geometry only. A fresh instance collects the cut contour across the
// surfaces of one article. The source PackedScene is never modified.
class FlightStoreSection final:public RefCounted {
    GDCLASS(FlightStoreSection,RefCounted)
    static constexpr int sides=32;
    std::array<float,sides> radius{};

    template<class Packed,class T> static Packed pack(const std::vector<T>& v){
        Packed out;
        if(!v.empty()){
            out.resize(v.size());
            std::copy(v.begin(),v.end(),out.ptrw());
        }
        return out;
    }

    // Invoke the running engine's interpolation only at the crossing
    // edges. This preserves its precision and final rounding even when
    // the host extension was built with different contraction flags.
    template<class T> static T sample(const T& a,const T& b,double fraction){
        const StringName method("lerp");
        return Variant(a).call(method,b,fraction);
    }

    void edge(Vector2 a,Vector2 b){
        static const auto spokes=[]{
            std::array<Vector2,sides> directions{};
            for(int k=0;k<sides;++k){
                const auto phase=2.*std::numbers::pi*k/sides;
                directions[k]={real_t(std::cos(phase)),real_t(std::sin(phase))};
            }
            return directions;
        }();
        const auto line=b-a;
        for(int i=0;i<sides;++i){
            const auto d=spokes[i].cross(line);
            if(std::abs(d)<1.e-10)continue;
            const double along=a.cross(spokes[i])/d;
            if(along<-.00002 || along>1.00002)continue;
            const float r=float(a.cross(line)/d);
            if(r>.002f && (radius[i]==0.f || r<radius[i]))radius[i]=r;
        }
    }
protected:
    static void _bind_methods(){
        ClassDB::bind_method(D_METHOD("trim","geometry","pose","cut","fore"),&FlightStoreSection::trim);
        ClassDB::bind_method(D_METHOD("contour"),&FlightStoreSection::contour);
    }
public:
    PackedFloat32Array contour()const{
        PackedFloat32Array result;
        result.resize(sides);
        std::copy(radius.begin(),radius.end(),result.ptrw());
        return result;
    }
    Array trim(const Array& geometry,Transform3D pose,double cut,bool fore){
        if(geometry.size()!=5 || !std::isfinite(cut))return {};
        const PackedVector3Array vertices=geometry[0],normals=geometry[1];
        const PackedVector2Array uv=geometry[2];
        const PackedColorArray colors=geometry[3];
        const PackedInt32Array indices=geometry[4];
        const auto count=vertices.size(),length=indices.size();
        if(!count || count!=normals.size() || count!=uv.size() || count!=colors.size() ||
           !length || length%3!=0 || count>std::numeric_limits<int32_t>::max()/4)return {};
        const auto* p=vertices.ptr();
        const auto* n=normals.ptr();
        const auto* tex=uv.ptr();
        const auto* col=colors.ptr();
        const auto* key=indices.ptr();
        std::vector<Vector3> positions,directions;
        std::vector<Vector2> coords;
        std::vector<Color> ink;
        std::vector<int32_t> output;
        std::vector<int32_t> map(count,-1);
        std::vector<double> depth(count);
        positions.reserve(count);directions.reserve(count);
        coords.reserve(count);ink.reserve(count);output.reserve(length);
        const double sign=fore?1.:-1.;
        for(int64_t i=0;i<count;++i){
            const double d=sign*((pose.xform(p[i])).z-cut);
            depth[i]=d;
            if(d>0.)continue;
            map[i]=int32_t(positions.size());
            positions.push_back(p[i]);directions.push_back(n[i]);
            coords.push_back(tex[i]);ink.push_back(col[i]);
        }
        if(positions.empty())return {};
        for(int64_t j=0;j<length;j+=3){
            const auto* id=key+j;
            for(int k=0;k<3;++k)if(id[k]<0 || id[k]>=count)return {};
            const auto a=map[id[0]],b=map[id[1]],c=map[id[2]];
            if(a<0 && b<0 && c<0)continue;
            if(a>=0 && b>=0 && c>=0){
                output.push_back(a);output.push_back(b);output.push_back(c);
                continue;
            }
            int32_t polygon[6]{};
            int used=0,found=0;
            Vector2 rim[3]{};
            for(int k=0;k<3;++k){
                const auto i=id[k],h=id[(k+1)%3];
                if(map[i]>=0)polygon[used++]=map[i];
                if(!depth[i]){
                    const auto q=pose.xform(p[i]);
                    rim[found++]={q.x,q.y};
                }
                if(depth[i]*depth[h]>=0.)continue;
                const auto t=depth[i]/(depth[i]-depth[h]);
                polygon[used++]=int32_t(positions.size());
                const auto point=sample(p[i],p[h],t);
                positions.push_back(point);
                directions.push_back(sample(n[i],n[h],t).normalized());
                coords.push_back(sample(tex[i],tex[h],t));
                ink.push_back(sample(col[i],col[h],t));
                const auto q=pose.xform(point);
                rim[found++]={q.x,q.y};
            }
            if(found==2)edge(rim[0],rim[1]);
            for(int k=2;k<used;++k){
                output.push_back(polygon[0]);output.push_back(polygon[k-1]);output.push_back(polygon[k]);
            }
        }
        if(output.empty())return {};
        return Array::make(pack<PackedVector3Array>(positions),pack<PackedVector3Array>(directions),
                           pack<PackedVector2Array>(coords),pack<PackedColorArray>(ink),pack<PackedInt32Array>(output));
    }
};
} // namespace godot
