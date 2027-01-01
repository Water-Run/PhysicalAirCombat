# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Typed little-endian geometry channels shared by streamed models and offline map previews.
static func read(raw:PackedByteArray,offset:int,n:int,stride:int,shape):
    if offset<0 or n<0 or offset+n*stride>raw.size():return shape
    var header:=var_to_bytes(shape)
    header.encode_u32(4,n)
    header.append_array(raw.slice(offset,offset+n*stride))
    return bytes_to_var(header)
