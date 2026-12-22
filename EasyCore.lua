-- EasyCore is bundled privately in each add-on's namespace. No global library or load order.
local addon,U=...
local title=addon:gsub("Forever$","")
local german=not GetLocale or GetLocale()=="deDE"
function U.L(de,en)
    return german and de or en
end
local L=U.L

-- Keep the original character DB intact. A newly named profile starts as an
-- independent copy. Apply changes only at login, before any secure frame exists.
local function copy(t)
    local result={}
    for k,v in pairs(t) do result[k]=type(v)=="table" and copy(v) or v end
    return result
end
local store,active,settings
function U.profile(defaults)
    local dbKey,profilesKey=addon.."DB",addon.."Profiles"
    local base=_G[dbKey]
    if type(base)~="table" then base=defaults or {};_G[dbKey]=base end
    store=_G[profilesKey]
    if type(store)~="table" then store={};_G[profilesKey]=store end
    if type(store.entries)~="table" then store.entries={} end
    active=store.nextName or store.current or "default"
    if active~="default" and type(store.entries[active])~="table" then active="default" end
    store.nextName=nil;store.current=active
    settings=active=="default" and base or store.entries[active]
    return settings
end
local function selectProfile(name,short)
    if name=="" then
        local names={"default"}
        for k in pairs(store.entries) do names[#names+1]=k end
        table.sort(names)
        U.say(L("Aktives Profil: ","Current profile: ")..active.."   ·   "..table.concat(names,", "))
        U.say("/"..short.." profile <"..L("Name","name")..">   ·   /reload")
        return
    end
    if U.lock() then return end
    if #name>24 or not name:match("^[%w_%-]+$") then
        return U.say(L("Profilname: 1–24 Zeichen (A–Z, a–z, 0–9, _ oder -).","Profile name: 1–24 characters (A–Z, a–z, 0–9, _ or -)."))
    end
    if name~="default" and not store.entries[name] then
        store.entries[name]=copy(settings)
    end
    store.nextName=name
    U.say(L("Profil nach /reload: ","Profile after /reload: ")..name)
end
local gold,ivory,quiet={1,.80,.40},{.97,.91,.77},{.72,.74,.66}
local brass,coal={.46,.36,.21},{.085,.087,.081,.97}
U.gold,U.ivory,U.quiet,U.brass,U.coal=gold,ivory,quiet,brass,coal
U.green,U.red={.49,.90,.63},{1,.56,.45}
U.media="Interface\\AddOns\\"..addon.."\\Media\\"
function U.say(s)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffcd67"..title.."|r  "..s)
end
function U.lock()
    if InCombatLockdown() then U.say(L("Bitte nach dem Kampf ändern.","Please change this after combat.")); return true end
end
function U.private(v)
    return (issecretvalue and issecretvalue(v)) or (canaccessvalue and not canaccessvalue(v))
end
function U.color(t,c)
    t:SetColorTexture(c[1],c[2],c[3],c[4] or 1)
end
function U.fill(f,c,layer,level,pad)
    local t=f:CreateTexture(nil,layer or "BACKGROUND",nil,level or 0)
    pad=pad or 0
    t:SetPoint("TOPLEFT",pad,-pad);t:SetPoint("BOTTOMRIGHT",-pad,pad)
    U.color(t,c);return t
end
function U.line(f,x,y,w,h,c,layer)
    local t=f:CreateTexture(nil,layer or "ARTWORK")
    t:SetPoint("TOPLEFT",x,-y);t:SetSize(w,h);U.color(t,c);return t
end
function U.skin(f,edge,bg)
    f.edge=U.fill(f,edge or brass,"BACKGROUND",-3)
    f.inside=U.fill(f,bg or coal,"BACKGROUND",-2,1)
    local t=f:CreateTexture(nil,"BACKGROUND",nil,-1)
    t:SetPoint("TOPLEFT",1,-1);t:SetPoint("TOPRIGHT",-1,-1);t:SetHeight(1)
    t:SetColorTexture(1,.92,.67,.10)
end
function U.icon(f,path,x,y,size,crop)
    local t=f:CreateTexture(nil,"ARTWORK")
    t:SetPoint("TOPLEFT",x,-y);t:SetSize(size,size);t:SetTexture(path)
    if crop then t:SetTexCoord(.07,.93,.07,.93) end
    return t
end
function U.label(f,s,x,y,w,c,font,align)
    local t=f:CreateFontString(nil,"OVERLAY",font or "GameFontHighlight")
    t:SetPoint("TOPLEFT",x,-y);t:SetWidth(w);t:SetJustifyH(align or "LEFT")
    t:SetWordWrap(false);t:SetTextColor(unpack(c or ivory))
    t:SetText(s);return t
end
function U.small(f,s,x,y,w,c,align)
    return U.label(f,s,x,y,w,c or quiet,"GameFontNormalSmall",align)
end
local off={.19,.166,.126}
function U.active(b,on)
    if b.tick then
        b.tick:SetShown(on and true or false)
        b.text:SetTextColor(unpack(on and ivory or quiet))
        return
    elseif b.choice then
        U.color(b.edge,on and gold or brass)
        U.color(b.inside,on and {.31,.205,.075} or {.105,.098,.085})
        b.text:SetTextColor(unpack(on and gold or ivory))
        if b.emblem then b.emblem:SetAlpha(on and 1 or .78) end
        return
    end
    if b.easyNative then
        if on then b:LockHighlight() else b:UnlockHighlight() end
        b.text:SetTextColor(unpack(on and U.gold or U.ivory))
        return
    end
    U.color(b.edge,on and {.51,.72,.36} or brass)
    U.color(b.inside,on and {.09,.239,.132} or off)
    b.text:SetTextColor(unpack(on and {.80,1,.69} or ivory))
end
function U.button(p,s,x,y,w,h,fn,flat)
    if not flat and PortraitFrameMixin then
        local ok,b=pcall(CreateFrame,"Button",nil,p,s=="X" and "UIPanelCloseButtonNoScripts" or "UIPanelButtonTemplate")
        if ok and b and s~="X" then b:SetText(s=="" and " " or s) end
        if ok and b and (s=="X" or b:GetFontString()) then
            b:SetSize(w,h);b:SetPoint("TOPLEFT",x,-y)
            -- The native close template has a fixed level (510). Our drag
            -- strip is higher; place title controls above their actual parent.
            if p.easyBar then b:SetFrameLevel(p:GetFrameLevel()+2) end
            if s=="X" then
                b:EnableMouse(true);b:RegisterForClicks("LeftButtonUp")
            else
                b.easyNative=true
                b.text=b:GetFontString()
                b.text:SetWordWrap(false)
                b.text:SetText(s)
            end
            if fn then b:SetScript("OnClick",fn) end
            return b
        elseif ok and b then b:Hide() end
    end
    local b=CreateFrame("Button",nil,p)
    b:SetSize(w,h);b:SetPoint("TOPLEFT",x,-y)
    U.skin(b,brass,off)
    U.fill(b,{1,.81,.41,.13},"HIGHLIGHT")
    b.text=U.label(b,s,1,math.floor((h-13)/2),w-2,ivory,nil,"CENTER")
    if fn then b:SetScript("OnClick",fn) end
    return b
end
-- Tabs and field choices stay dark. Reserve native red buttons for actions.
function U.choice(p,s,x,y,w,h,fn,texture)
    local b=U.button(p,s,x,y,w,h,fn,true)
    b.choice=true
    if texture then
        local size=math.min(24,h-6)
        b.emblem=U.icon(b,texture,6,math.floor((h-size)/2),size,true)
        b.text:ClearAllPoints()
        b.text:SetPoint("TOPLEFT",size+9,-math.floor((h-13)/2))
        b.text:SetWidth(w-size-14)
    end
    U.active(b,false)
    return b
end
function U.check(p,title,x,y,w,fn,texture)
    local b=CreateFrame("Button",nil,p)
    b:SetSize(w,26);b:SetPoint("TOPLEFT",x,-y)
    U.fill(b,{1,.78,.28,.09},"HIGHLIGHT")
    U.icon(b,"Interface\\Buttons\\UI-CheckBox-Up",-2,-1,28)
    b.tick=U.icon(b,"Interface\\Buttons\\UI-CheckBox-Check",0,-1,26)
    b.tick:SetDrawLayer("OVERLAY")
    if texture then U.icon(b,texture,28,2,22,true) end
    local offset=texture and 56 or 27
    b.text=U.label(b,title,offset,6,math.max(1,w-offset))
    b:SetScript("OnClick",fn)
    return b
end
function U.inset(p,x,y,w,h)
    local f=CreateFrame("Frame",nil,p)
    f:SetPoint("TOPLEFT",x,-y);f:SetSize(w,h)
    U.skin(f,brass,{.026,.038,.06,.96})
    return f
end

-- Syncing the thumb after a tab change must never edit the new profile.
function U.slider(p,x,y,w,label,lo,hi,step,changed)
    U.label(p,label,x,y,w-78,ivory)
    local value=U.label(p,"",x+w-79,y,79,gold,nil,"RIGHT")
    local rail=w-56
    local slider=CreateFrame("Slider",nil,p)
    slider:SetSize(rail,21);slider:SetPoint("TOPLEFT",x+28,-y-15)
    slider:SetOrientation("HORIZONTAL");slider:SetMinMaxValues(lo,hi)
    slider:SetValueStep(step);slider:EnableMouse(true)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    U.line(slider,0,7,rail,7,brass,"BACKGROUND")
    U.line(slider,1,8,rail-2,5,{.04,.033,.025},"BORDER")
    local fill=U.line(slider,1,9,1,3,{.86,.55,.16})
    if lo<0 then U.line(slider,-lo*rail/(hi-lo),5,1,11,ivory) end
    local thumb=slider:CreateTexture(nil,"OVERLAY")
    thumb:SetSize(25,25);thumb:SetTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    slider:SetThumbTexture(thumb)
    local current,syncing
    function slider:display(n,text)
        current=n;syncing=true;self:SetValue(n);syncing=false
        value:SetText(text or tostring(n))
        fill:SetWidth(math.max(1,(rail-2)*(n-lo)/(hi-lo)))
    end
    local function set(n)
        if syncing or not current then return end
        n=math.max(lo,math.min(hi,lo+math.floor((n-lo)/step+.5)*step))
        if n~=current then changed(n) end
    end
    slider:SetScript("OnValueChanged",function(_,n) set(n) end)
    U.choice(p,"−",x,y+15,21,20,function() set(current-step) end)
    U.choice(p,"+",x+w-21,y+15,21,20,function() set(current+step) end)
    return slider
end
function U.tip(b,title,note)
    b:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:AddLine(title,1,.81,.43)
        GameTooltip:AddLine(note,.90,.88,.79,true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave",function() GameTooltip:Hide() end)
end
local resets={}
function U.reset()
    if U.lock() then return end
    for _,reset in ipairs(resets) do reset() end
    U.say(L("Positionen zurückgesetzt.","Positions reset."))
end
-- Keep distinct, non-overlapping level ranges in a common overlay stratum.
-- Normal UI dialogs remain below, game tooltips and cursor above.
local windowLevels={EasyThreatForever=1000,EasyPocketForever=3000,EasyCastForever=7000}
function U.window(db,id,title,w,h,x,y,icon,slot)
    local f
    if PortraitFrameMixin then
        local ok,frame=pcall(CreateFrame,"Frame",nil,UIParent,"PortraitFrameTemplateNoCloseButton")
        if ok and frame then
            if frame.SetTitle and frame.SetPortraitTextureRaw then
                f=frame;f.easyNative=true
                f:SetTitle(title);f:SetPortraitTextureRaw(icon or 134400)
                if f.SetTitleOffsets then f:SetTitleOffsets(57,-46) end
            else frame:Hide() end
        end
    end
    f=f or CreateFrame("Frame",nil,UIParent)
    local level=(windowLevels[addon] or 1000)+(slot or 0)*800
    f:SetFrameStrata("FULLSCREEN_DIALOG");f:SetFrameLevel(level)
    if f.SetToplevel then f:SetToplevel(false) end
    -- Rebase native children whose XML levels may be absolute.
    for key,offset in pairs({PortraitContainer=400,NineSlice=500,FrameGlow=505,TitleContainer=510}) do
        if f[key] then f[key]:SetFrameLevel(level+offset) end
    end
    f:SetSize(w,h);f:SetMovable(true);f:SetClampedToScreen(true)
    local function home()
        db[id]=nil
        f:ClearAllPoints();f:SetPoint("TOPLEFT",UIParent,"CENTER",x,y)
    end
    resets[#resets+1]=home
    local pos=db[id]
    if pos and type(pos[1])=="number" and type(pos[2])=="number" then
        f:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",pos[1],pos[2])
    else home() end
    if not f.easyNative then U.skin(f,{.60,.48,.28},{.065,.067,.062,.98}) end
    local bar=CreateFrame("Frame",nil,f);f.bar=bar;bar.easyBar=true
    bar:SetPoint("TOPLEFT",2,-2);bar:SetPoint("TOPRIGHT",-2,-2)
    bar:SetHeight(26);bar:EnableMouse(true)
    if f.easyNative then
        bar:SetFrameLevel(f:GetFrameLevel()+520)
    else
        U.fill(bar,{.16,.135,.10})
        U.line(bar,0,30,w-4,1,brass)
        if icon then U.icon(bar,icon,4,3,25) end
        f.easyTitle=U.label(bar,title,icon and 35 or 9,8,w-80,gold)
    end
    bar:RegisterForDrag("LeftButton")
    local moving
    local function stop()
        if not moving or InCombatLockdown() then return end
        f:StopMovingOrSizing();moving=false
        local left,top=f:GetLeft(),f:GetTop()
        if left and top then
            db[id]={left,top}
            f:ClearAllPoints();f:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",left,top)
        end
    end
    bar:SetScript("OnDragStart",function() if not f.easyLocked and not U.lock() then f:StartMoving();moving=true end end)
    bar:SetScript("OnDragStop",stop)
    bar:RegisterEvent("PLAYER_REGEN_ENABLED");bar:SetScript("OnEvent",stop)
    return f
end
function U.mini(db,title,icon,angle,action,note)
    if not Minimap then return end
    local b=CreateFrame("Button",addon.."Mini",Minimap)
    b:SetSize(32,32);b:SetFrameLevel(Minimap:GetFrameLevel()+8)
    -- Keep the artwork inside the ring without sampling a portrait mask.
    local tx=b:CreateTexture(nil,"ARTWORK")
    tx:SetSize(20,20);tx:SetPoint("CENTER",b,"CENTER",0,0)
    tx:SetTexture(icon)
    b.icon=tx
    local rim=b:CreateTexture(nil,"OVERLAY")
    rim:SetPoint("TOPLEFT",-1,1);rim:SetSize(54,54)
    rim:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local function place()
        local a=db.angle or angle
        b:ClearAllPoints()
        b:SetPoint("CENTER",Minimap,"CENTER",math.cos(a)*(Minimap:GetWidth()/2+5),math.sin(a)*(Minimap:GetHeight()/2+5))
    end
    resets[#resets+1]=function() db.angle=nil;place() end
    place()
    b:RegisterForClicks("LeftButtonUp","RightButtonUp");b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart",function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate",function()
            local x,y=GetCursorPosition()
            local cx,cy=Minimap:GetCenter();local s=Minimap:GetEffectiveScale()
            if cx and cy then db.angle=math.atan2(y/s-cy,x/s-cx);place() end
        end)
    end)
    b:SetScript("OnDragStop",function(self) self:SetScript("OnUpdate",nil) end)
    b:SetScript("OnClick",function(self,button) action(button) end)
    U.tip(b,title,note..L("\nZiehen: Position ändern","\nDrag to move"))
end
function U.secure(p,x,y,w,h)
    local b=CreateFrame("Button",nil,p,"SecureActionButtonTemplate")
    b:SetSize(w,h);b:SetPoint("TOPLEFT",x,-y)
    b:RegisterForClicks("AnyDown","AnyUp")
    b:SetAttribute("useOnKeyDown",false)
    U.skin(b);U.fill(b,{1,.84,.50,.23},"HIGHLIGHT")
    return b
end
function U.spell(id)
    if C_Spell and C_Spell.GetSpellInfo then
        local info=C_Spell.GetSpellInfo(id)
        if info then return info.name,info.iconID end
    elseif GetSpellInfo then
        local n,_,tex=GetSpellInfo(id)
        return n,tex
    end
end
function U.cursor(items)
    local kind,a,_,id=GetCursorInfo()
    if kind=="spell" and not U.private(id) and type(id)=="number" and id>0 then return "spell",id end
    if items and kind=="item" and not U.private(a) and type(a)=="number" and a>0 then return "item",a end
    U.say(items and L("Zauber aus dem Buch oder Item aus dem Rucksack ziehen.","Drag a spell from your spellbook or an item from your bags.") or L("Zauber direkt aus dem Zauberbuch ziehen.","Drag a spell directly from your spellbook."))
end
function U.tooltip(b,entry)
    if not entry then return end
    GameTooltip:SetOwner(b,"ANCHOR_RIGHT")
    if entry.type=="item" then GameTooltip:SetHyperlink("item:"..entry.id)
    else GameTooltip:SetSpellByID(entry.id) end
    GameTooltip:Show()
end
function U.login(start)
    local f=CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent",function(self)
        if InCombatLockdown() then self:RegisterEvent("PLAYER_REGEN_ENABLED");return end
        self:UnregisterAllEvents()
        start()
    end)
end
-- A single open menu per add-on. All entries use the same local theme.
local openList
function U.dropdown(parent,x,y,w,items,choose)
    local list=CreateFrame("Frame",nil,parent)
    list:SetSize(w,4+25*#items)
    if y+30+25*#items>405 then list:SetPoint("BOTTOMLEFT",parent,"TOPLEFT",x,-y)
    else list:SetPoint("TOPLEFT",x,-y-26) end
    list:SetFrameLevel(parent:GetFrameLevel()+15);list:EnableMouse(true)
    U.skin(list);list:Hide()
    local toggle=U.choice(parent,"",x,y,w,26,function()
        if openList and openList~=list then openList:Hide() end
        list:SetShown(not list:IsShown())
        if list:IsShown() then openList=list end
    end)
    list:SetScript("OnHide",function() if openList==list then openList=nil end end)
    toggle.text:SetWidth(w-24)
    U.icon(toggle,"Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up",w-23,2,22)
    for index,name in ipairs(items) do
        U.choice(list,name,2,2+(index-1)*25,w-4,24,function()
            list:Hide();choose(index)
        end)
    end
    parent:HookScript("OnHide",function() list:Hide() end)
    return toggle
end
function U.commands(key,short,fn)
    _G["SLASH_"..key.."1"]="/"..short.."f"
    _G["SLASH_"..key.."2"]="/"..short
    SlashCmdList[key]=function(msg)
        msg=(msg or ""):match("^%s*(.-)%s*$")
        if msg=="profile" or msg:match("^profile%s") then
            return selectProfile(msg:match("^profile%s*(.*)$"),short)
        end
        fn(msg)
    end
end
