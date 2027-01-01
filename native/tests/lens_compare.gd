# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Compare city_lens or lens_descent outputs at identical camera samples.
## -- <before-directory> <before-label> <after-directory> <after-label>
## Keep all three dimensions of the comparison separate: missing drawable
## geometry, speculative pages outside the fade band, and image differences.
func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if args.size()!=4:
        push_error("Expected two picture directories and their labels")
        quit(2)
        return
    var seen:=0
    var failed:=false
    for file in DirAccess.get_files_at(args[0]):
        if not file.begins_with(args[1]+"-") or not file.ends_with(".pages.json"):continue
        var suffix:=file.trim_prefix(args[1]).trim_suffix(".pages.json")
        var a:=args[0].path_join(args[1]+suffix)
        var b:=args[2].path_join(args[3]+suffix)
        if not _compare(suffix,a,b):failed=true
        seen+=1
    if not seen:push_error("No reference views")
    print("TEST lens samples ",seen," passed ",seen>0 and not failed)
    quit(int(failed or seen==0))

func _compare(label:String,before:String,after:String)->bool:
    var a:Variant=JSON.parse_string(FileAccess.get_file_as_string(before+".pages.json"))
    var b:Variant=JSON.parse_string(FileAccess.get_file_as_string(after+".pages.json"))
    if not a is Dictionary or not b is Dictionary or a.is_empty() or b.is_empty():return false
    var added:=0
    var removed:=0
    var restored:=0
    var changes:=0
    var nearest_removal:=INF
    for key in a:
        if a[key][1]<=0. and (not b.has(key) or b[key][0]<a[key][0]):
            push_error("Missing reference page "+label+" "+key)
            return false
        if a[key][0]==0:restored+=1
        if not b.has(key):
            removed+=1
            nearest_removal=minf(nearest_removal,a[key][1])
    for key in b:
        if b[key][0]<=0:
            push_error("Empty in-range page "+label+" "+key)
            return false
        if not a.has(key):
            added+=1
        elif b[key][0]!=a[key][0]:changes+=1
    var old:=Image.load_from_file(before+".png")
    var current:=Image.load_from_file(after+".png")
    if not old or not current or old.get_size()!=current.get_size():return false
    # Temporal sampling can differ between runs; report it independently
    # of the page checks so a bright runway is not hidden by a global mean.
    var metrics:=old.compute_image_metrics(current,true)
    print("COMPARE ",label," pages ",a.size()," -> ",b.size()," added ",added," removed ",removed,
        " changed ",changes," restored ",restored," nearest removal outside draw range (m) ",nearest_removal," luma ",metrics)
    return true
