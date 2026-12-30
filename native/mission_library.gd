# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Drafts are independent of the live plan. Only apply / restore commits one.
const C=preload("res://carbon.gd")
const LABELS=preload("res://designations.gd")
const TASK=preload("res://mission_types.gd")
const FILTERS:=["全部","编队","拦截","对抗","单机","BVR","ACM"]
const FILTERS_TW:=["全部","編隊","攔截","對抗","單機","BVR","ACM"]
const FILTERS_EN:=["All","Group","Intercept","Combat","Solo","BVR","ACM"]
const TASKS:=[0,4,5,8,TASK.BVR,TASK.FORMATION_BVR,TASK.ACM,1,2,3,6,7]
var save_path:="user://sorties.ini"
const BRIEFS:=[
    "从机场上空开始，自由选择航线和飞行高度。",
    "从断电状态开始，观察供电、启动和滑行。",
    "从跑道起步，检查加速、离地和收轮。",
    "从跑道延长线上开始，完成一次进近着陆。",
    "三机同队飞行。用机外视角观察相对位置和翼面动作。",
    "两组飞机相向进入场景，双方各有长机和僚机。",
    "飞往训练区，观察地面目标和命中记录。",
    "带着初始损伤返航，通过部件页查看剩余操纵能力。",
    "单机对单机。可以在起飞前调整天气、燃油和挂载。"]
signal apply_plan(plan:Dictionary)
signal edit_team
signal notice(text:String)
var source:Dictionary
var filters:Dictionary
var titles:Array
var pilots:Array
var fleet:Array
var profiles:Dictionary={}
var fields:Array
var side:float
var choices:Array=[]
var selected:Dictionary={}
var primary:Button
var saved:=ConfigFile.new()
var limit:=6
var pick_kind:=""
var locate_selection:=false
var body:Control

func setup(plan:Dictionary,state:Dictionary,options:Array,models:Array,sites:Array,
           names:Array,left:float,_light:bool,charts:Dictionary={})->void:
    profiles=charts
    name="MissionLibrary"
    source=plan
    filters=state
    fleet=models
    pilots=options
    fields=sites
    side=left
    titles=names
    limit=maxi(3,floori((size.y-347.)/72.))
    saved.load(save_path)
    primary=C.button(self,TASK.text("使用此场景","使用此場景","Use this mission"),side,size.y-76.,size.x-side,76.,_apply,"primary","arrow--right",22)
    if filters.is_empty():_reset()
    _refresh()

func _reset()->void:
    filters.clear()
    locate_selection=true
    filters.merge({"models":[source.aircraft],"bases":[int(source.runway)],
        "group":0,"page":0,"picked":_entry(source.aircraft,source.runway,source.scenario,
            source.wingman,source.opponent,source.get("opposingWingman",source.wingman))})

func _entry(id:String,base:int,kind:int,wing:String="",second:String="",red:String="")->Dictionary:
    var row:={"aircraft":id,"runway":base,"scenario":kind}
    if kind==TASK.FORMATION or kind in TASK.PAIRS:row.wingman=wing
    if TASK.with_peers(kind):row.opponent=second
    if kind in TASK.PAIRS:row.opposingWingman=red
    return row

func _include(row:Dictionary)->void:
    var i:int=row.scenario
    var group:=4
    if i==TASK.FORMATION:group=1
    elif i==TASK.INTERCEPT:group=2
    elif i==TASK.DUEL or i in TASK.EXERCISES:group=3
    match int(filters.group):
        0:pass
        5:
            if i not in [TASK.BVR,TASK.FORMATION_BVR]:return
        6:
            if i!=TASK.ACM:return
        _:
            if filters.group!=group:return
    choices.append(row)

func _airliner(id:String)->bool:
    return profiles.get(id,{}).get("role","")=="liner"

func _candidates()->void:
    choices.clear()
    # Enumerate seats only for flyable models, with one rotation per
    # companion. This stays linear in fleet size per seat and airport.
    for kind in TASKS:
        for base in filters.bases:
            for id in filters.models:
                if id not in pilots:continue
                if not TASK.with_peers(kind):
                    _include(_entry(id,base,kind))
                    continue
                var pool:Array=(fleet if filters.models.size()==1 else filters.models).duplicate()
                pool.erase(id)
                if kind!=4:pool=pool.filter(func(other):return not _airliner(other))
                if pool.is_empty() and kind in TASK.EXERCISES and filters.models.size()==1:pool.append(id)
                for j in pool.size():
                    var a:String=pool[j]
                    var b:String=pool[(j+1)%pool.size()] if pool.size()>1 else id
                    var c:String=pool[(j+2)%pool.size()] if pool.size()>2 else a
                    if kind==4:_include(_entry(id,base,kind,a,b))
                    elif kind in TASK.PAIRS:_include(_entry(id,base,kind,b,a,c))
                    else:_include(_entry(id,base,kind,"",a))
    var current:Dictionary=filters.picked
    if _available(current) and TASK.with_peers(current.scenario) and current.aircraft in filters.models and current.runway in filters.bases:
        var accepted:=true
        for role in ["wingman","opponent","opposingWingman"]:
            if current.has(role) and filters.models.size()>1 and current[role] not in filters.models:accepted=false
        if accepted and not choices.has(current):_include(current)
    if choices.is_empty():
        selected={}
        filters.page=0
    else:
        selected=current if choices.has(current) else choices.front()
        if locate_selection:filters.page=choices.find(selected)/limit
        filters.picked=selected
        filters.page=clampi(filters.page,0,_pages()-1)
    locate_selection=false

func _pages()->int:
    return maxi(1,ceili(choices.size()/float(limit)))

func _available(plan:Dictionary)->bool:
    if plan.get("aircraft","") not in pilots:return false
    var idx:=int(plan.get("runway",-1))
    var kind:=int(plan.get("scenario",-1))
    if idx<0 or idx>=fields.size() or kind not in TASKS:return false
    for key in ["opponent","wingman","opposingWingman"]:
        if plan.has(key) and plan[key] not in fleet:return false
    if kind in TASK.EXERCISES and int(plan.get("players",1))!=1:return false
    for role in TASK.roles(kind):
        # Original intercept plans may predate the independent fourth type.
        if role=="opposingWingman" and kind==TASK.INTERCEPT and not plan.has(role):continue
        if not plan.has(role) or (kind in TASK.EXERCISES and _airliner(plan[role])):return false
    return true

func _site(idx:int)->String:
    var f:Dictionary=fields[idx]
    return preload("res://airfield_guide.gd").field_name(f,true)+" "+str(f.end)

func _title(plan:Dictionary)->String:
    if plan.scenario==4 and (_airliner(plan.wingman) or _airliner(plan.opponent)):return TASK.text("客机伴飞","客機伴飛","Airliner escort")
    if plan.scenario==4 and plan.wingman!=plan.opponent:return TASK.text("异型编队","異型編隊","Mixed formation")
    if plan.scenario==5:return TASK.text("双机编组拦截","雙機編組攔截","Pair intercept")
    return titles[plan.scenario]

func _team(plan:Dictionary)->String:
    match int(plan.scenario):
        4:return "编队    %s    %s"%[LABELS.short_name(plan.wingman),LABELS.short_name(plan.opponent)]
        TASK.INTERCEPT,TASK.FORMATION_BVR:return "%s    /    %s  +  %s"%[LABELS.short_name(plan.wingman),LABELS.short_name(plan.opponent),LABELS.short_name(plan.get("opposingWingman",plan.wingman))]
        TASK.DUEL,TASK.BVR,TASK.ACM:return TASK.text("对手","對手","Opponent")+"    "+LABELS.title(plan.opponent)
    return "单机"

func _refresh()->void:
    if is_instance_valid(body):
        remove_child(body)
        body.queue_free()
    body=Control.new()
    C.full(self,body)
    _candidates()
    var width:=side-80.
    C.label(body,TASK.text("任务库","任務庫","Missions"),40.,17.,width-201.,64.,35,C.INK,1)
    C.button(body,"多机任务",side-233.,25.,193.,46.,edit_team.emit,"secondary","user--multiple",17).name="Roster"
    var col:=(width-160.)*.5
    var models:String="未选择" if filters.models.is_empty() else "  /  ".join(filters.models.map(LABELS.short_name))
    var all_models:="  /  ".join(filters.models.map(LABELS.title))
    if filters.models.size()>2:models=LABELS.short_name(filters.models[0])+"  等 %d 种机型"%filters.models.size()
    var bases:String="未选择" if filters.bases.is_empty() else _site(filters.bases[0])
    if filters.bases.size()>1:bases+="  等 %d 条跑道"%filters.bases.size()
    C.label(body,TASK.text("机型   ·   多选","機型   ·   多選","Aircraft"),40.,88.,col,25.,15,C.MUTED)
    C.label(body,TASK.text("机场与跑道   ·   多选","機場與跑道   ·   多選","Runways"),48.+col,88.,col,25.,15,C.MUTED)
    for i in 2:
        var key:="models" if i==0 else "bases"
        var btn:=C.button(body,models if i==0 else bases,40.+i*(col+8.),118.,col,48.,
            _choose.bind(key),"selected" if pick_kind==key else "default","chevron--down",16)
        btn.name="AircraftFilter" if i==0 else "AirportFilter"
        btn.tooltip_text=all_models if i==0 else "  /  ".join(filters.bases.map(_site))
        btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
        btn.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    C.button(body,"当前计划",side-174.,118.,134.,48.,_reset_all,"ghost","renew",16)
    if pick_kind.is_empty():_list(width)
    else:_picker(width)
    _brief()

func _reset_all()->void:
    _reset()
    pick_kind=""
    _refresh()

func _choose(key:String)->void:
    pick_kind=key if key!=pick_kind else ""
    _refresh()

func _toggle(key:String,value:Variant)->void:
    var chosen:Array=filters[key]
    if chosen.has(value):chosen.erase(value)
    else:chosen.append(value)
    filters.page=0
    _refresh()

func _all(key:String,value:bool)->void:
    filters[key]=(fleet.duplicate() if key=="models" else range(fields.size())) if value else []
    filters.page=0
    _refresh()

func _picker(width:float)->void:
    var aircraft:=pick_kind=="models"
    var hint:="只选本机时自动搭配 AI。多选时从所选机型中安排同伴。" if aircraft else "同一机场可选择多个跑道起点。"
    C.label(body,hint,40.,188.,width-191.,39.,16,C.MUTED)
    C.button(body,"全选",side-224.,188.,87.,39.,_all.bind(pick_kind,true),"ghost","",16)
    C.button(body,"清空",side-132.,188.,92.,39.,_all.bind(pick_kind,false),"ghost","",16)
    var scroll:=ScrollContainer.new()
    C.place(body,scroll,40.,241.,width,size.y-335.)
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    var grid:=GridContainer.new()
    grid.columns=3 if width>=700. else 2
    grid.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroll.add_child(grid)
    var values:Array=fleet if aircraft else range(fields.size())
    for value in values:
        var active:bool=filters[pick_kind].has(value)
        var title:String=LABELS.title(value) if aircraft else _site(value)
        if aircraft and value not in pilots:title+="   ·   AI"
        var btn:=C.button(grid,title,0.,0.,0.,0.,_toggle.bind(pick_kind,value),
            "selected" if active else "default","checkmark" if active else "",17)
        btn.custom_minimum_size.y=51.
        btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        btn.name="Pick"+str(value)
        if aircraft:btn.tooltip_text=LABELS.full_name(value)
    C.label(body,"已选 %d 项    ·    %d 个任务"%[filters[pick_kind].size(),choices.size()],40.,size.y-74.,width-211.,48.,17,C.PALE)
    C.button(body,"查看任务",side-211.,size.y-78.,171.,53.,_choose.bind(""),"primary","arrow--right",17).name="ShowTasks"

func _change_group(index:int)->void:
    filters.group=index
    locate_selection=true
    filters.page=0
    _refresh()

func _page(index:int)->void:
    filters.page=clampi(index,0,_pages()-1)
    _refresh()

func _select(plan:Dictionary)->void:
    filters.picked=plan
    _refresh()

func _list(width:float)->void:
    var tab:=minf(120.,(width-148.)/FILTERS.size())
    for i in FILTERS.size():
        var caption:=TASK.text(FILTERS[i],FILTERS_TW[i],FILTERS_EN[i])
        var control:=C.button(body,caption,40.+tab*i,190.,tab-2.,43.,_change_group.bind(i),
            "selected" if i==filters.group else "ghost","",17)
        control.name="Filter"+str(i)
        if tab<100.:control.add_theme_font_size_override("font_size",14)
    var total:=C.label(body,TASK.text("%d 个任务","%d 個任務","%d missions")%choices.size(),side-207.,190.,167.,43.,16,C.MUTED)
    total.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    if choices.is_empty():
        var why:="请至少选一个机场和一种可驾驶机型，或切换任务类别。"
        if not filters.models.is_empty() and filters.models.all(func(id):return id not in pilots):
            why="所选机型仅供 AI 使用。添加一架可驾驶机型后查看混合编队。"
        C.label(body,"没有相符的任务",40.,283.,width,49.,24,C.INK,1)
        C.label(body,why,40.,346.,width,55.,17,C.MUTED)
        return
    var x:=[16.,width*.237,width*.419,width*.658]
    var lens:=[x[1]-x[0]-6.,x[2]-x[1]-6.,x[3]-x[2]-6.,width-x[3]-10.]
    var headings:=[TASK.text("任务","任務","Mission"),TASK.text("本机","本機","Own aircraft"),
        TASK.text("起点","起點","Departure"),TASK.text("同伴 / 对方","同伴 / 對方","Ally / opposing")]
    for k in 4:C.label(body,headings[k],40.+x[k],239.,lens[k],37.,15,C.MUTED)
    var start:int=filters.page*limit
    for i in range(start,mini(start+limit,choices.size())):
        var p:Dictionary=choices[i]
        var active:bool=selected==p
        var row:=C.button(body,"",40.,278.+(i-start)*72.,width,69.,_select.bind(p),
            "selected" if active else "default")
        row.name="Mission"+str(i)
        var values:=[_title(p),LABELS.short_name(p.aircraft),_site(p.runway),_team(p)]
        row.tooltip_text="   ·   ".join(values)
        for k in 4:
            var cell:=C.label(row,values[k],x[k],0.,lens[k],67.,16 if k==3 or width<830. else 18,
                C.PALE if active and k==0 else C.MUTED if k==3 else C.INK,1 if k==0 else 0)
            cell.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    var yy:=size.y-62.
    C.label(body,TASK.text("第 %d / %d 页","第 %d / %d 頁","Page %d / %d")%[filters.page+1,_pages()],40.,yy,width-292.,44.,16,C.MUTED)
    C.button(body,TASK.text("上一页","上一頁","Previous"),side-288.,yy,119.,44.,_page.bind(filters.page-1),"default","arrow--left",16).disabled=filters.page<=0
    C.button(body,TASK.text("下一页","下一頁","Next"),side-163.,yy,123.,44.,_page.bind(filters.page+1),"default","arrow--right",16).disabled=filters.page+1>=_pages()

func draft()->Dictionary:
    if selected.is_empty():return {}
    var plan:=source.duplicate(true)
    if selected.aircraft!=plan.aircraft:preload("res://loadout.gd").clear(plan)
    plan.erase("opposingWingman")
    plan.merge(selected,true)
    if not preload("res://start_profile.gd").valid(int(plan.scenario),str(plan.get("startPreset","standard"))):
        plan.erase("startPreset")
    return plan

func _load(idx:int)->void:
    var stored:Dictionary=saved.get_value("tasks","plan"+str(idx),{})
    if not _available(stored):
        notice.emit("存档中的机型或机场不可用")
        return
    apply_plan.emit(stored.duplicate(true))

func _store(idx:int)->void:
    var plan:=draft()
    if plan.is_empty():return
    saved.set_value("tasks","plan"+str(idx),plan)
    if saved.save(save_path)!=OK:
        saved.clear()
        saved.load(save_path)
        notice.emit("无法保存飞行计划")
    else:_refresh()

func _apply()->void:
    if not selected.is_empty():apply_plan.emit(draft())

func _brief()->void:
    var x:=side+30.
    var w:=size.x-side-60.
    C.label(body,TASK.text("任务简报","任務簡報","Mission brief"),x,27.,w,48.,28,C.INK,1)
    if not selected.is_empty():
        var f:Dictionary=fields[selected.runway]
        C.label(body,_title(selected),x,92.,w,48.,26,C.PALE,1)
        C.label(body,"%s    %s    %s / %s"%[LABELS.title(selected.aircraft),preload("res://airfield_guide.gd").field_name(f,true),f.end,f.opposite],x,143.,w,41.,18,C.INK)
        var detail:=TASK.brief(selected.scenario)
        if detail.is_empty():detail=BRIEFS[selected.scenario]
        var intro:=C.label(body,detail,x,193.,w,75.,17,C.MUTED)
        intro.name="MissionBrief"
        intro.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        intro.vertical_alignment=VERTICAL_ALIGNMENT_TOP
        if TASK.with_peers(selected.scenario):
            var ally:String=TASK.text("本机","本機","Own")+"   "+LABELS.short_name(selected.aircraft)
            if selected.scenario==TASK.FORMATION or selected.scenario in TASK.PAIRS:ally+="    +    "+LABELS.short_name(selected.wingman)
            if selected.scenario==4:ally+="    +    "+LABELS.short_name(selected.opponent)
            C.label(body,ally,x,263.,w,36.,17,C.INK).name="MissionOwn"
            if selected.scenario!=4:
                var red:String=TASK.text("对方","對方","Opposing")+"   "+LABELS.short_name(selected.opponent)
                if selected.scenario in TASK.PAIRS:red+="    +    "+LABELS.short_name(str(selected.get("opposingWingman",selected.wingman)))
                C.label(body,red,x,301.,w,36.,17,C.WARN).name="MissionOpposing"
    else:C.label(body,"选择任务后查看出场机型",x,112.,w,48.,18,C.MUTED)
    var yy:=maxf(350.,size.y-418.)
    C.divider(body,x,yy,w)
    C.label(body,TASK.text("本地飞行计划","本地飛行計畫","Saved plans"),x,yy+9.,w,46.,19,C.INK,1)
    var spacing:=minf(87.,(size.y-yy-145.)/3.)
    for i in 3:
        var stored:Dictionary=saved.get_value("tasks","plan"+str(i),{})
        var offset:=yy+56.+i*spacing
        var text_:=TASK.text("空存档","空存檔","Empty") if not _available(stored) else LABELS.short_name(stored.aircraft)+"    "+_title(stored)
        var title:=C.label(body,text_,x,offset,w-187.,spacing-3.,16,C.MUTED if stored.is_empty() else C.INK)
        title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        if _available(stored):title.tooltip_text=text_+"   "+_site(stored.runway)
        C.button(body,TASK.text("保存","儲存","Save"),x+w-178.,offset+(spacing-39.)*.5,84.,39.,_store.bind(i),"secondary","",16).disabled=selected.is_empty()
        C.button(body,TASK.text("载入","載入","Load"),x+w-88.,offset+(spacing-39.)*.5,88.,39.,_load.bind(i),"default","",16).disabled=stored.is_empty()
    primary.move_to_front()
    primary.disabled=selected.is_empty()
