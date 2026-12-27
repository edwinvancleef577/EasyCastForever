local _,U=...
local L=U.L
local mods={"","SHIFT-","CTRL-","ALT-","CTRL-SHIFT-","ALT-SHIFT-","ALT-CTRL-","ALT-CTRL-SHIFT-"}
local buttons={"LeftButton","RightButton","MiddleButton","Button4","Button5","WheelUp","WheelDown"}
local input={"BUTTON1","BUTTON2","BUTTON3","BUTTON4","BUTTON5","MOUSEWHEELUP","MOUSEWHEELDOWN"}
local labels={L("Links","Left"),L("Rechts","Right"),L("Mitte","Middle"),L("Maus 4","Mouse 4"),L("Maus 5","Mouse 5"),L("Rad hoch","Wheel up"),L("Rad runter","Wheel down")}
local primaryMode,wheelMode,enemyMode,friendlyMode,tipMode
local bindingsPage,optionsPage,showTab,foreverStatus
local db,menu,world,hint,grid,counter,mode,togglePortraits,toggleTips
local rows,keys,hints={},{},{}
local icon=U.media.."Icon"
local mi=1
local selfMenu,overrideMenu
local selfKeys={"none","SHIFT-","CTRL-","ALT-"}
local selfLabels={L("Aus","Off"),"Shift",L("Strg","Ctrl"),"Alt"}
-- Reserve only primary clicks. Keyboard rows, side buttons and the wheel
-- keep their assignments, including combinations with the override key.
local function overrideClick(p,i)
    return i<=2 and db.overrideModifier~="none" and p:find(db.overrideModifier,1,true)~=nil
end
local function overrideHeld()
    local k=db.overrideModifier
    return (k=="CTRL-" and IsControlKeyDown()) or (k=="SHIFT-" and IsShiftKeyDown())
        or (k=="ALT-" and IsAltKeyDown()) or false
end
local function selfMode(p)
    return p~="" and p==db.selfModifier
end
local function usesSelection(kind)
    return (kind=="harm" and db.selectedEnemy and UnitExists("target")) or (kind=="help" and db.selectedFriendly)
end
local function key(i) return mods[mi]..buttons[i] end
local resolved=U.book.resolve
local function actionFor(v)
    if v then return U.extraAction(v) or resolved(v) end
end

-- WoW can consume a modifier while resolving a CLICK binding. Give each
-- combination its own destination; the secure action must not read the
-- modifier again to choose a spell. Portraits use the native modifier path.
local selfButton
local worldButtons={}
-- Track releases independently of the CLICK callback. State drivers run
-- on a frame update: never use a stale state to select a different spell.
local heldDriver="[mod:alt,mod:ctrl,mod:shift] alt-ctrl-shift-; [mod:alt,mod:ctrl] alt-ctrl-; [mod:alt,mod:shift] alt-shift-; [mod:ctrl,mod:shift] ctrl-shift-; [mod:alt] alt-; [mod:ctrl] ctrl-; [mod:shift] shift-; none"
local worldGuard=[[
    local index=button=="LeftButton" and "1" or button=="RightButton" and "2"
        or button=="MiddleButton" and "3" or button=="Button4" and "4"
        or button=="Button5" and "5" or button=="WheelUp" and "6" or button=="WheelDown" and "7" or self:GetAttribute("ecidx-"..button)
    if not index then return false end
    local wheel=index=="6" or index=="7"
    local key="ecpress-"..button
    local mod=self:GetAttribute("ecmod")
    local held=self:GetAttribute("ec-held")
    local side,why
    if not mod or (mod=="none" and (index=="1" or index=="2")) then return false end
    -- The client can fall back to an unmodified wheel binding when
    -- an unassigned modifier is held. Do not send a different spell.
    if (wheel or self:GetAttribute("ecidx-"..button)) and mod=="none" and held and held~="none" then why="modifier-unbound"
    elseif self:GetAttribute("unit")=="player" then
        if UnitIsDead("player") or UnitIsGhost("player") then why="dead"
        else side="self" end
    elseif not UnitExists("mouseover") then why="no-unit"
    elseif PlayerCanAttack("mouseover") then
        if UnitIsDead("mouseover") then why="dead"
        elseif self:GetAttribute("ec-selected") and not UnitExists("target") then side="hoverharm"
        elseif self:GetAttribute("ec-selected") and not (PlayerCanAttack("target")
            and not UnitIsDead("target")) then why="select-enemy"
        else side="harm" end
    elseif PlayerCanAssist("mouseover") and
        (UnitPlayerOrPetInParty("mouseover") or UnitPlayerOrPetInRaid("mouseover")) then
        if self:GetAttribute("ec-selected-help") and not (UnitExists("target") and PlayerCanAssist("target")
            and (UnitPlayerOrPetInParty("target") or UnitPlayerOrPetInRaid("target"))) then why="select-friendly"
        else side="help" end
    else why="not-group" end
    local action=side and mod..side
    local route=side and side..index
    local kind=route and self:GetAttribute("*type-"..route)
    local spell=kind and (self:GetAttribute("*spell-"..route) or kind)
    if down then
        if not wheel then
            self:SetAttribute(key,action)
            self:SetAttribute(key.."-held",held==mod)
        end
        self:CallMethod("ReportInput","DOWN",button,mod,side or why,spell)
        return false
    end
    local start=wheel and action or self:GetAttribute(key)
    local tracked=not wheel and self:GetAttribute(key.."-held")
    self:SetAttribute(key,nil)
    self:SetAttribute(key.."-held",nil)
    if tracked and held and held~=mod then why="modifier-changed" end
    if why or not start or action~=start or not spell then
        self:CallMethod("ReportInput","CANCEL",button,mod,why or (not start and "no-start") or (action~=start and "changed") or "unbound",spell)
        return false
    end
    self:CallMethod("ReportInput","UP",button,mod,side,spell)
    return route
]]
local worldOK=false
-- Transient only. A combat transition may defer restoring secure attributes.
local primaryPaused,restorePending=false,false
local function worldKey(i,p)
    if i<=2 then return db.modifiedClicks and p and p~="" and not overrideClick(p,i) end
    if i>7 then return true end
    if i>=6 then return db.wheel end
    return i>=4 or db.middle
end
local occupied={}
local setAction=U.setAction
local function assign(p,i)
    local k=p..buttons[i]
    local reserved=overrideClick(p,i)
    local friendly=not reserved and actionFor(db.bindings.friendly[k]) or nil
    setAction(worldButtons[p],"help"..i,friendly)
    local hostile=not reserved and actionFor(db.bindings.hostile[k]) or nil
    setAction(worldButtons[p],"harm"..i,hostile)
    setAction(worldButtons[p],"hoverharm"..i,hostile)
    worldButtons[p]:SetAttribute("*unit-hoverharm"..i,"mouseover")
end
local function assignAll()
    for _,p in ipairs(mods) do
        for i=1,#buttons do assign(p,i) end
    end
end
local function worldBinding(p,i)
    if primaryPaused or not (worldOK and db.world and worldKey(i,p)) then return end
    local k=p..buttons[i]
    if occupied[k] then return end
    if selfMode(p) then
        if actionFor(db.bindings.friendly[k]) then return selfButton end
    elseif actionFor(db.bindings.friendly[k]) or actionFor(db.bindings.hostile[k]) then
        return worldButtons[p]
    end
end
local function syncWorld()
    if not worldOK then return end
    ClearOverrideBindings(world)
    occupied={}
    grid.occupied=occupied
    grid.base={}
    U.syncCombat(db,actionFor,primaryPaused,grid.base)
    local own=db.selfModifier
    selfButton:SetAttribute("ecmod",own~="none" and own:lower() or nil)
    for i=1,#buttons do
        if i>7 then selfButton:SetAttribute("ecidx-"..buttons[i],tostring(i)) end
        selfButton:SetAttribute("ecpress-"..buttons[i],nil)
        local id=own~="none" and not overrideClick(own,i) and actionFor(db.bindings.friendly[own..buttons[i]]) or nil
        setAction(selfButton,"self"..i,id)
    end
    for _,p in ipairs(mods) do
        local wb=worldButtons[p]
        wb:SetAttribute("ec-selected",db.selectedEnemy or nil)
        wb:SetAttribute("ec-selected-help",db.selectedFriendly or nil)
        for i=1,#buttons do
            wb:SetAttribute("*unit-harm"..i,db.selectedEnemy and "target" or "mouseover")
            wb:SetAttribute("*unit-help"..i,db.selectedFriendly and "target" or "mouseover")
            worldButtons[p]:SetAttribute("ecpress-"..buttons[i],nil)
            if i>7 then
                wb:SetAttribute("ecidx-"..buttons[i],tostring(i))
                local existing=GetBindingAction and GetBindingAction(p..input[i],true)
                local base=GetBindingAction and GetBindingAction(p..input[i],false)
                if not U.private(base) then grid.base[p..input[i]]=base end
                if U.private(existing) or (existing and existing~="") then occupied[p..buttons[i]]=true end
            end
            local dest=worldBinding(p,i)
            if dest then SetOverrideBindingClick(world,false,p..input[i],dest:GetName(),buttons[i]) end
        end
    end
end
local function glyph(i)
    if i>7 then return U.media.."Key" end
    if i>5 then return U.media..input[i] end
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
local targetPending=false
-- SecureUnitButton checks type1/type2 BEFORE resolving helpbutton and
-- harmbutton. When the client reports None, its default target/menu type
-- causes an early return. Mask only standard interactions for an EC route.
-- The empty attribute is Blizzard's ATTRIBUTE_NOOP. Never replace a
-- custom type, edit the global click profile, or change frames in combat.
local nativeModes={}
local function samplePrimary()
    local api=C_ClickBindings
    if not (api and api.GetBindingType and MakeModifiers and Enum and Enum.ClickBindingType) then return end
    local mod=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown()):lower()
    local bits=MakeModifiers()
    for i=1,2 do
        local key=mod.."type"..i
        local typ=api.GetBindingType(buttons[i],bits)
        if not U.private(typ) and nativeModes[key]~=typ then nativeModes[key]=typ;pending=true end
    end
end
local function syncPrimary(b,owned,p,i,needsMask)
    local key=p.."type"..i
    local current=b:GetAttribute(key)
    if owned[key] and current~="" then owned[key]=nil end
    local active=owned[p.."helpbutton"..i] or owned[p.."harmbutton"..i]
    local mask=active and needsMask
    if mask and not owned[key] then
        local interaction=b:GetAttribute(p,"type",tostring(i))
        if interaction=="target" or interaction=="menu" or interaction=="togglemenu" then
            -- Some unit buttons set the exact key rather than *type1/2.
            -- Save that value so disabling EC restores the original action.
            owned[key]={previous=current,native=interaction}
            b:SetAttribute(key,"")
        end
    elseif not mask and owned[key] then
        b:SetAttribute(key,owned[key].previous);owned[key]=nil
    end
end
local function syncPortrait(b)
    if not b or not b.GetAttribute or not b.SetAttribute or (b.IsForbidden and b:IsForbidden()) then return end
    local owned=portraits[b] or {}
    portraits[b]=owned
    local enabled=not primaryPaused and not db.portraitsOff
    local clickTypes=C_ClickBindings and C_ClickBindings.GetBindingType and MakeModifiers and Enum and Enum.ClickBindingType
    for _,mod in ipairs(mods) do
        local p=mod:lower()
        for i=1,5 do
            local button=buttons[i]
            local reserved=overrideClick(mod,i)
            local primary=p.."type"..i
            local mode=nativeModes[primary]
            -- The first press may happen in combat. Until the client has
            -- reported a mode for this modifier, prepare the stock action
            -- just as for None. An explicit WoW binding still runs first.
            local needsMask=i<=2 and clickTypes and clickTypes.None~=nil and (mode==clickTypes.None or (reserved and mode==nil))
            local fallback
            if enabled and reserved and needsMask then
                local native=b:GetAttribute(p,"type",tostring(i))
                if owned[primary] and b:GetAttribute(primary)=="" then native=owned[primary].native end
                if native=="target" or native=="menu" or native=="togglemenu" then fallback={type=native} end
            end
            for _,kind in ipairs({"help","harm"}) do
                local group=kind=="help" and "friendly" or "hostile"
                local id=fallback or (enabled and not reserved and actionFor(db.bindings[group][mod..button]))
                local key=p..kind.."button"..i
                local route="ecf"..kind..i
                local current=b:GetAttribute(key)
                if owned[key] and current~=route then owned[key]=nil end
                if id then
                    if owned[key] or (current==nil and b:GetAttribute(p,kind.."button",tostring(i))==nil) then
                        setAction(b,route,id,p)
                        if not owned[key] then
                            b:SetAttribute(key,route)
                            owned[key]=true
                        end
                    end
                elseif owned[key] then
                    b:SetAttribute(key,nil)
                    setAction(b,route,nil,p)
                    owned[key]=nil
                end
            end
            if i<=2 then syncPrimary(b,owned,p,i,needsMask) end
        end
    end
end
local function syncPortraits(includeRecycled)
    pending=true
    if InCombatLockdown() then return end
    pcall(samplePrimary)
    pending=false;targetPending=false
    syncPortrait(PlayerFrame);syncPortrait(TargetFrame);syncPortrait(PetFrame)
    if includeRecycled or primaryPaused or db.portraitsOff then
        -- Include recycled party frames that previously received EC routes.
        for b in pairs(portraits) do syncPortrait(b) end
    end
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
    -- Health and power bars take mouse motion, but their unit button
    -- receives clicks. Follow the top focus only, never a covered frame.
    local list=GetMouseFoci and GetMouseFoci()
    local f=list and list[1] or (not GetMouseFoci and GetMouseFocus and GetMouseFocus())
    for depth=1,10 do
        if not f or U.private(f) or f==UIParent or f==WorldFrame or (f.IsForbidden and f:IsForbidden()) then return end
        if portraits[f] then return f,depth end
        if f.IsMouseClickEnabled and f:IsMouseClickEnabled() and not (f.IsObjectType and f:IsObjectType("StatusBar")) then return end
        f=f.GetParent and f:GetParent()
    end
end
local function nativeAction(button,b)
    if not (C_ClickBindings and C_ClickBindings.GetBindingType and MakeModifiers and Enum and Enum.ClickBindingType) then return end
    local typ=C_ClickBindings.GetBindingType(button,MakeModifiers())
    local t=Enum.ClickBindingType
    if typ==t.Spell or typ==t.Macro or typ==t.PetAction then return "WoW" end
    if typ==t.None and (button=="LeftButton" or button=="RightButton") and b then
        local key=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown()):lower()
        local action=b:GetAttribute(key,"type",button=="LeftButton" and "1" or "2")
        if action=="target" or action=="menu" or action=="togglemenu" then return "WoW: None" end
    end
    if typ==t.Interaction and C_ClickBindings.GetEffectiveInteractionButton(button,MakeModifiers())~=button then return "WoW: remap" end
end
local function disposition(u,isWorld,p)
    if isWorld and selfMode(p) then
        if UnitIsDeadOrGhost("player") then return end
        return "friendly","self"
    end
    if not UnitExists(u) then return end
    if UnitCanAttack("player",u) then
        if isWorld and UnitIsDeadOrGhost(u) then return end
        if isWorld and db.selectedEnemy and UnitExists("target") and (not UnitCanAttack("player","target")
            or UnitIsDeadOrGhost("target")) then return nil,"select" end
        return "hostile","harm"
    end
    if UnitCanAssist("player",u) then
        if isWorld and not (UnitPlayerOrPetInParty(u) or UnitPlayerOrPetInRaid(u)) then return nil,"group" end
        if isWorld and db.selectedFriendly and not (UnitExists("target") and UnitCanAssist("player","target")
            and (UnitPlayerOrPetInParty("target") or UnitPlayerOrPetInRaid("target"))) then return nil,"select-friendly" end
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
local version="1.8"
local observer=CreateFrame("Frame")
local observing,quiet=false,false
local capture,reportFrame
local function clock()
    return GetTime and GetTime() or 0
end
local function record(line,chat)
    if not observing then return end
    local lines=capture.lines
    if #lines>=300 then table.remove(lines,1);capture.dropped=capture.dropped+1 end
    lines[#lines+1]=string.format("%7.3f  %s",math.max(0,clock()-capture.start),line)
    if chat and not quiet then U.say(line) end
end
local function safeRead(fn,...)
    if not fn then return nil end
    local ok,v=pcall(fn,...)
    if ok and not U.private(v) then return v end
end
local function flag(v)
    if v==nil then return "?" end
    return v and "1" or "0"
end
local function num(v)
    return not U.private(v) and type(v)=="number" and tostring(v) or "-"
end
local function bindingState(p,i)
    local key=p..input[i]
    local action=safeRead(GetBindingAction,key,true)
    if not action then action=safeRead(C_KeyBindings and C_KeyBindings.GetBindingByKey,key) end
    if action==nil then return "?" end
    if action=="" then return "free" end
    if i<=2 and p=="" and action=="CLICK EasyCastForeverFight"..i..":"..buttons[i] then return "EC-combat" end
    if action=="CLICK EasyCastForeverLeftTap:LeftButton" then return "EC-left" end
    if action=="CLICK EasyCastForeverRightTap:RightButton" then return "EC-tap" end
    if action=="CLICK EasyCastForeverProbeRight:RightButton" then return "EC-probe" end
    if action=="CLICK "..worldButtons[p]:GetName()..":"..buttons[i] then return "EC-world" end
    if action=="CLICK "..selfButton:GetName()..":"..buttons[i] then return "EC-self" end
    return "other"
end
local function bindingLine(p,i)
    local k=p..buttons[i]
    local friendly=U.actionLabel(worldButtons[p],"help"..i)
    local hostile=U.actionLabel(worldButtons[p],"harm"..i)
    local own=U.actionLabel(selfButton,"self"..i)
    local want=worldBinding(p,i)
    return k.."  help="..friendly.." harm="..hostile
        .." self="..(selfMode(p) and own or "off")
        .." want="..(i<=2 and p=="" and U.combatActive(i) and "EC-combat" or i==1 and p=="" and U.leftActive and "EC-left" or i==2 and p=="" and U.tapActive and "EC-tap" or want==worldButtons[p] and "EC-world" or want==selfButton and "EC-self" or "-").." active="..bindingState(p,i)
end
local function setupLog()
    local meta=C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local toc=safeRead(meta,"EasyCastForever","Version")
    if type(toc)~="string" or not toc:match("^%d+%.%d+[%w%.%-]*$") then toc="?" end
    local header={"EasyCast Forever  Lua="..version.."  TOC="..toc,
        mode.text:GetText().."  "..selfMenu.text:GetText().."  "..togglePortraits.text:GetText().."  secure="..flag(worldOK).."  override="..db.overrideModifier,
        "Modified L/R="..flag(not not db.modifiedClicks).." Wheel="..flag(not not db.wheel).." Selected enemy="..flag(not not db.selectedEnemy).." Selected friendly="..flag(not not db.selectedFriendly),
        "FRAME: native 0=none 1=spell 2=macro 3=interaction 4=pet. mask=1: EC handles unbound primary.",
        "Bindings: spell ID, macro, pet or '-' for none. Active = current WoW binding",
        "Mouse = observed input; EC = secure button; SENT/START/SUCCEEDED = client events"}
    for _,p in ipairs(mods) do
        for i=1,#buttons do
            local k=p..buttons[i]
            if p=="" or selfMode(p) or db.bindings.friendly[k] or db.bindings.hostile[k] then
                header[#header+1]=bindingLine(p,i)
            end
        end
    end
    return table.concat(header,"\n")
end
local function showReport()
    local saved=EasyCastForeverProfiles.report
    if not saved then return U.say(L("Zuerst /ec debug starten.","Start /ec debug first.")) end
    if not reportFrame then
        local w=math.min(780,UIParent:GetWidth()-30)
        local h=math.min(500,UIParent:GetHeight()-30)
        local f=U.window({},"report",L("EasyCast · Diagnosebericht","EasyCast · Diagnostic report"),w,h,-w/2,h/2,icon,1)
        f:EnableMouse(true)
        U.button(f.bar,"X",w-33,3,24,24,function() f:Hide() end)
        U.small(f,L("Mausrad zum Scrollen · Strg+A, Strg+C zum Kopieren","Mouse wheel to scroll · Ctrl+A, Ctrl+C to copy"),62,43,w-81,U.gold)
        local scroll=CreateFrame("ScrollFrame",nil,f)
        scroll:SetPoint("TOPLEFT",16,-66);scroll:SetSize(w-32,h-114)
        local edit=CreateFrame("EditBox",nil,scroll)
        edit:SetMultiLine(true);edit:SetAutoFocus(false);edit:SetMaxLetters(0)
        edit:SetFontObject(ChatFontNormal or GameFontHighlight)
        edit:SetWidth(w-42);edit:SetHeight(h-114)
        edit:SetJustifyH("LEFT")
        scroll:SetScrollChild(edit)
        local function wheel(_,d)
            scroll:SetVerticalScroll(math.max(0,math.min(scroll:GetVerticalScrollRange(),scroll:GetVerticalScroll()-d*54)))
        end
        for _,b in ipairs({scroll,edit}) do b:EnableMouseWheel(true);b:SetScript("OnMouseWheel",wheel) end
        edit:SetScript("OnEscapePressed",function() f:Hide() end)
        f:HookScript("OnHide",function() edit:ClearFocus() end)
        local function selectAll()
            edit:SetFocus();edit:SetCursorPosition(0);edit:HighlightText()
            scroll:SetVerticalScroll(0)
        end
        U.button(f,L("Alles markieren","Select all"),16,h-37,158,25,selectAll)
        U.button(f,L("Schließen","Close"),w-134,h-37,118,25,function() f:Hide() end)
        f.load=function(text)
            f:Show()
            edit:SetText(text)
            if edit.GetNumLines then
                local _,size=edit:GetFont()
                edit:SetHeight(math.max(h-114,(edit:GetNumLines()+1)*((size or 14)+3)))
            end
            selectAll()
        end
        reportFrame=f
    end
    reportFrame.load(saved)
end
local function unitTag(u)
    if not u or not UnitExists(u) then return "none" end
    if safeRead(UnitIsUnit,u,"player") then return "self" end
    if UnitCanAttack("player",u) then return "enemy" end
    if UnitPlayerOrPetInParty(u) or UnitPlayerOrPetInRaid(u) then return "group" end
    if UnitCanAssist("player",u) then return "friendly" end
    return "other"
end
-- The visible GameTooltip can lag behind the world cursor. Keep both
-- apart from mouseover and never pass observations into secure actions.
local probe,practice
local function tag(u) return safeRead(unitTag,u) or "?" end
local function field(t,k)
    if U.private(t) or type(t)~="table" then return end
    local v=t[k]
    if not U.private(v) then return v end
end
local function worldReading(own,hover)
    if not (C_TooltipInfo and C_TooltipInfo.GetWorldCursor) then return "unavailable" end
    local data=C_TooltipInfo.GetWorldCursor()
    if U.private(data) then return "?" end
    if not data then return "none" end
    local kind=field(data,"type")
    local types=Enum and Enum.TooltipDataType or {}
    local label="other"
    if kind==nil then label="?"
    elseif kind==(types.Unit or 2) then label="unit"
    elseif kind==(types.Object or 4) then label="object"
    elseif kind==(types.Corpse or 3) then label="corpse" end
    local guid=field(data,"guid") or field(data,"healthGUID")
    if guid and guid~="" then
        if own and guid==own then label=label..":self"
        elseif hover and guid==hover then label=label..":mouseover"
        elseif own then label=label..":other" end
    end
    local first=field(field(data,"lines"),1)
    return label,field(first,"leftText")
end
local function visibleTip()
    if not GameTooltip or not GameTooltip:IsShown() then return "none" end
    if not GameTooltip.GetUnit then return "unavailable" end
    local _,u=GameTooltip:GetUnit()
    if U.private(u) then return "?" end
    return type(u)=="string" and tag(u) or "other"
end
local pad
local function focusReading()
    local frames=GetMouseFoci and GetMouseFoci() or {safeRead(GetMouseFocus)}
    if not frames or #frames==0 then return "none" end
    local playerPlate=safeRead(C_NamePlate and C_NamePlate.GetNamePlateForUnit,"player")
    local mousePlate=safeRead(C_NamePlate and C_NamePlate.GetNamePlateForUnit,"mouseover")
    local hits={}
    for i=1,math.min(4,#frames) do
        local f=frames[i]
        local label="UI"
        for depth=1,5 do
            if not f or U.private(f) or (f.IsForbidden and f:IsForbidden()) then break end
            if f==pad then label="pad";break
            elseif f==WorldFrame then
                if depth==1 then label="world" end
                break
            elseif portraits[f] then
                label="portrait:"..tag(safeRead(f.GetAttribute,f,"unit"));break
            elseif f==playerPlate then label="own-plate";break
            elseif f==mousePlate then label="mouse-plate";break end
            f=safeRead(f.GetParent,f)
        end
        hits[i]=label
    end
    return table.concat(hits,",")
end
-- Read-only comparison: the cursor payload is a UI type, not a unit or
-- the artwork's Cast/CastError mode. Only a live unit can prove identity.
local cursorPanel
local cursorTasks={
    L("Ohne Zauber auf freien Boden zeigen.","Point at empty ground without a spell."),
    L("Auf die eigene Figur in der Welt zeigen.","Point at your own character in the world."),
    L("Zurück auf freien Boden.","Return to empty ground."),
    L("Jetzt Heilzauber per Taste wählen.","Press the heal hotkey on your WoW bar."),
    L("Mit Heilcursor auf freien Boden zeigen.","Keep the cast cursor on empty ground."),
    L("Mit Heilcursor auf die eigene Figur zeigen.","Move the cast cursor onto your character."),
    L("Wieder auf freien Boden zeigen.","Return to empty ground with the cast cursor."),
    L("Heilcursor mit Esc beenden. Dann /ec report.","Cancel the cursor with Esc, then /ec report."),
}
local function cursorSettings()
    local enabled=safeRead(GetCVarBool,"enableMouseoverCast")
    if enabled==nil and C_CVar then enabled=safeRead(C_CVar.GetCVarBool,"enableMouseoverCast") end
    local modifier=safeRead(GetModifiedClick,"MOUSEOVERCAST")
    if modifier~="NONE" and modifier~="ALT" and modifier~="SHIFT" and modifier~="CTRL" then modifier="?" end
    return "enableMouseoverCast="..flag(enabled).." MOUSEOVERCAST="..modifier
end
local function spellCursor()
    local targeting=safeRead(SpellIsTargeting)
    local id=safeRead(C_Spell and C_Spell.GetTargetSpellID)
    return targeting,id
end
local function makeCursorPanel()
    local f=CreateFrame("Frame",nil,UIParent)
    f:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",-32,-96)
    f:SetSize(404,174);f:SetFrameStrata("TOOLTIP");f:EnableMouse(false);U.skin(f)
    U.label(f,L("EasyCast   ·   Eigene Figur","EasyCast   ·   Own character"),14,12,258,U.gold)
    f.time=U.small(f,"",270,14,119,U.gold,"RIGHT")
    U.line(f,14,34,376,1,U.brass)
    f.task=U.label(f,"",14,47,376,U.ivory)
    f.note=U.small(f,"",14,72,376,U.quiet)
    f.live=U.small(f,"",14,100,376,U.gold)
    f.signal=U.small(f,"",14,119,376,U.ivory)
    U.small(f,L("Keine Mausklicks nötig.   /ec report  ·  Beenden","No mouse clicks needed.   /ec report  ·  Finish"),14,148,376,U.quiet)
    f:Hide()
    return f
end
local function cursorStep(t,step)
    t.step=step;t.since=clock();t.sampled=false
    cursorPanel.task:SetText(cursorTasks[step])
    cursorPanel.note:SetText(step==4 and L("Wirkt der Zauber sofort, öffne /ec report.","If the heal casts immediately, use /ec report.")
        or step==8 and L("Der Test ist fertig.","Test complete.")
        or L("Maus dort ruhig halten, bis der nächste Schritt erscheint.","Hold the cursor still there until the next step."))
    record("CURSOR STEP "..step.." "..({"plain-ground","plain-model","plain-ground","arm-heal",
        "aim-ground","aim-model","aim-ground","finish"})[step])
end
local function snapshot()
    local own,hover=safeRead(UnitGUID,"player"),safeRead(UnitGUID,"mouseover")
    local same=own and hover and flag(own==hover) or "?"
    local ok,worldHit,localText=pcall(worldReading,own,hover)
    if not ok then worldHit="?";localText=nil end
    local s={place=safeRead(focusReading) or "?",mouse=tag("mouseover"),
        same=same,highlight=flag(safeRead(UnitHasMouseoverHighlight,"player")),
        tip=safeRead(visibleTip) or "?",world=worldHit}
    local line="focus="..s.place.." mouse="..s.mouse.." sameGUID="..same
        .." playerHighlight="..s.highlight.." tip="..s.tip.." worldCursor="..s.world
        .." target="..tag("target").." camera="..flag(safeRead(IsMouselooking))
    if capture.cursor then
        local aim,id=spellCursor()
        line=line.." targeting="..flag(aim).." aimSpell="..num(id)
            .." exists="..flag(safeRead(UnitExists,"mouseover"))
            .." sameUnit="..flag(safeRead(UnitIsUnit,"mouseover","player"))
            .." assist="..flag(safeRead(UnitCanAssist,"player","mouseover"))
    end
    -- Names are shown on the local panel only, never on the recorded line.
    if capture.mouseView then
        s.name=safeRead(UnitName,"mouseover")
        s.title=localText
    end
    return line,s
end
local words={
    none=L("Keine","None"),self=L("Du","You"),enemy=L("Feind","Enemy"),
    friendly=L("Freundlich","Friendly"),group=L("Gruppe","Group"),other=L("Sonstiges","Other"),
    unavailable=L("Nicht verfügbar","Unavailable"),unit=L("Einheit","Unit"),
    corpse=L("Leichnam","Corpse"),object=L("Objekt","Object"),world=L("Welt","World"),
    portrait=L("Porträt","Portrait"),["own-plate"]=L("Eigene Namensplakette","Your nameplate"),
    ["mouse-plate"]=L("Namensplakette","Nameplate"),mouseover="Mouseover",
    ["0"]=L("Nein","No"),["1"]=L("Ja","Yes")
}
local function describe(v)
    return (v:gsub("[%w%-]+",words):gsub(":"," · "):gsub(",",", "))
end
local function named(v,name)
    local text=describe(v)
    if type(name)=="string" and name~="" and not name:find("[|%c]") then text=text.." · "..name end
    return text
end
local function makeProbe()
    local f=CreateFrame("Frame",nil,UIParent)
    f:SetPoint("TOP",UIParent,"TOP",0,-36);f:SetSize(428,180)
    f:SetFrameStrata("TOOLTIP");f:EnableMouse(false);U.skin(f)
    U.label(f,L("EasyCast   ·   Mausdiagnose","EasyCast   ·   Cursor inspector"),15,12,315,U.gold)
    f.timer=U.small(f,"",333,13,80,U.gold,"RIGHT")
    U.line(f,14,33,400,1,U.brass)
    f.values={}
    for i,k in ipairs({"Mouseover",L("Weltcursor","World cursor"),"Tooltip",L("UI-Fokus","UI focus"),
        L("Eigene Figur?","Own character?"),L("Eigene Kontur","Self highlight")}) do
        local y=42+(i-1)*18
        U.small(f,k,15,y,108,U.quiet)
        f.values[i]=U.label(f,"",126,y-1,286)
    end
    U.line(f,14,151,400,1,U.brass)
    U.small(f,L("/ec mark  ·  Markierung         /ec report  ·  Beenden","/ec mark  ·  Add marker         /ec report  ·  Finish"),15,160,397,U.gold)
    f:Hide()
    return f
end
local function drawProbe(s)
    if not probe or not capture.mouseView then return end
    local texts=s and {named(s.mouse,s.name),named(s.world,s.title),describe(s.tip),describe(s.place),
        describe(s.same),describe(s.highlight)} or {}
    for i,v in ipairs(probe.values) do
        v:SetText(texts[i] or "?")
        local color=U.ivory
        if s and i==1 then
            if s.mouse=="enemy" then color=U.red
            elseif s.mouse=="none" then color=U.quiet
            elseif s.mouse=="friendly" or s.mouse=="self" or s.mouse=="group" then color=U.green end
        end
        v:SetTextColor(unpack(color))
    end
    probe.timer:SetText(math.max(0,math.ceil(60-(clock()-capture.start))).." s")
end
local function reportState(force)
    if capture.reading then return end
    capture.reading=true
    local ok,state,reading=pcall(snapshot)
    capture.reading=nil
    if not ok then state="state unavailable";reading=nil end
    if force or capture.state~=state then
        capture.state=state
        record(state)
    end
    if capture.mouseView then drawProbe(reading) end
end
local function cursorTick(t)
    local step=t.step
    local now=clock()
    local aim,id=spellCursor()
    local active=aim==true or (aim==nil and type(id)=="number" and id>0)
    local elapsed=now-t.since
    local left=math.max(0,math.ceil(60-(now-capture.start)))
    local waiting=step==4 or step==8
    cursorPanel.time:SetText(step.."/8  ·  "..(waiting and left or math.max(0,math.ceil(4-elapsed))).." s")
    cursorPanel.live:SetText("SpellIsTargeting: "..flag(aim).."   ·   Spell ID: "..num(id).."   ·   UI: "..(t.ui or "?"))
    cursorPanel.signal:SetText("Mouseover: "..tag("mouseover").."   ·   Highlight: "..flag(safeRead(UnitHasMouseoverHighlight,"player")))
    if step==8 then return end
    if step<4 and active then
        if not t.early then
            record("CURSOR early targeting; pause until cancelled, then restart baseline")
            t.early=true
            cursorPanel.task:SetText(L("Bitte zuerst den Heilcursor mit Esc beenden.","Cancel the spell cursor with Esc first."))
            cursorPanel.note:SetText(L("Zauber erst in Schritt 4 per Taste wählen.","Wait until step 4 to press the heal key."))
        end
        cursorPanel.time:SetText(left.." s")
        return
    elseif t.early then
        t.early=nil;cursorStep(t,1);return
    end
    if step==4 then
        if active then cursorStep(t,5) end
        return
    end
    if step>=5 and not active then
        record("CURSOR targeting ended early; repeat from ground")
        cursorStep(t,4)
        return
    end
    -- Log a midpoint even if every visible signal remains unchanged.
    if elapsed>=2 and not t.sampled then
        t.sampled=true;record("SAMPLE step="..step);reportState(true)
    end
    if elapsed>=4 then cursorStep(t,step+1) end
end
-- Observe the hostile route without changing a binding or trying a cast.
local enemyPanel
local function enemyRead(i,p,u)
    local api=C_Spell or {}
    local id=resolved(db.bindings.hostile[p..buttons[i]])
    local base=p:lower()
    local route="ecfharm"..i
    local f=TargetFrame
    local actual,action,bound
    if f and not (f.IsForbidden and f:IsForbidden()) then
        actual=safeRead(f.GetAttribute,f,base,"harmbutton",tostring(i))
        action=safeRead(f.GetAttribute,f,base,"type","-"..route)
        bound=safeRead(f.GetAttribute,f,base,"spell","-"..route)
    end
    local ok,reason=pcall(nativeAction,buttons[i],f)
    if not ok then reason="?" end
    local path=not id and "empty" or db.portraitsOff and "off" or reason or
        actual~=route and (actual and "other" or "missing") or action~="spell" and "no-action" or
        bound~=id and "wrong-id" or "EC"
    local line="ENEMY "..p..buttons[i].." targetFrame="..path.." bound="..num(bound).." resolved="..num(id)
        .." native="..num(nativeModes[base.."type"..i]).." world="..bindingState(p,i)
        .." mask="..flag(not not (f and portraits[f] and portraits[f][base.."type"..i]))
        .." owned="..flag(not not (f and portraits[f] and portraits[f][base.."harmbutton"..i]))
    if not id then return line,L("Unbelegt","Unbound") end
    local inRange=safeRead(api.IsSpellInRange,id,u)
    local usable=safeRead(api.IsSpellUsable,id)
    local auto=safeRead(api.IsAutoAttackSpell,id)
    local cd=safeRead(api.GetSpellCooldown,id)
    local start,duration=field(cd,"startTime"),field(cd,"duration")
    local left
    if type(start)=="number" and type(duration)=="number" then left=math.max(0,math.ceil(start+duration-clock())) end
    line=line.." unit="..u.." range="..flag(inRange).." usable="..flag(usable)
        .." cd="..num(left).." auto="..flag(auto).." current="..flag(safeRead(api.IsCurrentSpell,id))
        .." known="..flag(safeRead(C_SpellBook and C_SpellBook.IsSpellKnown,id))
    local state=path~="EC" and path or inRange==false and L("Distanz","Range")
        or left and left>0 and left.." s" or usable==false and L("Nicht nutzbar","Unusable")
        or auto and L("Autoangriff","Auto attack") or "EC"
    return line,(safeRead(U.spell,id) or ("ID "..id)).." · "..state
end
local function enemyTick()
    local t=capture.enemy
    local p=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown())
    local f=mousePortrait()
    local unit=tag("target")
    local where=f and f==TargetFrame and "target-frame" or f and "other-frame" or "world/UI"
    local aimed=unit=="enemy" and not safeRead(UnitIsDeadOrGhost,"target")
    local line="FOCUS "..where.." scan="..(safeRead(focusReading) or "?").." target="..unit.." mouse="..tag("mouseover").." mod="..p
    local changed=line~=t.last
    if changed then t.last=line;record(line) end
    enemyPanel.focus:SetText(not aimed and L("Gegner wählen","Select an enemy") or f and f==TargetFrame and L("Zielporträt","Target portrait") or
        f and L("Anderes Porträt","Other portrait") or L("Welt / UI","World / UI"))
    enemyPanel.time:SetText(math.max(0,math.ceil(60-(clock()-capture.start))).." s")
    for i=1,2 do
        local ok,info,label=pcall(enemyRead,i,p,"target")
        if not ok then info="ENEMY "..buttons[i].." unavailable";label="?" end
        if changed or info~=t[i] then t[i]=info;record(info) end
        enemyPanel.rows[i]:SetText(labels[i].."   "..label)
    end
    enemyPanel.world:SetText(not db.world and L("Welt aus","World off")
        or InCombatLockdown() and ("Combat   L: "..bindingState("",1).."   R: "..bindingState("",2))
        or U.leftActive and L("Welt · Links-Tipp aktiv","World · Left tap armed")
        or U.tapActive and L("Welt · Rechts-Tipp aktiv","World · Right tap armed")
        or not db.modifiedClicks and L("Welt: L/R mit Zusatz aus.","World: modified L/R off.")
        or p=="" and L("Welt: L/R ohne Zusatz = WoW.","World: plain L/R = WoW.")
        or selfMode(p) and L("Welt: Selbstzauber aktiv.","World: self-cast active.")
        or ("World "..pretty(p).."   L: "..bindingState(p,1).."   R: "..bindingState(p,2)))
end
local function makeEnemyPanel()
    local f=CreateFrame("Frame",nil,UIParent)
    f:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",-32,-96);f:SetSize(394,230)
    f:SetFrameStrata("TOOLTIP");f:EnableMouse(false);U.skin(f)
    U.label(f,L("EasyCast   ·   Gegner","EasyCast   ·   Enemy"),14,12,170,U.gold)
    f.focus=U.small(f,"",182,14,146,U.gold,"RIGHT")
    f.time=U.small(f,"",332,14,46,U.gold,"RIGHT")
    U.line(f,14,34,366,1,U.brass)
    f.rows={U.label(f,"",14,44,366),U.label(f,"",14,66,366)}
    f.world=U.small(f,"",14,91,366,U.gold)
    U.line(f,14,112,366,1,U.brass)
    local tasks={
        L("1  Gegner wählen. Auf sein Porträt oben zeigen.","1  Target an enemy. Hover its target portrait."),
        L("2  Auf den Lebensbalken daneben zeigen.","2  Hover the health bar beside the portrait."),
        L("3  Auf die Gegnerfigur in der Welt zeigen.","3  Hover the enemy in the world."),
        L("Keine Klicks nötig. Zauber bleiben aktiv!","No clicks needed. Spells remain live!"),
        L("/ec report  ·  Beenden und Bericht öffnen","/ec report  ·  Finish and open report")}
    for i,v in ipairs(tasks) do U.small(f,v,14,122+20*(i-1),366,i>=4 and U.gold or U.ivory) end
    f:Hide()
    return f
end
local function sampleButtons()
    for i=3,5 do
        local held=safeRead(IsMouseButtonDown,buttons[i])
        if held~=nil and held~=(capture.held[i] or false) then
            capture.held[i]=held
            record("POLL "..buttons[i].." "..(held and "down" or "up"))
        end
    end
end
local function debugClick(event,button)
    if U.private(button) then return end
    local i
    for index,name in ipairs(buttons) do if name==button then i=index end end
    if not i then return end
    local totals=event=="GLOBAL_MOUSE_DOWN" and capture.down or capture.up
    totals[i]=(totals[i] or 0)+1
    local b,depth=mousePortrait()
    local u=b and b:GetAttribute("unit") or "mouseover"
    if U.private(u) or type(u)~="string" then return end
    local p=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown())
    record(bindingLine(p,i))
    local group,kind=disposition(u,not b,p)
    if kind=="self" then u="player" elseif not b and usesSelection(kind) then u="target" end
    local status
    if b then
        if i<=2 then
            local k=p:lower()
            local mode=nativeModes[k.."type"..i]
            local route=kind and b:GetAttribute(k..kind.."button"..i)
            record("FRAME "..button.." depth="..depth.." native="..num(mode)
                .." mask="..flag(not not portraits[b][k.."type"..i])
                .." route="..(route=="ecf"..(kind or "")..i and "EC" or "-"))
        end
        status=db.portraitsOff and L("Porträts aus","Portraits off") or nativeAction(button,b)
    elseif capture.trial and capture.trial.armed and not capture.trial.tail and i==2 and p=="" then status=capture.trial.id and ("PROBE · target "..capture.trial.id) or "PROBE · no spell"
    elseif i<=2 and p=="" and U.combatActive(i) then u="mouseover";status="EC-combat · mouseover"
    elseif i==1 and p=="" and (U.leftActive or (event=="GLOBAL_MOUSE_UP" and U.leftAt and GetTime()-U.leftAt<.05)) then u=U.leftActiveUnit or u;status="EC-left · "..(U.leftActive and "armed" or U.leftResult)
    elseif i==2 and p=="" and (U.tapActive or (event=="GLOBAL_MOUSE_UP" and U.tapAt and GetTime()-U.tapAt<.05)) then u=U.tapActiveUnit or u;status="EC-tap · "..(U.tapActive and (U.tapActiveSelect and "select" or "armed") or U.tapResult)
    elseif i<3 and p=="" then status=L("Welt: WoW ohne Zusatz","World: native without modifier")
    elseif i<3 and not worldKey(i,p) then status=L("Welt L/R + Taste aus","World L/R + key off")
    elseif not db.world or not worldKey(i,p) then status=L("Welt aus","World off")
    elseif selfMode(p) and not db.bindings.friendly[p..button] then
        status=L("Selbstzauber unbelegt","No self-cast binding")
    end
    if overrideClick(p,i) then status=L("WoW · Durchreichen","WoW · Override") end
    if not status and not group then
        status=kind=="select-friendly" and L("Gruppenziel wählen","Select a group member") or kind=="select" and L("Gegner wählen","Select enemy") or kind=="group" and L("Nicht in Gruppe","Outside group") or L("Kein Ziel","No unit")
    end
    if not status then
        local route=b and b:GetAttribute(p:lower()..kind.."button"..i) or (not b and kind..i)
        local source=b or (kind=="self" and selfButton or worldButtons[p])
        local id=route and source:GetAttribute((b and p:lower() or "*").."spell-"..route)
        status=not U.private(id) and type(id)=="number" and kind.." "..id or L("Unbelegt","Unbound")
    end
    local trace=""
    if not b and UnitIsUnit then
        local ok,value=pcall(selfTrace)
        if ok then trace=value end
    end
    record((event=="GLOBAL_MOUSE_DOWN" and "DOWN" or "UP").." · "..u.." · "..p..button.." · "..status..trace..(b and " [portrait]" or " [input]"),true)
end
-- Read-only observation of the client's native gestures. Never replay a
-- click, dispatch a spell, or use these samples as secure action inputs.
local function primarySample()
    local x,y=GetCursorPosition()
    if U.private(x) or U.private(y) or type(x)~="number" or type(y)~="number" then x,y=nil,nil end
    local guid=safeRead(UnitGUID,"mouseover")
    local target=safeRead(UnitGUID,"target")
    local mouse=tag("mouseover")
    local npc=false
    if mouse=="friendly" or mouse=="other" then
        npc=safeRead(UnitIsPlayer,"mouseover")==false and not safeRead(UnitPlayerControlled,"mouseover")
            and not safeRead(UnitIsUnit,"mouseover","pet")
    end
    return {t=clock(),x=x,y=y,guid=guid,target=target,mouse=mouse,npc=npc,
        focus=safeRead(focusReading) or "?",selection=tag("target"),
        mod=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown()),
        cam=safeRead(IsMouselooking),speed=safeRead(GetUnitSpeed,"player"),
        visible=safeRead(IsCursorVisible),facing=safeRead(GetPlayerFacing)}
end
local function primaryWhere(s)
    if not s then return "?" end
    return s.mouse..(s.npc and ":npc?" or "").."@"..s.focus
end
local function distance(a,b)
    if a and a.x and b.x then return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2) end
end
local function compareID(a,b)
    if not a or not b then return "?" end
    return a==b and "same" or "different"
end
-- Facing is the character's heading, not the free camera. Compare angles
-- across north without recording either absolute heading.
local function turnDegrees(a,b)
    if type(a)=="number" and type(b)=="number" then
        return math.abs((b-a+math.pi)%(2*math.pi)-math.pi)*180/math.pi
    end
end
local function measure(g,s,delta)
    local d=distance(g.start,s)
    if d then g.max=math.max(g.max or 0,d) else g.unknown=true end
    if delta then
        g.delta=math.max(g.delta or 0,delta)
        g.total=(g.total or 0)+delta
    end
    local turn=turnDegrees(g.start.facing,s.facing)
    if turn and s~=g.start then g.turn=math.max(g.turn or 0,turn) end
    if s.visible~=nil then g.hidden=g.hidden or not s.visible end
    if g.start.guid and s.mouse=="none" and not g.lost then g.lost=1000*(s.t-g.start.t) end
    if s.cam then g.camera=true end
    if type(s.speed)=="number" then g.moving=g.moving or s.speed>0 end
    if s.mod~=g.start.mod then g.modified=true end
    if s.focus~="none" and s.focus~="world" and s.focus~="mouse-plate" and s.focus~="own-plate"
        and s.focus~="pad" and s.focus~="pad,world" then g.ui=true end
    if g.start.target~=s.target or g.start.selection~=s.selection then g.swap=true end
    if g.start.guid and s.guid and g.start.guid~=s.guid then g.changed=true end
end
local function rounded(v)
    return v and string.format("%.1f",v) or "?"
end
-- This guide labels intended gestures. Never infer intent from a camera
-- event or pixel distance: those are exactly what the experiment measures.
local guide
local guideSeconds=90
local steps={
    {code="CLICK",text=L("Kurz klicken, Maus still","Click briefly, keep still")},
    {code="HOLD",text=L("1 s halten, Maus still","Hold still for 1 second")},
    {code="TURN",text=L("1 s seitlich drehen","Turn sideways for 1 second")},
    {code="FLICK",text=L("Ganz kurz seitlich drehen","Quick sideways flick")},
}
-- Bounded, opt-in routing test. Never bind BUTTON1/2 or attach a spell.
-- Request propagation first; don't show a pad if the client refuses it.
local function preparePad()
    if not (RegisterStateDriver and UnregisterStateDriver and SecureHandlerWrapScript) then return "API" end
    if not pad then
        local b=CreateFrame("Button",nil,UIParent,"SecureActionButtonTemplate")
        b:Hide()
        if not (b.SetPropagateMouseClicks and b.CanPropagateMouseClicks and b.SetMouseMotionEnabled) then return "API" end
        b:SetSize(250,110)
        b:SetPoint("CENTER",UIParent,"CENTER",0,108)
        b:SetFrameStrata("BACKGROUND")
        b:EnableMouse(true)
        b:SetMouseMotionEnabled(false)
        b:SetPropagateMouseClicks(true)
        if not b:CanPropagateMouseClicks() then return "propagation" end
        b:RegisterForClicks("LeftButtonDown","LeftButtonUp","RightButtonDown","RightButtonUp")
        U.skin(b,U.gold,{.10,.075,.04,.16})
        U.small(b,L("TESTFELD   ·   Hier beginnen","TEST AREA   ·   Start here"),4,8,242,U.gold,"CENTER")
        U.line(b,117,55,16,1,U.gold)
        U.line(b,125,47,1,16,U.gold)
        function b:PadInput(button,phase)
            if not (observing and capture.primary and capture.primary.pad) then return end
            if button~="LeftButton" and button~="RightButton" then return end
            record("PAD "..button.." "..phase)
        end
        SecureHandlerWrapScript(b,"OnClick",b,[[
            self:CallMethod("PadInput",button,down and "DOWN" or "UP")
            return false
        ]])
        pad=b
    end
    if not pad:CanPropagateMouseClicks() then return "propagation" end
    -- Hide on combat start. Do not automatically re-open after combat.
    RegisterStateDriver(pad,"visibility","[combat] hide; nil")
    pad:Show()
    if not pad:IsShown() then return "visibility" end
end
local function closePad()
    if pad and not InCombatLockdown() then
        pad:Hide()
        pcall(UnregisterStateDriver,pad,"visibility")
    end
end
local function makeGuide()
    local f=CreateFrame("Frame",nil,UIParent)
    f:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",-32,-116)
    f:SetSize(356,318);f:SetFrameStrata("TOOLTIP");f:EnableMouse(false);U.skin(f)
    U.label(f,L("EasyCast   ·   Maustest","EasyCast   ·   Mouse test"),14,12,227,U.gold)
    f.timer=U.small(f,"",244,14,97,U.gold,"RIGHT")
    U.line(f,14,34,328,1,U.brass)
    f.note=U.small(f,"",14,44,330,U.ivory)
    f.rows={}
    for i=1,8 do
        local y=68+(i-1)*23
        local side=(i-1)%2+1
        local task=steps[math.ceil(i/2)]
        f.rows[i]={bg=U.line(f,9,y-5,338,22,{.23,.18,.09},"BORDER"),
            number=U.small(f,"",14,y+1,23,U.gold,"CENTER"),
            side=U.label(f,labels[side],44,y,65),
            task=U.label(f,task.text,112,y,230)}
    end
    f.extra={}
    for i=1,3 do f.extra[i]=U.small(f,"",15,168+22*(i-1),326,U.ivory) end
    U.line(f,14,255,328,1,U.brass)
    f.status=U.label(f,"",14,266,328,U.gold)
    U.small(f,L("/ec back  ·  zurück       /ec report  ·  beenden","/ec back  ·  previous       /ec report  ·  finish"),14,293,330,U.quiet)
    f:Hide()
    return f
end
local function guideTask(t,step)
    if t.pad and step>2 then return steps[4] end
    return steps[math.ceil(step/2)]
end
local function drawGuide(t,msg)
    if not guide then return end
    local sec=math.max(0,math.ceil(guideSeconds-(clock()-capture.start)))
    if sec~=t.lastSec or t.lastStep~=t.step then
        guide.timer:SetText((t.step-1).."/"..t.count.."   ·   "..sec.." s")
        t.lastSec=sec
    end
    if t.lastStep~=t.step then
        guide.note:SetText(t.pad and L("Im goldenen Testfeld  ·  EC pausiert","Inside the gold test area  ·  EC paused")
            or L("Freier Boden  ·  Keine Zusatztaste  ·  EC pausiert","Empty ground  ·  No modifiers  ·  EC paused"))
        guide.extra[1]:SetText(t.pad and L("Nur auf freiem Boden, ohne Zusatztaste.","Empty ground only, no modifiers.") or "")
        guide.extra[2]:SetText(t.pad and L("Jedes Mal am Kreuz beginnen.","Start at the cross every time.") or "")
        guide.extra[3]:SetText(t.pad and L("Auch wenn die Kamera still bleibt: weiter.","Continue even if the camera stays still.") or "")
        for i,row in ipairs(guide.rows) do
            row.side:SetShown(i<=t.count)
            row.task:SetShown(i<=t.count)
            row.number:SetShown(i<=t.count)
            row.task:SetText(guideTask(t,i).text)
            local color=i<t.step and U.green or i==t.step and U.gold or U.quiet
            row.bg:SetShown(i<=t.count and i==t.step)
            row.number:SetText(i<t.step and "OK" or tostring(i))
            row.number:SetTextColor(unpack(color))
            row.side:SetTextColor(unpack(color))
            row.task:SetTextColor(unpack(color))
        end
        t.lastStep=t.step
        msg=t.step>t.count and L("Fertig!  /ec report  öffnet den Bericht.","Done!  /ec report  opens the log.")
            or L("Goldene Zeile ausführen, dann loslassen.","Follow the gold row, then release.")
    end
    if msg then guide.status:SetText(msg) end
end
local function guideRelease(t,g,i,ms)
    if t.step>t.count then return end
    local step=t.step
    local task=guideTask(t,step)
    local side=(step-1)%2+1
    local why,msg
    if t.pad and g.inside==false then
        why="outside";msg=L("Am Kreuz im Testfeld beginnen.","Start at the cross inside the test area.")
    elseif g.chord or g.ui or g.modified or g.start.mod~="" then
        why="context";msg=L("Einzeln auf freiem Boden wiederholen.","Retry one button over empty ground.")
    elseif i~=side then
        why="side";msg=L("Bitte wiederholen: ","Please retry: ")..labels[side]
    elseif (task.code=="HOLD" or task.code=="TURN") and ms<500 then
        why="too-fast";msg=L("Noch mal: etwa 1 Sekunde halten.","Retry: hold for about 1 second.")
    elseif (task.code=="CLICK" or task.code=="FLICK") and ms>=350 then
        why="too-slow";msg=L("Noch mal: schneller loslassen.","Retry: release more quickly.")
    end
    record(g.key.." STEP "..step.."/"..t.count.." "..task.code..(why and " retry="..why or " recorded"))
    if not why then t.step=step+1 end
    drawGuide(t,msg)
end
local function primaryEdge(i,down,s,source)
    local t=capture.primary
    local other=t.held[3-i]
    local g=t.held[i]
    if down then
        if g and g.released then primaryEdge(i,false,g.released,"poll")
        elseif g then record(g.key.." missing UP") end
        t.serial=t.serial+1
        g={key="#"..t.serial.." "..buttons[i],start=s,pre=t.previous,camera=s.cam,frames=0}
        if t.pad then g.inside=safeRead(pad.IsMouseOver,pad) end
        g.view=t.view
        t.held[i]=g
        if other and not other.released then other.chord=true;g.chord=true end
        measure(g,s)
        local age=g.pre and rounded(1000*(s.t-g.pre.t)) or "?"
        record(g.key.." DOWN/"..source.." pre="..primaryWhere(g.pre).." ageMs="..age
            .." prePx="..rounded(distance(g.pre,s)).." down="..primaryWhere(s)
            .." preSelected="..compareID(g.pre and g.pre.guid,g.pre and g.pre.target)
            .." target="..s.selection.." selected="..compareID(s.guid,s.target)
            .." mod="..(s.mod=="" and "-" or s.mod).." camera="..flag(s.cam)
            .." visible="..flag(s.visible))
        return
    end
    if not g then record(buttons[i].." UP/"..source.." missing DOWN");return end
    t.held[i]=nil
    measure(g,s)
    local ms=math.floor((s.t-g.start.t)*1000000+0.5)/1000
    local kind=g.chord and "BOTH" or g.modified and "MOD-CHANGE" or g.start.mod~="" and "MOD"
        or g.ui and "UI" or g.view or g.hidden and "HIDDEN" or g.unknown and "UNKNOWN" or g.max>6 and "DRAG"
        or ms>=150 and "HOLD" or "SHORT"
    local before=g.pre
    t.post[#t.post+1]=g
    record(g.key.." UP/"..source.." "..kind.." ms="..rounded(ms).." maxPx="..rounded(g.max)
        ..(t.pad and " inside="..flag(g.inside) or "").." peakDelta="..rounded(g.delta).." up="..primaryWhere(s)
        .." down/up="..compareID(g.start.guid,s.guid).." pre/up="..compareID(before and before.guid,s.guid)
        .." target="..s.selection.." targetChanged="..flag(g.swap or false)
        .." hoverChanged="..flag(g.changed or false).." camera="..flag(g.camera)
        .." moving="..flag(g.moving))
    record(g.key.." MOTION frames="..g.frames.." sumDelta="..rounded(g.total)
        .." faceDeg="..rounded(g.turn).." hidden="..flag(g.hidden)
        .." lostMs="..(g.lost and rounded(g.lost) or g.start.guid and "-" or "?"))
    guideRelease(t,g,i,ms)
end
local function primaryFrame()
    local t=capture.primary
    drawGuide(t)
    local s=primarySample()
    local held={}
    for i=1,2 do
        held[i]=safeRead(IsMouseButtonDown,buttons[i])
    end
    -- Global events are authoritative. Poll as a fallback if a world
    -- binding suppresses them. Handle overlapping presses before releases.
    for i=1,2 do
        if held[i] and not t.held[i] then primaryEdge(i,true,s,"poll") end
    end
    local delta
    if next(t.held) and GetCursorDelta then
        local ok,x,y=pcall(GetCursorDelta)
        if ok and not U.private(x) and not U.private(y) and type(x)=="number" and type(y)=="number" then
            delta=math.sqrt(x*x+y*y)
        end
    end
    for i=1,2 do
        local g=t.held[i]
        if g then
            if not g.released then
                g.frames=g.frames+1
                measure(g,s,delta)
            end
            if held[i]==false then
                -- Allow a late GLOBAL_MOUSE_UP to arrive before inferring it.
                if g.released then primaryEdge(i,false,g.released,"poll") else g.released=s end
            else g.released=nil end
        end
    end
    for i,g in ipairs(t.post) do
        record(g.key.." AFTER hover="..primaryWhere(s).." target="..s.selection
            .." pre/target="..compareID(g.pre and g.pre.guid,s.target)
            .." down/target="..compareID(g.start.guid,s.target).." camera="..flag(s.cam)
            .." visible="..flag(s.visible).." faceDeg="..rounded(turnDegrees(g.start.facing,s.facing)))
        t.post[i]=nil
    end
    t.previous=s
end
local function primaryEvent(event,button)
    local t=capture.primary
    if event=="GLOBAL_MOUSE_DOWN" or event=="GLOBAL_MOUSE_UP" then
        if U.private(button) then return end
        local i=button=="LeftButton" and 1 or button=="RightButton" and 2
        if not i then return end
        local down=event=="GLOBAL_MOUSE_DOWN"
        local totals=down and capture.down or capture.up
        totals[i]=(totals[i] or 0)+1
        primaryEdge(i,down,primarySample(),"event")
    elseif event=="PLAYER_STARTED_LOOKING" or event=="PLAYER_STOPPED_LOOKING"
        or event=="PLAYER_STARTED_TURNING" or event=="PLAYER_STOPPED_TURNING" then
        -- STOP can precede UP: retain the start on each open gesture.
        if event=="PLAYER_STARTED_LOOKING" or event=="PLAYER_STARTED_TURNING" then
            t.view=event=="PLAYER_STARTED_LOOKING" and "LOOK" or "TURN"
            for _,g in pairs(t.held) do
                if not g.released then g.view=t.view end
            end
        elseif (event=="PLAYER_STOPPED_LOOKING" and t.view=="LOOK")
            or (event=="PLAYER_STOPPED_TURNING" and t.view=="TURN") then t.view=nil end
        record(event.." visible="..flag(safeRead(IsCursorVisible)).." mouse="..tag("mouseover"))
    elseif event=="UPDATE_MOUSEOVER_UNIT" and next(t.held) then
        local s=primarySample()
        for _,g in pairs(t.held) do
            if not g.released then measure(g,s) end
        end
    elseif event=="MODIFIER_STATE_CHANGED" or event=="PLAYER_TARGET_CHANGED" then
        for _,g in pairs(t.held) do
            if event=="MODIFIER_STATE_CHANGED" then g.modified=true else g.swap=true end
        end
        record(event.." target="..tag("target"))
    elseif event=="PLAYER_STARTED_MOVING" or event=="PLAYER_STOPPED_MOVING"
        or event=="GOSSIP_SHOW" or event=="MERCHANT_SHOW" or event=="QUEST_GREETING"
        or event=="QUEST_DETAIL" or event=="PLAYER_REGEN_DISABLED" or event=="PLAYER_REGEN_ENABLED" then
        record(event)
    end
end
local function primaryHeader(usePad)
    local lines={"EasyCast Forever "..version..(usePad and " · PAD · no action" or " · PRIMARY · passive").." · EC spells paused",
        "LOOK/TURN: client event during press. HIDDEN: cursor loss. SHORT: <150 ms and <=6 px without those signals.",
        "MOTION: frame deltas, character heading change, cursor hidden, first hover loss. No cast decision.",
        "STEP = requested gesture, not a classification. For repeats use the last recorded attempt.",
        "pre/down/up: hover@focus. same/different compare IDs locally; ? = unavailable. Counts: global events only."}
    for i=1,2 do
        local a=safeRead(GetBindingAction,"BUTTON"..i,true)
        local native=i==1 and "CAMERAORSELECTORMOVE" or "TURNORACTION"
        lines[#lines+1]=buttons[i].."="..(a==native and native or a=="" and "free" or a and "other" or "?")
    end
    return table.concat(lines,"\n")
end
-- Live commands use one temporary binding per gesture. /ec gate,
-- /ec gestures, /ec flick and the ground probes never arm a spell.
local trialButton,trialPanel,trialCleanup,trialArea
-- Right-look and gate tests can request mouselook. Cleanup can retry independently
-- of the recorder if a release is missed or the first stop fails.
local lookOwner,lookGuard
-- Prompts describe intent. Measurements and the marker at secure UP never
-- consult the requested gesture to decide whether movement was detected.
local gestures={
    {"tap",L("KURZ KLICKEN","TAP"),L("Einmal kurz rechts klicken. Maus still halten.","Tap right once without moving.")},
    {"hold",L("STILL HALTEN","HOLD STILL"),L("Rechts halten, bis LOSLASSEN erscheint.","Hold right still until RELEASE NOW.")},
    {"flick",L("KURZER SCHWUNG","QUICK FLICK"),L("Rechts kurz zur Seite ziehen, sofort loslassen.","Flick right sideways and release immediately.")},
    {"drag",L("LANGSAM ZIEHEN","SLOW DRAG"),L("Rechts seitlich ziehen bis LOSLASSEN.","Hold right and drag sideways until RELEASE NOW.")},
}
local flicks={
    gestures[1],
    {"sweep-right",L("NACH RECHTS + KLICK","MOVE RIGHT + TAP"),L("Maus nach rechts bewegen, dabei kurz rechts klicken.","Move right and tap right while moving.")},
    {"sweep-left",L("NACH LINKS + KLICK","MOVE LEFT + TAP"),L("Maus nach links bewegen, dabei kurz rechts klicken.","Move left and tap right while moving.")},
}
local gateSteps={gestures[1],gestures[2],gestures[4]}
local function beginGesture(step)
    local cancel=capture.cancel
    local plan=cancel and cancel.plan or capture.gate and gateSteps or capture.flick and flicks or gestures
    local prompt=plan[step]
    capture.trial={age=0,life=0,hover=0,drag=true,rightlook=true,step=step,plan=plan,flick=capture.flick,gate=capture.gate}
    if cancel then
        local t=capture.trial
        t.cancel=true;t.id=cancel.id;t.targetID=cancel.targetID;t.waitOff=step==2
        trialPanel.title:SetText(L("ECHTER ZAUBER ","LIVE SPELL ")..t.id.."   ·   "..step.."/"..#plan)
    else
        trialPanel.title:SetText(L("EasyCast   ·   Rechts ohne Zauber","EasyCast   ·   Right, no spell").."   "..step.."/"..#plan)
    end
    trialPanel.step:SetText(capture.gate and L("Auf gewählten Gegner zeigen. JETZT abwarten.","Hover the selected enemy. Wait for NOW.")
        or L("Leerer Boden. Auf JETZT warten.","Empty ground. Wait for NOW."))
    if cancel and step==2 then
        trialPanel.step:SetText(L("Auf leeren Boden und zurück zum Gegner zeigen.","Move to empty ground, then back to the enemy."))
        local cue=trialPanel.cue
        cue:ClearAllPoints();cue:SetPoint("CENTER",UIParent,"CENTER",0,95)
        cue.label:SetText(L("AUF BODEN ZEIGEN","HOVER EMPTY GROUND"))
        cue:Show()
    end
    trialPanel.note:SetText(cancel and L("Nicht tippen! Kurzer Klick kann Kampf starten.","Do not tap! A short click can start combat.") or prompt[3])
    trialPanel:Show()
    record("STEP "..step.."/"..#plan.." prompt="..prompt[1])
end
-- Polling is evidence of client state only. It never substitutes for secure UP.
local function sampleRelease(t)
    if not t.gesture or t.newPress then return end
    local held=safeRead(IsMouseButtonDown,"RightButton")
    if held==false and not t.pollUp then t.pollUp=clock() end
    return held
end
local function releaseReport(t)
    local g=t.gesture
    if not g then return end
    local held=sampleRelease(t)
    local function ms(at) return rounded(at and 1000*(at-g.start.t)) end
    record("RELEASE ms from DOWN: cue="..ms(t.cueAt).." secureUp="..ms(t.secureAt)
        .." globalUp="..ms(t.globalAt).." pollUp="..ms(t.pollUp).." stop="..ms(t.stopAt)
        .." heldAtStop="..flag(t.heldAtStop).." heldNow="..flag(held))
end
local function stopLook(t,reason)
    if lookOwner~=t or t.inStop then return end
    t.inStop=true
    if not t.stopAt then t.stopAt=clock();t.heldAtStop=sampleRelease(t) end
    t.stops=(t.stops or 0)+1
    local ok=pcall(MouselookStop)
    local active=safeRead(IsMouselooking)
    t.inStop=nil
    if active==false then
        lookOwner=nil
    else
        t.retry=clock()+.1
        if t.stops==3 then
            U.say(L("Kamerastopp unbestätigt. Tasten loslassen und /reload eingeben.",
                "Camera stop unconfirmed. Release the buttons and use /reload."))
        end
    end
    if observing and capture.trial==t then
        record("CAM stop="..reason.." ok="..flag(ok).." active="..flag(active))
    end
end
local function watchLook()
    local t=lookOwner
    if not t then return end
    if t.retry then
        if clock()>=t.retry then
            if safeRead(IsMouselooking)==false then lookOwner=nil
            elseif t.stops<3 then stopLook(t,"retry")
            else lookOwner=nil end
        end
    elseif not observing or capture.trial~=t or InCombatLockdown()
        or clock()-t.requested>=2 or safeRead(IsMouseButtonDown,"RightButton")~=true then
        stopLook(t,"watchdog")
    end
end
local function prepareLook()
    local start=type(MouselookStart)=="function"
    local stop=type(MouselookStop)=="function"
    local active=safeRead(IsMouselooking)
    local idle=safeRead(IsMouseButtonDown,"RightButton")==false
        and safeRead(IsMouseButtonDown,"LeftButton")==false
    local escape=type(UISpecialFrames)=="table"
    record("CAM available start="..flag(start).." stop="..flag(stop).." active="..flag(active)
        .." idle="..flag(idle).." escape="..flag(escape))
    if not start or not stop or active~=false or not idle or lookOwner or not escape then return false end
    if not lookGuard then
        lookGuard=CreateFrame("Frame","EasyCastForeverLookGuard",UIParent)
        lookGuard:SetSize(1,1);lookGuard:SetPoint("TOPLEFT");lookGuard:EnableMouse(false);lookGuard:Hide()
        table.insert(UISpecialFrames,lookGuard:GetName())
        lookGuard:SetScript("OnHide",function()
            local t=observing and capture.trial
            if t and t.rightlook and not t.closing then
                t.escaped=true
                stopLook(t,"escape")
            end
        end)
    end
    lookGuard:Show()
    return true
end
local function lookTick(t,ready,reason)
    if not t.down then return end
    if sampleRelease(t)~=true then return "button-lost" end
    -- Moving off the enemy vetoes a tap but must not interrupt a turn.
    local movedOff=t.gate and (reason=="hover-lost" or reason=="other-unit" or reason=="not-hostile")
    if not ready and reason~="camera" and not movedOff then return reason end
    local g=t.gesture
    if not g or (not t.requested and g.unknown) then return "position-unavailable" end
    if clock()-g.start.t>=2 then return "hold-limit" end
    local active=safeRead(IsMouselooking)
    if t.requested then
        if active then t.seen=true end
        if t.stops then return "camera-stopped" end
        if not active and (t.seen or clock()-t.requested>.15) then return "camera-inactive" end
        return
    end
    if active~=false or g.camera then return "camera-busy" end
    if t.flick or t.cueAt then return end
    if not g.max or g.max<=6 then return end
    if bindingState("",2)~="EC-probe" then return "binding-changed" end
    t.requested=clock()
    lookOwner=t
    local ok=pcall(MouselookStart)
    t.seen=safeRead(IsMouselooking)
    record("CAM start px="..rounded(g.max).." ms="..rounded(1000*(t.requested-g.start.t))
        .." ok="..flag(ok).." active="..flag(t.seen))
    if not ok then return "camera-start-error" end
end
-- Sample the gesture under the actual BUTTON2 override. Peak movement
-- can veto a tap even if the pointer returns to its starting position.
local function dragSample(t,phase)
    local s=primarySample()
    if not t.gesture and phase=="down" then
        t.gesture={start=s,frames=0}
    end
    local g=t.gesture
    if not g or g.finish then return end
    local delta
    if phase=="frame" then
        g.frames=g.frames+1
        if GetCursorDelta then
            local ok,x,y=pcall(GetCursorDelta)
            if ok and not U.private(x) and not U.private(y) and type(x)=="number" and type(y)=="number" then
                delta=math.sqrt(x*x+y*y)
            end
        end
    end
    measure(g,s,delta)
    if phase=="up" then g.finish=s end
end
local function dragReport(t)
    local g=t.gesture
    if not g then record("DRAG no press");return end
    local elapsed=g.finish and 1000*(g.finish.t-g.start.t)
    record("DRAG ms="..rounded(elapsed).." frames="..g.frames.." maxPx="..rounded(g.max)
        .." sumDelta="..rounded(g.total).." faceDeg="..rounded(g.turn)
        .." hidden="..flag(not not g.hidden).." look="..flag(not not t.look).." turn="..flag(not not t.turn)
        .." afterDeg="..rounded(t.afterDeg or turnDegrees(g.start.facing,safeRead(GetPlayerFacing))))
end
local function releaseTrial(waiting)
    if trialPanel then
        trialPanel.cue:Hide()
        if not waiting then trialPanel:Hide() end
    end
    if not trialButton or not trialCleanup then return end
    if InCombatLockdown() then return end
    ClearOverrideBindings(trialButton)
    trialButton:SetAttribute("ec-live",nil)
    trialButton:SetAttribute("ec-shot",nil)
    trialButton:SetAttribute("ec-down",nil)
    trialButton:SetAttribute("ec-sample",nil)
    trialButton:SetAttribute("ec-edges",nil)
    trialButton:SetAttribute("ec-gate",nil)
    trialButton:SetAttribute("ec-check",nil)
    trialButton:SetAttribute("ec-x",nil)
    trialButton:SetAttribute("ec-y",nil)
    setAction(trialButton,"ecprobe",nil)
    trialCleanup=false
end
local function trialReady(drag)
    local focus=focusReading()
    if focus~="none" and focus~="world" then return false,"ui-focus" end
    if IsAltKeyDown() or IsShiftKeyDown() or IsControlKeyDown() then return false,"modifier" end
    if safeRead(SpellIsTargeting) or GetCursorInfo() then return false,"cursor" end
    if safeRead(IsMouselooking) then return false,"camera" end
    if drag then return not UnitExists("mouseover"),"not-ground" end
    if not UnitExists("target") or UnitIsDeadOrGhost("target") then return false,"target" end
    if not UnitExists("mouseover") then return false,"hover-lost" end
    if not UnitCanAttack("player","mouseover") then return false,"not-hostile" end
    if not safeRead(UnitIsUnit,"mouseover","target") then return false,"other-unit" end
    return true
end
local function makeTrial()
    local b=CreateFrame("Button","EasyCastForeverProbeRight",UIParent,"SecureActionButtonTemplate,SecureHandlerStateTemplate")
    b:SetSize(1,1);b:SetPoint("TOPLEFT");b:EnableMouse(false)
    b:RegisterForClicks("AnyDown","AnyUp")
    b:SetAttribute("useOnKeyDown",false)
    b:SetAttribute("*unit-ecprobe","target")
    b:SetAttribute("_onstate-eccombat",[[
        if newstate=="yes" then
            self:SetAttribute("ec-live",nil)
            self:SetAttribute("ec-shot",nil)
            self:SetAttribute("ec-down",nil)
            self:ClearBindings()
        end
    ]])
    RegisterStateDriver(b,"eccombat","[combat] yes; no")
    if b:GetAttribute("state-eccombat")~="no" then return end
    -- Sample actual release time and unit identity in
    -- ordinary Lua outside combat. A missing reply never counts as a tap.
    function b:CheckTap()
        local t=observing and capture.trial
        if not (t and t.gate and t.armed and t.down and t.gesture) or t.up or InCombatLockdown() then return end
        local g=t.gesture
        local ms=1000*(clock()-g.start.t)
        local ready,reason=trialReady(false)
        local check="ok"
        if ms<0 or ms>=150 then check="hold"
        elseif g.frames==0 then check="no-frame"
        elseif g.unknown or not g.max or g.max>6 then check="motion"
        elseif t.requested or t.turn or t.look or g.hidden or g.camera then check="camera"
        elseif t.newPress or t.escaped or t.cutoff or t.tail or IsMouseButtonDown("LeftButton") then check="cancel"
        elseif not ready then check=reason
        elseif t.id then
            if not t.startOK or not t.pressed or t.interrupted or t.abort or t.spellEvent then check="input"
            elseif ms<=0 then check="timing"
            elseif not t.deadline or clock()>=t.deadline then check="expired"
            elseif bindingState("",2)~="EC-probe" or not db.world or resolved(db.bindings.hostile.RightButton)~=t.id then check="binding-changed"
            elseif t.targetID and safeRead(UnitGUID,"target")~=t.targetID then check="target-changed"
            elseif safeRead(C_Spell and C_Spell.IsSpellInRange,t.id,"target")==false then check="out-of-range" end
        end
        self:SetAttribute("ec-check",check)
    end
    function b:ReadTrial(down,hostile,dispatch,sample,edge,d2,decision,check)
        local t=observing and capture.trial
        if not t or t.up then return end
        if down and t.gate and t.id then
            t.startOK=not t.down and hostile and safeRead(trialReady,false)==true
        end
        record("PROBE secure "..(down and "DOWN" or "UP").." hostile="..flag(hostile))
        if t.drag then pcall(dragSample,t,down and "down" or "up") end
        if down then t.down=true else
            t.up=true
            if t.step then t.sample=sample end
            if t.gate then t.decision=decision;t.check=check;t.hostileUp=hostile end
            if t.flick or t.gate then
                t.edge=edge
                if not U.private(d2) and type(d2)=="number" then t.edgePx=math.sqrt(d2) end
            end
            if t.rightlook and not t.newPress then t.secureAt=t.secureAt or clock() end
            if t.rightlook and not t.stops then stopLook(t,"secure-up") end
            if t.id then
                t.dispatched=not not dispatch
                record("PROBE "..(dispatch and "dispatch" or "cancel").." unit=target spell="..t.id)
            end
        end
    end
    SecureHandlerWrapScript(b,"OnClick",b,[[
        if button~="RightButton" then return false end
        -- Measure both edges. Only an explicitly armed one-shot may
        -- dispatch on UP, after the complete gate has accepted it.
        if self:GetAttribute("ec-edges") then
            local gate=self:GetAttribute("ec-gate")
            local eligible=gate and not PlayerInCombat() and not IsModifierKeyDown()
                and UnitExists("mouseover") and PlayerCanAttack("mouseover") and not UnitIsDead("mouseover")
                and UnitExists("target") and PlayerCanAttack("target") and not UnitIsDead("target")
            local area=self:GetFrameRef("ec-area")
            local x,y
            if area and area.GetMousePosition and not PlayerInCombat() then
                local u,v=area:GetMousePosition()
                local w,h,k=area:GetWidth(),area:GetHeight(),area:GetEffectiveScale()
                if u and v and w and h and k and w>0 and h>0 and k>0 then
                    x,y=u*w*k,v*h*k
                end
            end
            if down then
                self:SetAttribute("ec-x",x)
                self:SetAttribute("ec-y",y)
                self:SetAttribute("ec-down",eligible or nil)
                self:SetAttribute("ec-check",nil)
                self:CallMethod("ReadTrial",true,eligible or false,false)
                return false
            end
            local sx,sy=self:GetAttribute("ec-x"),self:GetAttribute("ec-y")
            local edge,d2="unknown",false
            if sx and sy and x and y then
                local dx,dy=x-sx,y-sy
                d2=dx*dx+dy*dy
                edge=d2>36 and "move" or "still"
            end
            self:SetAttribute("ec-x",nil)
            self:SetAttribute("ec-y",nil)
            local sample=self:GetAttribute("ec-sample") or false
            local decision,check=false,false
            if gate then
                if not PlayerInCombat() then self:CallMethod("CheckTap") end
                check=self:GetAttribute("ec-check") or "unavailable"
                if not self:GetAttribute("ec-down") then decision="invalid-down"
                elseif edge~="still" then decision=edge
                elseif sample~="open" then decision=sample or "unavailable"
                elseif not eligible then decision="invalid-up"
                elseif check~="ok" then decision=check
                else decision="candidate" end
            end
            local shot=self:GetAttribute("ec-shot")
            local dispatch=shot and decision=="candidate" and not PlayerInCombat()
                and self:GetAttribute("state-eccombat")=="no"
                and self:GetAttribute("*spell-ecprobe")==shot and self:GetAttribute("*unit-ecprobe")=="target"
                and self:GetAttribute("*type-ecprobe")=="spell"
            self:SetAttribute("ec-shot",nil)
            self:SetAttribute("ec-down",nil)
            self:SetAttribute("ec-check",nil)
            self:ClearBindings()
            self:CallMethod("ReadTrial",false,eligible or false,dispatch or false,sample,edge,d2,decision,check)
            if dispatch then return "ecprobe" end
            return false
        end
        local hostile=UnitExists("mouseover") and PlayerCanAttack("mouseover")
        local valid=self:GetAttribute("ec-live") and hostile and not UnitIsDead("mouseover")
            and UnitExists("target") and PlayerCanAttack("target") and not UnitIsDead("target")
            and not IsModifierKeyDown() and not PlayerInCombat()
        if down then
            self:SetAttribute("ec-down",valid or nil)
            self:CallMethod("ReadTrial",true,hostile,false)
            return false
        end
        local dispatch=valid and self:GetAttribute("ec-down")
        self:SetAttribute("ec-live",nil)
        self:SetAttribute("ec-down",nil)
        self:ClearBindings()
        self:CallMethod("ReadTrial",false,hostile,dispatch or false,self:GetAttribute("ec-sample") or false)
        if dispatch then return "ecprobe" end
        return false
    ]])
    trialButton=b
    return true
end
-- GetMousePosition is relative to the frame and nil outside it. Use a
-- blank, mouse-disabled reference instead of resizing the 1 px button.
local function prepareEdges()
    if not trialArea then
        local area=CreateFrame("Frame",nil,UIParent,"SecureHandlerStateTemplate")
        area:EnableMouse(false)
        area:SetAllPoints(UIParent)
        SecureHandlerSetFrameRef(trialButton,"ec-area",area)
        trialArea=area
    end
end
local function cueTrial(t)
    local cue=trialPanel.cue
    if t.step and not t.gesture then
        if not t.prompted then
            t.prompted=true
            cue:ClearAllPoints()
            cue:SetPoint("CENTER",UIParent,"CENTER",0,95)
            cue.label:SetText(L("JETZT: ","NOW: ")..t.plan[t.step][2])
            trialPanel.step:SetText(t.plan[t.step][3])
            trialPanel.note:SetText(t.gate and L("Ohne Signal nicht drücken. Esc bricht ab.","Only press on cue. Esc cancels.")
                or L("Nur rechts. Esc bricht den Test ab.","Right only. Esc cancels the test."))
            cue:Show()
        end
        return
    end
    -- Keep the instruction stationary while mouselook hides the pointer.
    -- The cue asks for release. Only an observed release or a safety exit stops the camera.
    if t.rightlook and t.gesture then
        if not t.centered then
            t.centered=true
            cue:ClearAllPoints()
            cue:SetPoint("CENTER",UIParent,"CENTER",0,95)
            cue.label:SetText((t.flick or (t.id and not t.cancel)) and L("LOSLASSEN","RELEASE") or t.step and t.plan[t.step][2] or L("SEITLICH ZIEHEN","DRAG SIDEWAYS"))
        end
        local held=clock()-t.gesture.start.t
        local drag=not t.step or t.plan[t.step][1]=="drag"
        local ready=not drag or (t.seen and clock()-t.requested>=.25)
        if not t.cueAt and (not t.cancel or held>=.65)
            and ((ready and held>=.65) or held>=1.3 or t.life>=3.2 or t.age>=14.2) then
            t.cueAt=clock()
            cue.label:SetText(L("JETZT LOSLASSEN","RELEASE NOW"))
            trialPanel.step:SetText(L("Jetzt rechts loslassen.","Release the right button now."))
            record("CAM release cue")
        end
        cue:Show()
        return
    end
    local x,y=GetCursorPosition()
    local scale=UIParent:GetEffectiveScale()
    cue:ClearAllPoints()
    cue:SetPoint("CENTER",UIParent,"BOTTOMLEFT",x/scale,y/scale+(y/scale>80 and -52 or 52))
    local remaining=math.min(4-t.life,15-t.age)
    local seconds=math.max(1,math.ceil(remaining))
    if t.seconds~=seconds or t.down~=t.shownDown then
        t.seconds=seconds;t.shownDown=t.down
        local text=t.down and L("LOSLASSEN","RELEASE") or L("JETZT RECHTS","RIGHT-CLICK NOW")
        if t.drag then
            text=t.down and L("ZIEHEN & LOSLASSEN","DRAG & RELEASE") or L("JETZT RECHTS ZIEHEN","RIGHT-DRAG NOW")
        end
        cue.label:SetText(text.."   "..seconds.." s")
    end
    cue:Show()
end
-- Latch the first reason to reject the press. The UP handler also
-- checks the final cursor position and duration between frames.
local function markGesture(t,ready)
    if not t.down then return end
    local g=t.gesture
    if g and g.max and g.max>6 and not t.moveMs then t.moveMs=1000*(clock()-g.start.t) end
    if t.marked then return end
    local why
    if not g or g.unknown or not g.max then why="unknown"
    elseif g.max>6 then why="move"
    elseif g.camera or g.hidden or t.turn or t.look then why="camera"
    elseif t.gate and not ready then why="context"
    elseif clock()-g.start.t>=.15 then why="hold" end
    if why then
        trialButton:SetAttribute("ec-sample",why)
        t.marked=why
    end
end
-- Check the evidence after a live cancellation. The requested gesture never
-- changes the secure decision. Any ambiguity ends the series.
local function cancelProblem(t)
    if t.dispatched then return "dispatch" end
    if t.spellEvent then return "spell-event" end
    if t.abort then return t.abort end
    if not (t.startOK and t.up and t.pressed and t.released and t.cueAt and t.gesture and t.gesture.finish)
        or t.newPress or t.interrupted or t.cutoff then return "incomplete" end
    if t.step==1 then
        if not t.hostileUp or t.gesture.lost or t.gesture.changed
            or t.sample~="hold" or t.decision~="hold" or t.check~="hold" or t.edge~="still"
            or t.gesture.unknown or not t.gesture.max or t.gesture.max>6 or t.requested or t.turn or t.look
            or t.gesture.hidden or t.gesture.camera then return "hold-unconfirmed" end
    elseif not (t.gesture.max and t.gesture.max>6 and t.requested and t.seen and t.stops)
        or (t.decision~="move" and t.decision~="hold") or safeRead(IsMouselooking)~=false then
        return "drag-unconfirmed"
    end
end
local function gestureReport(t,restored)
    local g=t.gesture
    local ms=g and g.finish and 1000*(g.finish.t-g.start.t)
    local observed="incomplete"
    if ms and t.down and t.up and not g.unknown and g.max then
        if g.max>6 then observed=ms<150 and "flick" or "drag"
        elseif g.camera or g.hidden or t.look or t.turn or t.requested then observed="camera"
        elseif ms>=150 then observed="hold"
        else observed="tap" end
    end
    local tap=t.plan[t.step][1]=="tap"
    local risk=t.sample=="open" and (observed~="tap" or not tap)
    record("GESTURE "..t.step.." prompt="..t.plan[t.step][1].." measured="..observed
        .." atSecureUp="..(t.sample or "?").." review="..flag(risk).." restored="..flag(restored))
    if t.gate then
        local result=t.decision or "incomplete"
        local expected=tap and "candidate" or "cancel"
        local actual=result=="candidate" and "candidate" or "cancel"
        local review=expected~=actual or observed=="incomplete" or result=="incomplete" or not restored
            or result=="unknown" or t.check=="unavailable" or (actual=="candidate" and observed~="tap")
            or (t.id~=nil and actual=="candidate" and not t.dispatched)
            or (t.cancel and cancelProblem(t)~=nil) or (not t.dispatched and t.spellEvent==true)
        record("GATE "..t.step.." expected="..expected.." result="..result.." check="..(t.check or "?")
            .." review="..flag(review).." noSpell="..flag(not t.id))
        if t.id then
            record("LIVE spell="..t.id.." dispatch="..flag(t.dispatched).." sent="..(t.sent or 0)
                .." succeeded="..(t.succeeded or 0).." failed="..(t.failed or 0).." started="..(t.started or 0))
        end
    end
    if t.flick or t.gate then
        local direct=g and g.finish and distance(g.start,g.finish)
        local short=ms and ms<150
        record("EDGE "..t.step.." ms="..rounded(ms).." short="..flag(short)
            .." frameMoveMs="..rounded(t.moveMs).." secure="..(t.edge or "?")
            .." securePx="..rounded(t.edgePx).." observedPx="..rounded(direct)
            .." frames="..(g and g.frames or 0))
    end
end
local function finishGesture(t)
    local restored=safeRead(GetBindingAction,"BUTTON2",true)=="TURNORACTION"
    if not (t.down and t.up and t.pressed and t.released and t.sample and t.gesture and t.gesture.finish)
        or t.newPress or t.cutoff then return "incomplete" end
    if InCombatLockdown() or lookOwner or not restored or safeRead(IsMouselooking)~=false
        or safeRead(IsMouseButtonDown,"RightButton")~=false or safeRead(IsMouseButtonDown,"LeftButton")~=false then
        return "recovery-unconfirmed"
    end
    if t.cancel then
        local problem=cancelProblem(t)
        if problem then return problem end
        if t.step==#t.plan then return "gatecancel" end
    elseif t.step==#t.plan then return t.gate and "gate" or t.flick and "flick" or "gestures" end
    releaseReport(t)
    dragReport(t)
    gestureReport(t,restored)
    beginGesture(t.step+1)
end
-- End the override and camera immediately. Only the passive recorder stays
-- alive briefly to distinguish a late global release from a missing one.
local function observeAfterStop(t,reason)
    t.cutoff=reason
    t.tail=0
    if not t.stops then stopLook(t,reason) end
    releaseTrial()
    record("CAM cutoff="..reason.." held="..flag(sampleRelease(t)).." observing only")
end
local function trialTick(t,dt)
    if t.escaped then return "escape" end
    if t.rightlook and t.gesture then
        sampleRelease(t)
        if t.cutoff then
            t.tail=t.tail+dt
            if t.tail>=1.25 or t.newPress then return t.cutoff end
            return
        end
    end
    if t.up or t.released then
        if not t.id and not t.drag then return "click" end
        if not t.tail then
            local waiting=t.cancel and t.step==1 and not t.dispatched
            t.tail=0;releaseTrial(waiting)
            if waiting then
                trialPanel.step:SetText(L("Warten. Taste ist frei.","Wait. Button released."))
                trialPanel.note:SetText(L("Nicht klicken. Erst das nächste Signal abwarten.","No clicks. Wait for the next prompt."))
            end
            record("PROBE after click; observing client events only")
        end
        t.tail=t.tail+dt
        if t.id and t.gesture and not t.afterDeg and t.tail>=.3 and not t.newPress then
            t.afterDeg=turnDegrees(t.gesture.start.facing,safeRead(GetPlayerFacing))
        end
        if t.cancel and t.step==1 and not t.dispatched and not t.spellEvent and t.tail>=1.25 then return finishGesture(t) end
        if t.tail>=(t.id and 6 or .3) then
            if t.cancel then return finishGesture(t) end
            if t.id and t.gate then return "gatecast" end
            if t.step then return finishGesture(t) end
            return t.rightlook and "rightlook" or t.drag and "drag" or "click"
        end
        return
    end
    if InCombatLockdown() then return "combat" end
    if t.cancel then
        if t.abort or t.interrupted then return t.abort or "input" end
        if t.spellEvent then return "spell-event" end
        if t.targetID and safeRead(UnitGUID,"target")~=t.targetID then return "target-changed" end
    end
    t.age=t.age+dt
    if t.age>=15 then return "timeout" end
    local ready,reason=trialReady(t.drag and not t.gate)
    if t.drag and t.gesture then dragSample(t,"frame") end
    if t.armed then
        t.life=t.life+dt
        if t.life>=4 then
            if t.rightlook and t.gesture then return observeAfterStop(t,"expired") end
            return "expired"
        end
        if not ready and ((t.id and not t.gate) or not (t.down or t.pressed)) then
            -- Disarm immediately on a pre-click hover gap. Never re-arm on
            -- a held/released button, never restart either timeout.
            if reason=="hover-lost" and not (t.down or t.pressed)
                and not IsMouseButtonDown("RightButton") and not IsMouseButtonDown("LeftButton") then
                releaseTrial(true)
                t.prompted=nil
                t.armed=false;t.hover=0;t.seconds=nil;t.waiting=true
                trialPanel.step:SetText(L("Pause: wieder auf denselben Gegner zeigen.","Paused: hover the same enemy again."))
                record("PROBE hover-lost before click; released, waiting for same target")
                return
            end
            return reason
        end
        if t.drag and IsMouseButtonDown("LeftButton") then return "both" end
        if t.rightlook then
            if t.step then markGesture(t,ready) end
            local abort=lookTick(t,ready,reason)
            if abort=="hold-limit" or abort=="button-lost" then return observeAfterStop(t,abort) end
            if abort then return abort end
        end
        if t.id then
            if IsMouseButtonDown("LeftButton") then return "both" end
            if not db.world or resolved(db.bindings.hostile.RightButton)~=t.id then return "binding-changed" end
            if not t.gate and (t.down or t.pressed) then
                t.held=t.held+dt
                local x,y=GetCursorPosition()
                if t.held>.4 or (x-t.x)^2+(y-t.y)^2>36 then return "hold-or-drag" end
            elseif not t.gate then t.x,t.y=GetCursorPosition() end
        end
        cueTrial(t)
        return
    end
    local free=not IsMouseButtonDown("LeftButton") and not IsMouseButtonDown("RightButton")
    if t.pressed or t.down or (t.waiting and not free) then return "early-press" end
    if t.waitOff then
        if free and reason=="hover-lost" then
            t.waitOff=nil
            trialPanel.cue.label:SetText(L("ZURÜCK ZUM ZIEL","BACK TO THE TARGET"))
            trialPanel.step:SetText(L("Wieder auf den Gegner zeigen. JETZT abwarten.","Hover the same enemy again. Wait for NOW."))
            record("STEP 2 ground confirmed; waiting for same target")
        end
        return
    end
    t.hover=ready and free and (t.hover+math.min(dt,.1)) or 0
    if t.hover<(t.step and 1 or .35) then return end
    if trialButton:GetAttribute("state-eccombat")~="no" then return "combat-state" end
    if GetBindingAction("BUTTON2",true)~="TURNORACTION" then return "occupied" end
    if t.id then
        if not db.world or resolved(db.bindings.hostile.RightButton)~=t.id then return "binding-changed" end
        if safeRead(C_Spell and C_Spell.IsSpellInRange,t.id,"target")==false then return "out-of-range" end
        if not t.gate then t.x,t.y=GetCursorPosition();t.held=0 end
    end
    trialCleanup=true
    setAction(trialButton,"ecprobe",t.id)
    trialButton:SetAttribute("ec-down",nil)
    trialButton:SetAttribute("ec-sample",t.step and "open" or nil)
    trialButton:SetAttribute("ec-edges",(t.flick or t.gate) and true or nil)
    trialButton:SetAttribute("ec-gate",t.gate and true or nil)
    trialButton:SetAttribute("ec-live",t.id and not t.gate and true or nil)
    trialButton:SetAttribute("ec-shot",t.gate and t.id or nil)
    SetOverrideBindingClick(trialButton,false,"BUTTON2",trialButton:GetName(),"RightButton")
    local expected="CLICK "..trialButton:GetName()..":RightButton"
    if GetBindingAction("BUTTON2",true)~=expected then return "binding-rejected" end
    t.armed=true;t.waiting=false
    t.deadline=clock()+math.min(4-t.life,15-t.age)
    record("PROBE armed BUTTON2 verified; "..(t.id and ("spell="..t.id) or "no action"))
    trialPanel.step:SetText(t.rightlook and L("Rechts halten und langsam seitlich ziehen.","Hold right and drag slowly sideways.")
        or t.drag and L("JETZT rechts halten, ziehen, loslassen.","NOW hold right, drag and release.")
        or L("JETZT einmal rechts auf die Figur klicken.","NOW right-click the model once."))
    cueTrial(t)
end
local function stopDebug(reason)
    if not observing then return end
    if capture.trial then
        local t=capture.trial
        if t.rightlook then
            t.closing=true
            if not t.stops then stopLook(t,reason) end
            if lookGuard then lookGuard:Hide() end
            record("CAM requested="..flag(t.requested~=nil).." seen="..flag(t.seen)
                .." stops="..(t.stops or 0).." final="..flag(safeRead(IsMouselooking)))
            releaseReport(t)
        end
        releaseTrial()
        if t.step then gestureReport(t,safeRead(GetBindingAction,"BUTTON2",true)=="TURNORACTION") end
        if t.drag then dragReport(t) end
        if reason=="out-of-range" then U.say(L("Außer Reichweite. Test beendet.","Out of range. Test ended."))
        elseif t.armed and reason~="logout" and not (t.down or t.pressed or t.up or t.released) then
            U.say(L("Kein Rechtsklick erfasst. Test beendet.","No right-click recorded. Test ended."))
        end
        record("PROBE armed="..flag(not not t.armed).." secureDown="..flag(not not t.down)
            .." secureUp="..flag(not not t.up).." restored="..flag(safeRead(GetBindingAction,"BUTTON2",true)=="TURNORACTION"))
    end
    if enemyPanel then enemyPanel:Hide() end
    if cursorPanel then cursorPanel:Hide() end
    if probe then probe:Hide() end
    if practice then practice:Hide() end
    local primary=capture.primary
    if primary then
        for i=1,2 do
            local g=primary.held[i]
            if g and g.released then primaryEdge(i,false,g.released,"poll")
            elseif g then record(g.key.." incomplete: no UP") end
        end
        if guide then guide:Hide() end
        if primary.pad then closePad() end
        record("GUIDE "..(primary.step-1).."/"..primary.count)
    end
    if capture.fight then U.fightStop() end
    record("STOP "..reason)
    observing=false
    observer:UnregisterAllEvents()
    observer:SetScript("OnUpdate",nil)
    observer:SetScript("OnEvent",nil)
    local counts={}
    for i=1,primary and 2 or 5 do counts[#counts+1]=buttons[i].."="..(capture.down[i] or 0).."/"..(capture.up[i] or 0) end
    EasyCastForeverProfiles.report=capture.header.."\nMouse DOWN/UP: "..table.concat(counts,"  ")
        .."  dropped="..capture.dropped.."\n"..table.concat(capture.lines,"\n")
    lastSelf=nil;capture=nil
    if primaryPaused and primary and reason~="logout" then
        if InCombatLockdown() then
            restorePending=true
            U.say(L("EasyCast pausiert bis zum Kampfende.","EasyCast paused until combat ends."))
        else
            primaryPaused=false
            syncWorld();syncPortraits()
            U.say(L("EasyCast wieder aktiv.","EasyCast resumed."))
        end
    end
    if reason~="logout" then U.say(L("Diagnose gespeichert: /ec report","Diagnostics saved: /ec report")) end
end
local function debugEvent(_,event,unit,a,b,c)
    if event=="PLAYER_LOGOUT" then stopDebug("logout");return end
    if capture.fight then
        if event=="PLAYER_REGEN_DISABLED" or event=="PLAYER_REGEN_ENABLED" then U.fightSample(event);return end
        if event=="GLOBAL_MOUSE_DOWN" or event=="GLOBAL_MOUSE_UP" then U.fightInput(event,unit) end
    end
    if capture.trial then
        local t=capture.trial
        if t.rightlook and event=="PLAYER_LEAVING_WORLD" then stopDebug("leaving-world");return end
        local afterShot=t.id and t.gate and t.up
        if t.cancel then
            if event=="PLAYER_REGEN_DISABLED" then t.abort="combat"
            elseif event=="PLAYER_TARGET_CHANGED" then t.abort="target-changed"
            elseif event=="ADDON_ACTION_BLOCKED" or event=="ADDON_ACTION_FORBIDDEN" then t.abort="blocked"
            elseif event=="GLOBAL_MOUSE_DOWN" and not U.private(unit) and unit~="RightButton" then t.abort="input" end
        end
        if not afterShot and t.drag and event=="PLAYER_STARTED_LOOKING" then t.look=true end
        if not afterShot and t.drag and event=="PLAYER_STARTED_TURNING" then t.turn=true end
        if not afterShot and (t.step or not ((t.id or t.drag) and (t.up or t.released))) then
            if event=="PLAYER_REGEN_DISABLED" then stopDebug("combat");return end
            if event=="PLAYER_TARGET_CHANGED" then stopDebug("target-changed");return end
        end
        if t.gate and t.id and t.armed and not t.up then
            if event=="MODIFIER_STATE_CHANGED" or (event=="GLOBAL_MOUSE_DOWN" and not U.private(unit) and unit~="RightButton") then
                t.interrupted=true
            end
        end
        if (event=="GLOBAL_MOUSE_DOWN" or event=="GLOBAL_MOUSE_UP") and not U.private(unit) and unit=="RightButton" then
            if t.rightlook and t.gesture then
                if event=="GLOBAL_MOUSE_DOWN" and (t.tail or t.up or t.released) then
                    if t.id and not t.newPress and not t.afterDeg then
                        t.afterDeg=turnDegrees(t.gesture.start.facing,safeRead(GetPlayerFacing))
                    end
                    t.newPress=true
                end
                if event=="GLOBAL_MOUSE_UP" and not t.newPress then t.globalAt=t.globalAt or clock() end
            end
            if not t.tail then
                if event=="GLOBAL_MOUSE_DOWN" then t.pressed=true else t.released=true end
                if t.drag and t.armed then pcall(dragSample,t,t.pressed and not t.released and "down" or "up") end
                if t.rightlook and t.released and not t.stops then stopLook(t,"global-up") end
            end
        end
    end
    if capture.cursor and event=="CURSOR_CHANGED" then
        capture.cursor.ui=num(a)
        record("CURSOR_CHANGED default="..(U.private(unit) and "?" or flag(unit)).." ui="..num(b).."->"..num(a))
        reportState(false)
        return
    end
    if capture.primary then
        if not pcall(primaryEvent,event,unit) then record(event.." · ?") end
        if capture.primary.pad and event=="PLAYER_REGEN_DISABLED" then stopDebug("combat");return end
        if event~="UNIT_SPELLCAST_SENT" and event~="UNIT_SPELLCAST_START" and event~="UNIT_SPELLCAST_SUCCEEDED"
            and event~="ADDON_ACTION_BLOCKED" and event~="ADDON_ACTION_FORBIDDEN" then return end
    end
    if event=="GLOBAL_MOUSE_DOWN" or event=="GLOBAL_MOUSE_UP" then
        if not pcall(debugClick,event,unit) then record(event.." · ?",true) end
        reportState(true)
    elseif event=="UPDATE_MOUSEOVER_UNIT" or event=="WORLD_CURSOR_TOOLTIP_UPDATE" then
        reportState(false)
    elseif event=="MODIFIER_STATE_CHANGED" then
        record("MOD "..prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown()))
    elseif event=="ADDON_ACTION_BLOCKED" or event=="ADDON_ACTION_FORBIDDEN" then
        record(event..(not U.private(unit) and unit=="EasyCastForever" and " EC" or " other/unknown"),true)
    elseif event=="UI_ERROR_MESSAGE" then
        local range=not U.private(a) and type(a)=="string" and
            (a==ERR_OUT_OF_RANGE or a==SPELL_FAILED_OUT_OF_RANGE or a==ERR_SPELL_OUT_OF_RANGE)
        record("UI: "..num(unit)..(range and " OUT_OF_RANGE" or ""),true)
    elseif not U.private(unit) and unit=="player" then
        local id=b
        local recipient=""
        if event=="UNIT_SPELLCAST_SENT" then
            id=c
            local me=safeRead(UnitName,"player")
            if not U.private(a) and type(a)=="string" and a~="" and me then
                recipient=(a:match("^[^-]+")==me) and " recipient=self-name" or " recipient=other-name"
            else recipient=" recipient=?" end
        end
        local t=capture.trial
        if t and t.gate and t.id and (t.down or t.cancel) and not U.private(id) and id==t.id then
            t.spellEvent=true
            -- Follow the first matching player cast when the client supplies
            -- a readable identifier. Never include it in the saved report.
            local cast=a
            if event=="UNIT_SPELLCAST_SENT" then cast=b end
            if U.private(cast) or type(cast)~="string" or cast=="" then cast=nil end
            if not t.cast then t.cast=cast end
            if not cast or cast==t.cast then
                if event=="UNIT_SPELLCAST_SENT" then t.sent=(t.sent or 0)+1
                elseif event=="UNIT_SPELLCAST_START" then t.started=(t.started or 0)+1
                elseif event=="UNIT_SPELLCAST_SUCCEEDED" then t.succeeded=(t.succeeded or 0)+1
                elseif event=="UNIT_SPELLCAST_FAILED" or event=="UNIT_SPELLCAST_FAILED_QUIET"
                    or event=="UNIT_SPELLCAST_INTERRUPTED" then t.failed=(t.failed or 0)+1 end
            end
        end
        record(event:sub(16).." · "..num(id)..recipient,true)
    end
end
local function debugToggle(silent,mouseView,primary,usePad)
    if observing then stopDebug("manual");return end
    if primary and (U.lock() or restorePending) then return end
    if primary then guide=guide or makeGuide() end
    if reportFrame then reportFrame:Hide() end
    if menu then menu:Hide() end
    lastSelf=nil
    quiet=silent
    if mouseView then probe=probe or makeProbe();probe:Show() end
    local ok,header=pcall(primary and primaryHeader or setupLog,usePad)
    capture={mouseView=mouseView,marks=0,lines={},start=clock(),dropped=0,down={},up={},held={},header=ok and header or ("EasyCast "..version.." · settings unavailable")}
    observing=true
    if primary then
        capture.primary={serial=0,held={},post={},step=1,pad=usePad,count=usePad and 4 or 8}
        if usePad then
            local ready,reason=pcall(preparePad)
            if not ready or reason then
                capture.header=capture.header:gsub("EC spells paused","test not started; bindings unchanged")
                record("PAD unavailable: "..(ready and reason or "setup"))
                stopDebug("unavailable")
                if reason=="propagation" then
                    U.say(L("Keine Klickweitergabe. Normale Weltklicks bleiben bei WoW. /ec primary","Click propagation unavailable. Normal world clicks stay with WoW. /ec primary"))
                else U.say(L("Testfeld nicht verfügbar. /ec report","Test area unavailable. /ec report")) end
                return
            end
            record("PAD propagation=1; callbacks are diagnostic only.")
        end
        drawGuide(capture.primary)
        guide:Show()
        primaryPaused=true
        hint:Hide()
        syncWorld();syncPortraits()
        U.say(L("Links/Rechts · 90 s · EC-Zauber pausiert · /ec report","Left/right · 90 s · EC spells paused · /ec report"))
    else
        U.say(version.." · "..mode.text:GetText().." · "..selfMenu.text:GetText().." · "..L("Diagnose 60 s · /ec report","Recording 60 s · /ec report"))
    end
    local elapsed,dtState=0,0
    observer:SetScript("OnUpdate",function(_,dt)
        elapsed=elapsed+dt;dtState=dtState+dt
        if primary then
            if not pcall(primaryFrame) and not capture.warned then
                capture.warned=true;record("Frame sample unavailable")
            end
            if elapsed>=guideSeconds then stopDebug("timeout") end
            return
        end
        if capture.trial then
            local ok,reason=pcall(trialTick,capture.trial,dt)
            if not ok or reason then stopDebug(ok and reason or "trial-error");return end
        end
        if UnitIsUnit and not pcall(sampleSelf) then lastSelf=nil end
        if IsMouseButtonDown then pcall(sampleButtons) end
        if dtState>=0.05 then
            dtState=0
            if capture.fight then U.fightSample() end
            if capture.cursor then cursorTick(capture.cursor) end
            if capture.enemy and elapsed>=capture.enemy.nextSample then
                capture.enemy.nextSample=elapsed+.15
                if not pcall(enemyTick) and not capture.enemy.warned then
                    capture.enemy.warned=true;record("ENEMY sample unavailable")
                end
            end
            reportState(false)
        end
        if practice and practice:IsShown() then practice.timer:SetText(math.max(0,math.ceil(60-elapsed)).." s") end
        if elapsed>=60 then stopDebug("timeout") end
    end)
    observer:SetScript("OnEvent",debugEvent)
    for _,event in ipairs({"GLOBAL_MOUSE_DOWN","GLOBAL_MOUSE_UP","MODIFIER_STATE_CHANGED","UPDATE_MOUSEOVER_UNIT","WORLD_CURSOR_TOOLTIP_UPDATE",
        "ADDON_ACTION_BLOCKED","ADDON_ACTION_FORBIDDEN","UNIT_SPELLCAST_SENT","UNIT_SPELLCAST_START",
        "UNIT_SPELLCAST_SUCCEEDED","UNIT_SPELLCAST_FAILED","UNIT_SPELLCAST_FAILED_QUIET",
        "UNIT_SPELLCAST_INTERRUPTED","UI_ERROR_MESSAGE","PLAYER_LOGOUT"}) do
        local registered,accepted=pcall(observer.RegisterEvent,observer,event)
        if not registered or accepted==false then record("Unavailable: "..event) end
    end
    if primary then
        for _,event in ipairs({"PLAYER_TARGET_CHANGED","PLAYER_STARTED_MOVING","PLAYER_STOPPED_MOVING",
            "PLAYER_STARTED_LOOKING","PLAYER_STOPPED_LOOKING","PLAYER_STARTED_TURNING","PLAYER_STOPPED_TURNING",
            "GOSSIP_SHOW","MERCHANT_SHOW","QUEST_GREETING","QUEST_DETAIL","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED"}) do
            local registered,accepted=pcall(observer.RegisterEvent,observer,event)
            if not registered or accepted==false then record("Unavailable: "..event) end
        end
    else reportState(true) end
end
function U.fightCommand()
    if observing then stopDebug("switch") end
    debugToggle(true)
    capture.fight=true
    observer:RegisterEvent("PLAYER_REGEN_DISABLED")
    observer:RegisterEvent("PLAYER_REGEN_ENABLED")
    U.fightStart(db,record,bindingState)
    U.say(L("Echte Belegungen aktiv. Kurze Klicks testen. /ec report","Live bindings. Test quick taps. /ec report"))
end
local function startTrial(kind)
    U.tapCancel()
    if observing then stopDebug("switch") end
    if U.lock() then return end
    local cancel=kind=="gatecancel"
    local shot=kind=="gatecast" or cancel
    local live=kind=="rightcast" or shot
    local rightlook=kind=="rightlook" or kind=="gestures" or kind=="flick" or kind=="gate" or shot
    local drag=kind=="rightdrag" or rightlook
    local id=live and resolved(db.bindings.hostile.RightButton) or nil
    if live and (not db.world or not id) then
        return U.say(L("Welt aktivieren und Feindlich > Rechts ohne Zusatz belegen.","Enable World and bind Hostile > Right without modifiers."))
    end
    if not trialPanel then
        local f=CreateFrame("Frame",nil,UIParent)
        f:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",-32,-96);f:SetSize(406,145)
        f:SetFrameStrata("TOOLTIP");f:EnableMouse(false);U.skin(f)
        f.title=U.label(f,"",13,12,380,U.gold)
        local cue=CreateFrame("Frame",nil,UIParent)
        cue:SetFrameStrata("TOOLTIP");cue:SetFrameLevel(9000);cue:EnableMouse(false)
        cue:SetClampedToScreen(true);cue:SetSize(304,42);cue:Hide()
        U.skin(cue,U.gold,{.04,.05,.04,.98})
        cue.label=U.label(cue,"",4,11,296,U.gold,"GameFontNormalLarge","CENTER")
        f.cue=cue
        f.step=U.label(f,"",13,44,380,U.ivory)
        f.note=U.small(f,"",13,70,380)
        U.small(f,L("Nur rechts, ohne Zusatztaste. Abbruch: /ec report",
            "Right only, no modifier. Cancel: /ec report"),13,93,380)
        f.limit=U.small(f,"",13,116,380,U.gold)
        f:Hide();trialPanel=f
    end
    if (not drag or kind=="gate" or shot) and not (UnitExists("target") and UnitCanAttack("player","target") and not UnitIsDeadOrGhost("target")) then
        return U.say(L("Lebenden Gegner wählen, dann ","Select a living enemy, then ").."/ec "..kind)
    end
    debugToggle(true)
    capture.flick=kind=="flick"
    capture.gate=kind=="gate" or cancel
    trialPanel.limit:SetText(cancel and L("Echt · 1 Halten · 2 Ziehen · Esc bricht ab","Live · 1 Hold · 2 Drag · Esc cancels")
        or shot and L("Ein Versuch · 6 s warten · /ec report","One attempt · wait 6 s · /ec report")
        or capture.gate and L("3 Schritte · kein Zauber · /ec report","3 steps · no spell · /ec report")
        or capture.flick and L("3 Klicks · keine Drehung · /ec report","3 taps · no turning · /ec report")
        or kind=="gestures" and L("4 Schritte · danach /ec report","4 steps · then /ec report")
        or L("Max. 15 s · danach /ec report","Max 15 s · then /ec report"))
    capture.trial={age=0,life=0,hover=0,id=id,drag=drag,rightlook=rightlook}
    if rightlook then
        if cancel then
            capture.cancel={id=id,targetID=safeRead(UnitGUID,"target"),plan={gestures[2],gestures[4]}}
            record("PROBE gatecancel; LIVE spell="..id.."; selected hostile only; hold then drag; a tap can cast")
        elseif shot then
            local t=capture.trial
            t.gate=true;t.step=1;t.targetID=safeRead(UnitGUID,"target")
            t.plan={{"tap",L("ECHTER ZAUBER","LIVE CAST"),L("Einmal kurz rechts klicken. Nicht ziehen.","Tap right once without dragging.")}}
            trialPanel.title:SetText((L("ECHTER ZAUBER: ","LIVE CAST: "))..(U.spell(id) or tostring(id)).." ("..id..")")
            trialPanel.note:SetText(L("Kann Kampf starten. Esc bricht ab.","May start combat. Esc cancels."))
            record("PROBE gatecast; LIVE spell="..id.."; selected hostile only; one attempt")
        else
            trialPanel.title:SetText(L("EasyCast   ·   Kameratest ohne Zauber","EasyCast   ·   Camera test without a spell"))
            trialPanel.note:SetText(L("Beim zweiten Signal loslassen. Esc bricht ab.","Release at the second cue. Esc cancels."))
            record("PROBE "..kind..(capture.gate and "; selected enemy" or "; ground only").."; no spell; "..(capture.flick and "no camera; secure displacement >6 px" or "drag >6 px").."; max hold 2 s")
        end
        local ok,ready=pcall(prepareLook)
        if not ok or not ready then stopDebug("camera-unavailable");return end
        observer:RegisterEvent("PLAYER_LEAVING_WORLD")
    elseif drag then
        trialPanel.title:SetText(L("EasyCast   ·   Ziehen ohne Zauber","EasyCast   ·   Drag without a spell"))
        trialPanel.note:SetText(L("Maus ca. 1 s seitlich bewegen. Dreht sich die Figur?",
            "Move sideways for 1 s. Does the character turn?"))
        record("PROBE right drag; ground only; no action")
    else
        trialPanel.title:SetText(id and (L("ECHTER ZAUBER: ","LIVE CAST: ")..(U.spell(id) or tostring(id)).." ("..id..")")
            or L("EasyCast   ·   Ein Rechtsklick ohne Zauber","EasyCast   ·   One right-click without a spell"))
        trialPanel.note:SetText(L("Erst bei JETZT klicken. Nicht ziehen. Kamera kurz belegt.",
            "Wait for NOW. Do not drag. Camera briefly reserved."))
        record("PROBE one right click; "..(id and ("LIVE spell="..id) or "no spell").."; selected hostile only; outside combat")
    end
    if not trialButton then
        local ok,ready=pcall(makeTrial)
        if not ok or not ready then stopDebug("trial-unavailable");return end
    end
    observer:RegisterEvent("PLAYER_REGEN_DISABLED");observer:RegisterEvent("PLAYER_TARGET_CHANGED")
    if drag then
        for _,event in ipairs({"PLAYER_STARTED_LOOKING","PLAYER_STARTED_TURNING"}) do
            local ok,accepted=pcall(observer.RegisterEvent,observer,event)
            if not ok or accepted==false then record("Unavailable: "..event) end
        end
    end
    if (capture.flick or capture.gate or shot) and not pcall(prepareEdges) then stopDebug("edge-unavailable");return end
    if kind=="gestures" or capture.flick or capture.gate then return beginGesture(1) end
    trialPanel.step:SetText(drag and not shot and L("Auf leeren Boden zeigen und warten.","Hover empty ground and wait.")
        or L("Auf die gewählte Gegnerfigur zeigen und warten.","Hover the selected enemy model and wait."))
    trialPanel:Show()
end
-- Manual offsets are UI units measured from the pointer. The original
-- native cursor anchor remains the default until the user chooses a side.
local corners={"BOTTOMLEFT","BOTTOMRIGHT","TOPLEFT","TOPRIGHT"}
local function relativeTip(t)
    local x,y=GetCursorPosition()
    local scale=UIParent:GetEffectiveScale()
    local ratio=t:GetEffectiveScale()/scale
    x,y=x/scale,y/scale
    local width,height=UIParent:GetWidth(),UIParent:GetHeight()
    local w,h=t:GetWidth()*ratio,t:GetHeight()*ratio
    local side=db.tipSide or 1
    local function edge(pos,gap,size,limit,positive)
        local a,b=pos+gap,pos-gap-size
        if not positive then a,b=b,a end
        if (a<3 or a+size>limit-3) and b>=3 and b+size<=limit-3 then a=b end
        return math.max(3,math.min(a,limit-size-3))
    end
    local left=edge(x,db.tipX,w,width,side==1 or side==3)
    local bottom=edge(y,db.tipY,h,height,side<=2)
    if t.SetAnchorType and safeRead(t.GetAnchorType,t)~="ANCHOR_NONE" then t:SetAnchorType("ANCHOR_NONE") end
    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",left/ratio,bottom/ratio)
end
-- Only reposition the default world-unit tooltip. Keep the client's owner,
-- contents and fade logic. Never claim item, spell or unit-frame tooltips.
local movedInfo
local function worldTooltip()
    local t=GameTooltip
    if not t or not t:IsShown() or (t.IsForbidden and t:IsForbidden()) then return end
    local info=safeRead(t.GetPrimaryTooltipInfo,t)
    local ett=_G.EasyToolipAPI
    if info and ett and ett.SuppliedWorld and safeRead(ett.SuppliedWorld)==info then return info end
    if field(info,"getterName")~="GetWorldCursor" then return end
    local kind=field(field(info,"tooltipData"),"type")
    if kind~=(Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit or 2) then return end
    return info
end
local function toolip()
    local api=_G.EasyToolipAPI
    if type(api)=="table" and api.version==1 and type(api.Open)=="function" then return api end
end
-- A world mouseover can outlive the pointer entering a loot button. Never
-- use that unit to draw over a different tooltip, even in separate mode.
local function hintsBlocked()
    if overrideHeld() then return true end
    local ett=toolip()
    if ett and ett.NativePriority then return safeRead(ett.NativePriority)~=false end
    if (ShoppingTooltip1 and safeRead(ShoppingTooltip1.IsShown,ShoppingTooltip1))
        or (ShoppingTooltip2 and safeRead(ShoppingTooltip2.IsShown,ShoppingTooltip2)) then return true end
    local t=GameTooltip
    if not t then return false end
    if safeRead(t.IsForbidden,t) then return true end
    if not safeRead(t.IsShown,t) then return false end
    local info=safeRead(t.GetPrimaryTooltipInfo,t)
    if not info then return true end
    local getter=field(info,"getterName")
    local data=field(info,"tooltipData")
    return (getter~="GetWorldCursor" and getter~="GetUnit")
        or field(data,"type")~=(Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit or 2)
end
local function placeWorldTip()
    if toolip() then movedInfo=nil;return end
    if not db.cursorTip and not movedInfo then return end
    local info=worldTooltip()
    local t=GameTooltip
    if not info then movedInfo=nil;return end
    if not db.cursorTip or overrideHeld() then
        local restore=movedInfo==info
        movedInfo=nil
        if restore and GameTooltip_SetDefaultAnchor then t:ClearAllPoints();GameTooltip_SetDefaultAnchor(t,UIParent) end
        return
    end
    if not field(info,"fadeOut") then movedInfo=nil;return end
    if db.tipSide then relativeTip(t);movedInfo=info;return end
    if movedInfo==info and t.GetAnchorType and t:GetAnchorType()=="ANCHOR_CURSOR" then return end
    if t.SetAnchorType then
        t:SetAnchorType("ANCHOR_CURSOR")
    else
        local x,y=GetCursorPosition()
        local scale=t:GetEffectiveScale()
        local v=y>UIParent:GetHeight()*UIParent:GetEffectiveScale()/2 and "TOP" or "BOTTOM"
        local h=x>UIParent:GetWidth()*UIParent:GetEffectiveScale()/2 and "RIGHT" or "LEFT"
        t:ClearAllPoints()
        t:SetPoint(v..h,UIParent,"BOTTOMLEFT",x/scale+(h=="LEFT" and 16 or -16),y/scale+(v=="TOP" and -20 or 20))
    end
    movedInfo=info
end
local function placeHints(w,h)
    local x,y=GetCursorPosition();local scale=UIParent:GetEffectiveScale()
    x,y=x/scale,y/scale
    local left,bottom=x+16,y+22
    local external=toolip()
    local host=external and external.frame or GameTooltip
    if hint.attached and external and external.active and external.spells and host:IsShown() then
        hint:ClearAllPoints()
        local level=host:GetFrameLevel()+6
        if hint:GetFrameLevel()~=level then hint:SetFrameLevel(level) end
        hint:SetPoint("TOPLEFT",host,"BOTTOMLEFT",external.inset or 0,-external.spells)
        return
    end
    if ((external and external.active) or (not external and db.cursorTip and movedInfo)) and GameTooltip:IsShown() then
        -- Prefer the opposite side of the cursor; flip near screen edges.
        local t=GameTooltip
        local ratio=(safeRead(t.GetEffectiveScale,t) or scale)/scale
        local low,high=safeRead(t.GetBottom,t),safeRead(t.GetTop,t)
        local et=_G.EasyThreatForeverUI
        if type(et)=="table" and et.version==1 and et.HoverBounds then
            local ok,b,top=pcall(et.HoverBounds)
            if ok and not U.private(b) and not U.private(top) and b and top and low and high then
                low=math.min(low,b/ratio);high=math.max(high,top/ratio)
            end
        end
        local below=math.min(y-18,(low or y/ratio)*ratio-6)-h
        local above=math.max(y+22,(high or y/ratio)*ratio+6)
        bottom=below>=4 and below or above
        if bottom+h>UIParent:GetHeight() and high and low then
            local l,r=safeRead(t.GetLeft,t),safeRead(t.GetRight,t)
            if l and r then left=l*ratio>w+10 and l*ratio-w-8 or r*ratio+8 end
            bottom=y+22
        end
        if left+w>UIParent:GetWidth() then left=x-w-16 end
    end
    hint:ClearAllPoints();hint:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",left,bottom)
end
local function updateForeverStatus()
    local auto=safeRead(GetCVarBool,"autoSelfCast")
    if auto==nil and C_CVar then auto=safeRead(C_CVar.GetCVarBool,"autoSelfCast") end
    local key=safeRead(GetModifiedClick,"SELFCAST")
    local state=L("Unbekannt","Unknown")
    if auto~=nil and type(key)=="string" then
        if key=="NONE" then state=auto and L("Automatisch","Auto") or L("Keiner","None")
        else state=auto and L("Auto + Taste","Auto + key") or L("Taste","Key press") end
    end
    foreverStatus:SetText("Forever · Self Cast: "..state)
end

local function paint()
    local count=0
    grid.paint()
    if overrideClick(mods[mi],1) then
        grid.note:SetText(L("Links/Rechts pausiert. Unter Steuerung die Vorrangtaste ändern.",
            "Left and right clicks paused. Change the override key under Controls."))
    end
    for _,r in ipairs(rows) do
        r.index=grid.offset+r.line
        r:SetShown(buttons[r.index]~=nil)
        if buttons[r.index] then
            local v=db.bindings[r.group][key(r.index)]
            r:SetAlpha(overrideClick(mods[mi],r.index) and .48 or 1)
            local n,tex
            local id=resolved(v)
            local extra=v and U.extraAction(v)
            if id then
                n,tex=U.spell(id);count=count+1
                if not n and U.book.entry(id) then n=U.book.entry(id).name end
            elseif extra then
                n,tex=extra.value or extra.name,extra.icon
                count=count+1
            elseif v then
                n=L("Fehlt · ","Missing · ")..(v.value or v.name or "?")
            end
            local spell=id and not v.petSpell and U.book.entry(id)
            local rank=spell and spell.rank
            r.rank:SetShown(not not rank)
            if rank then
                r.rank.text:SetText("R"..rank)
                U.active(r.rank,v.fixed)
            end
            r.nameText:SetWidth(rank and 97 or 141)
            r.remove:SetShown(v~=nil)
            r.lock:SetShown(v and v.fixed or false)
            r.icon:SetTexture(tex or (v and 134400))
            r.icon:SetShown(v~=nil);r.plus:SetShown(not v)
            r.nameText:SetText(v and (n or v.value or ("ID "..tostring(id))) or "")
            if r.nameText.IsTruncated then
                r.nameText:SetFontObject(GameFontHighlight)
                if r.nameText:IsTruncated() then r.nameText:SetFontObject(GameFontHighlightSmall) end
            end
            r.nameText:SetTextColor(unpack(r.group=="friendly" and U.green or U.red))
            r.entry=id and {type="spell",id=id} or v
        end
    end
    counter:SetText(count.." / "..math.min(grid.pageSize,#buttons-grid.offset)*2 ..L(" belegt"," bound"))
    U.active(primaryMode,db.modifiedClicks)
    U.active(wheelMode,db.wheel)
    primaryMode:SetAlpha(db.world and 1 or .6)
    wheelMode:SetAlpha(db.world and 1 or .6)
    U.paintCombat()
    friendlyMode.text:SetText(db.selectedFriendly and L("Nur Ziel","Target only") or L("Mausziel","Mouseover"))
    U.active(friendlyMode,db.selectedFriendly)
    local external=toolip()
    tipMode.text:SetText(external and L("EasyTooltip öffnen","Open EasyTooltip") or db.cursorTip and L("WoW-Tooltip: Maus","WoW tooltip: Cursor") or L("WoW-Tooltip: Standard","WoW tooltip: Default"))
    tipMode.controls:SetShown(not external)
    U.active(tipMode,not external and db.cursorTip);updateForeverStatus()
    enemyMode.text:SetText(db.selectedEnemy and L("Ziel bevorzugen","Prefer target") or L("Mausziel","Mouseover"))
    U.active(enemyMode,db.selectedEnemy)
    for _,b in ipairs(keys) do
        U.active(b,(b.mod=="" and mi==1) or (b.mod~="" and mods[mi]:find(b.mod,1,true)~=nil))
    end
    U.active(mode,db.world);U.active(togglePortraits,not db.portraitsOff);U.active(toggleTips,not db.hideTips)
    for i,k in ipairs(selfKeys) do
        if k==db.selfModifier then selfMenu.text:SetText(selfLabels[i]) end
        if k==db.overrideModifier then overrideMenu.text:SetText(selfLabels[i]) end
    end
    U.active(selfMenu,db.world and db.selfModifier~="none")
    U.active(overrideMenu,db.overrideModifier~="none")
    mode.text:SetText(db.world and not db.middle and L("Welt · 4/5","World · 4/5") or L("Welt","World"))
end
local function change(group,p,i,v)
    if U.lock() then return end
    local k=p..buttons[i]
    if v and overrideClick(p,i) then
        return U.say(L("Für WoW reserviert. Unter Steuerung die Vorrangtaste ändern.",
            "Reserved for WoW. Change the override key under Controls."))
    end
    if v and occupied[k] then
        return U.say(L("Diese Taste ist in WoW belegt. Bitte zuerst freigeben.","That key is bound in WoW. Free it first."))
    end
    if not v and not db.bindings[group][k] then return end
    db.bindings[group][k]=v
    if U.refreshActions(db) then assignAll() else assign(p,i) end
    syncPortraits()
    syncWorld()
    paint()
    return true
end
local function edit(r,clear)
    if U.lock() then return end
    local v
    local dropped=not clear and GetCursorInfo()
    if dropped then
        v=U.dropAction()
        if not v then return U.say(L("Zauber, Makro oder Pet-Aktion ablegen.","Drop a spell, macro or pet action.")) end
    elseif not clear then
        if not grid.pet then return end
        if r.group~="hostile" then return U.say(L("Ein feindliches Feld wählen.","Choose a Hostile slot.")) end
        v=U.petAttack()
        if not v then return U.say(L("Pet-Angriff fehlt in der Pet-Leiste.","Pet Attack is missing from the pet bar.")) end
    end
    GameTooltip:Hide()
    if change(r.group,mods[mi],r.index,v) and dropped then ClearCursor() end
end
local function typeSpell(r,ranks)
    if U.lock() then return end
    local mod,index,route=mods[mi],r.index,key(r.index)
    if overrideClick(mod,index) or occupied[route] then
        return U.say(L("Diese Belegung ist für WoW reserviert.","That binding is reserved for WoW."))
    end
    local v=db.bindings[r.group][route]
    local id=v and not v.petSpell and resolved(v)
    grid.reset()
    grid.spellEditor=grid.spellEditor or U.spellEditor(bindingsPage,grid.note)
    grid.spellEditor.open(r,id,v and v.fixed,ranks,function(value)
        if bindingsPage:IsVisible() and mods[mi]==mod and r.index==index and key(index)==route
            and db.bindings[r.group][route]==v then change(r.group,mod,index,value) end
    end)
end
local function bindingCell(group,i,x,y)
    local r=CreateFrame("Button",nil,bindingsPage)
    r:SetPoint("TOPLEFT",x,-y);r:SetSize(213,37)
    r.line=i;r.index=i;r.group=group
    U.fill(r,group=="friendly" and {.24,.64,.34,.15} or {.9,.28,.19,.15},"HIGHLIGHT")
    r.icon=U.icon(r,nil,7,6,28,true)
    r.lock=U.icon(r,"Interface\\Buttons\\LockButton-Locked-Up",24,22,13)
    r.lock:SetDrawLayer("OVERLAY")
    r.plus=U.label(r,"+",6,11,30,U.gold,"GameFontNormalLarge","CENTER")
    r.nameText=U.label(r,"",42,13,141)
    r.rank=U.choice(r,"",141,7,40,23,function(_,mouse)
        if mouse=="RightButton" then edit(r,true)
        elseif grid.pet or GetCursorInfo() then edit(r,false) else typeSpell(r,true) end
    end)
    r.rank:RegisterForClicks("LeftButtonUp","RightButtonUp")
    r.rank:SetScript("OnReceiveDrag",function() edit(r,false) end)
    U.tip(r.rank,L("Zauberrang","Spell rank"),L("Auto folgt dem höchsten Rang. Ein fester Rang bleibt beim Erlernen neuer Ränge erhalten.",
        "Auto follows your highest learned rank. Choose a rank to keep it fixed."))
    r.remove=CreateFrame("Button",nil,r)
    r.remove:SetPoint("TOPLEFT",184,-7);r.remove:SetSize(24,24)
    U.label(r.remove,"×",0,3,24,U.quiet,"GameFontNormalLarge","CENTER")
    U.fill(r.remove,{1,.3,.2,.26},"HIGHLIGHT")
    r.remove:SetScript("OnClick",function() edit(r,true) end)
    U.tip(r.remove,L("Belegung entfernen","Clear assignment"),L("Nur dieses Feld löschen.","Clear only this slot."))
    r:RegisterForClicks("LeftButtonUp","RightButtonUp")
    r:SetScript("OnReceiveDrag",function() edit(r,false) end)
    r:SetScript("OnClick",function(_,mouse)
        if mouse=="RightButton" then edit(r,true)
        elseif grid.pet or GetCursorInfo() then edit(r,false)
        else typeSpell(r,false) end
    end)
    r:SetScript("OnEnter",function(self)
        U.actionTip(self,self.entry)
        if self.entry and self.index<=2 and mods[mi]=="" then
            local advice=U.tapAdvice(db,self.index,self.group,false) or U.tapAdvice(db,self.index,self.group,true,true)
            if advice then
                self.previousNote=grid.note:GetText()
                self.advice=L("Welt · Steuerung → ","World · Controls → ")..advice
                grid.note:SetText(self.advice)
            end
        end
    end)
    r:SetScript("OnLeave",function(self)
        if self.advice and grid.note:GetText()==self.advice then grid.note:SetText(self.previousNote) end
        self.advice=nil
        GameTooltip:Hide()
    end)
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
    paint()
end
local function makeMenu()
    menu=U.window(db,"config","EasyCast",562,524,-281,254,icon)
    menu:EnableMouse(true)
    U.button(menu.bar,"X",529,3,24,24,function() menu:Hide() end)
    counter=U.small(menu.bar,"",382,6,130,U.gold,"RIGHT")
    local function page()
        local f=CreateFrame("Frame",nil,menu)
        f:SetPoint("TOPLEFT",0,-28);f:SetSize(562,490)
        return f
    end
    bindingsPage,optionsPage=page(),page()
    local appearance=page()
    U.legendMenu(appearance,db,glyph,function(kind)
        local ext=toolip()
        if ext then ext.Open(kind,true)
        else U.say(L("EasyTooltip für getrennte Position und Zeiten aktivieren.","Enable EasyTooltip for separate placement and timing.")) end
    end)
    local tabs={}
    local illustrations={133739,glyph(1),134939}
    for i,label in ipairs({L("Belegung","Bindings"),L("Steuerung","Controls"),L("Stil","Style")}) do
        tabs[i]=U.choice(menu,label,64+(i-1)*160,33,155,30,function() showTab(i);paint() end,illustrations[i])
    end
    U.line(menu,15,66,532,1,U.brass)
    showTab=function(index)
        bindingsPage:SetShown(index==1);optionsPage:SetShown(index==2);appearance:SetShown(index==3)
        counter:SetShown(index==1)
        for i,b in ipairs(tabs) do U.active(b,i==index) end
    end
    U.label(bindingsPage,L("Zusatztasten","Modifiers"),17,55,104,U.gold)
    for i,k in ipairs({"","SHIFT","CTRL","ALT"}) do
        local b=U.choice(bindingsPage,({L("Ohne","None"),"Shift",L("Strg","Ctrl"),"Alt"})[i],122+(i-1)*107,48,101,28,function() choose(k) end)
        b.mod=k;keys[i]=b
    end
    U.small(bindingsPage,L("EINGABE","INPUT"),17,92,100)
    U.icon(bindingsPage,135907,127,87,20,true)
    U.icon(bindingsPage,132349,347,87,20,true)
    U.label(bindingsPage,L("Freundlich","Friendly"),154,90,178,U.green)
    U.label(bindingsPage,L("Feindlich","Hostile"),374,90,168,U.red)
    grid.build(bindingsPage,glyph,bindingCell,function(removed,last,captured)
        if captured then
            local mod=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown())
            if mod~="" then
                for j,m in ipairs(mods) do if m==mod then mi=j;break end end
            end
        end
        if removed then
            selfButton:SetAttribute("ecidx-"..removed,nil)
            selfButton:SetAttribute("ecpress-"..removed,nil)
            setAction(selfButton,"self"..last,nil)
            for _,mod in ipairs(mods) do
                local b=worldButtons[mod]
                b:SetAttribute("ecidx-"..removed,nil);b:SetAttribute("ecpress-"..removed,nil)
                for _,side in ipairs({"help","harm","hoverharm"}) do setAction(b,side..last,nil) end
            end
            if U.refreshActions(db) then syncPortraits() end
        end
        assignAll()
        syncWorld();paint()
    end,paint,function() return mods[mi] end)
    U.label(optionsPage,L("Zauberbereiche","Where to cast"),17,48,210,U.gold)
    U.label(optionsPage,L("Weitere Welteingaben","Other world inputs"),17,137,215,U.gold)
    U.line(optionsPage,236,48,1,264,U.brass)
    U.combatMenu(optionsPage,db,syncWorld,paint,glyph)
    U.line(optionsPage,17,321,528,1,U.brass)
    U.small(optionsPage,L("Mausziel ohne Auswahl bei „Ziel bevorzugen“.","Prefer target falls back to mouseover when nothing is selected."),17,329,528)
    foreverStatus=U.small(optionsPage,"",17,408,351,U.ivory)
    local test=U.button(optionsPage,L("Belegung prüfen","Test bindings"),387,405,157,23,function()
        menu:Hide();U.startPractice()
    end)
    U.tip(test,L("Belegung prüfen","Test bindings"),
        L("Startet /ec test. Belegte Zauber bleiben aktiv.","Start /ec test. Assigned spells remain live."))
    U.label(optionsPage,L("Vorrangtaste","Override key"),17,448,111,U.gold)
    overrideMenu=U.dropdown(optionsPage,129,441,99,selfLabels,function(index)
        if U.lock() then return end
        U.tapCancel()
        db.overrideModifier=selfKeys[index]
        assignAll();syncWorld();syncPortraits(true);paint()
    end)
    U.tip(overrideMenu,L("WoW-Vorrang","WoW override"),
        L("Halten für normale WoW-Klicks in der Welt und auf Porträts. Links und rechts mit dieser Taste pausieren, auch bei Selbstzaubern. Belegungen bleiben gespeichert. Aus gibt alle Kombinationen frei.",
          "Hold for normal WoW clicks in the world and on unit frames. Left and right clicks using this key pause, including self-casts. Assignments stay saved. Off frees every combination."))
    U.small(optionsPage,L("Halten für WoW-Klicks und freie Sicht.","Hold for normal clicks and hidden hints."),242,441,310,U.ivory)
    U.small(optionsPage,L("Links auswählen · Rechts interagieren","Left to select · Right to interact"),242,459,310,U.gold)
    local hover=L("Mausziel","Mouseover")
    U.label(optionsPage,L("Freund","Friendly"),18,164,72,U.green)
    U.label(optionsPage,L("Feind","Hostile"),18,196,72,U.red)
    U.label(optionsPage,L("Selbst","Self-cast"),18,228,72,U.ivory)
    friendlyMode=U.dropdown(optionsPage,92,157,136,{hover,L("Nur Ziel","Target only")},function(n)
        if U.lock() then return end
        db.selectedFriendly=n==2;syncWorld();paint()
    end)
    U.tip(friendlyMode,L("Freundliche Weltzauber","Friendly world spells"),
        L("Direkt heilt das Gruppenmitglied unter der Maus ohne Zielwechsel. Auswahl heilt stattdessen das ausgewählte Gruppenmitglied.",
          "Mouseover heals the group member under the pointer. Target only requires a selected group member. Plain clicks have separate choices."))
    tipMode=U.button(optionsPage,"",289,348,256,27,function()
        local api=toolip()
        if api then return api.Open() end
        db.cursorTip=not db.cursorTip;pcall(placeWorldTip);paint()
    end)
    U.tip(tipMode,L("WoW-Tooltip","WoW tooltip"),L("Name, Stufe und weitere WoW-Infos für Einheiten in der Welt am Mauszeiger anzeigen.",
        "Show the normal name, level and other world unit information at the cursor."))
    local controls=CreateFrame("Frame",nil,optionsPage)
    controls:SetAllPoints(optionsPage);tipMode.controls=controls
    local position,xLabel,yLabel
    local sides={L("Rechts oben","Upper right"),L("Links oben","Upper left"),L("Rechts unten","Lower right"),L("Links unten","Lower left")}
    local function updatePosition()
        position.text:SetText(sides[db.tipSide] or L("Automatisch","Automatic"))
        xLabel:SetText("X: "..db.tipX);yLabel:SetText("Y: "..db.tipY)
    end
    local function adjust(k,d)
        db.cursorTip=true
        db.tipSide=db.tipSide or 1
        db[k]=math.max(0,math.min(240,db[k]+d))
        updatePosition();paint()
    end
    position=U.button(controls,"",17,378,145,25,function()
        db.cursorTip=true
        db.tipSide=((db.tipSide or 0)%#sides)+1
        updatePosition();paint()
    end)
    U.tip(position,L("Position am Mauszeiger","Cursor position"),
        L("Klick: Ecke wechseln. X/Y: Abstand zur Maus. Am Bildschirmrand wechselt die Seite automatisch.",
          "Click to cycle corners. X/Y: distance from the pointer. Flips at screen edges."))
    local function axis(x,k)
        U.button(controls,"–",x,378,26,25,function() adjust(k,-4) end)
        U.button(controls,"+",x+88,378,26,25,function() adjust(k,4) end)
        return U.small(controls,"",x+26,384,62,U.ivory,"CENTER")
    end
    xLabel=axis(174,"tipX");yLabel=axis(299,"tipY")
    U.button(controls,L("Zurücksetzen","Reset position"),425,378,120,25,function()
        db.tipSide=nil;db.tipX=16;db.tipY=20;updatePosition()
    end)
    updatePosition()
    togglePortraits=U.check(optionsPage,L("Einheitenfenster","Unit frames"),17,99,210,function()
        if U.lock() then return end
        db.portraitsOff=not db.portraitsOff;syncPortraits();paint()
    end,135995)
    toggleTips=U.check(optionsPage,L("Zauberhinweise","Spell hints"),17,348,256,function() db.hideTips=not db.hideTips;paint() end)
    mode=U.check(optionsPage,"",17,68,210,function()
        if U.lock() then return end
        if not worldOK then return U.say(L("Weltklicks sind hier nicht verfügbar.","World bindings are unavailable.")) end
        db.world=not db.world;db.middle=db.world;syncWorld();paint()
    end,134269)
    U.tip(mode,L("Weltklicks","World clicks"),L("Hauptschalter: Mitte, 4/5 und optionale Eingaben. Belegte Kombinationen sind global reserviert. Freundlich: Gruppe und Begleiter.","Master switch: middle, 4/5 and optional inputs. Bound combinations are reserved globally. Friendly: group and pets."))
    U.tip(togglePortraits,L("Porträts","Portraits"),L("Zaubern auf den WoW-Porträts von Spieler, Ziel, Gruppe und Begleitern.","Cast on WoW's player, target, party and pet frames."))
    U.tip(toggleTips,L("Zauberhinweise","Spell hints"),L("Anordnung und inaktive Belegungen unter Stil einstellen.","Customize the layout and inactive bindings on the Style tab."))
    local function flip(field)
        if U.lock() then return end
        db[field]=not db[field]
        syncWorld();paint()
    end
    primaryMode=U.check(optionsPage,L("Klicks mit Taste","Modified clicks"),17,254,210,function() flip("modifiedClicks") end,glyph(1))
    U.tip(primaryMode,L("Welt: Links und Rechts","World: left and right"),
        L("Nur mit Shift, Strg oder Alt. Belegte Kombinationen sind Zaubertasten, auch beim Ziehen. Kamera, Laufen und Händler ohne Zusatztaste benutzen.",
          "Shift, Ctrl or Alt only. Assigned combinations are spell buttons, even on drag. Use plain clicks for camera, movement and vendors."))
    wheelMode=U.check(optionsPage,L("Mausrad","Mouse wheel"),17,284,210,function() flip("wheel") end,glyph(6))
    U.tip(wheelMode,L("Welt: Mausrad","World: mouse wheel"),
        L("Belegte Richtungen ersetzen den Zoom auch ohne Mausziel. Belege z. B. Shift + Rad, um den normalen Zoom zu behalten.",
          "Bound directions replace zoom even with no mouseover. Assign Shift + wheel to keep normal zoom."))
    enemyMode=U.dropdown(optionsPage,92,189,136,{hover,L("Ziel bevorzugen","Prefer target")},function(n)
        if U.lock() then return end
        db.selectedEnemy=n==2;syncWorld();paint()
    end)
    U.tip(enemyMode,L("Feindliche Weltzauber","Hostile world spells"),
        L("Für Zusatztasten, Rad, Mitte, Seitentasten und eigene Tasten. Ziel bevorzugen zaubert auf den gewählten Gegner A, auch über B. Ohne Auswahl zählt B. Ein totes oder freundliches Ziel blockiert. Einfache Klicks sind getrennt.",
          "For modified clicks, wheel, middle, side buttons and added keys. Prefer target casts on selected A while hovering B. Without a target it casts on B. A dead or friendly selection blocks the cast. Plain clicks have separate choices."))
    selfMenu=U.dropdown(optionsPage,92,221,136,selfLabels,function(index)
        if U.lock() then return end
        db.selfModifier=selfKeys[index]
        if index~=1 then mi=index end
        syncWorld();paint()
    end)
    U.tip(selfMenu,L("Selbstzauber","Self-cast"),
        L("Halte in der Welt nur diese Taste und verwende eine freundliche Belegung, um dich selbst zu heilen. Für den Heilcursor in Forever unter Optionen > Kampf > Selbstzauber die Option Keine wählen. Heilzauber per Taste wählen und die eigene Figur anklicken.",
          "In the world, hold only this modifier to cast a Friendly binding on yourself, even over enemies. For the healing cursor, choose None in Forever > Options > Combat > Self Cast. Press the heal key, then click your character."))
    showTab(1)
    menu:HookScript("OnShow",updateForeverStatus)
    paint();menu:Hide()
end
local function makeHints()
    hint=U.legend(UIParent,14);hints=hint.cells
    _G.EasyCastForeverUI={version=1,Refresh=U.refreshHints,Align=U.alignHints,OverrideActive=overrideHeld,HintsBlocked=hintsBlocked,
    HintDefaults=function() return db.legend.size,db.legend.columns end,
    OpenHints=function(kind)
        menu:Show();showTab(3);paint();U.refreshHintPreview(kind)
        if menu.Raise then menu:Raise() end
    end,
    RefreshPreview=U.refreshHintPreview,
    SampleHints=function(parent) return U.sampleHints(parent,db.legend,glyph) end,Footprint=function(context)
        if hint.attached and hint:IsShown() and (not context or hint.context==context) then return hint.footprint end
    end}
    hint:SetFrameStrata("TOOLTIP");hint:SetClampedToScreen(true);hint:Hide()
end
local function timeLeft(c,id)
    local api=C_Spell or {}
    local d=safeRead(api.GetSpellCooldownDuration,id,false)
    local clock=c.clock
    local native=d and clock.SetCooldownFromDurationObject and pcall(clock.SetCooldownFromDurationObject,clock,d,true)
    local left=d and safeRead(d.GetRemainingDuration,d)
    if type(left)~="number" or not native then
        local info=safeRead(api.GetSpellCooldown,id)
        if info and not U.private(info.startTime) and not U.private(info.duration)
            and type(info.startTime)=="number" and type(info.duration)=="number" then
            left=info.startTime+info.duration-GetTime()
            if not native and left>0 then native=pcall(clock.SetCooldown,clock,info.startTime,info.duration) end
        end
    end
    if not native and clock.Clear then clock:Clear() end
    if clock.SetHideCountdownNumbers then clock:SetHideCountdownNumbers(type(left)=="number") end
    return type(left)=="number" and math.max(0,left) or 0
end
local function showHint(c,i,id,u)
    local _,tex=U.spell(id)
    c.mouse:SetTexture(glyph(i));c.spell:SetTexture(tex or 134400)
    local left=timeLeft(c,id)
    local ranged=C_Spell and safeRead(C_Spell.IsSpellInRange,id,u)
    local ok,usable,power=pcall(C_Spell and C_Spell.IsSpellUsable,id)
    local oom=ok and not U.private(power) and power
    local unavailable=ok and not U.private(usable) and usable==false
    local totem=U.missingTotem(id,unavailable)
    local dim=left>0 or oom or ranged==false or unavailable or totem
    c.spell:SetDesaturated(not not dim)
    local a=dim and .34 or 1
    c.spell:SetVertexColor(a,a,a)
    c.timer:SetText(left>60 and math.ceil(left/60).."m" or left>0 and tostring(math.ceil(left)) or "")
    local status=ranged==false and L("Distanz","Range") or oom and (UnitPowerType and UnitPowerType("player")==0 and "Mana" or L("Energie","Power")) or ""
    if totem then status=L("Totem fehlt","Missing totem").." · "..totem
    elseif status=="" and unavailable and left<=0 then status=L("Nicht nutzbar","Unusable") end
    c.totem=totem
    c.reason=status
    return status~=""
end
local function hintsForUnit()
    hint.attached=false
    local d=db.legend
    local function hide(reason)
        hint.hiddenReason=reason;hint:Hide()
    end
    if primaryPaused then return hide(L("Pausiert","Paused")) end
    if db.hideTips then return hide(L("Hinweise aus","Hints disabled")) end
    local ext=toolip()
    if hintsBlocked() then
        if overrideHeld() then return hide(L("Vorrangtaste aktiv","Override key held")) end
        return hide(L("Anderer Tooltip oder Kompaktansicht","Native tooltip priority or Simple view"))
    end
    local b=mousePortrait()
    local hover=b and not db.portraitsOff and safeRead(b.GetAttribute,b,"unit")
    if b and not hover and not db.portraitsOff and not U.private(b.unit) then hover=b.unit end
    if b and not hover then return hide(L("Kein aktives Porträt","Unit frame unavailable")) end
    if not hover and not db.world then return hide(L("Welt aus","World casting disabled")) end
    if not d.separate and ext and ext.SectionEnabled and safeRead(ext.SectionEnabled,"cast",hover and "portrait" or "world")==false then
        return hide(L("EasyCast in der /ett Bibliothek hinzufügen","Add EasyCast in the /ett Library"))
    end
    if not hover then
        local list=safeRead(GetMouseFoci)
        local focus=field(list,1) or safeRead(GetMouseFocus)
        if (focus and focus~=UIParent and focus~=WorldFrame)
            or (GameTooltip and GameTooltip:IsShown() and not worldTooltip()) then return hide(L("Über der Oberfläche","Over the interface")) end
    end
    local u=hover or "mouseover"
    local p=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown())
    local group,kind=disposition(u,not hover,p)
    -- Do not hide a hostile hover when the user's selected target is
    -- friendly/dead. The secure action still rejects that selection.
    local blocked=not group and (kind=="select" or kind=="select-friendly")
    if blocked then group=kind=="select" and "hostile" or "friendly" end
    if not group then return hide(L("Keine passende Einheit","No eligible unit")) end
    if d[(hover and "frame" or "world")..group] then return hide(L("Gruppe in /ec hints aus","Group disabled in /ec hints")) end
    -- Empty input markers only help once this side has a spell assigned.
    if not next(db.bindings[group]) then return hide(L("Gruppe ohne Belegung","No bindings for this group")) end
    local selected=not hover and usesSelection(kind)
    local unit=kind=="self" and "player" or selected and "target" or u
    local n,active=0,0
    local function add(i,v,target,reason,mod)
        local id=resolved(v)
        local a=v and U.extraAction(v)
        if v and not id and not a then reason=L("Fehlt","Missing") end
        if reason and d.activeOnly then return end
        n=n+1
        local c=hints[n] or hint:more()
        c.keyboard=i>7 and input[i] or nil
        c.totem=nil;c.advice=nil
        c.index=i;c.binding=mod..buttons[i];c.recipient=target;c.inactive=reason
        c.mouse:SetTexture(glyph(i))
        if id then
            showHint(c,i,id,target)
        elseif v then
            c.spell:SetTexture(a and a.icon or 134400)
            c.spell:SetDesaturated(false);c.spell:SetVertexColor(1,1,1)
            c.timer:SetText("");c.reason=""
            if c.clock.Clear then c.clock:Clear() end
            if a and a.type=="macro" then
                c.recipient=L("Makro","Macro")
                local spell=safeRead(GetMacroSpell,a.name)
                if type(spell)=="number" and spell>0 then
                    local left=timeLeft(c,spell)
                    if left>0 then c.timer:SetText(tostring(math.ceil(left))) end
                end
            elseif a and GetPetActionCooldown then
                local ok,start,duration=pcall(GetPetActionCooldown,a.slot)
                if ok and not U.private(start) and not U.private(duration) and type(start)=="number"
                    and type(duration)=="number" and start+duration>GetTime() then
                    c.clock:SetCooldown(start,duration)
                    c.timer:SetText(tostring(math.ceil(start+duration-GetTime())))
                end
            end
        else
            c.spell:SetTexture(glyph(i));c.spell:SetDesaturated(true)
            if c.clock.Clear then c.clock:Clear() end
            c.timer:SetText("")
        end
        c.unassigned=not v
        if reason then
            c.totem=nil
            c.reason=reason
            if v and not hover and mod=="" and i<=2 and reason=="WoW" then
                c.advice=U.tapAdvice(db,i,group,InCombatLockdown())
            end
            c.spell:SetVertexColor(.32,.32,.32);c.spell:SetDesaturated(true)
        else active=active+1 end
    end
    local wheelSelf,wheelSelected,plainTarget,needsSelect
    local function collect(mod,extra)
        local before=n
        for i=1,5 do
            local v=not overrideClick(mod,i) and db.bindings[group][mod..buttons[i]]
            if hover then
                local owned=portraits[b][mod:lower()..kind.."button"..i]
                if v then
                    local reason
                    local known,native=pcall(nativeAction,buttons[i],b)
                    if not owned or native or not known then reason="WoW" end
                    if not extra or not reason then add(i,v,unit,reason,mod) end
                end
            elseif i<=2 and mod=="" then
                local active=i==1 and "leftActive" or "tapActive"
                if v and U.combatActive(i,group) then
                    plainTarget="mouseover";add(i,v,"mouseover",nil,mod)
                elseif v and U.selectFirstHint(i,group) then
                    needsSelect=true;add(i,v,"mouseover","select",mod)
                elseif v and U[active] and U[active.."Group"]==group and not U[active.."Select"] then
                    plainTarget=U[active.."Unit"];add(i,v,plainTarget,nil,mod)
                else add(i,v,"mouseover","WoW",mod) end
            elseif v and not blocked and worldBinding(mod,i) then
                add(i,v,unit,nil,mod)
            elseif v and not extra and (blocked or i<=2) then
                add(i,v,unit,blocked and L("Ziel ?","Target ?") or "WoW",mod)
            end
        end
        if db.world and db.wheel then
            local side,why=disposition("mouseover",true,mod)
            local selfWheel=why=="self"
            local matches=side and (not hover or selfWheel or safeRead(UnitIsUnit,"mouseover",hover))
            local source=selfWheel and side or group
            for i=6,7 do
                local v=db.bindings[source][mod..buttons[i]]
                if v and matches and source==side and worldBinding(mod,i) then
                    wheelSelected=usesSelection(why);wheelSelf=selfWheel
                    add(i,v,selfWheel and "player" or wheelSelected and "target" or "mouseover",nil,mod)
                elseif v and hover then
                    -- Show the assignment but never claim that a wheel
                    -- event will reach a portrait without client mouseover.
                    add(i,v,u,L("Rad ?","Wheel ?"),mod)
                end
            end
        end
        if db.world and not blocked and not extra and #buttons>7 then
            local side,why=disposition("mouseover",true,mod)
            if side==group and (not hover or why=="self" or safeRead(UnitIsUnit,"mouseover",hover)) then
                for i=8,#buttons do
                    local v=db.bindings[side][mod..buttons[i]]
                    if v and worldBinding(mod,i) then
                        add(i,v,why=="self" and "player" or usesSelection(why) and "target" or "mouseover",nil,mod)
                    end
                end
            end
        end
        return n>before
    end
    collect(p,false)
    local primary=n
    local suggested
    if p=="" and not blocked and (active==0 or hover) and d.debug then
        for i=2,#mods do
            local mod=mods[i]
            if not selfMode(mod) then
                local bindings=db.bindings[group]
                local wheel=bindings[mod.."WheelUp"] or bindings[mod.."WheelDown"]
                if (active==0 or wheel) and collect(mod,true) then suggested=mod;break end
            end
        end
    end
    if n==0 then return hide(L("Keine sichtbaren Belegungen","No visible bindings")) end
    local note=kind=="self" and selfMenu.text:GetText() or (p~="" and pretty(p) or "")
    if suggested then note=pretty(suggested) end
    local function append(s) note=note..(note~="" and " · " or "")..s end
    if hover and wheelSelf then append(L("Rad: Selbst","Wheel: Self")) end
    if hover and wheelSelected then append(L("Rad: Ziel","Wheel: Target")) end
    if needsSelect and not suggested then append(L("Erst wählen","Select first"))
    elseif plainTarget=="mouseover" and not suggested then append(L("Mausziel","Mouseover"))
    elseif plainTarget=="target" and not suggested then append(L("Gewähltes Ziel","Selected target"))
    elseif blocked then append(L("Ziel prüfen","Check target"))
    elseif selected then append(L("Gewähltes Ziel","Selected target"))
    elseif not hover and kind=="harm" then append(L("Mausziel","Mouseover")) end
    local attached=ext and ext.active and ((hover and ext.context=="portrait"
        and (ext.unit==hover or safeRead(UnitIsUnit,ext.unit,hover))) or
        (not hover and ext.context~="portrait" and worldTooltip()~=nil))
    hint.attached=not d.separate and attached or false
    hint.context=hover and "portrait" or "world"
    hint.count=n;hint.available=active
    local width=hint.attached and ext.width or 0
    local w,h=hint:layout(d,n,d.debug and note or "",width,UIParent:GetWidth()-10,suggested and primary or nil)
    local inside=hint.attached and (ext.inset or 0)>0
    hint.edge:SetShown(not inside);hint.inside:SetShown(not inside)
    U.color(hint.edge,hint.attached and U.brass or group=="friendly" and U.green or U.red)
    placeHints(w,h)
    hint:Show()
    hint.hiddenReason=nil
    hint.last=hint.context.." "..group.."  "..n.." "..L("Symbole","icons").."  "..active.." "..L("aktiv","active").."  "..note
        .."  "..(hint.attached and L("im Tooltip","attached") or L("separat","separate"))
    if hover then
        hint.last=hint.last.."  wheel="..flag(db.world and db.wheel)
            .."  mouseMatch="..flag(safeRead(UnitIsUnit,"mouseover",hover))
    end
end
-- EasyTooltip asks for the first measurement before drawing the unit.
-- Reflow only when the final inner width differs from the initial estimate.
U.refreshHints=hintsForUnit
function U.alignHints()
    if not hint.attached or not hint:IsShown() then return end
    local ext=toolip()
    if not ext or not ext.width then return end
    if math.abs(hint:GetWidth()-ext.width)>.5 then hintsForUnit();return end
    hint.edge:SetShown(ext.inset==0);hint.inside:SetShown(ext.inset==0)
    placeHints(hint:GetWidth(),hint:GetHeight())
end
function U.startPractice()
    if observing then stopDebug("switch") end
    debugToggle(true)
    if not practice then
        practice=CreateFrame("Frame",nil,UIParent)
        practice:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",-32,-116)
        practice:SetSize(362,188);practice:SetFrameStrata("TOOLTIP");practice:EnableMouse(false);U.skin(practice)
        U.label(practice,L("EasyCast   ·   Zauber aktiv!","EasyCast   ·   Live spells!"),14,12,230,U.gold)
        practice.timer=U.small(practice,"",247,14,100,U.gold,"RIGHT")
        U.line(practice,14,34,334,1,U.brass)
        local tasks={
            L("1  Eigenes Porträt: Links, dann Rechts.","1  Your portrait: left, then right click."),
            L("2  Lebensbalken: beide Klicks wiederholen.","2  Repeat both clicks on your health bar."),
            L("3  Zaubersymbole auf beiden vergleichen.","3  Compare spell icons on both areas."),
            L("4  Wenn belegt: Rad auf beiden testen.","4  If bound, try the wheel on both."),
            "",
            L("/ec report  ·  beenden und Bericht öffnen","/ec report  ·  stop and open report")}
        for i,v in ipairs(tasks) do
            local row=U.small(practice,v,14,46+22*(i-1),336,i==6 and U.gold or U.ivory)
            if i==5 then practice.world=row end
        end
    end
    practice.world:SetText(db.world and db.modifiedClicks and L("5  Welt: belegte Zusatztaste + Links/Rechts.","5  World: bound modifier + left/right.")
        or L("5  Welt L/R + Taste ist aus. Kamera testen.","5  World L/R + key is off. Test camera."))
    practice:Show()
end
local function open()
    if menu:IsShown() then menu:Hide() else menu:Show();paint() end
end
local function cleanupTrials()
    if lookOwner then watchLook() end
    if trialCleanup and not (observing and capture.trial) and not InCombatLockdown() then releaseTrial() end
end
function U.initProfile()
    db=U.profile()
    -- Older profiles used missing fields for disabled controls.
    -- Only a fresh character should start with these routes enabled.
    if next(db)==nil then
        db.world=true;db.middle=true;db.portraitsOff=false;db.hideTips=false
        db.selectedFriendly=false;db.selectedEnemy=true;db.selfModifier="ALT-"
        db.modifiedClicks=true;db.wheel=true
        U.quickAllies(db)
        db.combatFriendly=4;db.combatTaps=4
    end
    if db.selectedFriendly==nil then db.selectedFriendly=false end
    if db.cursorTip==nil then db.cursorTip=true end
    if not corners[db.tipSide] then db.tipSide=nil end
    db.tipX=math.max(0,math.min(240,tonumber(db.tipX) or 16))
    db.tipY=math.max(0,math.min(240,tonumber(db.tipY) or 20))
    if db.selfModifier~="SHIFT-" and db.selfModifier~="CTRL-" and db.selfModifier~="ALT-" then db.selfModifier="none" end
    if db.overrideModifier~="SHIFT-" and db.overrideModifier~="ALT-" and db.overrideModifier~="none" then db.overrideModifier="CTRL-" end
    db.bindings=db.bindings or {}
    db.bindings.friendly=db.bindings.friendly or {}
    db.bindings.hostile=db.bindings.hostile or {}
    grid=U.keyRows(db,buttons,input,labels,mods)
    U.tapSetup(db,actionFor,function()
        return not worldOK or primaryPaused or trialCleanup or (observing and capture.trial)
    end)
    -- Older profiles could store a modified click but opt out of every
    -- such world route. Migrate once. Subsequent explicit choices win.
    if not db.clickSetup then
        db.clickSetup=true
        for k=2,#mods do
            for _,side in ipairs({"friendly","hostile"}) do
                local entries=db.bindings[side]
                if entries[mods[k].."LeftButton"] or entries[mods[k].."RightButton"] then db.modifiedClicks=true end
            end
        end
        if db.modifiedClicks==nil then db.modifiedClicks=true end
    end
end
U.login(function()
    U.initProfile()
    local function makeSecure(name,unit)
        local b=CreateFrame("Button",name,UIParent,"SecureActionButtonTemplate")
        b:SetPoint("TOPLEFT");b:SetSize(1,1);b:EnableMouse(false)
        b:SetAttribute("unit",unit)
        b:SetAttribute("useOnKeyDown",false)
        b:RegisterForClicks("AnyDown","AnyUp")
        function b:ReportInput(phase,button,mod,choice,id)
            if not observing then return end
            record("EC · "..button.." · "..choice.."  "..phase.." binding="..mod.." held="..(self:GetAttribute("ec-held") or "?")
                .." unit="..(usesSelection(choice) and "target" or unit).." spell="..((id=="macro" or id=="pet") and id or num(id)),phase~="DOWN")
        end
        return b
    end
    local function prepare(b)
        if RegisterAttributeDriver then pcall(RegisterAttributeDriver,b,"ec-held",heldDriver) end
        return pcall(SecureHandlerWrapScript,b,"OnClick",b,worldGuard)
    end
    worldOK=SetOverrideBindingClick and ClearOverrideBindings and SecureHandlerWrapScript
        and UnitPlayerOrPetInParty and UnitPlayerOrPetInRaid and true or false
    for index,p in ipairs(mods) do
        local suffix=index==1 and "" or tostring(index)
        local b=makeSecure("EasyCastForeverMouseover"..suffix,"mouseover")
        b:SetAttribute("ecmod",p=="" and "none" or p:lower())
        worldButtons[p]=b
        if worldOK then worldOK=prepare(b) end
    end
    world=worldButtons[""]
    selfButton=makeSecure("EasyCastForeverSelf","player")
    if worldOK then worldOK=prepare(selfButton) end
    if not worldOK then db.world=false end
    local function refreshSpells()
        U.refreshActions(db)
        pcall(U.book.refresh)
        assignAll()
        if menu then paint() end
    end
    refreshSpells()
    syncWorld()
    makeMenu();makeHints()
    local tick=CreateFrame("Frame")
    syncPortraits()
    local ht,bookDirty,checkKeys,actionsDirty=0,false,false,false
    for _,event in ipairs({"UPDATE_BINDINGS","SPELLS_CHANGED","SPELL_TEXT_UPDATE","PLAYER_ENTERING_WORLD","GROUP_ROSTER_UPDATE","UNIT_PET","PLAYER_REGEN_ENABLED","EDIT_MODE_LAYOUTS_UPDATED","PET_BAR_UPDATE","UPDATE_MACROS"}) do
        pcall(tick.RegisterEvent,tick,event)
    end
    tick:RegisterEvent("PLAYER_TARGET_CHANGED")
    tick:SetScript("OnEvent",function(_,event)
        if event=="UPDATE_BINDINGS" then checkKeys=true;return end
        if event=="UNIT_PET" or event=="PET_BAR_UPDATE" or event=="UPDATE_MACROS" then
            actionsDirty=true
            if event~="UNIT_PET" then return end
        end
        if event=="PLAYER_TARGET_CHANGED" then targetPending=true;return end
        if event=="MODIFIER_STATE_CHANGED" then
            if overrideHeld() then
                hint:Hide()
                if not InCombatLockdown() then U.tapCancel() end
            end
            ht=.055
            pcall(samplePrimary);return
        end
        if event=="SPELLS_CHANGED" or event=="SPELL_TEXT_UPDATE" or event=="PLAYER_ENTERING_WORLD" then bookDirty=true end
        pending=true
    end)
    local function profileChanged()
        nativeModes={};pending=true
    end
    if hooksecurefunc and C_ClickBindings then
        for _,k in ipairs({"SetProfileByInfo","ResetCurrentProfile"}) do
            if C_ClickBindings[k] then pcall(hooksecurefunc,C_ClickBindings,k,profileChanged) end
        end
    end
    pcall(tick.RegisterEvent,tick,"MODIFIER_STATE_CHANGED")
    if hooksecurefunc and CompactPartyFrame_Generate then
        hooksecurefunc("CompactPartyFrame_Generate",function() pending=true end)
    end
    tick:SetScript("OnUpdate",function(_,dt)
        cleanupTrials()
        U.tapTick()
        if checkKeys and worldOK and not InCombatLockdown() then
            checkKeys=false
            -- Ignore notifications for our own overrides.
            for k,old in pairs(grid.base) do
                local base=GetBindingAction(k,false)
                if U.private(base) or base~=old then syncWorld();break end
            end
        end
        if restorePending and not InCombatLockdown() then
            closePad()
            restorePending=false
            primaryPaused=false
            syncWorld()
            pending=true
            U.say(L("EasyCast wieder aktiv.","EasyCast resumed."))
        end
        if actionsDirty and not InCombatLockdown() then
            actionsDirty=false
            if not bookDirty and U.refreshActions(db) then
                assignAll()
                syncWorld();paint();pending=true
            end
        end
        if pending and not InCombatLockdown() then
            if bookDirty then bookDirty=false;refreshSpells();syncWorld() end
            syncPortraits()
        elseif targetPending and not InCombatLockdown() then
            targetPending=false
            syncPortrait(TargetFrame)
        end
        ht=ht+dt
        -- Native tooltips may be repopulated without an OnShow. Remove the
        -- previous grid on the first frame instead of waiting for a scan.
        if hint:IsShown() and hintsBlocked() then hint.attached=false;hint:Hide() end
        if db.cursorTip and db.tipSide then pcall(placeWorldTip) end
        if ht>=.055 then
            ht=0
            if not (db.cursorTip and db.tipSide) then pcall(placeWorldTip) end
            local ok,err=pcall(hintsForUnit)
            if not ok then
                hint.failure=not U.private(err) and tostring(err) or "Restricted hover";hint:Hide()
            elseif hint:IsShown() then hint.failure=nil end
        end
    end)
    U.mini(db,"EasyCast",icon,3.54,open,L("Zauberbelegung","Spell bindings"))
    U.commands("EASYCASTFOREVER","ec",function(msg)
        if msg=="primary" or msg=="pad" then
            local usePad=msg=="pad"
            if observing and (not capture.primary or capture.primary.pad~=usePad) then stopDebug("switch") end
            debugToggle(true,false,true,usePad)
        elseif msg=="back" then
            local t=observing and capture.primary
            if not t then return U.say(L("Zuerst /ec primary starten.","Start /ec primary first.")) end
            if next(t.held) then return U.say(L("Erst die Maustasten loslassen.","Release the mouse buttons first.")) end
            if t.step>1 then
                t.step=t.step-1
                record("UNDO STEP "..t.step)
                drawGuide(t)
            end
        elseif msg=="right" or msg=="rightcast" or msg=="rightdrag" or msg=="rightlook" or msg=="gestures" or msg=="flick" or msg=="gate" or msg=="gatecast" or msg=="gatecancel" then startTrial(msg)
        elseif msg=="combat" then U.fightCommand()
        elseif msg=="enemy" then
            if observing then stopDebug("switch") end
            enemyPanel=enemyPanel or makeEnemyPanel()
            debugToggle(true)
            capture.enemy={nextSample=0}
            record("ENEMY targetFrame=portrait route, not a confirmed cast. Range, cooldown and usable refer to selected target.")
            enemyPanel:Show()
            if not pcall(enemyTick) then record("ENEMY initial sample unavailable") end
        elseif msg=="cursor" then
            if observing then stopDebug("switch") end
            cursorPanel=cursorPanel or makeCursorPanel()
            debugToggle(true)
            capture.cursor={}
            record("CURSOR "..cursorSettings())
            record("STEP is the requested location, not proof of identity. UI is the cursor payload type.")
            local ok,accepted=pcall(observer.RegisterEvent,observer,"CURSOR_CHANGED")
            if not ok or accepted==false then record("Unavailable: CURSOR_CHANGED") end
            cursorStep(capture.cursor,1);cursorPanel:Show();cursorTick(capture.cursor);reportState(true)
        elseif msg=="mouse" then
            if observing and (capture.cursor or capture.enemy) then stopDebug("switch") end
            if observing and capture.primary then stopDebug("switch") end
            if observing and not capture.mouseView then
                probe=probe or makeProbe();probe:Show()
                capture.mouseView=true
                reportState(true)
            else debugToggle(true,true) end
        elseif msg=="mark" then
            if not observing then return U.say(L("Zuerst /ec mouse starten.","Start /ec mouse first.")) end
            capture.marks=capture.marks+1
            local x,y=GetCursorPosition()
            local pos=""
            if not U.private(x) and not U.private(y) and type(x)=="number" and type(y)=="number" then
                pos=string.format(" xy=%.0f,%.0f",x,y)
            end
            record("MARK "..capture.marks..pos)
            reportState(true)
            U.say(L("Markierung ","Marker ")..capture.marks)
        elseif msg=="test" then U.startPractice()
        elseif msg=="debug" then debugToggle(false)
        elseif msg=="trace" or msg=="record on" then
            if not observing then debugToggle(true) end
        elseif msg=="trace stop" or msg=="record off" then stopDebug("manual")
        elseif msg=="report" then stopDebug("report");showReport()
        elseif msg:match("^key ") then
            menu:Show();showTab(1);grid.add(msg:sub(5))
        elseif msg=="style" or msg=="hints" or msg=="tips" then menu:Show();showTab(3);paint()
        elseif msg=="hover" then
            if hint.hiddenReason then U.say(L("Ausgeblendet · ","Hidden · ")..hint.hiddenReason) end
            U.say(hint.failure or hint.last or L("Noch kein Hinweis","No hint recorded yet"))
            if hint.last then
                local inputs={}
                for i=1,hint.count do
                    local c=hints[i]
                    inputs[i]=c.binding.."="..(c.inactive or c.reason~="" and c.reason or c.recipient)
                        ..(c.advice and " ("..c.advice..")" or "")
                end
                U.say(table.concat(inputs,"  "))
            end
            if db.combatTaps~=1 or db.combatFriendly~=1 or db.leftTap~=0 or db.rightTap then U.reportCombat(db) end
            if db.leftTap~=0 or db.allyLeftTap~=0 then U.say("Left tap · "..(U.leftActive and "armed" or U.leftResult or "idle")) end
            if db.rightTap or db.allyRightTap~=0 then U.say("Right tap · "..(U.tapResult or "idle")) end
            local et=_G.EasyThreatForeverUI
            if et and et.Status then U.say(et.Status()) end
        elseif msg=="options" or msg=="bindings" then
            menu:Show();showTab(msg=="options" and 2 or 1);paint()
        elseif msg=="reset" then U.reset()
        else open() end
    end)
    U.say(version.." · /ec    /ec test    /ec enemy    /ec cursor    /ec report")
end)
