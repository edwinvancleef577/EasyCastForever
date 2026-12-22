local _,U=...
local L=U.L
local mods={"","SHIFT-","CTRL-","ALT-","CTRL-SHIFT-","ALT-SHIFT-","ALT-CTRL-","ALT-CTRL-SHIFT-"}
local buttons={"LeftButton","RightButton","MiddleButton","Button4","Button5","WheelUp","WheelDown"}
local input={"BUTTON1","BUTTON2","BUTTON3","BUTTON4","BUTTON5","MOUSEWHEELUP","MOUSEWHEELDOWN"}
local labels={L("Links","Left"),L("Rechts","Right"),L("Mitte","Middle"),L("Maus 4","Mouse 4"),L("Maus 5","Mouse 5"),L("Rad hoch","Wheel up"),L("Rad runter","Wheel down")}
local primaryMode,wheelMode,enemyMode,friendlyMode,tipMode
local bindingsPage,optionsPage,showTab,foreverStatus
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
local function usesSelection(kind)
    return (kind=="harm" and db.selectedEnemy) or (kind=="help" and db.selectedFriendly)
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
        or button=="Button5" and "5" or button=="WheelUp" and "6" or button=="WheelDown" and "7"
    if not index then return false end
    local wheel=index=="6" or index=="7"
    local key="ecpress-"..button
    local mod=self:GetAttribute("ecmod")
    local held=self:GetAttribute("ec-held")
    local side,why
    if not mod or (mod=="none" and (index=="1" or index=="2")) then return false end
    -- The client can fall back to an unmodified wheel binding when
    -- an unassigned modifier is held. Do not send a different spell.
    if wheel and mod=="none" and held and held~="none" then why="modifier-unbound"
    elseif self:GetAttribute("unit")=="player" then
        if UnitIsDead("player") or UnitIsGhost("player") then why="dead"
        else side="self" end
    elseif not UnitExists("mouseover") then why="no-unit"
    elseif PlayerCanAttack("mouseover") then
        if self:GetAttribute("ec-selected") and not (UnitExists("target") and PlayerCanAttack("target")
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
    local spell=route and self:GetAttribute("*spell-"..route)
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
    if i<=2 then return db.modifiedClicks and p and p~="" end
    if i>=6 then return db.wheel end
    return i>=4 or db.middle
end
local function setAction(b,route,id)
    b:SetAttribute("*type-"..route,id and "spell" or nil)
    b:SetAttribute("*spell-"..route,id)
end
local function assign(p,i)
    local k=p..buttons[i]
    local friendly=resolved(db.bindings.friendly[k])
    setAction(worldButtons[p],"help"..i,friendly)
    setAction(worldButtons[p],"harm"..i,resolved(db.bindings.hostile[k]))
end
local function worldBinding(p,i)
    if primaryPaused or not (worldOK and db.world and worldKey(i,p)) then return end
    local k=p..buttons[i]
    if selfMode(p) then
        if db.bindings.friendly[k] then return selfButton end
    elseif db.bindings.friendly[k] or db.bindings.hostile[k] then return worldButtons[p] end
end
local function syncWorld()
    if not worldOK then return end
    ClearOverrideBindings(world)
    local own=db.selfModifier
    selfButton:SetAttribute("ecmod",own~="none" and own:lower() or nil)
    for i=1,7 do
        selfButton:SetAttribute("ecpress-"..buttons[i],nil)
        local id=own~="none" and worldButtons[own]:GetAttribute("*spell-help"..i) or nil
        setAction(selfButton,"self"..i,id)
    end
    for _,p in ipairs(mods) do
        local wb=worldButtons[p]
        wb:SetAttribute("ec-selected",db.selectedEnemy or nil)
        wb:SetAttribute("ec-selected-help",db.selectedFriendly or nil)
        for i=1,7 do
            wb:SetAttribute("*unit-harm"..i,db.selectedEnemy and "target" or "mouseover")
            wb:SetAttribute("*unit-help"..i,db.selectedFriendly and "target" or "mouseover")
            worldButtons[p]:SetAttribute("ecpress-"..buttons[i],nil)
            local dest=worldBinding(p,i)
            if dest then SetOverrideBindingClick(world,false,p..input[i],dest:GetName(),buttons[i]) end
        end
    end
end
local function glyph(i)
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
local function syncPrimary(b,owned,p,i)
    local key=p.."type"..i
    local current=b:GetAttribute(key)
    if owned[key] and current~="" then owned[key]=nil end
    local active=owned[p.."helpbutton"..i] or owned[p.."harmbutton"..i]
    local mask=active and nativeModes[key]~=nil and nativeModes[key]==Enum.ClickBindingType.None
    if mask and not owned[key] then
        local interaction=b:GetAttribute(p,"type",tostring(i))
        if interaction=="target" or interaction=="menu" or interaction=="togglemenu" then
            -- Some unit buttons set the exact key rather than *type1/2.
            -- Save that value so disabling EC restores the original action.
            owned[key]={previous=current}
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
    for _,mod in ipairs(mods) do
        local p=mod:lower()
        for i=1,5 do
            local button=buttons[i]
            for _,kind in ipairs({"help","harm"}) do
                local group=kind=="help" and "friendly" or "hostile"
                local v=not primaryPaused and not db.portraitsOff and db.bindings[group][mod..button]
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
                        if b:GetAttribute(action)~="spell" then b:SetAttribute(action,"spell") end
                        if not owned[key] then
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
            if i<=2 then syncPrimary(b,owned,p,i) end
        end
    end
end
local function syncPortraits()
    pending=true
    if InCombatLockdown() then return end
    pcall(samplePrimary)
    pending=false;targetPending=false
    syncPortrait(PlayerFrame);syncPortrait(TargetFrame);syncPortrait(PetFrame)
    if primaryPaused or db.portraitsOff then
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
        if f.IsMouseClickEnabled and f:IsMouseClickEnabled() then return end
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
        if isWorld and db.selectedEnemy and (not UnitExists("target") or not UnitCanAttack("player","target")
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
local version="0.3.7"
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
    if action=="CLICK EasyCastForeverProbeRight:RightButton" then return "EC-probe" end
    if action=="CLICK "..worldButtons[p]:GetName()..":"..buttons[i] then return "EC-world" end
    if action=="CLICK "..selfButton:GetName()..":"..buttons[i] then return "EC-self" end
    return "other"
end
local function bindingLine(p,i)
    local k=p..buttons[i]
    local friendly=worldButtons[p]:GetAttribute("*spell-help"..i)
    local hostile=worldButtons[p]:GetAttribute("*spell-harm"..i)
    local own=selfButton:GetAttribute("*spell-self"..i)
    local want=worldBinding(p,i)
    return k.."  help="..num(friendly).." harm="..num(hostile)
        .." self="..(selfMode(p) and num(own) or "off")
        .." want="..(want==worldButtons[p] and "EC-world" or want==selfButton and "EC-self" or "-").." active="..bindingState(p,i)
end
local function setupLog()
    local meta=C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local toc=safeRead(meta,"EasyCastForever","Version")
    if type(toc)~="string" or not toc:match("^%d+%.%d+%.%d+[%w%.%-]*$") then toc="?" end
    local header={"EasyCast Forever  Lua="..version.."  TOC="..toc,
        mode.text:GetText().."  "..selfMenu.text:GetText().."  "..togglePortraits.text:GetText().."  secure="..flag(worldOK),
        "Modified L/R="..flag(not not db.modifiedClicks).." Wheel="..flag(not not db.wheel).." Selected enemy="..flag(not not db.selectedEnemy).." Selected friendly="..flag(not not db.selectedFriendly),
        "FRAME: native 0=none 1=spell 2=macro 3=interaction 4=pet. mask=1: EC handles unbound primary.",
        "Bindings: spell IDs, '-' = none, active = current WoW binding",
        "Mouse = observed input; EC = secure button; SENT/START/SUCCEEDED = client events"}
    for _,p in ipairs(mods) do
        for i=1,7 do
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
    elseif i<3 and p=="" then status=L("Welt: WoW ohne Zusatz","World: native without modifier")
    elseif i<3 and not worldKey(i,p) then status=L("Welt L/R + Taste aus","World L/R + key off")
    elseif not db.world or not worldKey(i,p) then status=L("Welt aus","World off")
    elseif selfMode(p) and not db.bindings.friendly[p..button] then
        status=L("Selbstzauber unbelegt","No self-cast binding")
    end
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
-- Explicit one-shot diagnostics. /ec right is always inert. Only /ec
-- rightcast can arm the dedicated action; never write a permanent binding.
local trialButton,trialPanel,trialCleanup
-- Sample the gesture under the actual BUTTON2 override. This telemetry
-- never drives a cast. The earlier /ec primary baseline had no override.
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
        .." afterDeg="..rounded(turnDegrees(g.start.facing,safeRead(GetPlayerFacing))))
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
    trialButton:SetAttribute("ec-down",nil)
    setAction(trialButton,"ecprobe",nil)
    trialCleanup=false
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
            self:SetAttribute("ec-down",nil)
            self:ClearBindings()
        end
    ]])
    RegisterStateDriver(b,"eccombat","[combat] yes; no")
    if b:GetAttribute("state-eccombat")~="no" then return end
    function b:ReadTrial(down,hostile,dispatch)
        local t=observing and capture.trial
        if not t then return end
        record("PROBE secure "..(down and "DOWN" or "UP").." hostile="..flag(hostile))
        if t.drag then pcall(dragSample,t,down and "down" or "up") end
        if down then t.down=true else
            t.up=true
            if t.id then
                record("PROBE "..(dispatch and "dispatch" or "cancel").." unit=target spell="..t.id)
            end
        end
    end
    SecureHandlerWrapScript(b,"OnClick",b,[[
        if button~="RightButton" then return false end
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
        self:CallMethod("ReadTrial",false,hostile,dispatch or false)
        if dispatch then return "ecprobe" end
        return false
    ]])
    trialButton=b
    return true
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
local function cueTrial(t)
    local cue=trialPanel.cue
    local x,y=GetCursorPosition()
    local scale=UIParent:GetEffectiveScale()
    cue:ClearAllPoints()
    cue:SetPoint("CENTER",UIParent,"BOTTOMLEFT",x/scale,y/scale+(y/scale>80 and -52 or 52))
    local seconds=math.max(1,math.ceil(math.min(4-t.life,15-t.age)))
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
local function trialTick(t,dt)
    if t.up or t.released then
        if not t.id and not t.drag then return "click" end
        if not t.tail then
            t.tail=0;releaseTrial()
            record("PROBE after click; observing client events only")
        end
        t.tail=t.tail+dt
        if t.tail>=(t.drag and .3 or 6) then return t.drag and "drag" or "click" end
        return
    end
    if InCombatLockdown() then return "combat" end
    t.age=t.age+dt
    if t.age>=15 then return "timeout" end
    local ready,reason=trialReady(t.drag)
    if t.drag and t.gesture then dragSample(t,"frame") end
    if t.armed then
        t.life=t.life+dt
        if t.life>=4 then return "expired" end
        if not ready and (t.id or not (t.down or t.pressed)) then
            -- Disarm immediately on a pre-click hover gap. Never re-arm on
            -- a held/released button, never restart either timeout.
            if reason=="hover-lost" and not (t.down or t.pressed)
                and not IsMouseButtonDown("RightButton") and not IsMouseButtonDown("LeftButton") then
                releaseTrial(true)
                t.armed=false;t.hover=0;t.seconds=nil;t.waiting=true
                trialPanel.step:SetText(L("Pause: wieder auf denselben Gegner zeigen.","Paused: hover the same enemy again."))
                record("PROBE hover-lost before click; released, waiting for same target")
                return
            end
            return reason
        end
        if t.drag and IsMouseButtonDown("LeftButton") then return "both" end
        if t.id then
            if IsMouseButtonDown("LeftButton") then return "both" end
            if not db.world or resolved(db.bindings.hostile.RightButton)~=t.id then return "binding-changed" end
            if t.down or t.pressed then
                t.held=t.held+dt
                local x,y=GetCursorPosition()
                if t.held>.4 or (x-t.x)^2+(y-t.y)^2>36 then return "hold-or-drag" end
            else t.x,t.y=GetCursorPosition() end
        end
        cueTrial(t)
        return
    end
    local free=not IsMouseButtonDown("LeftButton") and not IsMouseButtonDown("RightButton")
    if t.pressed or t.down or (t.waiting and not free) then return "early-press" end
    t.hover=ready and free and (t.hover+math.min(dt,.1)) or 0
    if t.hover<.35 then return end
    if trialButton:GetAttribute("state-eccombat")~="no" then return "combat-state" end
    if GetBindingAction("BUTTON2",true)~="TURNORACTION" then return "occupied" end
    if t.id then
        if not db.world or resolved(db.bindings.hostile.RightButton)~=t.id then return "binding-changed" end
        if safeRead(C_Spell and C_Spell.IsSpellInRange,t.id,"target")==false then return "out-of-range" end
        t.x,t.y=GetCursorPosition();t.held=0
    end
    trialCleanup=true
    setAction(trialButton,"ecprobe",t.id)
    trialButton:SetAttribute("ec-down",nil)
    trialButton:SetAttribute("ec-live",t.id and true or nil)
    SetOverrideBindingClick(trialButton,false,"BUTTON2",trialButton:GetName(),"RightButton")
    local expected="CLICK "..trialButton:GetName()..":RightButton"
    if GetBindingAction("BUTTON2",true)~=expected then return "binding-rejected" end
    t.armed=true;t.waiting=false
    record("PROBE armed BUTTON2 verified; "..(t.id and ("spell="..t.id) or "no action"))
    trialPanel.step:SetText(t.drag and L("JETZT rechts halten, ziehen, loslassen.","NOW hold right, drag and release.")
        or L("JETZT einmal rechts auf die Figur klicken.","NOW right-click the model once."))
    cueTrial(t)
end
local function stopDebug(reason)
    if not observing then return end
    if capture.trial then
        local t=capture.trial
        releaseTrial()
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
    if capture.trial then
        local t=capture.trial
        if t.drag and event=="PLAYER_STARTED_LOOKING" then t.look=true end
        if t.drag and event=="PLAYER_STARTED_TURNING" then t.turn=true end
        if not ((t.id or t.drag) and (t.up or t.released)) then
            if event=="PLAYER_REGEN_DISABLED" then stopDebug("combat");return end
            if event=="PLAYER_TARGET_CHANGED" then stopDebug("target-changed");return end
        end
        if (event=="GLOBAL_MOUSE_DOWN" or event=="GLOBAL_MOUSE_UP") and not U.private(unit) and unit=="RightButton" then
            if not t.tail then
                if event=="GLOBAL_MOUSE_DOWN" then t.pressed=true else t.released=true end
                if t.drag and t.armed then pcall(dragSample,t,t.pressed and not t.released and "down" or "up") end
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
local function startTrial(live,drag)
    if observing then stopDebug("switch") end
    if U.lock() then return end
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
        U.small(f,L("Max. 15 s · danach /ec report","Max 15 s · then /ec report"),13,116,380,U.gold)
        f:Hide();trialPanel=f
    end
    if not drag and not (UnitExists("target") and UnitCanAttack("player","target") and not UnitIsDeadOrGhost("target")) then
        return U.say(L("Lebenden Gegner wählen, dann ","Select a living enemy, then ")..(live and "/ec rightcast" or "/ec right"))
    end
    debugToggle(true)
    capture.trial={age=0,life=0,hover=0,id=id,drag=drag}
    trialPanel.note:SetText(drag and L("Maus ca. 1 s seitlich bewegen. Dreht sich die Figur?",
        "Move sideways for 1 s. Does the character turn?")
        or L("Erst bei JETZT klicken. Nicht ziehen. Kamera kurz belegt.",
            "Wait for NOW. Do not drag. Camera briefly reserved."))
    trialPanel.title:SetText(drag and L("EasyCast   ·   Ziehen ohne Zauber","EasyCast   ·   Drag without a spell") or id and (L("ECHTER ZAUBER: ","LIVE CAST: ")..(U.spell(id) or tostring(id)).." ("..id..")")
        or L("EasyCast   ·   Ein Rechtsklick ohne Zauber","EasyCast   ·   One right-click without a spell"))
    record(drag and "PROBE right drag; ground only; no action" or "PROBE one right click; "..(id and ("LIVE spell="..id) or "no spell").."; selected hostile only; outside combat")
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
    trialPanel.step:SetText(drag and L("Auf leeren Boden zeigen und warten.","Hover empty ground and wait.")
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
    if field(info,"getterName")~="GetWorldCursor" then return end
    local kind=field(field(info,"tooltipData"),"type")
    if kind~=(Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit or 2) then return end
    return info
end
local function placeWorldTip()
    if not db.cursorTip and not movedInfo then return end
    local info=worldTooltip()
    local t=GameTooltip
    if not info then movedInfo=nil;return end
    if not db.cursorTip then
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
    if db.cursorTip and movedInfo and GameTooltip:IsShown() then
        -- Prefer the opposite side of the cursor; flip near screen edges.
        local t=GameTooltip
        local ratio=(safeRead(t.GetEffectiveScale,t) or scale)/scale
        local low,high=safeRead(t.GetBottom,t),safeRead(t.GetTop,t)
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
    counter:SetText(count..L(" / 14 belegt"," / 14 bound"))
    U.active(primaryMode,db.modifiedClicks and db.world)
    U.active(wheelMode,db.wheel and db.world)
    primaryMode.text:SetText(L("Welt L/R + Taste: ","World L/R + key: ")..(db.modifiedClicks and L("An","On") or L("Aus","Off")))
    wheelMode.text:SetText(db.wheel and L("Mausrad: An","Wheel: On") or L("Mausrad: Aus","Wheel: Off"))
    friendlyMode.text:SetText(db.selectedFriendly and L("Freundlich: Auswahl","Friendly: Target") or L("Freundlich: Direkt","Friendly: Direct"))
    tipMode.text:SetText(db.cursorTip and L("WoW-Tooltip: Maus","WoW tooltip: Cursor") or L("WoW-Tooltip: Standard","WoW tooltip: Default"))
    U.active(tipMode,db.cursorTip);updateForeverStatus()
    enemyMode.text:SetText(db.selectedEnemy and L("Feind: Auswahl","Enemy: Target") or L("Feind: Direkt","Enemy: Direct"))
    for _,b in ipairs(keys) do
        U.active(b,(b.mod=="" and mi==1) or (b.mod~="" and mods[mi]:find(b.mod,1,true)~=nil))
    end
    U.active(mode,db.world);U.active(togglePortraits,not db.portraitsOff);U.active(toggleTips,not db.hideTips)
    for i,k in ipairs(selfKeys) do
        if k==db.selfModifier then selfMenu.text:SetText(L("Selbstzauber: ","Self-cast: ")..selfLabels[i]) end
    end
    U.active(selfMenu,db.world and db.selfModifier~="none")
    mode.text:SetText(not db.world and L("Welt: Aus","World: Off")
        or db.middle and L("Welt: An","World: On") or L("Welt 4/5: An","World 4/5: On"))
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
    assign(p,i)
    syncWorld()
    notice:SetText((restore and L("Wiederhergestellt","Restored") or (v and L("Gespeichert","Saved") or L("Entfernt","Removed"))).."  ·  "..(group=="friendly" and L("Freundlich","Friendly") or L("Feindlich","Hostile")).."  ·  "..labels[i].."  ·  "..pretty(p))
    if i<=2 and v and not restore then
        if p=="" then notice:SetText(L("Links/Rechts ohne Zusatz: nur auf Porträts.","Plain left/right clicks: portraits only."))
        elseif not db.world or not db.modifiedClicks then
            notice:SetText(L("Für die Welt: Welt und Welt L/R + Taste einschalten.","For world casts enable World and World L/R + key."))
        end
    end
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
    local r=U.button(bindingsPage,"",x,y,213,40,nil,true)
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
    notice:SetText(nextKey=="" and L("Links/Rechts ohne Zusatz: nur auf Porträts.","Plain left/right clicks: portraits only.") or L("Aktiv im Editor: ","Editing: ")..pretty(nextKey))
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
    local tabs={}
    menu.minTabWidth=145;menu.maxTabWidth=145
    for i,label in ipairs({L("Belegung","Bindings"),L("Optionen","Options")}) do
        local x=63+(i-1)*150
        local function click() showTab(i);paint() end
        if PanelTopTabButtonMixin and PanelTemplates_SelectTab and PanelTemplates_DeselectTab then
            local ok,b=pcall(CreateFrame,"Button",nil,menu,"PanelTopTabButtonTemplate")
            if ok and b and b.Text and b.LeftActive then
                b:SetText(label);b:SetWidth(145);b:SetPoint("TOPLEFT",x,-32)
                b:SetScript("OnClick",click);b.ecTab=true;tabs[i]=b
            elseif ok and b then b:Hide() end
        end
        if not tabs[i] then tabs[i]=U.button(menu,label,x,34,145,27,click) end
    end
    U.line(menu,15,64,532,1,U.brass)
    showTab=function(index)
        bindingsPage:SetShown(index==1);optionsPage:SetShown(index==2)
        counter:SetShown(index==1)
        for i,b in ipairs(tabs) do
            if b.ecTab then
                if i==index then PanelTemplates_SelectTab(b) else PanelTemplates_DeselectTab(b) end
            else U.active(b,i==index) end
        end
    end
    U.label(bindingsPage,L("Zusatztasten","Modifiers"),17,60,104,U.gold)
    for i,k in ipairs({"","SHIFT","CTRL","ALT"}) do
        local b=U.button(bindingsPage,({L("Ohne","None"),"Shift",L("Strg","Ctrl"),"Alt"})[i],122+(i-1)*107,46,101,28,function() choose(k) end)
        b.mod=k;keys[i]=b
    end
    U.small(bindingsPage,L("MAUSTASTE","BUTTON"),17,91,100)
    U.label(bindingsPage,L("Freundlich","Friendly"),122,89,213,U.green)
    U.label(bindingsPage,L("Feindlich","Hostile"),342,89,202,U.red)
    for i,name in ipairs(labels) do
        local y=111+(i-1)*44
        U.icon(bindingsPage,glyph(i),14,y+6,28)
        U.label(bindingsPage,name,49,y+13,71)
        bindingCell("friendly",i,122,y);bindingCell("hostile",i,342,y)
    end
    U.small(bindingsPage,L("Zauber ablegen: höchster Rang · Shift beim Ablegen: Rang fixieren · Rechtsklick: löschen","Drop: highest rank · Shift-drop: lock rank · Right-click: clear"),16,426,532)
    U.line(bindingsPage,15,448,532,1,U.brass)
    notice=U.small(bindingsPage,L("Welt: Links/Rechts ohne Zusatz bleiben bei WoW.","World: plain left/right clicks stay with WoW."),16,464,395)
    revert=U.button(bindingsPage,L("Rückgängig","Undo"),428,457,119,25,function()
        if undo then change(undo.group,undo.p,undo.i,undo.old,true) end
    end)
    local function heading(label,y)
        U.label(optionsPage,label,17,y,528,U.gold)
    end
    heading(L("Eingaben","Controls"),48)
    heading(L("Zielwahl in der Spielwelt","World targeting"),148)
    U.small(optionsPage,L("Direkt: Mausziel. Auswahl: gewähltes Ziel derselben Art, auch wenn es ein anderes ist.",
        "Direct: mouseover. Target: selected unit of the same kind, even if different."),17,206,530)
    U.small(optionsPage,L("Freundlich: Gruppe und Begleiter. Auf Porträts zählt die angeklickte Einheit.",
        "Friendly: group and pets. Portrait clicks use the clicked unit."),17,225,530)
    heading(L("Tooltips","Tooltips"),251)
    heading(L("Selbstzauber","Self-cast"),341)
    foreverStatus=U.small(optionsPage,"",290,371,255,U.ivory)
    U.small(optionsPage,L("EasyCast: Taste halten und die freundliche Weltbelegung benutzen.",
        "EasyCast: hold the modifier and use its Friendly world binding."),17,397,530)
    U.small(optionsPage,L("Für den Heilcursor: Forever > Optionen > Kampf > Self Cast: None",
        "For the healing cursor: Forever > Options > Combat > Self Cast: None"),17,421,530,U.gold)
    U.small(optionsPage,L("Heilzauber per Taste wählen, dann mit dem Zielcursor auf die eigene Figur klicken.",
        "Press the heal key, then click your character with the targeting cursor."),17,441,530)
    U.small(optionsPage,L("EasyCast ändert diese Forever-Einstellung nicht.",
        "EasyCast leaves this Forever setting unchanged."),17,461,530)
    friendlyMode=U.button(optionsPage,"",17,171,256,27,function()
        if U.lock() then return end
        db.selectedFriendly=not db.selectedFriendly;syncWorld();paint()
    end)
    U.tip(friendlyMode,L("Freundliche Weltzauber","Friendly world spells"),
        L("Direkt heilt das Gruppenmitglied unter der Maus ohne Zielwechsel. Auswahl heilt stattdessen das ausgewählte Gruppenmitglied.",
          "Direct heals the group member under the pointer without changing targets. Target heals the selected group member instead."))
    tipMode=U.button(optionsPage,"",289,273,256,27,function()
        db.cursorTip=not db.cursorTip;pcall(placeWorldTip);paint()
    end)
    U.tip(tipMode,L("WoW-Tooltip","WoW tooltip"),L("Name, Stufe und weitere WoW-Infos für Einheiten in der Welt am Mauszeiger anzeigen.",
        "Show the normal name, level and other world unit information at the cursor."))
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
    position=U.button(optionsPage,"",17,306,145,25,function()
        db.cursorTip=true
        db.tipSide=((db.tipSide or 0)%#sides)+1
        updatePosition();paint()
    end)
    U.tip(position,L("Position am Mauszeiger","Cursor position"),
        L("Klick: Ecke wechseln. X/Y: Abstand zur Maus. Am Bildschirmrand wechselt die Seite automatisch.",
          "Click to cycle corners. X/Y: distance from the pointer. Flips at screen edges."))
    local function axis(x,k)
        U.button(optionsPage,"–",x,306,26,25,function() adjust(k,-4) end)
        U.button(optionsPage,"+",x+88,306,26,25,function() adjust(k,4) end)
        return U.small(optionsPage,"",x+26,312,62,U.ivory,"CENTER")
    end
    xLabel=axis(174,"tipX");yLabel=axis(299,"tipY")
    U.button(optionsPage,L("Zurücksetzen","Reset position"),425,306,120,25,function()
        db.tipSide=nil;db.tipX=16;db.tipY=20;updatePosition()
    end)
    updatePosition()
    togglePortraits=U.button(optionsPage,"",289,72,256,27,function()
        if U.lock() then return end
        db.portraitsOff=not db.portraitsOff;syncPortraits();paint()
    end)
    toggleTips=U.button(optionsPage,"",17,273,256,27,function() db.hideTips=not db.hideTips;paint() end)
    mode=U.button(optionsPage,"",17,72,256,27,function()
        if U.lock() then return end
        if not worldOK then return U.say(L("Weltklicks sind hier nicht verfügbar.","World bindings are unavailable.")) end
        db.world=not db.world;db.middle=db.world;syncWorld();paint()
        notice:SetText(db.world and L("Aktive Belegungen global reserviert.","Active bindings reserved globally.") or L("Weltbelegungen frei.","World bindings released."))
    end)
    U.tip(mode,L("Weltklicks","World clicks"),L("Hauptschalter: Mitte, 4/5 und optionale Eingaben. Belegte Kombinationen sind global reserviert. Freundlich: Gruppe und Begleiter.","Master switch: middle, 4/5 and optional inputs. Bound combinations are reserved globally. Friendly: group and pets."))
    U.tip(togglePortraits,L("Porträts","Portraits"),L("Zaubern auf den WoW-Porträts von Spieler, Ziel, Gruppe und Begleitern.","Cast on WoW's player, target, party and pet frames."))
    U.tip(toggleTips,L("Zauberhinweise","Spell hints"),L("Zeigt beim Überfahren nur die passenden Belegungen für deine aktuell gedrückten Zusatztasten.","Show matching bindings for the modifiers you are holding."))
    local function flip(field)
        if U.lock() then return end
        db[field]=not db[field]
        syncWorld();paint()
        notice:SetText(not db.world and L("Zum Zaubern Welt aktivieren.","Enable World to cast.")
            or L("Normale Weltklicks bleiben frei.","Unmodified world clicks stay free."))
    end
    primaryMode=U.button(optionsPage,"",17,106,256,27,function() flip("modifiedClicks") end)
    U.tip(primaryMode,L("Welt: Links und Rechts","World: left and right"),
        L("Nur mit Shift, Strg oder Alt. Belegte Kombinationen sind Zaubertasten, auch beim Ziehen. Kamera, Laufen und Händler ohne Zusatztaste benutzen.",
          "Shift, Ctrl or Alt only. Assigned combinations are spell buttons, even on drag. Use plain clicks for camera, movement and vendors."))
    wheelMode=U.button(optionsPage,"",289,106,256,27,function() flip("wheel") end)
    U.tip(wheelMode,L("Welt: Mausrad","World: mouse wheel"),
        L("Belegte Richtungen ersetzen den Zoom auch ohne Mausziel. Belege z. B. Shift + Rad, um den normalen Zoom zu behalten.",
          "Bound directions replace zoom even with no mouseover. Assign Shift + wheel to keep normal zoom."))
    enemyMode=U.button(optionsPage,"",289,171,256,27,function() flip("selectedEnemy") end)
    U.tip(enemyMode,L("Feindliche Weltzauber","Hostile world spells"),
        L("Direkt: Gegner unter der Maus. Auswahl: Bei feindlichem Mausziel immer den ausgewählten Gegner treffen, auch wenn ein anderer unter der Maus steht.",
          "Direct: enemy under your pointer. Target: while hovering an enemy, always cast on the selected enemy, even when hovering another."))
    selfMenu=U.dropdown(optionsPage,17,364,256,selfLabels,function(index)
        if U.lock() then return end
        db.selfModifier=selfKeys[index]
        if index~=1 then mi=index end
        syncWorld();paint()
        notice:SetText(index==1 and L("Selbstzauber aus.","Self-cast off.") or
            L("Unter Freundlich belegen: ","Set a Friendly binding for ")..pretty(mods[mi]))
    end)
    U.tip(selfMenu,L("Selbstzauber","Self-cast"),L("Nur in der Welt: Halte genau diese Taste und klicke mit einer belegten Welttaste. Die passende freundliche Belegung wirkt auf dich, auch über Gegnern.","World only: hold just this modifier and click a bound world input. Its Friendly binding targets you, even over enemies."))
    showTab(1)
    menu:HookScript("OnShow",updateForeverStatus)
    paint();menu:Hide()
end
local function makeHints()
    hint=CreateFrame("Frame",nil,UIParent)
    hint:SetFrameStrata("TOOLTIP");hint:SetClampedToScreen(true);hint:EnableMouse(false)
    U.skin(hint);hint:Hide()
    for i=1,7 do
        local cell=CreateFrame("Frame",nil,hint)
        cell:SetPoint("TOPLEFT",6+(i-1)*64,-6);cell:SetSize(60,34)
        cell.mouse=U.icon(cell,nil,0,4,26)
        cell.spell=U.icon(cell,nil,27,0,34,true)
        local clock=CreateFrame("Cooldown",nil,cell,"CooldownFrameTemplate")
        clock:SetAllPoints(cell.spell);clock:EnableMouse(false)
        cell.clock=clock
        local cover=CreateFrame("Frame",nil,cell)
        cover:SetAllPoints(cell);cover:SetFrameLevel(clock:GetFrameLevel()+2);cover:EnableMouse(false)
        cell.timer=U.label(cover,"",25,9,38,U.ivory,"NumberFontNormal","CENTER")
        cell.status=U.small(cover,"",0,35,62,U.gold,"CENTER")
        hints[i]=cell
    end
    hint.mod=U.small(hint,"",0,51,156,U.gold,"CENTER")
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
    local dim=left>0 or oom or ranged==false or (ok and not U.private(usable) and usable==false)
    c.spell:SetDesaturated(not not dim)
    local a=left>0 and .48 or 1
    c.spell:SetVertexColor(a,a,a)
    c.timer:SetText(left>60 and math.ceil(left/60).."m" or left>0 and tostring(math.ceil(left)) or "")
    local status=ranged==false and L("Distanz","Range") or oom and (UnitPowerType and UnitPowerType("player")==0 and "Mana" or L("Energie","Power")) or ""
    if oom and ranged~=false then c.status:SetTextColor(.43,.73,1) else c.status:SetTextColor(1,.38,.28) end
    c.status:SetText(status);c:Show()
    return status~=""
end
local function hintsForUnit()
    if primaryPaused or db.hideTips then hint:Hide();return end
    local b=mousePortrait()
    local hover=b and not db.portraitsOff and b:GetAttribute("unit")
    if (b and db.portraitsOff) or (not hover and not db.world) then hint:Hide();return end
    local u=hover or "mouseover"
    local p=prefix(IsAltKeyDown(),IsControlKeyDown(),IsShiftKeyDown())
    local group,kind=disposition(u,not hover,p)
    local selected=not hover and usesSelection(kind)
    local unit=kind=="self" and "player" or selected and "target" or u
    local n,warning=0,false
    local function add(i,v,target)
        n=n+1
        warning=showHint(hints[n],i,resolved(v),target) or warning
    end
    if group then
        for i=1,5 do
            local v=db.bindings[group][p..buttons[i]]
            local route=hover and portraits[b][p:lower()..kind.."button"..i]
            if v and ((route and not nativeAction(buttons[i],b)) or (not hover and worldBinding(p,i))) then
                add(i,v,unit)
            end
        end
    end
    -- Wheels arrive through override bindings even when the mouse is over
    -- a unit button. Require a matching live mouseover, not a stale tooltip.
    local wheelSelf,wheelSelected
    if db.world and db.wheel then
        local side,why=disposition("mouseover",true,p)
        if side and (not hover or why=="self" or safeRead(UnitIsUnit,"mouseover",hover)) then
            local target=why=="self" and "player" or usesSelection(why) and "target" or "mouseover"
            for i=6,7 do
                local v=db.bindings[side][p..buttons[i]]
                if v and worldBinding(p,i) then
                    add(i,v,target)
                    wheelSelf=why=="self"
                    wheelSelected=usesSelection(why)
                    group=group or side
                end
            end
        end
    end
    if n==0 then hint:Hide();return end
    for i=n+1,7 do hints[i]:Hide() end
    local note=kind=="self" and selfMenu.text:GetText() or (p~="" and pretty(p) or "")
    if hover and wheelSelf then note=note..L(" · Rad: Selbst"," · Wheel: Self") end
    if hover and wheelSelected then note=note..L(" · Rad: Ziel"," · Wheel: Target") end
    if selected then note=note..(p~="" and " · " or "")..L("Gewähltes Ziel","Selected target") end
    local w=math.max(note~="" and 226 or 0,n*64+9)
    for i=1,n do
        local c=hints[i];c:ClearAllPoints();c:SetPoint("TOPLEFT",(w-n*64)/2+1+(i-1)*64,-6)
    end
    local y0=warning and 57 or 44
    hint:SetSize(w,y0+(note~="" and 17 or 0))
    U.color(hint.edge,group=="friendly" and U.green or U.red)
    hint.mod:ClearAllPoints();hint.mod:SetPoint("TOPLEFT",0,-y0);hint.mod:SetWidth(w);hint.mod:SetText(note)
    placeHints(w,y0+(note~="" and 17 or 0))
    hint:Show()
end
local function startPractice()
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
U.login(function()
    db=U.profile()
    if db.selectedFriendly==nil then db.selectedFriendly=false end
    if db.cursorTip==nil then db.cursorTip=true end
    if not corners[db.tipSide] then db.tipSide=nil end
    db.tipX=math.max(0,math.min(240,tonumber(db.tipX) or 16))
    db.tipY=math.max(0,math.min(240,tonumber(db.tipY) or 20))
    if db.selfModifier~="SHIFT-" and db.selfModifier~="CTRL-" and db.selfModifier~="ALT-" then db.selfModifier="none" end
    db.bindings=db.bindings or {}
    db.bindings.friendly=db.bindings.friendly or {}
    db.bindings.hostile=db.bindings.hostile or {}
    local function makeSecure(name,unit)
        local b=CreateFrame("Button",name,UIParent,"SecureActionButtonTemplate")
        b:SetPoint("TOPLEFT");b:SetSize(1,1);b:EnableMouse(false)
        b:SetAttribute("unit",unit)
        b:SetAttribute("useOnKeyDown",false)
        b:RegisterForClicks("AnyDown","AnyUp")
        function b:ReportInput(phase,button,mod,choice,id)
            if not observing then return end
            record("EC · "..button.." · "..choice.."  "..phase.." binding="..mod.." held="..(self:GetAttribute("ec-held") or "?")
                .." unit="..(usesSelection(choice) and "target" or unit).." spell="..num(id),phase~="DOWN")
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
        pcall(readBook)
        for _,p in ipairs(mods) do
            for i=1,7 do assign(p,i) end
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
    tick:RegisterEvent("PLAYER_TARGET_CHANGED")
    tick:SetScript("OnEvent",function(_,event)
        if event=="PLAYER_TARGET_CHANGED" then targetPending=true;return end
        if event=="MODIFIER_STATE_CHANGED" then pcall(samplePrimary);return end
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
        if trialCleanup and not (observing and capture.trial) and not InCombatLockdown() then releaseTrial() end
        if restorePending and not InCombatLockdown() then
            closePad()
            restorePending=false
            primaryPaused=false
            syncWorld()
            pending=true
            U.say(L("EasyCast wieder aktiv.","EasyCast resumed."))
        end
        if pending and not InCombatLockdown() then
            if bookDirty then bookDirty=false;refreshSpells() end
            syncPortraits()
        elseif targetPending and not InCombatLockdown() then
            targetPending=false
            syncPortrait(TargetFrame)
        end
        ht=ht+dt
        if db.cursorTip and db.tipSide then pcall(placeWorldTip) end
        if ht>=.055 then
            ht=0
            if not (db.cursorTip and db.tipSide) then pcall(placeWorldTip) end
            if not pcall(hintsForUnit) then hint:Hide() end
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
        elseif msg=="right" then startTrial(false)
        elseif msg=="rightcast" then startTrial(true)
        elseif msg=="rightdrag" then startTrial(false,true)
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
        elseif msg=="test" then startPractice()
        elseif msg=="debug" then debugToggle(false)
        elseif msg=="trace" or msg=="record on" then
            if not observing then debugToggle(true) end
        elseif msg=="trace stop" or msg=="record off" then stopDebug("manual")
        elseif msg=="report" then stopDebug("report");showReport()
        elseif msg=="options" or msg=="bindings" then
            menu:Show();showTab(msg=="options" and 2 or 1);paint()
        elseif msg=="reset" then U.reset()
        else open() end
    end)
    U.say(version.." · /ec    /ec test    /ec enemy    /ec cursor    /ec report")
end)
