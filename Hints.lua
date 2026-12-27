-- Mouse input legend and its settings preview share one layout. These
-- frames never participate in hit testing or determine the spell recipient.
local _,U=...
local L=U.L
local names={L("Links","Left"),L("Rechts","Right"),L("Mitte","Middle"),"M4","M5",L("Rad +","Up"),L("Rad –","Down")}
local defaults={size=24,columns=3,gap=5,label=1}
local modes={L("Symbol","Icon"),L("Text","Text"),L("Aus","Off")}
local function passive(parent)
    local f=CreateFrame("Frame",nil,parent)
    f:EnableMouse(false)
    if f.SetMouseMotionEnabled then f:SetMouseMotionEnabled(false) end
    return f
end
function U.hintSettings(db)
    if type(db.legend)~="table" then db.legend={} end
    local d=db.legend
    local function limit(k,lo,hi)
        d[k]=math.floor(math.min(hi,math.max(lo,tonumber(d[k]) or defaults[k])))
    end
    limit("size",12,40);limit("columns",1,7);limit("gap",0,12);limit("label",1,3)
    return d
end
local function cell(parent)
    local f=passive(parent)
    f.mouse=U.icon(f,nil,0,0,20)
    f.spell=U.icon(f,nil,0,0,24,true)
    f.key=U.small(f,"",0,0,44,U.ivory,"CENTER")
    f.clock=CreateFrame("Cooldown",nil,f,"CooldownFrameTemplate")
    f.clock:SetAllPoints(f.spell);f.clock:EnableMouse(false)
    local cover=passive(f)
    cover:SetAllPoints(f);cover:SetFrameLevel(f.clock:GetFrameLevel()+2)
    f.timer=U.label(cover,"",0,0,34,U.ivory,"NumberFontNormal","CENTER")
    f.rim=cover:CreateTexture(nil,"BACKGROUND")
    f.rim:SetColorTexture(.02,.015,.006,1)
    f.back=cover:CreateTexture(nil,"ARTWORK")
    f.back:SetColorTexture(.015,.018,.024,1)
    f.badge=U.icon(cover,nil,0,0,14)
    f.badge:SetDrawLayer("OVERLAY")
    f.wings={}
    for i=1,8 do
        local stroke=cover:CreateTexture(nil,"OVERLAY")
        stroke:SetColorTexture(1,.8,.14,1)
        f.wings[i]=stroke
    end
    f.status=f.badge
    return f
end
local function at(f,point,parent,relative,x,y)
    f:ClearAllPoints();f:SetPoint(point,parent,relative,x,y)
end
function U.legend(parent,count,embedded)
    local f=passive(parent)
    if not embedded then
        -- Both layers hide inside a unit tooltip. A window skin's extra
        -- highlight would leave an unwanted line above the first spell.
        f.edge=U.fill(f,U.brass,"BACKGROUND",-3)
        f.inside=U.fill(f,{.026,.038,.06,.96},"BACKGROUND",-2,1)
    end
    f.mod=U.small(f,"",0,0,190,U.gold,"CENTER")
    f.cells={}
    for i=1,count do f.cells[i]=cell(f) end
    function f:more()
        local c=cell(self)
        self.cells[#self.cells+1]=c
        return c
    end
    function f:layout(d,n,caption,width,limit,split)
        local size,gap,columns=d.size,d.gap,d.columns
        local api=self.attached and not embedded and _G.EasyToolipAPI
        if api and api.SectionValue then
            local ok,n=pcall(api.SectionValue,"cast","size",self.context)
            if ok and not U.private(n) and type(n)=="number" then size=math.max(12,math.min(40,n)) end
            ok,n=pcall(api.SectionValue,"cast","columns",self.context)
            if ok and not U.private(n) and type(n)=="number" then columns=math.floor(math.max(1,math.min(7,n))) end
        end
        local mouse=math.min(size,math.max(15,math.floor(size*.84)))
        local label=d.label
        local pair=label==1 and mouse+2 or 0
        local cw=math.max(size+pair,label==2 and 46 or 0)
        local rowText=label==2 and 14 or 0
        for i=1,n do
            if self.cells[i].keyboard then cw=math.max(cw,size+43) end
        end
        local ch=size+rowText
        local cols=math.min(n,columns,math.max(1,math.floor((limit-14+gap)/(cw+gap))))
        if split==0 then split=nil end
        local first=split and math.ceil(split/cols) or 0
        local rows=first+math.ceil((n-(split or 0))/cols)
        local want=math.max(14+cols*(cw+gap)-gap,caption~="" and math.min(limit,math.max(140,#caption*6+12)) or 0)
        local w=math.max(width or 0,want)
        -- Only a standalone window needs a margin around the grid.
        -- The current EasyTooltip manages both edges of an attached row.
        local pad=self.attached and _G.EasyToolipAPI and _G.EasyToolipAPI.sectionSpacing and 0 or 6
        local h=2*pad+rows*(ch+gap)-gap+(caption~="" and 16 or 0)
        self:SetSize(w,h)
        self.footprint={w=want,h=h}
        self.mod:SetWidth(w-8);self.mod:SetText(caption);self.mod:SetShown(caption~="")
        if split then at(self.mod,"TOP",self,"TOP",0,-pad-first*(ch+gap))
        else at(self.mod,"BOTTOM",self,"BOTTOM",0,pad==0 and 1 or 4) end
        for i,c in ipairs(self.cells) do
            c:SetShown(i<=n)
            if i<=n then
                local second=split and i>split
                local slot=i-1-(second and split or 0)
                local row,col=math.floor(slot/cols)+(second and first or 0),slot%cols
                local x=((self.attached or embedded) and 0 or 7)+col*(cw+gap)
                at(c,"TOPLEFT",self,"TOPLEFT",x,-pad-row*(ch+gap)-(second and 16 or 0))
                c:SetSize(cw,ch)
                local left=((self.attached or embedded) and label==1) and 0 or math.floor((cw-size-pair)/2)
                c.mouse:SetSize(mouse,mouse)
                at(c.mouse,"TOPLEFT",c,"TOPLEFT",left,-math.floor((size-mouse)/2))
                c.mouse:SetShown(label==1 and not c.unassigned and not c.keyboard)
                c.key:SetText(c.keyboard or names[c.index]);c.key:SetShown(label==2 or c.keyboard~=nil)
                local side=c.keyboard and label~=2
                c.key:SetWidth(side and cw-size-2 or cw)
                at(c.key,"TOPLEFT",c,"TOPLEFT",0,side and -math.floor((size-12)/2) or 0)
                c.spell:SetSize(size,size)
                at(c.spell,"TOPLEFT",c,"TOPLEFT",side and cw-size or c.unassigned and math.floor((cw-size)/2) or left+pair,-rowText)
                if c.unassigned then c.spell:SetTexCoord(0,1,0,1)
                else c.spell:SetTexCoord(.07,.93,.07,.93) end
                c.timer:SetWidth(math.max(30,size));at(c.timer,"CENTER",c.spell,"CENTER",0,0)
                local range=c.reason==L("Distanz","Range")
                c.rim:SetShown(range);c.back:SetShown(range)
                c.badge:SetShown(c.reason~="")
                for _,stroke in ipairs(c.wings) do stroke:SetShown(range) end
                if range then
                    c.rim:SetColorTexture(.02,.015,.006,1)
                    -- One slim double arrow, inside the corner of the spell.
                    local w,h=math.max(10,math.floor(size*.60)),math.max(6,math.floor(size*.36))
                    local thickness=math.max(1,math.floor(h*.19+.5))
                    local step=(h-thickness-1)/4
                    local dot=math.max(thickness,step+.25)
                    c.rim:SetSize(w,h);c.back:SetSize(w-1,h-1)
                    at(c.rim,"BOTTOMRIGHT",c.spell,"BOTTOMRIGHT",0,0)
                    at(c.back,"CENTER",c.rim,"CENTER",0,0)
                    c.badge:SetTexCoord(0,1,0,1)
                    c.badge:SetColorTexture(1,1,1,1);c.badge:SetVertexColor(1,.8,.14)
                    c.badge:SetSize(w-2,thickness);at(c.badge,"CENTER",c.rim,"CENTER",0,0)
                    for j,stroke in ipairs(c.wings) do
                        local dy=step*(j>4 and 2 or 1)
                        stroke:SetSize(dot,dot)
                        at(stroke,"CENTER",c.rim,"CENTER",((j-1)%4<2 and -1 or 1)*(w/2-1-dot*.5-dy),(j%2==1 and 1 or -1)*dy)
                    end
                elseif c.reason~="" then
                    local icon=c.totem and "Interface\\Icons\\Spell_Nature_StoneClawTotem"
                        or (c.reason=="WoW" or c.reason==L("Rad ?","Wheel ?")) and "Interface\\Buttons\\LockButton-Locked-Up"
                        or (c.reason=="select" or c.reason==L("Ziel ?","Target ?")) and "Interface\\Icons\\Ability_Hunter_SniperShot"
                        or c.reason==L("Fehlt","Missing") and 134400
                        or c.reason=="Mana" and "Interface\\Icons\\INV_Drink_07"
                        or c.reason==L("Energie","Power") and "Interface\\Icons\\Spell_Nature_Lightning"
                        or "Interface\\Buttons\\UI-GroupLoot-Pass-Up"
                    c.badge:SetTexture(icon)
                    local sz=math.max(9,math.floor(size*(c.totem and .56 or .42)))
                    c.badge:SetVertexColor(1,1,1);c.badge:SetSize(sz,sz)
                    at(c.badge,"BOTTOMRIGHT",c.spell,"BOTTOMRIGHT",1,-1)
                    if c.totem then
                        c.rim:SetSize(sz+2,sz+2);at(c.rim,"CENTER",c.badge,"CENTER",0,0)
                        c.rim:SetColorTexture(1,.22,.07,1);c.rim:Show()
                    end
                end
            end
        end
        return w,h
    end
    return f
end
-- The tooltip editor uses the same dimensions, labels and button art.
-- Give the sample a private layout so edits cannot alter live bindings.
function U.sampleHints(parent,d,glyph)
    local f=U.legend(parent,3,true)
    f.attached=true
    local friendly,hostile={135907,135966,136052},{135812,136048,135846}
    for i,c in ipairs(f.cells) do
        c.index=i;c.reason="";c.mouse:SetTexture(glyph(i))
    end
    function f.render(ally,opt,width,kind)
        if kind and (d.separate or d[(kind=="portrait" and "frame" or "world")..(ally and "friendly" or "hostile")]) then return false end
        for i,c in ipairs(f.cells) do c.spell:SetTexture((ally and friendly or hostile)[i]) end
        local size=tonumber(opt and opt.size) or 0
        local columns=tonumber(opt and opt.columns) or 0
        f:layout({size=size>0 and math.max(12,math.min(40,size)) or d.size,columns=columns>0 and columns or d.columns,
            label=d.label,gap=d.gap},3,"",width,kind and UIParent:GetWidth()-10 or width+14)
    end
    return f
end
function U.legendMenu(page,db,glyph,openSettings)
    local d=U.hintSettings(db)
    local refresh={}
    U.label(page,L("Vorschau","Preview"),17,52,76,U.gold)
    local sample=U.inset(page,17,75,249,180)
    U.label(sample,L("Dünenpirscher","Dune Stalker"),12,11,220,U.red)
    U.small(sample,L("Stufe 14  ·  Wildtier","Level 14  ·  Beast"),12,30,220,U.ivory)
    U.line(sample,12,49,225,16,{.04,.12,.08})
    U.line(sample,12,49,180,16,{.1,.48,.21})
    U.small(sample,"320 / 400",12,51,225,{1,1,1},"CENTER")
    local preview=U.legend(sample,6,true)
    preview:SetPoint("TOPLEFT",sample,"TOPLEFT",12,-71)

    U.line(page,279,52,1,342,U.brass)
    U.label(page,L("Anordnung","Layout"),295,52,248,U.gold)
    local art={135907,135966,136048,136052,136026,136100}
    for i,c in ipairs(preview.cells) do
        c.index=i<5 and i or i+1;c.reason=""
        c.mouse:SetTexture(glyph(c.index));c.spell:SetTexture(art[i])
        if i==2 then
            c.reason=L("Distanz","Range")
            c.spell:SetDesaturated(true);c.spell:SetVertexColor(.34,.34,.34)
        end
    end
    local kind="world"
    local note=U.small(page,"",17,262,249,U.gold,"CENTER")
    local settings=U.choice(page,"",17,406,249,27,function() openSettings(kind) end,134939)
    local world,frames
    local view=CreateFrame("ScrollFrame",nil,page)
    view:SetPoint("TOPLEFT",17,-75);view:SetSize(249,180);view:Hide()
    local child=CreateFrame("Frame",nil,view)
    child:SetSize(249,180);view:SetScrollChild(child)
    local host,x,y,maxX,maxY
    local function scroll(dx,dy)
        x=math.max(0,math.min(maxX,x+dx));y=math.max(0,math.min(maxY,y+dy))
        view:SetHorizontalScroll(x);view:SetVerticalScroll(y)
    end
    view:EnableMouseWheel(true)
    view:SetScript("OnMouseWheel",function(_,n)
        if maxX>0 and (maxY==0 or IsShiftKeyDown()) then scroll(-24*n,0) else scroll(0,-24*n) end
    end)
    local function render(context)
        if context=="world" or context=="portrait" then kind=context end
        if not _G.EasyCastForeverUI or not page:IsVisible() then return end
        local api=_G.EasyToolipAPI
        local shared=not d.separate and api and api.version==1 and api.SampleUnit
        world:SetShown(not not shared);frames:SetShown(not not shared)
        U.active(world,kind=="world");U.active(frames,kind=="portrait")
        settings.text:SetText(kind=="portrait" and L("Porträt-Tooltip öffnen","Portrait tooltip settings")
            or L("Welt-Tooltip öffnen","World tooltip settings"))
        settings:SetShown(api and api.version==1 and true or false)
        if shared and not host then host=api.SampleUnit(child) end
        local shown,top
        if shared and host then shown,top=host.render(kind,"cast") end
        view:SetShown(not not shown);sample:SetShown(not shown)
        if shown then
            local w,h=host:GetWidth(),host:GetHeight()
            maxX=math.max(0,w+8-249);maxY=math.max(0,h+8-180)
            child:SetSize(249+maxX,180+maxY)
            host:ClearAllPoints()
            host:SetPoint("TOPLEFT",child,"TOPLEFT",math.max(4,(249-w)/2),-math.max(4,(180-h)/2))
            host:Show()
            x,y=0,0;scroll(0,(top or 0)-40)
            local size=api.SectionValue and api.SectionValue("cast","size",kind)
            local columns=api.SectionValue and api.SectionValue("cast","columns",kind)
            local status=size and columns and L("Größe und Spalten von EasyTooltip","EasyTooltip sets size and columns")
                or size and L("Größe von EasyTooltip","EasyTooltip sets the icon size")
                or columns and L("Spalten von EasyTooltip","EasyTooltip sets the columns")
            note:SetText(status or L("Layout von EasyCast","EasyCast layout"))
            return
        end
        note:SetText(shared and L("Nur Vorschau · Bereich inaktiv","Sample only · Section inactive")
            or L("Pfeile · Außer Reichweite","Arrows · Out of range"))
        -- Bound only the sample, leaving the full live grid unchanged.
        local n=6
        repeat
            local _,h=preview:layout(d,n,"",nil,225)
            if h<=105 then break end
            n=n-1
        until n==0
    end
    world=U.choice(page,L("Welt","World unit"),95,45,79,26,function() render("world") end)
    frames=U.choice(page,L("Porträt","Unit frame"),177,45,89,26,function() render("portrait") end)
    page:HookScript("OnShow",render)
    U.refreshHintPreview=render
    local function paint()
        for _,fn in ipairs(refresh) do fn() end
        render()
        local api=_G.EasyToolipAPI
        if _G.EasyCastForeverUI and api and api.version==1 and api.RefreshPreview then api.RefreshPreview("cast") end
    end
    for i,field in ipairs({
        {"size",L("Symbolgröße","Icon size"),12,40,2},
        {"columns",L("Pro Zeile","Icons per row"),1,7,1},
        {"gap",L("Abstand","Spacing"),0,12,1}
    }) do
        local key=field[1]
        local rail=U.slider(page,295,78+(i-1)*47,247,field[2],field[3],field[4],field[5],function(v)
            d[key]=v;paint()
        end)
        refresh[#refresh+1]=function() rail:display(d[key]) end
    end
    U.label(page,L("Eingabe","Input"),295,232,88)
    local input=U.dropdown(page,385,225,157,modes,function(i) d.label=i;paint() end)
    refresh[#refresh+1]=function() input.text:SetText(modes[d.label]) end
    local function toggle(k,title,x,y,invert)
        local b=U.check(page,title,x,y,title=="" and 26 or 246,function() d[k]=not d[k];paint() end)
        refresh[#refresh+1]=function() U.active(b,(not not d[k])~=invert) end
        return b
    end
    toggle("separate",L("Im Tooltip","Attach to tooltip"),295,264,true)
    toggle("activeOnly",L("Inaktive zeigen","Show inactive"),295,295,true)
    toggle("debug",L("Diagnosetext","Debug text"),295,326,false)
    U.label(page,L("Hinweise anzeigen","Show hints"),17,290,245,U.gold)
    U.small(page,L("Freundlich","Friendly"),106,314,79,U.green,"CENTER")
    U.small(page,L("Feindlich","Hostile"),187,314,79,U.red,"CENTER")
    for i,scope in ipairs({"world","frame"}) do
        local caption=i==1 and L("Welt","World") or L("Porträts","Unit frames")
        local y=332+(i-1)*30
        U.label(page,caption,17,y+6,100)
        for j,side in ipairs({"friendly","hostile"}) do
            local group=j==1 and L("Freundlich","Friendly") or L("Feindlich","Hostile")
            local b=toggle(scope..side,"",132+(j-1)*81,y,true)
            U.tip(b,caption.." · "..group,L("Hinweise für diese Einheiten einblenden.","Show binding hints for these units."))
        end
    end
    U.line(page,17,396,527,1,U.brass)
    U.button(page,L("Layout zurücksetzen","Reset layout"),295,365,247,26,function()
        for k in pairs(d) do d[k]=nil end
        U.hintSettings(db);paint()
    end)
    local test=U.button(page,L("Kampf-Tipp prüfen","Record combat taps"),295,406,247,26,function()
        U.fightCommand()
    end)
    U.tip(test,L("Kampf-Tipp prüfen","Record combat taps"),
        L("60 Sekunden mit echten Belegungen. Keine Änderungen. Mit /ec report beenden.",
          "Record live clicks and client events for 60 seconds. Bindings stay active. Finish with /ec report."))
    U.small(page,L("Schloss = WoW · Ziel = wählen · Pfeile = Distanz · Totem = fehlt","Lock = WoW · Crosshair = select · Arrows = range · Totem = missing"),17,449,525)
    paint()
end
