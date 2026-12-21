local _,U=...
local L=U.L
local mods={"","SHIFT-","CTRL-","ALT-","CTRL-SHIFT-","ALT-SHIFT-","ALT-CTRL-","ALT-CTRL-SHIFT-"}
local buttons={"LeftButton","RightButton","MiddleButton","Button4","Button5"}
local labels={L("Links","Left"),L("Rechts","Right"),L("Mitte","Middle"),L("Maus 4","Mouse 4"),L("Maus 5","Mouse 5")}
local db,menu,world,hint,undo,notice,counter,mode,togglePortraits,toggleTips,revert
local rows,keys,hints={},{},{}
local icon=U.media.."Icon"
local mi=1
local selfMenu
local selfKeys={"none","SHIFT-","CTRL-","ALT-"}
local selfLabels={L("Aus","Off"),"Shift",L("Strg","Ctrl"),"Alt"}
local function selfMode(p)
    return p~="" and p==db.selfModifier
end
local function key(i) return mods[mi]..buttons[i] end
-- Keep the dropped ID as the stable, language-independent choice. Never
-- guess a rank from the numeric ID or from a name-only spell lookup.
local ranks,rankByID,upgrades={},{},{}
local function rankNumber(text)
    return type(text)=="string" and tonumber(text:match("%d+")) or nil
end
local function readBook()
    local book=C_SpellBook
    if not (book and book.GetNumSpellBookSkillLines and book.GetSpellBookSkillLineInfo
        and book.GetSpellBookItemInfo and Enum and Enum.SpellBookSpellBank) then return end
    local bank=Enum.SpellBookSpellBank.Player
    local byName,byID,low,top={},{},{},{}
    for t=1,book.GetNumSpellBookSkillLines() do
        local tab=book.GetSpellBookSkillLineInfo(t)
        if tab and (not tab.offSpecID or tab.offSpecID==0) then
            for slot=tab.itemIndexOffset+1,tab.itemIndexOffset+tab.numSpellBookItems do
                local info=book.GetSpellBookItemInfo(slot,bank)
                if info and info.spellID and info.spellID>0 and not info.isPassive and not info.isOffSpec
                    and info.name and info.name~="" and (not Enum.SpellBookItemType or info.itemType==Enum.SpellBookItemType.Spell)
                    and (not book.IsSpellKnown or book.IsSpellKnown(info.spellID,bank)) then
                    if book.IsSpellBookItemLowRank then
                        if book.IsSpellBookItemLowRank(slot,bank) then
                            low[info.spellID]=info.name
                        elseif top[info.name]==nil then
                            top[info.name]=info.spellID
                        elseif top[info.name]~=info.spellID then
                            top[info.name]=false
                        end
                    end
                    local rank=rankNumber(info.subName)
                    if rank then
                        byID[info.spellID]=rank
                        local old=byName[info.name]
                        if not old or old.rank<rank then byName[info.name]={rank=rank,id=info.spellID} end
                    end
                end
            end
        end
    end
    local higher={}
    for id,name in pairs(low) do higher[id]=top[name] or nil end
    ranks,rankByID,upgrades=byName,byID,higher
end
local function resolved(v)
    if not v then return end
    local id=v.spellID
    if v.fixed then return id end
    if upgrades[id] then return upgrades[id] end
    if not next(ranks) then return id end
    local name=U.spell(id)
    local best=ranks[name]
    if best then
        local rank=rankByID[id]
        if not rank and C_Spell and C_Spell.GetSpellSubtext then rank=rankNumber(C_Spell.GetSpellSubtext(id)) end
        if rank and best.rank>rank then return best.id end
    end
    return id
end

-- Only a secure click can authorize the world action. There is deliberately
-- no action on the physical button if the wrapper is missing or fails.
local worldGuard=[[
    if button~="MiddleButton" and button~="Button4" and button~="Button5" then return false end
    local key="ecpress-"..button
    local mod=(IsAltKeyDown() and "alt-" or "")..(IsControlKeyDown() and "ctrl-" or "")..(IsShiftKeyDown() and "shift-" or "")
    local side
    if mod~="" and mod==self:GetAttribute("ecself") then
        if not UnitIsDead("player") and not UnitIsGhost("player") then side="self" end
    elseif UnitExists("mouseover") then
        if PlayerCanAttack("mouseover") then
            side="harm"
        elseif PlayerCanAssist("mouseover") and
            (UnitPlayerOrPetInParty("mouseover") or UnitPlayerOrPetInRaid("mouseover")) then
            side="help"
        end
    end
    local action=side and mod..side
    if down then
        self:SetAttribute(key,action)
        return false
    end
    local start=self:GetAttribute(key)
    self:SetAttribute(key,nil)
    if not start or action~=start then
        self:CallMethod("ReportRelease",button,"cancel")
        return false
    end
    self:CallMethod("ReportRelease",button,side)
    return side..(button=="MiddleButton" and "3" or button=="Button4" and "4" or "5")
]]
local worldOK=false
local function worldKey(i) return i>=4 or (i==3 and db.middle) end
local function assign(b,prefix,i)
    local p=prefix:lower()
    for _,pair in ipairs({{"friendly","help"},{"hostile","harm"}}) do
        local id=resolved(db.bindings[pair[1]][prefix..buttons[i]])
        local virtual=pair[2]..i
        b:SetAttribute(p.."type-"..virtual,id and "spell" or nil)
        b:SetAttribute(p.."spell-"..virtual,id)
        if pair[1]=="friendly" and i>=3 and p~="" then
            -- A separate secure route leaves the normal mouseover unit intact.
            b:SetAttribute(p.."unit-self"..i,id and "player" or nil)
            b:SetAttribute(p.."type-self"..i,id and "spell" or nil)
            b:SetAttribute(p.."spell-self"..i,id)
        end
    end
end
local function syncWorld()
    if not worldOK then return end
    ClearOverrideBindings(world)
    world:SetAttribute("ecself",db.selfModifier:lower())
    for i=3,5 do world:SetAttribute("ecpress-"..buttons[i],nil) end
    if not db.world then return end
    for _,prefix in ipairs(mods) do
        for i=3,5 do
            local k=prefix..buttons[i]
            if worldKey(i) and (db.bindings.friendly[k] or (not selfMode(prefix) and db.bindings.hostile[k])) then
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
                local id=v and resolved(v)
                local key=p..kind.."button"..i
                local route="ecf"..kind..i
                local attr=p.."spell-"..route
                local action=p.."type-"..route
                local current=b:GetAttribute(key)
                if owned[key] and current~=route then owned[key]=nil end
                if id then
                    if owned[key] or (current==nil and b:GetAttribute(p,kind.."button",tostring(i))==nil) then
                        if b:GetAttribute(attr)~=id then b:SetAttribute(attr,id) end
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
local function nativeAction(button)
    if not (C_ClickBindings and C_ClickBindings.GetBindingType and MakeModifiers and Enum and Enum.ClickBindingType) then return end
    local typ=C_ClickBindings.GetBindingType(button,MakeModifiers())
    local t=Enum.ClickBindingType
    if typ==t.Spell or typ==t.Macro or typ==t.PetAction then return "WoW" end
    if typ==t.None and (button=="LeftButton" or button=="RightButton") then return "WoW: None" end
    if typ==t.Interaction and C_ClickBindings.GetEffectiveInteractionButton(button,MakeModifiers())~=button then return "WoW: remap" end
end
local function disposition(u,isWorld,p)
    if isWorld and selfMode(p) then
        if UnitIsDeadOrGhost("player") then return end
        return "friendly","self"
    end
    if not UnitExists(u) then return end
    if UnitCanAttack("player",u) then return "hostile","harm" end
    if UnitCanAssist("player",u) then
        if isWorld and not (UnitPlayerOrPetInParty(u) or UnitPlayerOrPetInRaid(u)) then return nil,"group" end
        return "friendly","help"
    end
end
-- Diagnostic only. Never feed last-frame identity or cursor proximity into
-- secure spell dispatch. No names or GUIDs are recorded.
local lastSelf
local function sampleSelf()
    if mousePortrait() or not UnitExists("mouseover") or not UnitIsUnit("mouseover","player") then
        lastSelf=nil
        return
    end
    local x,y=GetCursorPosition()
    lastSelf={time=GetTime(),x=x,y=y}
end
local function selfTrace()
    if UnitExists("mouseover") and UnitIsUnit("mouseover","player") then return " · self now" end
    if lastSelf and GetTime()-lastSelf.time<=0.15 then
        local x,y=GetCursorPosition()
        if (x-lastSelf.x)^2+(y-lastSelf.y)^2<=36 then return " · self <150ms" end
    end
    return ""
end
local function debugClick(event,button)
    if U.private(button) then return end
    local i
    for index,name in ipairs(buttons) do if name==button then i=index end end
    if not i then return end
    local b=mousePortrait()
    local u=b and b:GetAttribute("unit") or "mouseover"
    if U.private(u) or type(u)~="string" then return end
    local p=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown())
    local group,kind=disposition(u,not b,p)
    if kind=="self" then u="player" end
    local status
    if b then
        status=db.portraitsOff and L("Porträts aus","Portraits off") or nativeAction(button)
    elseif i<3 then status=L("Nur Porträt","Portrait only")
    elseif not db.world or not worldKey(i) then status=L("Welt aus","World off")
    elseif GetBindingAction and (db.bindings.friendly[p..button] or (not selfMode(p) and db.bindings.hostile[p..button])) then
        local active=GetBindingAction(p.."BUTTON"..i,true)
        if not U.private(active) and active~="CLICK "..world:GetName()..":"..button then
            status=L("Andere Bindung","Other binding")
        end
    end
    if not status and not group then
        status=kind=="group" and L("Nicht in Gruppe","Outside group") or L("Kein Ziel","No unit")
    end
    if not status then
        local route=b and b:GetAttribute(p:lower()..kind.."button"..i) or (not b and kind..i)
        local id=route and (b or world):GetAttribute(p:lower().."spell-"..route)
        status=not U.private(id) and type(id)=="number" and kind.." "..id or L("Unbelegt","Unbound")
    end
    local trace=""
    if not b and UnitIsUnit then
        local ok,value=pcall(selfTrace)
        if ok then trace=value end
    end
    U.say((event=="GLOBAL_MOUSE_DOWN" and "DOWN" or "UP").." · "..u.." · "..p..button.." · "..status..trace)
end
local observer=CreateFrame("Frame")
local observing=false
local function debugToggle()
    lastSelf=nil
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
    U.say("0.2.5 · "..mode.text:GetText().." · "..selfMenu.text:GetText().." · "..L("Diagnose 30 s · sichtbare Porträts: ","Diagnostics 30 s · visible portraits: ")..count)
    local elapsed=0
    observer:SetScript("OnUpdate",function(_,dt)
        elapsed=elapsed+dt
        if UnitIsUnit and not pcall(sampleSelf) then lastSelf=nil end
        if elapsed>=30 then debugToggle() end
    end)
    observer:SetScript("OnEvent",function(_,event,unit,guid,id)
        if event=="GLOBAL_MOUSE_DOWN" or event=="GLOBAL_MOUSE_UP" then
            if not pcall(debugClick,event,unit) then U.say(event.." · ?") end
        elseif event=="ADDON_ACTION_BLOCKED" or event=="ADDON_ACTION_FORBIDDEN" then
            if not U.private(unit) and unit=="EasyCastForever" then U.say(event) end
        elseif event=="UI_ERROR_MESSAGE" then
            if not U.private(unit) and type(unit)=="number" then U.say("UI: "..unit) end
        elseif not U.private(unit) and unit=="player" then
            U.say(event:sub(16).." · "..(not U.private(id) and type(id)=="number" and id or "–"))
        end
    end)
    for _,event in ipairs({"GLOBAL_MOUSE_DOWN","GLOBAL_MOUSE_UP","ADDON_ACTION_BLOCKED","ADDON_ACTION_FORBIDDEN","UNIT_SPELLCAST_START","UNIT_SPELLCAST_SUCCEEDED",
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
        local id=resolved(v)
        if id then
            n,tex=U.spell(id);count=count+1
            if n and rankByID[id] then n=n.." ("..rankByID[id]..")" end
        end
        r.lock:SetShown(v and v.fixed or false)
        r.icon:SetTexture(tex or (v and 134400))
        r.icon:SetShown(v~=nil);r.plus:SetShown(not v)
        r.nameText:SetText(v and (n or v.value or ("ID "..v.spellID)) or L("Zauber ablegen","Drop spell"))
        if r.nameText.IsTruncated then
            r.nameText:SetFontObject(GameFontHighlight)
            if r.nameText:IsTruncated() then r.nameText:SetFontObject(GameFontHighlightSmall) end
        end
        r.nameText:SetTextColor(unpack(v and U.ivory or U.quiet))
        r.entry=v and {type="spell",id=id} or nil
        U.color(r.inside,v and (r.group=="friendly" and {.094,.157,.117} or {.183,.111,.094}) or {.111,.111,.098})
        U.color(r.edge,v and (r.group=="friendly" and {.29,.49,.32} or {.55,.30,.23}) or {.265,.24,.18})
    end
    counter:SetText(count..L(" / 10 belegt"," / 10 bound"))
    for _,b in ipairs(keys) do
        U.active(b,(b.mod=="" and mi==1) or (b.mod~="" and mods[mi]:find(b.mod,1,true)~=nil))
    end
    U.active(mode,db.world);U.active(togglePortraits,not db.portraitsOff);U.active(toggleTips,not db.hideTips)
    for i,k in ipairs(selfKeys) do
        if k==db.selfModifier then selfMenu.text:SetText(L("Selbstzauber: ","Self-cast: ")..selfLabels[i]) end
    end
    U.active(selfMenu,db.world and db.selfModifier~="none")
    mode.text:SetText(not db.world and L("Welt 3–5: Aus","World 3–5: Off")
        or db.middle and L("Welt 3–5: An","World 3–5: On") or L("Welt 4/5: An","World 4/5: On"))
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
    if i>=3 then syncWorld() end
    notice:SetText((restore and L("Wiederhergestellt","Restored") or (v and L("Gespeichert","Saved") or L("Entfernt","Removed"))).."  ·  "..(group=="friendly" and L("Freundlich","Friendly") or L("Feindlich","Hostile")).."  ·  "..labels[i].."  ·  "..pretty(p))
    paint()
end
local function edit(r,clear)
    if U.lock() then return end
    local v
    if not clear then
        local _,id=U.cursor(false)
        if not id then return end
        v={type="spell",spellID=id,value=U.spell(id),fixed=IsShiftKeyDown() or nil}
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
    r.lock=U.icon(r,"Interface\\Buttons\\LockButton-Locked-Up",24,22,13)
    r.lock:SetDrawLayer("OVERLAY")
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
    menu=U.window(db,"config","EasyCast",562,460,-281,216,icon)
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
    U.small(menu,L("Zauber ablegen: höchster Rang · Shift beim Ablegen: Rang fixieren · Rechtsklick: löschen","Drop: highest rank · Shift-drop: lock rank · Right-click: clear"),16,338,532)
    U.line(menu,15,360,532,1,U.brass)
    togglePortraits=U.button(menu,"",15,371,172,26,function()
        if U.lock() then return end
        db.portraitsOff=not db.portraitsOff;syncPortraits();paint()
    end)
    toggleTips=U.button(menu,"",195,371,172,26,function() db.hideTips=not db.hideTips;paint() end)
    mode=U.button(menu,"",375,371,172,26,function()
        if U.lock() then return end
        if not worldOK then return U.say(L("Weltklicks sind hier nicht verfügbar.","World bindings are unavailable.")) end
        db.world=not db.world;db.middle=db.world;syncWorld();paint()
        notice:SetText(db.world and L("Belegte Tasten 3–5 global reserviert.","Bound buttons 3–5 reserved globally.") or L("Tasten 3–5 wieder frei.","Buttons 3–5 released."))
    end)
    U.tip(mode,L("Weltklicks","World clicks"),L("Reserviert belegte Tasten 3–5 global. Freundlich: nur Gruppe und Schlachtzug samt Begleitern. Links und rechts nur auf Porträts.","Reserves bound buttons 3–5 globally. Friendly: party and raid members and pets only. Left and right on portraits only."))
    U.tip(togglePortraits,L("Porträts","Portraits"),L("Zaubern auf den WoW-Porträts von Spieler, Ziel, Gruppe und Begleitern.","Cast on WoW's player, target, party and pet frames."))
    U.tip(toggleTips,L("Zauberhinweise","Spell hints"),L("Zeigt beim Überfahren nur die passenden Belegungen für deine aktuell gedrückten Zusatztasten.","Show matching bindings for the modifiers you are holding."))
    selfMenu=U.dropdown(menu,15,403,172,selfLabels,function(index)
        if U.lock() then return end
        db.selfModifier=selfKeys[index]
        if index~=1 then mi=index end
        syncWorld();paint()
        notice:SetText(index==1 and L("Selbstzauber aus.","Self-cast off.") or
            L("Unter Freundlich belegen: ","Set a Friendly binding for ")..pretty(mods[mi]))
    end)
    U.tip(selfMenu,L("Selbstzauber","Self-cast"),L("Nur in der Welt: Halte genau diese Taste und klicke mit Mitte, 4 oder 5. Die passende freundliche Belegung wirkt auf dich, auch über Gegnern.","World only: hold just this modifier and click middle, 4 or 5. Its Friendly binding targets you, even over enemies."))
    U.small(menu,L("Welt: Selbstzauber nutzt nur die freundliche Belegung.","World: self-cast uses only the Friendly binding."),195,411,352)
    notice=U.small(menu,L("Links/Rechts nur auf Porträts · Welt: Mitte, 4 und 5","Left/right on portraits only · World: middle, 4 and 5"),16,438,395)
    revert=U.button(menu,L("Rückgängig","Undo"),428,434,119,21,function()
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
    local p=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown())
    local group,kind=disposition(u,not hover,p)
    if not group then hint:Hide();return end
    local n=0
    for i=hover and 1 or (db.middle and 3 or 4),5 do
        local v=db.bindings[group][p..buttons[i]]
        local route=hover and portraits[b][p:lower()..(group=="friendly" and "help" or "harm").."button"..i]
        if v and (not hover or (route and not nativeAction(buttons[i]))) then
            n=n+1
            local c=hints[n];local _,tex=U.spell(resolved(v))
            c.mouse:SetTexture(glyph(i));c.spell:SetTexture(tex or 134400);c:Show()
        end
    end
    if n==0 then hint:Hide();return end
    for i=n+1,5 do hints[i]:Hide() end
    local w=math.max(p~="" and 156 or 0,n*54+10)
    hint:SetSize(w,p=="" and 38 or 55)
    hint.mod:SetWidth(w);hint.mod:SetText(kind=="self" and selfMenu.text:GetText() or (p~="" and pretty(p) or ""))
    local x,y=GetCursorPosition();local scale=UIParent:GetEffectiveScale()
    hint:ClearAllPoints();hint:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",x/scale+16,y/scale+22)
    hint:Show()
end
local function open()
    if menu:IsShown() then menu:Hide() else menu:Show();paint() end
end
U.login(function()
    db=U.profile()
    if db.selfModifier~="SHIFT-" and db.selfModifier~="CTRL-" and db.selfModifier~="ALT-" then db.selfModifier="none" end
    db.bindings=db.bindings or {}
    db.bindings.friendly=db.bindings.friendly or {}
    db.bindings.hostile=db.bindings.hostile or {}
    world=CreateFrame("Button","EasyCastForeverMouseover",UIParent,"SecureActionButtonTemplate")
    world:SetPoint("TOPLEFT");world:SetSize(1,1);world:EnableMouse(false)
    world:SetAttribute("unit","mouseover")
    world:SetAttribute("useOnKeyDown",false)
    world:RegisterForClicks("AnyDown","AnyUp")
    function world:ReportRelease(button,side)
        if observing then U.say("EC · "..button.." · "..side) end
    end
    if SetOverrideBindingClick and ClearOverrideBindings and SecureHandlerWrapScript
        and UnitPlayerOrPetInParty and UnitPlayerOrPetInRaid then
        worldOK=pcall(SecureHandlerWrapScript,world,"OnClick",world,worldGuard)
    end
    if not worldOK then db.world=false end
    local function refreshSpells()
        pcall(readBook)
        for _,p in ipairs(mods) do
            for i=1,5 do assign(world,p,i) end
        end
        if menu then paint() end
    end
    refreshSpells()
    syncWorld()
    makeMenu();makeHints()
    local tick=CreateFrame("Frame")
    syncPortraits()
    local ht,bookDirty=0,false
    for _,event in ipairs({"SPELLS_CHANGED","SPELL_TEXT_UPDATE","PLAYER_ENTERING_WORLD","GROUP_ROSTER_UPDATE","UNIT_PET","PLAYER_REGEN_ENABLED","EDIT_MODE_LAYOUTS_UPDATED"}) do
        pcall(tick.RegisterEvent,tick,event)
    end
    tick:SetScript("OnEvent",function(_,event)
        if event=="SPELLS_CHANGED" or event=="SPELL_TEXT_UPDATE" or event=="PLAYER_ENTERING_WORLD" then bookDirty=true end
        pending=true
    end)
    if hooksecurefunc and CompactPartyFrame_Generate then
        hooksecurefunc("CompactPartyFrame_Generate",function() pending=true end)
    end
    tick:SetScript("OnUpdate",function(_,dt)
        if pending and not InCombatLockdown() then
            if bookDirty then bookDirty=false;refreshSpells() end
            syncPortraits()
        end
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
    U.say("0.2.5 · "..L("/ec · Belegung    /ec debug · Diagnose","/ec · Bindings    /ec debug · Diagnostics"))
end)
