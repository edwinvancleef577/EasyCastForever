local _,U=...
local L=U.L
local mods={"","SHIFT-","CTRL-","ALT-","CTRL-SHIFT-","ALT-SHIFT-","ALT-CTRL-","ALT-CTRL-SHIFT-"}
local buttons={"LeftButton","RightButton","MiddleButton","Button4","Button5"}
local labels={L("Links","Left"),L("Rechts","Right"),L("Mitte","Middle"),L("Maus 4","Mouse 4"),L("Maus 5","Mouse 5")}
local units={"player","pet","target","party1","partypet1","party2","partypet2","party3","partypet3","party4","partypet4"}
local roles={L("Ich","Me"),"Pet",L("Ziel","Target"),L("Gruppe 1","Party 1"),"Pet 1",L("Gruppe 2","Party 2"),"Pet 2",L("Gruppe 3","Party 3"),"Pet 3",L("Gruppe 4","Party 4"),"Pet 4"}
local db,bar,menu,world,hover,hint,undo,notice,counter,mode,toggleBar,toggleTips,revert
local rows,frames,keys,hints={},{},{},{}
local icon=U.media.."Icon"
local mi=1
local function key(i) return mods[mi]..buttons[i] end
local function assign(b,prefix,i)
    local p=prefix:lower()
    for _,pair in ipairs({{"friendly","help"},{"hostile","harm"}}) do
        local v=db.bindings[pair[1]][prefix..buttons[i]]
        local virtual=pair[2]..i
        b:SetAttribute(p..pair[2].."button"..i,v and virtual or nil)
        b:SetAttribute(p.."type-"..virtual,v and "spell" or nil)
        b:SetAttribute(p.."spell-"..virtual,v and v.spellID or nil)
    end
end
local function syncWorld()
    if not ClearOverrideBindings or not SetOverrideBindingClick then return end
    ClearOverrideBindings(world)
    if not db.world then return end
    for _,prefix in ipairs(mods) do
        for i=4,5 do
            local k=prefix..buttons[i]
            if db.bindings.friendly[k] or db.bindings.hostile[k] then
                SetOverrideBindingClick(world,false,prefix.."BUTTON"..i,world:GetName(),buttons[i])
            end
        end
    end
end
local function glyph(i)
    return U.media..buttons[i==4 and 5 or i==5 and 4 or i]
end
local function prefix(alt,ctrl,shift)
    return (alt and "ALT-" or "")..(ctrl and "CTRL-" or "")..(shift and "SHIFT-" or "")
end
local function pretty(p)
    if p=="" then return L("Ohne Zusatz","No modifier") end
    return p:sub(1,-2):gsub("CTRL",L("STRG","CTRL")):gsub("%-"," + ")
end
local function paint()
    local count=0
    for _,r in ipairs(rows) do
        local v=db.bindings[r.group][key(r.index)]
        local n,tex
        if v then n,tex=U.spell(v.spellID);count=count+1 end
        r.icon:SetTexture(tex or (v and 134400))
        r.icon:SetShown(v~=nil);r.plus:SetShown(not v)
        r.nameText:SetText(v and (n or v.value or ("ID "..v.spellID)) or L("Zauber ablegen","Drop spell"))
        if r.nameText.IsTruncated then
            r.nameText:SetFontObject(GameFontHighlight)
            if r.nameText:IsTruncated() then r.nameText:SetFontObject(GameFontHighlightSmall) end
        end
        r.nameText:SetTextColor(unpack(v and U.ivory or U.quiet))
        r.entry=v and {type="spell",id=v.spellID} or nil
        U.color(r.inside,v and (r.group=="friendly" and {.094,.157,.117} or {.183,.111,.094}) or {.111,.111,.098})
        U.color(r.edge,v and (r.group=="friendly" and {.29,.49,.32} or {.55,.30,.23}) or {.265,.24,.18})
    end
    counter:SetText(count..L(" / 10 belegt"," / 10 bound"))
    for _,b in ipairs(keys) do
        U.active(b,(b.mod=="" and mi==1) or (b.mod~="" and mods[mi]:find(b.mod,1,true)~=nil))
    end
    U.active(mode,db.world);U.active(toggleBar,not db.hideBar);U.active(toggleTips,not db.hideTips)
    mode.text:SetText(db.world and L("Welt 4/5: An","World 4/5: On") or L("Welt 4/5: Aus","World 4/5: Off"))
    toggleBar.text:SetText(db.hideBar and L("Klickfelder: Aus","Unit buttons: Off") or L("Klickfelder: An","Unit buttons: On"))
    toggleTips.text:SetText(db.hideTips and L("Hinweise: Aus","Hints: Off") or L("Hinweise: An","Hints: On"))
    revert:SetShown(undo~=nil)
end
local function change(group,p,i,v,restore)
    if U.lock() then return end
    local k=p..buttons[i]
    local old=db.bindings[group][k]
    if not v and not old then return end
    if restore then undo=nil else undo={group=group,p=p,i=i,old=old} end
    db.bindings[group][k]=v
    for _,b in ipairs(frames) do assign(b,p,i) end
    assign(world,p,i)
    if i>=4 then syncWorld() end
    notice:SetText((restore and L("Wiederhergestellt","Restored") or (v and L("Gespeichert","Saved") or L("Entfernt","Removed"))).."  ·  "..(group=="friendly" and L("Freundlich","Friendly") or L("Feindlich","Hostile")).."  ·  "..labels[i].."  ·  "..pretty(p))
    paint()
end
local function edit(r,clear)
    if U.lock() then return end
    local v
    if not clear then
        local _,id=U.cursor(false)
        if not id then return end
        v={type="spell",spellID=id,value=U.spell(id)}
        ClearCursor()
    end
    GameTooltip:Hide()
    change(r.group,mods[mi],r.index,v)
end
local function showBar()
    if U.lock() then return end
    db.hideBar=not db.hideBar;hover=nil;bar:SetShown(not db.hideBar);paint()
end
local function bindingCell(group,i,x,y)
    local r=U.button(menu,"",x,y,213,40)
    r.index=i;r.group=group
    U.line(r,6,5,30,30,{.055,.052,.04},"BORDER")
    r.icon=U.icon(r,nil,7,6,28,true)
    r.plus=U.label(r,"+",6,11,30,U.brass,"GameFontNormalLarge","CENTER")
    r.nameText=U.label(r,"",42,13,166)
    r:RegisterForClicks("LeftButtonUp","RightButtonUp")
    r:SetScript("OnReceiveDrag",function() edit(r,false) end)
    r:SetScript("OnClick",function(_,mouse)
        if mouse=="RightButton" then edit(r,true) elseif GetCursorInfo() then edit(r,false) end
    end)
    r:SetScript("OnEnter",function(self) U.tooltip(self,self.entry) end)
    r:SetScript("OnLeave",function() GameTooltip:Hide() end)
    rows[#rows+1]=r
end
local function choose(k)
    local p=mods[mi]
    local function on(name)
        local before=p:find(name,1,true)~=nil
        return k~="" and before~=(k==name)
    end
    local nextKey=prefix(on("ALT"),on("CTRL"),on("SHIFT"))
    for j,m in ipairs(mods) do if nextKey==m then mi=j;break end end
    notice:SetText(L("Aktiv im Editor: ","Editing: ")..pretty(nextKey))
    paint()
end
local function makeMenu()
    menu=U.window(db,"config","EasyCast",562,425,-281,216,icon)
    menu:SetFrameStrata("DIALOG");menu:EnableMouse(true)
    U.small(menu.bar,L("ZAUBERBELEGUNG","SPELL BINDINGS"),126,10,160)
    U.button(menu.bar,"X",529,3,24,24,function() menu:Hide() end)
    counter=U.small(menu.bar,"",368,10,148,U.gold,"RIGHT")
    U.label(menu,L("Zusatztasten","Modifiers"),17,54,112,U.gold)
    for i,k in ipairs({"","SHIFT","CTRL","ALT"}) do
        local b=U.button(menu,({L("Ohne","None"),"Shift",L("Strg","Ctrl"),"Alt"})[i],122+(i-1)*107,46,101,28,function() choose(k) end)
        b.mod=k;keys[i]=b
    end
    U.small(menu,L("MAUSTASTE","BUTTON"),17,91,100)
    U.label(menu,L("Freundlich","Friendly"),122,89,213,U.green)
    U.label(menu,L("Feindlich","Hostile"),342,89,202,U.red)
    for i,name in ipairs(labels) do
        local y=111+(i-1)*44
        U.icon(menu,glyph(i),14,y+6,28)
        U.label(menu,name,49,y+13,71)
        bindingCell("friendly",i,122,y);bindingCell("hostile",i,342,y)
    end
    U.small(menu,L("Zauber aus dem Buch hier ablegen. Rechtsklick entfernt eine Belegung.","Drop a spell from the spellbook. Right-click a binding to clear it."),16,338,532)
    U.line(menu,15,360,532,1,U.brass)
    toggleBar=U.button(menu,"",15,371,172,26,showBar)
    toggleTips=U.button(menu,"",195,371,172,26,function() db.hideTips=not db.hideTips;paint() end)
    mode=U.button(menu,"",375,371,172,26,function()
        if U.lock() then return end
        if not (SetOverrideBindingClick and ClearOverrideBindings) then return U.say(L("Weltklicks sind hier nicht verfügbar.","World bindings are unavailable.")) end
        db.world=not db.world;syncWorld();paint()
        notice:SetText(db.world and L("Belegte Seitentasten sind global reserviert.","Bound side buttons are now reserved globally.") or L("Seitentasten wieder freigegeben.","Side buttons released."))
    end)
    U.tip(mode,L("Weltklicks","World clicks"),L("Reserviert belegte Kombinationen mit Maus 4/5 global, auch ohne passendes Ziel. Wirkt auf die Einheit unter der Maus.","Reserves assigned Mouse 4/5 combinations globally, even without a valid target. Casts on the unit under the cursor."))
    U.tip(toggleBar,L("Klickfelder","Unit buttons"),L("Eigene Felder für dich, dein Ziel, die Gruppe und Begleiter.","Buttons for you, your target, party and pets."))
    U.tip(toggleTips,L("Zauberhinweise","Spell hints"),L("Zeigt beim Überfahren nur die passenden Belegungen für deine aktuell gedrückten Zusatztasten.","Show matching bindings for the modifiers you are holding."))
    notice=U.small(menu,L("Shift, Strg und Alt lassen sich kombinieren.","Combine Shift, Ctrl and Alt as needed."),16,404,395)
    revert=U.button(menu,L("Rückgängig","Undo"),428,400,119,21,function()
        if undo then change(undo.group,undo.p,undo.i,undo.old,true) end
    end)
    paint();menu:Hide()
end
local function makeHints()
    hint=CreateFrame("Frame",nil,UIParent)
    hint:SetFrameStrata("TOOLTIP");hint:SetClampedToScreen(true);hint:EnableMouse(false)
    U.skin(hint);hint:Hide()
    for i=1,5 do
        local x=7+(i-1)*54
        local cell=CreateFrame("Frame",nil,hint)
        cell:SetPoint("TOPLEFT",x,-6);cell:SetSize(50,26)
        cell.mouse=U.icon(cell,nil,0,2,22)
        cell.spell=U.icon(cell,nil,23,0,26,true)
        hints[i]=cell
    end
    hint.mod=U.small(hint,"",0,37,156,U.gold,"CENTER")
end
local function hintsForUnit()
    if db.hideTips or (not hover and not db.world) then if hint:IsShown() then hint:Hide() end;return end
    local u=hover or "mouseover"
    if not UnitExists(u) then hint:Hide();return end
    local group
    if UnitCanAttack("player",u) then group="hostile"
    elseif UnitCanAssist("player",u) then group="friendly"
    else hint:Hide();return end
    local p=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown())
    local n=0
    for i=hover and 1 or 4,5 do
        local v=db.bindings[group][p..buttons[i]]
        if v then
            n=n+1
            local c=hints[n];local _,tex=U.spell(v.spellID)
            c.mouse:SetTexture(glyph(i));c.spell:SetTexture(tex or 134400);c:Show()
        end
    end
    if n==0 then hint:Hide();return end
    for i=n+1,5 do hints[i]:Hide() end
    local w=math.max(p~="" and 156 or 0,n*54+10)
    hint:SetSize(w,p=="" and 38 or 55)
    hint.mod:SetWidth(w);hint.mod:SetText(p~="" and pretty(p) or "")
    local x,y=GetCursorPosition();local scale=UIParent:GetEffectiveScale()
    hint:ClearAllPoints();hint:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",x/scale+16,y/scale+22)
    hint:Show()
end
local function readUnit(b,i)
    local u=units[i]
    if not UnitExists(u) then return end
    local name=UnitName(u)
    b.label:SetText(not U.private(name) and name or roles[i])
    local color={.35,.61,.45}
    if u:find("pet") then color={.29,.70,.78}
    elseif UnitCanAttack("player",u) then color={.83,.30,.23}
    elseif RAID_CLASS_COLORS then
        local _,class=UnitClass(u)
        local c=not U.private(class) and class and RAID_CLASS_COLORS[class]
        if c then color={c.r,c.g,c.b} end
    end
    b.hp:SetStatusBarColor(color[1]*.45,color[2]*.45,color[3]*.45,1)
    U.color(b.stripe,color)
    b.hp:SetMinMaxValues(0,UnitHealthMax(u))
    b.hp:SetValue(UnitHealth(u))
end
local function field(i,x,y,w)
    local b=U.secure(bar,x,y,w,26);frames[i]=b
    b:SetAttribute("unit",units[i])
    local hp=CreateFrame("StatusBar",nil,b);b.hp=hp;hp:EnableMouse(false)
    hp:SetPoint("TOPLEFT",1,-1);hp:SetPoint("BOTTOMRIGHT",-1,1)
    hp:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    b.stripe=U.line(hp,0,0,3,24,U.brass,"OVERLAY")
    b.label=U.label(hp,roles[i],8,5,w-12)
    if i==3 then
        b.label:SetWidth(w-58)
        U.small(hp,L("ZIEL","TARGET"),w-56,7,50,U.gold,"RIGHT")
    end
    b:SetScript("OnEnter",function() hover=units[i] end)
    b:SetScript("OnLeave",function() hover=nil;hint:Hide() end)
    b:SetScript("OnHide",function() if hover==units[i] then hover=nil end end)
    if RegisterUnitWatch then RegisterUnitWatch(b) end
end
local function open()
    if menu:IsShown() then menu:Hide() else menu:Show();paint() end
end
U.login(function()
    db=U.profile()
    db.bindings=db.bindings or {}
    db.bindings.friendly=db.bindings.friendly or {}
    db.bindings.hostile=db.bindings.hostile or {}
    bar=U.window(db,"bar","EasyCast",214,35,-515,126,icon)
    bar:SetClampRectInsets(0,0,0,-174)
    U.button(bar.bar,"/ec",158,4,46,22,open)
    field(1,0,37,126);field(2,129,37,85);field(3,0,66,214)
    for i=1,4 do
        field(2*i+2,0,66+i*29,126)
        field(2*i+3,129,66+i*29,85)
    end
    bar:SetShown(not db.hideBar)
    world=CreateFrame("Button","EasyCastForeverMouseover",UIParent,"SecureActionButtonTemplate")
    world:SetPoint("TOPLEFT");world:SetSize(1,1);world:EnableMouse(false)
    world:SetAttribute("unit","mouseover")
    world:SetAttribute("useOnKeyDown",false)
    world:RegisterForClicks("AnyDown","AnyUp")
    for _,p in ipairs(mods) do
        for i=1,5 do
            for _,b in ipairs(frames) do assign(b,p,i) end
            assign(world,p,i)
        end
    end
    if not (SetOverrideBindingClick and ClearOverrideBindings) then db.world=false
    else syncWorld() end
    makeMenu();makeHints()
    local tick=CreateFrame("Frame")
    local t,ht=.3,.1
    for _,event in ipairs({"UNIT_HEALTH","UNIT_MAXHEALTH","UNIT_NAME_UPDATE","UNIT_PET","PLAYER_TARGET_CHANGED","GROUP_ROSTER_UPDATE"}) do
        pcall(tick.RegisterEvent,tick,event)
    end
    tick:SetScript("OnEvent",function(_,event,unit)
        if db.hideBar then return end
        if event=="UNIT_HEALTH" or event=="UNIT_MAXHEALTH" then
            if U.private(unit) then return end
            for i,b in ipairs(frames) do
                if unit==units[i] and b:IsShown() then
                    if not pcall(readUnit,b,i) then b.hp:SetValue(0) end
                    return
                end
            end
        else t=1 end
    end)
    tick:SetScript("OnUpdate",function(_,dt)
        t=t+dt;ht=ht+dt
        if t>=.6 then
            t=0
            if not db.hideBar then
                for i,b in ipairs(frames) do
                    if b:IsShown() and not pcall(readUnit,b,i) then
                        b.label:SetText(roles[i]);b.hp:SetValue(0);U.color(b.stripe,U.brass)
                    end
                end
            end
        end
        if ht>=.055 then
            ht=0
            if not pcall(hintsForUnit) then hint:Hide() end
        end
    end)
    U.mini(db,"EasyCast",icon,3.54,function(mouse)
        if mouse=="RightButton" then showBar() else open() end
    end,L("Links: Belegung\nRechts: Klickfelder","Left: Bindings\nRight: Unit buttons"))
    U.commands("EASYCASTFOREVER","ec",function(msg)
        if msg=="bar" then showBar()
        elseif msg=="reset" then U.reset()
        else open() end
    end)
    U.say(L("/ec · Belegung    /ec bar · Klickfelder","/ec · Bindings    /ec bar · Unit buttons"))
end)
