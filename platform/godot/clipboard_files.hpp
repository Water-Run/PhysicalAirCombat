// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <godot_cpp/variant/packed_string_array.hpp>
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <shellapi.h>
#include <vector>
#endif

namespace pac_clipboard {
// Godot exposes text and bitmaps. A Windows Explorer copy is instead
// CF_HDROP. This is queried only by an explicit paste in the composer.
inline godot::PackedStringArray files(){
    godot::PackedStringArray paths;
#ifdef _WIN32
    if(!IsClipboardFormatAvailable(CF_HDROP) || !OpenClipboard(nullptr))return paths;
    struct Guard {~Guard(){CloseClipboard();}} guard;
    auto drop=static_cast<HDROP>(GetClipboardData(CF_HDROP));
    if(!drop)return paths;
    const UINT count=DragQueryFileW(drop,0xffffffffu,nullptr,0);
    for(UINT i=0;i<count && i<65;++i){
        const UINT n=DragQueryFileW(drop,i,nullptr,0);
        if(!n || n>32767)continue;
        std::vector<wchar_t> path(n+1);
        if(DragQueryFileW(drop,i,path.data(),n+1)==n)
            paths.push_back(godot::String(path.data()));
    }
#endif
    return paths;
}
}
