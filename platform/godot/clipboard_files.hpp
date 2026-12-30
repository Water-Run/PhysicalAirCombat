// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/classes/image.hpp>
#include <cstring>
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <shellapi.h>
#include <vector>
#endif

namespace pac_clipboard {
// Probe format availability only on the event thread. Retrieving delayed
// clipboard formats can block on the owner of the Windows clipboard.
inline bool has_bitmap(){
#ifdef _WIN32
    return !IsClipboardFormatAvailable(CF_HDROP) &&
        (IsClipboardFormatAvailable(CF_DIB) || IsClipboardFormatAvailable(RegisterClipboardFormatW(L"PNG")));
#else
    return false;
#endif
}
inline godot::Ref<godot::Image> bitmap(){
#ifdef _WIN32
    // Release Windows handles before decoding, scaling or touching disk.
    godot::PackedByteArray bytes;
    int width=0,height=0;
    {
        if(!OpenClipboard(nullptr))return {};
        struct Guard {~Guard(){CloseClipboard();}} guard;
        const UINT png=RegisterClipboardFormatW(L"PNG");
        const bool encoded=png && IsClipboardFormatAvailable(png);
        auto source=GetClipboardData(encoded?png:CF_DIB);
        if(!source)return {};
        const auto size=GlobalSize(source);
        if(!size || size>144u*1024u*1024u)return {};
        const auto* data=static_cast<const unsigned char*>(GlobalLock(source));
        if(!data)return {};
        struct Unlock {HGLOBAL block;~Unlock(){GlobalUnlock(block);}} unlock{source};
        if(encoded){
            if(size<24 || size>32u*1024u*1024u || std::memcmp(data,"\x89PNG\r\n\x1a\n",8))return {};
            auto big=[&](int at){unsigned v=0;for(int j=0;j<4;++j)v=v*256u+data[at+j];return v;};
            if(big(16)>16384 || big(20)>16384 || big(16)*big(20)>33554432u)return {};
            bytes.resize(size);
            std::memcpy(bytes.ptrw(),data,size);
        }else{
            if(size<sizeof(BITMAPINFOHEADER))return {};
            BITMAPINFOHEADER header{};
            std::memcpy(&header,data,sizeof(header));
            if(header.biSize<sizeof(header) || header.biSize>size || header.biPlanes!=1 ||
                header.biWidth<=0 || header.biWidth>16384 || header.biHeight==0 ||
                header.biHeight < -16384 || header.biHeight>16384 ||
                (header.biBitCount!=24 && header.biBitCount!=32) ||
                (header.biCompression!=BI_RGB && header.biCompression!=BI_BITFIELDS))return {};
            width=header.biWidth;
            height=header.biHeight<0?-header.biHeight:header.biHeight;
            if(width*height>33554432)return {};
            size_t offset=header.biSize;
            if(header.biCompression==BI_BITFIELDS){
                if(size<sizeof(header)+12 || header.biBitCount!=32)return {};
                DWORD masks[3]{};
                std::memcpy(masks,data+sizeof(header),12);
                if(masks[0]!=0xff0000 || masks[1]!=0x00ff00 || masks[2]!=0xff)return {};
                if(offset==sizeof(header))offset+=12;
            }
            if(offset>size || header.biClrUsed>(size-offset)/4)return {};
            offset+=4*header.biClrUsed;
            const int channels=header.biBitCount/8;
            const int stride=(width*channels+3)&~3;
            if(size-offset<size_t(stride)*height)return {};
            bytes.resize(width*height*3);
            auto* out=bytes.ptrw();
            for(int y=0;y<height;++y){
                const auto* row=data+offset+(header.biHeight<0?y:height-1-y)*stride;
                for(int x=0;x<width;++x,row+=channels){
                    *out++=row[2];*out++=row[1];*out++=row[0];
                }
            }
        }
    }
    if(width)return godot::Image::create_from_data(width,height,false,godot::Image::FORMAT_RGB8,bytes);
    godot::Ref<godot::Image> image;image.instantiate();
    if(image->load_png_from_buffer(bytes)==godot::OK)return image;
#endif
    return {};
}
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
