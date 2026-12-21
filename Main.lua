local _,U=...
local L=U.L
local mods={"","SHIFT-","CTRL-","ALT-","CTRL-SHIFT-","ALT-SHIFT-","ALT-CTRL-","ALT-CTRL-SHIFT-"}
local buttons={"LeftButton","RightButton","MiddleButton","Button4","Button5"}
local labels={L("Links","Left"),L("Rechts","Right"),L("Mitte","Middle"),L("Maus 4","Mouse 4"),L("Maus 5","Mouse 5")}
local db,menu,world,hint,undo,notice,counter,mode,togglePortraits,toggleTips,revert
local rows,keys,hints={},{},{}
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
-- Use the unit already bound to each native button. Never replace its
-- OnClick script or write the client's click-casting profile.
local portraits={}
local pending=true
local function syncPortrait(b)
    if not b or not b.GetAttribute or not b.SetAttribute or (b.IsForbidden and b:IsForbidden()) then return end
    local owned=portraits[b] or {}
    portraits[b]=owned
    for _,mod in ipairs(mods) do
        local p=mod:lower()
        for i,button in ipairs(buttons) do
            for _,kind in ipairs({"help","harm"}) do
                local group=kind=="help" and "friendly" or "hostile"
                local v=not db.portraitsOff and db.bindings[group][mod..button]
                local key=p..kind.."button"..i
                local route="ecf"..kind..i
                local attr=p.."spell-"..route
                local action=p.."type-"..route
                local current=b:GetAttribute(key)
                if owned[key] and current~=route then owned[key]=nil end
                if v and v.spellID then
                    if owned[key] or (current==nil and b:GetAttribute(p,kind.."button",tostring(i))==nil) then
                        if b:GetAttribute(attr)~=v.spellID then b:SetAttribute(attr,v.spellID) end
                        if not owned[key] then
                            b:SetAttribute(action,"spell")
                            b:SetAttribute(key,route)
                            owned[key]=true
                        end
                    end
                elseif owned[key] then
                    b:SetAttribute(key,nil)
                    b:SetAttribute(action,nil)
                    b:SetAttribute(attr,nil)
                    owned[key]=nil
                end
            end
        end
    end
end
local function syncPortraits()
    pending=true
    if InCombatLockdown() then return end
    pending=false
    syncPortrait(PlayerFrame);syncPortrait(TargetFrame);syncPortrait(PetFrame)
    for i=1,4 do
        local member=PartyFrame and PartyFrame["MemberFrame"..i] or _G["PartyMemberFrame"..i]
        syncPortrait(member)
        syncPortrait(member and member.PetFrame or _G["PartyMemberFrame"..i.."PetFrame"])
    end
    if CompactPartyFrame then
        for _,b in ipairs(CompactPartyFrame.memberUnitFrames or {}) do syncPortrait(b) end
        for _,b in ipairs(CompactPartyFrame.petUnitFrames or {}) do syncPortrait(b) end
    end
end
local function mousePortrait()
    local b
    if GetMouseFoci then b=GetMouseFoci()[1] elseif GetMouseFocus then b=GetMouseFocus() end
    if b and portraits[b] and not (b.IsForbidden and b:IsForbidden()) then return b end
end
local observer=CreateFrame("Frame")
local observing=false
local function debugToggle()
    if observing then
        observer:UnregisterAllEvents()
        observer:SetScript("OnUpdate",nil)
        observer:SetScript("OnEvent",nil)
        observing=false
        U.say(L("Diagnose aus.","Diagnostics off."))
        return
    end
    observing=true
    local count=0
    for b in pairs(portraits) do
        if b:IsVisible() then count=count+1 end
    end
    U.say(L("Diagnose 30 s · sichtbare Porträts: ","Diagnostics 30 s · visible portraits: ")..count)
    local elapsed=0
    observer:SetScript("OnUpdate",function(_,dt)
        elapsed=elapsed+dt
        if elapsed>=30 then debugToggle() end
    end)
    observer:SetScript("OnEvent",function(_,event,unit,guid,id)
        if event=="GLOBAL_MOUSE_DOWN" then
            local b=mousePortrait()
            if U.private(unit) then return end
            local p=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown())
            local u=b and b:GetAttribute("unit") or "mouseover"
            if U.private(u) or type(u)~="string" then return end
            local from=b and L("Porträt","Portrait") or L("Außerhalb","Outside")
            local i
            for index,name in ipairs(buttons) do if name==unit then i=index end end
            if not i then return end
            local source=b or (db.world and i>=4 and world)
            local target=UnitCanAttack("player",u) and "harm" or (UnitCanAssist("player",u) and "help")
            local route=source and target and source:GetAttribute(p:lower()..target.."button"..i)
            if U.private(route) or type(route)~="string" then route=nil end
            local spell=route and source:GetAttribute(p:lower().."spell-"..route)
            U.say(from.." · "..u.." · "..p..unit.." · "..(not U.private(spell) and type(spell)=="number" and tostring(spell) or "–"))
        elseif event=="UI_ERROR_MESSAGE" then
            if not U.private(unit) and type(unit)=="number" then U.say("UI: "..unit) end
        elseif not U.private(unit) and unit=="player" then
            U.say(event:sub(16).." · "..(not U.private(id) and type(id)=="number" and id or "–"))
        end
    end)
    for _,event in ipairs({"GLOBAL_MOUSE_DOWN","UNIT_SPELLCAST_START","UNIT_SPELLCAST_SUCCEEDED",
        "UNIT_SPELLCAST_FAILED","UNIT_SPELLCAST_INTERRUPTED","UI_ERROR_MESSAGE"}) do
        local ok,accepted=pcall(observer.RegisterEvent,observer,event)
        if not ok or accepted==false then U.say(event.." –") end
    end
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
    U.active(mode,db.world);U.active(togglePortraits,not db.portraitsOff);U.active(toggleTips,not db.hideTips)
    mode.text:SetText(db.world and L("Welt 4/5: An","World 4/5: On") or L("Welt 4/5: Aus","World 4/5: Off"))
    togglePortraits.text:SetText(db.portraitsOff and L("Porträts: Aus","Portraits: Off") or L("Porträts: An","Portraits: On"))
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
    syncPortraits()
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
    togglePortraits=U.button(menu,"",15,371,172,26,function()
        if U.lock() then return end
        db.portraitsOff=not db.portraitsOff;syncPortraits();paint()
    end)
    toggleTips=U.button(menu,"",195,371,172,26,function() db.hideTips=not db.hideTips;paint() end)
    mode=U.button(menu,"",375,371,172,26,function()
        if U.lock() then return end
        if not (SetOverrideBindingClick and ClearOverrideBindings) then return U.say(L("Weltklicks sind hier nicht verfügbar.","World bindings are unavailable.")) end
        db.world=not db.world;syncWorld();paint()
        notice:SetText(db.world and L("Belegte Seitentasten sind global reserviert.","Bound side buttons are now reserved globally.") or L("Seitentasten wieder freigegeben.","Side buttons released."))
    end)
    U.tip(mode,L("Weltklicks","World clicks"),L("Reserviert belegte Kombinationen mit Maus 4/5 global, auch ohne passendes Ziel. Wirkt auf die Einheit unter der Maus.","Reserves assigned Mouse 4/5 combinations globally, even without a valid target. Casts on the unit under the cursor."))
    U.tip(togglePortraits,L("Porträts","Portraits"),L("Zaubern auf den WoW-Porträts von Spieler, Ziel, Gruppe und Begleitern.","Cast on WoW's player, target, party and pet frames."))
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
    if db.hideTips then hint:Hide();return end
    local b=mousePortrait()
    local hover=b and not db.portraitsOff and b:GetAttribute("unit")
    if (b and db.portraitsOff) or (not hover and not db.world) then hint:Hide();return end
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
        local route=hover and portraits[b][p:lower()..(group=="friendly" and "help" or "harm").."button"..i]
        if v and (not hover or route) then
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
local function open()
    if menu:IsShown() then menu:Hide() else menu:Show();paint() end
end
U.login(function()
    db=U.profile()
    db.bindings=db.bindings or {}
    db.bindings.friendly=db.bindings.friendly or {}
    db.bindings.hostile=db.bindings.hostile or {}
    world=CreateFrame("Button","EasyCastForeverMouseover",UIParent,"SecureActionButtonTemplate")
    world:SetPoint("TOPLEFT");world:SetSize(1,1);world:EnableMouse(false)
    world:SetAttribute("unit","mouseover")
    world:SetAttribute("useOnKeyDown",false)
    world:RegisterForClicks("AnyDown","AnyUp")
    for _,p in ipairs(mods) do
        for i=1,5 do
            assign(world,p,i)
        end
    end
    if not (SetOverrideBindingClick and ClearOverrideBindings) then db.world=false
    else syncWorld() end
    makeMenu();makeHints()
    local tick=CreateFrame("Frame")
    syncPortraits()
    local ht=0
    for _,event in ipairs({"PLAYER_ENTERING_WORLD","GROUP_ROSTER_UPDATE","UNIT_PET","PLAYER_REGEN_ENABLED","EDIT_MODE_LAYOUTS_UPDATED"}) do
        pcall(tick.RegisterEvent,tick,event)
    end
    tick:SetScript("OnEvent",function() pending=true end)
    if hooksecurefunc and CompactPartyFrame_Generate then
        hooksecurefunc("CompactPartyFrame_Generate",function() pending=true end)
    end
    tick:SetScript("OnUpdate",function(_,dt)
        if pending and not InCombatLockdown() then syncPortraits() end
        ht=ht+dt
        if ht>=.055 then
            ht=0
            if not pcall(hintsForUnit) then hint:Hide() end
        end
    end)
    U.mini(db,"EasyCast",icon,3.54,open,L("Zauberbelegung","Spell bindings"))
    U.commands("EASYCASTFOREVER","ec",function(msg)
        if msg=="debug" then debugToggle()
        elseif msg=="reset" then U.reset()
        else open() end
    end)
    U.say(L("/ec · Belegung    /ec debug · Diagnose","/ec · Bindings    /ec debug · Diagnostics"))
end)
