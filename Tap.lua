-- Optional world taps. Use a separate binding owner from the
-- modifier/wheel keys and never change protected actions in combat.
local _,U=...
local L=U.L
local function makeButton(name,mouse)
    local b=CreateFrame("Button",name,UIParent,"SecureActionButtonTemplate,SecureHandlerStateTemplate")
    b:EnableMouse(false);b:SetSize(1,1);b:SetPoint("TOPLEFT");b:RegisterForClicks("AnyDown","AnyUp")
    b:SetAttribute("ec-mouse",mouse)
    b:SetAttribute("useOnKeyDown",false)
    local area=CreateFrame("Frame",nil,UIParent,"SecureHandlerStateTemplate")
    area:EnableMouse(false);area:SetAllPoints(UIParent)
    SecureHandlerSetFrameRef(b,"screen",area)
    b:SetAttribute("_onstate-ectap",[[
        if newstate=="combat" then
            self:SetAttribute("ec-ready",nil)
            self:SetAttribute("ec-down",nil)
            self:ClearBindings()
        end
    ]])
    RegisterStateDriver(b,"ectap","[combat] combat; idle")
    SecureHandlerWrapScript(b,"OnClick",b,[[
        if button~=self:GetAttribute("ec-mouse") then return false end
        local friendly=self:GetAttribute("ec-friendly")
        local valid=not PlayerInCombat() and self:GetAttribute("state-ectap")=="idle"
            and not IsModifierKeyDown() and UnitExists("mouseover") and not UnitIsDead("mouseover")
        if friendly then
            valid=valid and PlayerCanAssist("mouseover")
                and (UnitPlayerOrPetInParty("mouseover") or UnitPlayerOrPetInRaid("mouseover"))
        else valid=valid and PlayerCanAttack("mouseover") end
        local unit=self:GetAttribute("*unit-tap")
        if unit=="target" then
            valid=valid and UnitExists("target") and not UnitIsDead("target")
            if friendly then
                valid=valid and PlayerCanAssist("target")
                    and (UnitPlayerOrPetInParty("target") or UnitPlayerOrPetInRaid("target"))
            else valid=valid and PlayerCanAttack("target") end
        elseif unit~="mouseover" then valid=false end
        local x,y
        local area=self:GetFrameRef("screen")
        if valid and area and area.GetMousePosition then
            local u,v=area:GetMousePosition()
            if u and v then
                local k=area:GetEffectiveScale()
                x,y=u*area:GetWidth()*k,v*area:GetHeight()*k
            end
        end
        if down then
            self:SetAttribute("ec-ready",nil)
            self:SetAttribute("ec-down",valid and x and true or nil)
            self:SetAttribute("ec-x",x)
            self:SetAttribute("ec-y",y)
            self:CallMethod("StartTap",valid and x and true or false)
            return false
        end
        local sx,sy=self:GetAttribute("ec-x"),self:GetAttribute("ec-y")
        local still=valid and x and y and sx and sy and (x-sx)*(x-sx)+(y-sy)*(y-sy)<=36
        if still and self:GetAttribute("ec-down") then self:CallMethod("CheckTap") end
        local action=self:GetAttribute("*type-tap")
        local dispatch=still and self:GetAttribute("ec-down") and self:GetAttribute("ec-ready")
            and ((action=="spell" and self:GetAttribute("*spell-tap"))
                or (action=="macro" and self:GetAttribute("*macro-tap"))
                or (action=="pet" and self:GetAttribute("*action-tap"))
                or (action=="target" and unit=="mouseover" and button=="RightButton"))
        self:SetAttribute("ec-down",nil)
        self:SetAttribute("ec-ready",nil)
        self:ClearBindings()
        self:CallMethod("FinishTap",dispatch and true or false)
        if dispatch then return "tap" end
        return false
    ]])
    return b
end
-- Zero keeps WoW's click. One requires the hovered unit to be selected,
-- two always casts on hover. Three preserves the old right-tap preference.
local function tapMode(db,left,friend)
    if friend then return db[left and "allyLeftTap" or "allyRightTap"] end
    if left then return db.leftTap end
    return db.rightTap and db.rightTapMode or 0
end
local function groupUnit(u)
    return UnitCanAssist("player",u) and (UnitPlayerOrPetInParty(u) or UnitPlayerOrPetInRaid(u))
end
local function controller(db,resolve,suspended,left)
    local mouse=left and "LeftButton" or "RightButton"
    local other=left and "RightButton" or "LeftButton"
    local key=left and "BUTTON1" or "BUTTON2"
    local normal=left and "CAMERAORSELECTORMOVE" or "TURNORACTION"
    local name=left and "EasyCastForeverLeftTap" or "EasyCastForeverRightTap"
    local command="CLICK "..name..":"..mouse
    local active=left and "leftActive" or "tapActive"
    local result=left and "leftResult" or "tapResult"
    local function enabled()
        return tapMode(db,left,false)>0 or tapMode(db,left,true)>0
    end
    local b,spell,recipient,hovered,target,press,friendly,selecting
    local armed,disabled,looking,cooldown=false,false,false,0
    local cleanAfterCombat=false
    local function stopLook()
        if looking then
            pcall(MouselookStop)
            looking=IsMouselooking() and true or false
        end
    end
    local function cancel()
        stopLook()
        if armed and not InCombatLockdown() then ClearOverrideBindings(b) end
        press=nil;armed=false;U[active]=false
    end
    local function match()
        if not enabled() or not db.world or suspended() or InCombatLockdown() or IsMouselooking()
            or IsShiftKeyDown() or IsAltKeyDown() or IsControlKeyDown() or IsMouseButtonDown(other)
            or GetCursorInfo() or (SpellIsTargeting and SpellIsTargeting()) then return end
        local list=GetMouseFoci and GetMouseFoci()
        local focus=list and list[1] or (not GetMouseFoci and GetMouseFocus and GetMouseFocus())
        if U.private(focus) or (focus and focus~=UIParent and focus~=WorldFrame) then return end
        if not UnitExists("mouseover") or UnitIsDeadOrGhost("mouseover") then return end
        local ally=not UnitCanAttack("player","mouseover")
        local mode=tapMode(db,left,ally)
        if mode==0 or (ally and not groupUnit("mouseover")) then return end
        local id=resolve(db.bindings[ally and "friendly" or "hostile"][mouse])
        if not id then return end
        local unit,pick="mouseover",false
        if mode==1 then
            local same=UnitExists("target") and UnitIsUnit("mouseover","target")
            if U.private(same) then return end
            if same then unit="target"
            elseif left then return -- normal left click selects and preserves orbit
            else pick=true end -- a native right click would attack or interact
        elseif mode==3 and UnitExists("target") then
            unit="target"
        end
        if unit=="target" and (UnitIsDeadOrGhost(unit) or (ally and not groupUnit(unit))
            or (not ally and not UnitCanAttack("player",unit))) then return end
        local guid,to=UnitGUID("mouseover"),UnitGUID(unit)
        if U.private(guid) or U.private(to) or not guid or not to then return end
        return id,unit,guid,to,ally,pick
    end
    local function current()
        local id,unit,guid,to,ally,pick=match()
        return id and id==spell and unit==recipient and guid==hovered and to==target
            and friendly==ally and selecting==pick and GetBindingAction(key,true)==command
    end
    local function initialize()
        b=makeButton(name,mouse)
        function b:StartTap(valid)
            local x,y=GetCursorPosition()
            press={time=GetTime(),x=x,y=y,frames=0,blocked=not (valid and armed and current())}
        end
        function b:CheckTap()
            if not press or press.blocked or press.frames<1 or looking or not current() then return end
            local elapsed=GetTime()-press.time
            if elapsed<=0 or elapsed>=.15 then return end
            if not selecting and type(spell)=="number" and C_Spell and C_Spell.IsSpellInRange then
                local ok,inRange=pcall(C_Spell.IsSpellInRange,spell,recipient)
                if not ok or U.private(inRange) or inRange==false then return end
            end
            self:SetAttribute("ec-ready",true)
        end
        function b:FinishTap(accepted)
            U[result]=accepted and (selecting and "select" or "dispatch") or "cancel"
            U[left and "leftAt" or "tapAt"]=GetTime()
            armed=false;press=nil;U[active]=false;cooldown=GetTime()+(selecting and 0 or .18)
            stopLook()
        end
        b:RegisterEvent("PLAYER_LEAVING_WORLD")
        b:RegisterEvent("PLAYER_REGEN_DISABLED")
        b:SetScript("OnEvent",function(_,event)
            if event=="PLAYER_REGEN_DISABLED" then cleanAfterCombat=true end
            cancel()
        end)
    end
    local function step()
        if InCombatLockdown() or suspended() or not enabled() or not db.world then cancel();return end
        local now=GetTime()
        if press then
            if not IsMouseButtonDown(mouse) or now-press.time>=2 then cancel();return end
            press.frames=press.frames+1
            if not current() or now-press.time>=.15 then press.blocked=true end
            if not looking then
                local x,y=GetCursorPosition()
                if (x-press.x)^2+(y-press.y)^2>36 then
                    press.blocked=true
                    -- Mouselook turns the character. It cannot replace left orbit.
                    if not left and not IsMouselooking() then
                        looking=true
                        MouselookStart()
                    end
                end
            end
            return
        end
        if looking then stopLook();return end
        if armed then
            if not current() then cancel() end
            return
        end
        if now<cooldown or IsMouseButtonDown(mouse) then return end
        spell,recipient,hovered,target,friendly,selecting=match()
        if not spell or GetBindingAction(key,true)~=normal then return end
        if not b then
            if not ((left or (MouselookStart and MouselookStop)) and SecureHandlerSetFrameRef and RegisterStateDriver) then
                error("Tap API unavailable")
            end
            initialize()
        end
        if b:GetAttribute("state-ectap")~="idle" then return end
        b:SetAttribute("ec-friendly",friendly)
        b:SetAttribute("*unit-tap",recipient)
        U.setAction(b,"tap",not selecting and spell or nil)
        if selecting then b:SetAttribute("*type-tap","target") end
        U[active.."Unit"]=recipient
        U[active.."Group"]=friendly and "friendly" or "hostile"
        U[active.."Select"]=selecting
        armed=true
        SetOverrideBindingClick(b,false,key,b:GetName(),mouse)
        if GetBindingAction(key,true)~=command then cancel();return end
        U[active]=true
    end
    local function tick()
        -- A short encounter can finish between two driver samples. A cancelled
        -- out-of-combat owner may still have its old override in that case.
        if cleanAfterCombat and not InCombatLockdown() then
            cleanAfterCombat=false
            if b and not armed then ClearOverrideBindings(b) end
        end
        if disabled then
            if looking then stopLook() end
            return
        end
        if not enabled() and not armed and not looking then return end
        if not pcall(step) then
            disabled=true;cancel();U[result]="unavailable"
            U.say(left and L("Links-Tipp nicht verfügbar. /reload zum erneuten Test.","Left tap unavailable. Reload to try again.")
                or L("Rechts-Tipp nicht verfügbar. /reload zum erneuten Test.","Right tap unavailable. Reload to try again."))
        end
    end
    return tick,cancel
end

function U.quickAllies(db)
    db.allyLeftTap=2;db.allyRightTap=2
    db.leftTap=1;db.rightTap=true;db.rightTapMode=1
end

function U.tapSetup(db,resolve,suspended)
    for _,field in ipairs({"leftTap","allyLeftTap","allyRightTap"}) do
        if db[field]~=1 and db[field]~=2 then db[field]=0 end
    end
    if db.rightTapMode~=1 and db.rightTapMode~=2 and db.rightTapMode~=3 then
        db.rightTapMode=db.rightTap and db.selectedEnemy and 3 or 2
    end
    local tickRight,stopRight=controller(db,resolve,suspended,false)
    local tickLeft,stopLeft=controller(db,resolve,suspended,true)
    function U.tapTick() tickRight();tickLeft() end
    function U.tapCancel() stopRight();stopLeft() end
    function U.selectFirstHint(i,group)
        if not db.world or suspended() or InCombatLockdown() then return false end
        if i==2 then return U.tapActive and U.tapActiveGroup==group and U.tapActiveSelect end
        if tapMode(db,true,group=="friendly")~=1 or UnitIsDeadOrGhost("mouseover") then return false end
        local same=UnitExists("target") and UnitIsUnit("mouseover","target")
        return not U.private(same) and not same
    end
end

-- Combat uses a separate mouseover binding. Configure it before
-- lockdown. The state and hardware click snippets alone change secure state
-- during combat. Ordinary Lua never arms a cast or supplies a decision.
local combatLabels={L("Aus","Off"),L("Links","Left"),L("Rechts","Right"),L("Beide","Both")}
local combatButtons,preflight,allySetup={},{},{}
local fightCondition="[@mouseover,combat,harm,nodead,nomod] enemy; [@mouseover,combat,help,nodead,nomod,party][@mouseover,combat,help,nodead,nomod,raid] ally; idle"
local function checked(mode,i) return mode==4 or mode==i+1 end
-- Keep explicit WoW choices intact. Explain inactive assignments using
-- the same two independent controls that govern the real click.
function U.tapAdvice(db,i,group,combat,settings)
    if not db.world then return L("Steuerung → Welt einschalten","Controls → Enable World") end
    local ally=group=="friendly"
    local path=(ally and L("Freundlich","Friendly") or L("Feindlich","Hostile")).." · "..combatLabels[i+1]
    if combat then
        if not checked(ally and db.combatFriendly or db.combatTaps,i) then
            return path..L(" → Im Kampf einschalten"," → Enable In combat")
        end
        local setup=(ally and allySetup or preflight)[i]
        if settings and setup=="ready" then return end
        if setup=="reserved" then return path..L(" · Taste anderweitig belegt"," · Button reserved") end
        return path.." · "..(setup or "?")..L(" · Kampfklick inaktiv"," · Combat click inactive")
    elseif tapMode(db,i==1,ally)==0 then
        return path..L(" → Außer Kampf · Direkt zaubern"," → Outside combat · Quick cast")
    end
end
local trace
local function traceEdge(i,result,why)
    if not trace then return end
    local now=GetTime()
    local key=i==1 and "L" or "R"
    local age=""
    if result=="down" then trace.start[i]=now
    else
        if trace.start[i] then age=" ms="..math.floor(1000*(now-trace.start[i])+.5) end
        trace.start[i]=nil
    end
    trace.write("SECURE "..key.." "..result.." reason="..why..age)
end
local bindingState=[[
    self:ClearBindings()
    self:SetAttribute("ec-held",nil)
    local gate=self:GetFrameRef("window")
    if not gate or not gate.RegisterAutoHide or not gate.UnregisterAutoHide then return end
    gate:UnregisterAutoHide()
    gate:Hide()
    if (newstate=="enemy" and self:GetAttribute("*type-strike"))
        or (newstate=="ally" and self:GetAttribute("*type-aid")) then
        self:SetBindingClick(false,self:GetAttribute("ec-key"),self:GetName(),self:GetAttribute("ec-mouse"))
    end
]]
local combatClick=[[
    local gate=self:GetFrameRef("window")
    local area=self:GetFrameRef("screen")
    local why
    local state=self:GetAttribute("state-ecfight")
    local action=state=="ally" and "aid" or "strike"
    if button~=self:GetAttribute("ec-mouse") then why="button"
    elseif state~="enemy" and state~="ally" then why="state"
    elseif not PlayerInCombat() then why="combat"
    elseif IsModifierKeyDown() then why="modifier"
    elseif not UnitExists("mouseover") then why="no-unit"
    elseif state=="enemy" and not PlayerCanAttack("mouseover") then why="friendly"
    elseif state=="ally" and (not PlayerCanAssist("mouseover") or not
        (UnitPlayerOrPetInParty("mouseover") or UnitPlayerOrPetInRaid("mouseover"))) then why="not-group"
    elseif UnitIsDead("mouseover") then why="dead"
    elseif self:GetAttribute("*unit-"..action)~="mouseover" or not self:GetAttribute("*type-"..action) then why="assignment" end
    local x,y
    if not why and area and area.GetMousePosition then
        local u,v=area:GetMousePosition()
        if u and v then
            local k=area:GetEffectiveScale()
            x,y=u*area:GetWidth()*k,v*area:GetHeight()*k
        end
    end
    if not why and not (x and y) then why="position" end
    if down then
        self:SetAttribute("ec-held",nil)
        gate:UnregisterAutoHide()
        gate:Hide()
        if not why then
            self:SetAttribute("ec-x",x)
            self:SetAttribute("ec-y",y)
            gate:Show()
            gate:RegisterAutoHide(.15)
            self:SetAttribute("ec-held",action)
        end
        self:CallMethod("TapReport","down",why or "ready")
        return false
    end
    if not why then
        if self:GetAttribute("ec-held")~=action then why="no-press"
        elseif not gate:IsShown() then why="window"
        else
            local dx,dy=x-self:GetAttribute("ec-x"),y-self:GetAttribute("ec-y")
            if dx*dx+dy*dy>36 then why="movement" end
        end
    end
    self:SetAttribute("ec-held",nil)
    gate:UnregisterAutoHide()
    gate:Hide()
    if why then
        self:CallMethod("TapReport","cancel",why)
        return false
    end
    self:CallMethod("TapReport","dispatch",action=="aid" and "ally" or "tap")
    return action
]]
local function makeCombat(i,mouse,key)
    local name="EasyCastForeverFight"..i
    local b=CreateFrame("Button",name,UIParent,"SecureActionButtonTemplate,SecureHandlerStateTemplate")
    b:EnableMouse(false);b:SetSize(1,1);b:SetPoint("TOPLEFT");b:RegisterForClicks("AnyDown","AnyUp")
    b:SetAttribute("useOnKeyDown",false)
    b:SetAttribute("ec-key",key);b:SetAttribute("ec-mouse",mouse)
    b:SetAttribute("*unit-strike","mouseover")
    b:SetAttribute("*unit-aid","mouseover")
    local area=CreateFrame("Frame",nil,UIParent,"SecureHandlerStateTemplate")
    area:EnableMouse(false);area:SetAllPoints(UIParent)
    local gate=CreateFrame("Frame",nil,UIParent,"SecureHandlerStateTemplate")
    -- Keep the auto-hide window outside the pointer's reach.
    gate:EnableMouse(false);gate:SetSize(1,1);gate:SetPoint("BOTTOMLEFT",UIParent,"TOPRIGHT",20,20);gate:Hide()
    SecureHandlerSetFrameRef(b,"screen",area);SecureHandlerSetFrameRef(b,"window",gate)
    function b:TapReport(result,why)
        self.last=result;self.reason=why
        if trace then pcall(traceEdge,i,result,why) end
    end
    b:SetAttribute("_onstate-ecfight",bindingState)
    SecureHandlerWrapScript(b,"OnClick",b,combatClick)
    RegisterStateDriver(b,"ecfight",fightCondition)
    return b
end
function U.syncCombat(db,resolve,paused,base)
    if InCombatLockdown() then return end
    for i,mouse in ipairs({"LeftButton","RightButton"}) do
        local b=combatButtons[i]
        local function plan(mode,group,checks)
            local enabled=db.world and not paused and checked(mode,i)
            local id=enabled and resolve(db.bindings[group][mouse]) or nil
            checks[i]=not db.world and "world-off" or paused and "paused" or not enabled and "off" or not id and "unbound" or "ready"
            return id
        end
        local id=plan(db.combatTaps,"hostile",preflight)
        local aid=plan(db.combatFriendly,"friendly",allySetup)
        local function block(reason)
            if id then preflight[i]=reason end
            if aid then allySetup[i]=reason end
            id,aid=nil,nil
        end
        local key="BUTTON"..i
        if id or aid then
            local binding=GetBindingAction and GetBindingAction(key,true)
            local normal=GetBindingAction and GetBindingAction(key,false)
            if not U.private(normal) then base[key]=normal end
            local native=i==1 and "CAMERAORSELECTORMOVE" or "TURNORACTION"
            local ours=i==1 and "CLICK EasyCastForeverLeftTap:LeftButton" or "CLICK EasyCastForeverRightTap:RightButton"
            if U.private(normal) or normal~=native or U.private(binding) or (binding~=native and binding~=ours) then block("reserved") end
        end
        if (id or aid) and not b then
            local ok,frame=pcall(makeCombat,i,mouse,key)
            if ok then b=frame;combatButtons[i]=b
            else block("setup-error");U.say(L("Kampf-Tipp nicht verfügbar.","Combat taps unavailable.").." "..mouse) end
        end
        if b then U.setAction(b,"strike",id);U.setAction(b,"aid",aid) end
    end
end
function U.combatActive(i,group)
    local b=combatButtons[i]
    if not b or not InCombatLockdown() then return false end
    local current=b:GetAttribute("state-ecfight")
    if current~="enemy" and current~="ally" then return false end
    if group and group~=(current=="ally" and "friendly" or "hostile") then return false end
    local action=GetBindingAction("BUTTON"..i,true)
    return not U.private(action) and action=="CLICK "..b:GetName()..":"..b:GetAttribute("ec-mouse")
end
function U.combatMenu(page,db,sync,paint,glyph)
    local checks={}
    U.label(page,L("Einfache Weltklicks","Plain world clicks"),248,48,295,U.gold)
    local modes={L("WoW · Kein Zauber","WoW · No cast"),L("Erst wählen","Select first"),L("Direkt zaubern","Quick cast")}
    local oldRight={unpack(modes)}
    oldRight[4]=L("Ziel bevorzugen","Prefer target")
    local help=L("WoW behält die normale Funktion. Direkt zaubert auf das Mausziel. Erst wählen wählt beim ersten Tipp und zaubert beim zweiten auf dieselbe Figur. Rechts wählt ohne Angriff. Kamera über freiem Boden starten.",
        "WoW keeps the normal click. Quick cast uses the hovered unit. Select first selects on the first tap, then casts on the same unit. Right selects without attacking. Start camera drags on open ground.")
    for _,ally in ipairs({true,false}) do
        local y=ally and 76 or 170
        local key=ally and "combatFriendly" or "combatTaps"
        local setup=ally and allySetup or preflight
        if not combatLabels[db[key]] then db[key]=1 end
        local group=ally and L("Freundlich","Friendly") or L("Feindlich","Hostile")
        U.icon(page,ally and 135907 or 132349,245,y-2,17,true)
        U.label(page,group,265,y,72,ally and U.green or U.red)
        U.small(page,L("Außer Kampf","Outside combat"),334,y+1,123,U.ivory,"CENTER")
        U.small(page,L("Im Kampf","In combat"),465,y+1,82,U.ivory,"CENTER")
        for i=1,2 do
            local top=y+19+(i-1)*32
            local left=i==1
            local field=ally and (left and "allyLeftTap" or "allyRightTap") or (left and "leftTap" or "rightTapMode")
            local items=field=="rightTapMode" and oldRight or modes
            local button=U.dropdown(page,326,top,141,items,function(n)
                if U.lock() then return end
                U.tapCancel()
                if field=="rightTapMode" then
                    db.rightTap=n~=1
                    if db.rightTap then db.rightTapMode=n-1 end
                else db[field]=n-1 end
                paint()
            end)
            button.tapField=field
            U.tip(button,group.." · "..combatLabels[i+1],help..(field=="rightTapMode" and
                L(" Ziel bevorzugen nutzt den gewählten Gegner, sonst das Mausziel.",
                  " Prefer target uses the selected enemy, or mouseover when there is no target.") or ""))
            U.icon(page,glyph(i),246,top+2,22)
            local c=CreateFrame("CheckButton",nil,page,"UICheckButtonTemplate")
            c:SetPoint("TOPLEFT",page,"TOPLEFT",493,-top);c:SetSize(26,26)
            c.caption=U.small(page,combatLabels[i+1],270,top+7,55)
            c.tapSide=key
            c:SetScript("OnClick",function()
                if U.lock() then U.paintCombat();return end
                db[key]=db[key]+(checked(db[key],i) and -i or i)
                sync();paint()
                if checked(db[key],i) and setup[i]~="ready" then
                    U.say(group.." · "..combatLabels[i+1]..L(" · Welt, Zauber und WoW-Belegung prüfen."," · Check World, spell and WoW binding."))
                end
            end)
            U.tip(c,group.." · "..L("Im Kampf","In combat"),ally and
                L("Direkt auf das lebende Gruppen- oder Schlachtzugsmitglied unter der Maus zaubern. Ohne Auswahl. Rot bedeutet, dass die Belegung fehlt oder blockiert ist.",
                  "Cast directly on a living party or raid member under the pointer. Red means a missing or blocked binding.") or
                L("Direkt auf den lebenden Gegner unter der Maus zaubern. Ersetzt Auswahl oder Angriff. Rot bedeutet, dass die Belegung fehlt oder blockiert ist.",
                  "Cast directly on the hovered enemy. Replaces selection or attack there. Red means a missing or blocked binding."))
            checks[#checks+1]=function()
                local selected=checked(db[key],i)
                c:SetChecked(selected)
                local value=tapMode(db,left,ally)
                button.text:SetText(items[value+1])
                local assigned=db.bindings[ally and "friendly" or "hostile"][left and "LeftButton" or "RightButton"]
                local blocked=(selected and setup[i]~="ready") or (value>0 and (not db.world or not assigned))
                c.caption:SetTextColor(unpack(blocked and U.red or U.ivory))
                U.active(button,value~=0)
            end
        end
    end
    U.small(page,L("Direkt zaubern nutzt das Mausziel.","Quick cast uses the hovered unit."),246,256,303)
    U.small(page,L("Im Kampf zählt immer das Mausziel.","Combat taps always use mouseover."),246,273,303)
    local preset=U.button(page,L("Freunde direkt · Gegner erst wählen","Quick allies · Select enemies"),246,286,299,26,function()
        if U.lock() then return end
        U.tapCancel()
        U.quickAllies(db)
        paint()
    end)
    U.tip(preset,L("Vorgabe außer Kampf","Outside combat preset"),
        L("Setzt beide Tasten für Freunde auf Direkt und für Gegner auf Erst wählen. Kampfklicks und Zauber bleiben unverändert. Welt muss aktiv sein.",
          "Set both friendly taps to Quick cast and both hostile taps to Select first. Keeps spells and combat choices. Requires World."))
    function U.paintCombat()
        for _,update in ipairs(checks) do update() end
    end
end
function U.reportCombat(db)
    if db.combatTaps==1 and db.combatFriendly==1 then
        U.say(L("Kampf-Tipp aus · /ec options","Combat taps off · /ec options"));return
    end
    local results={}
    for i=1,2 do
        local b=combatButtons[i]
        if b and (b:GetAttribute("*type-strike") or b:GetAttribute("*type-aid")) then
            results[#results+1]="BUTTON"..i.." "..tostring(b:GetAttribute("state-ecfight"))
                .." · "..(preflight[i] or "?").." / "..(allySetup[i] or "?")
                .." · "..(b.last or "–")..(b.last=="cancel" and " ("..b.reason..")" or "")
        else results[#results+1]="BUTTON"..i.." "..(preflight[i] or "?").."/"..(allySetup[i] or "?") end
    end
    U.say(L("Kampf-Tipp · Gegner ","Combat taps · Hostile ")..combatLabels[db.combatTaps]..L(" · Freunde "," · Friendly ")..combatLabels[db.combatFriendly].." · "..table.concat(results," / "))
end

-- Read-only observations. The state driver never consumes this data.
local function query(fn,...)
    if type(fn)=="function" then
        local ok,value=pcall(fn,...)
        if ok and not U.private(value) then return value end
    end
end
local function bit(value)
    return value==nil and "?" or value and "1" or "0"
end
local function state(i)
    local b=combatButtons[i]
    if not b or not (query(b.GetAttribute,b,"*type-strike") or query(b.GetAttribute,b,"*type-aid")) then return preflight[i] or "unavailable" end
    local value=query(b.GetAttribute,b,"state-ecfight")
    return (value=="enemy" or value=="ally" or value=="idle") and value or "?"
end
function U.fightSample(event)
    if not trace then return end
    local active=InCombatLockdown()
    local cmd=query(SecureCmdOptionParse,fightCondition)
    local line="FIGHT combat="..bit(active).." condition="..((cmd=="idle" or cmd=="enemy" or cmd=="ally") and cmd or "?")
    for i=1,2 do
        line=line..(i==1 and " L=" or " R=")..state(i).."/"..(query(trace.binding,"",i) or "?")
    end
    if event or line~=trace.previous then
        trace.write(line..(event and " "..event or ""));trace.previous=line
    end
end
function U.fightStart(db,write,binding)
    trace={write=write,binding=binding,start={}}
    write("FIGHT taps="..(combatLabels[db.combatTaps] or "?").." leftTap="..db.leftTap.." rightTap="..bit(db.rightTap))
    for i=1,2 do
        local b=combatButtons[i]
        local id=b and query(b.GetAttribute,b,"*spell-strike")
        local auto=id and (id==6603 or query(C_Spell and C_Spell.IsAutoAttackSpell,id))
        write("CONFIG BUTTON"..i.." setup="..(preflight[i] or "?").." spell="..U.actionLabel(b,"strike").." auto="..bit(auto))
        write("CONFIG FRIENDLY BUTTON"..i.." setup="..(allySetup[i] or "?").." spell="..U.actionLabel(b,"aid"))
        if auto then U.say(L("Autoangriff ist kein eindeutiger Zaubertest.","Auto attack can be hard to verify. Test an available spell.")) end
    end
    U.reportCombat(db)
    U.fightSample("start")
end
function U.fightStop()
    if trace then U.fightSample("end");trace=nil end
end
function U.fightInput(event,button)
    if not trace or U.private(button) or (button~="LeftButton" and button~="RightButton") then return end
    local i=button=="LeftButton" and 1 or 2
    U.fightSample(event)
    if event~="GLOBAL_MOUSE_DOWN" then return end
    local b=combatButtons[i]
    local id=b and query(b.GetAttribute,b,state(i)=="ally" and "*spell-aid" or "*spell-strike")
    if not id then return end
    local api=C_Spell or {}
    local cd=query(api.GetSpellCooldown,id)
    local remain="?"
    if type(cd)=="table" and not U.private(cd.startTime) and not U.private(cd.duration)
        and type(cd.startTime)=="number" and type(cd.duration)=="number" then
        remain=math.max(0,math.ceil((cd.startTime+cd.duration-GetTime())*1000))
    end
    trace.write("CHECK BUTTON"..i.." spell="..id.." range="..bit(query(api.IsSpellInRange,id,"mouseover"))
        .." usable="..bit(query(api.IsSpellUsable,id)).." cdMs="..remain.." current="..bit(query(api.IsCurrentSpell,id)).." highlight="..bit(query(UnitHasMouseoverHighlight,"mouseover")))
end
