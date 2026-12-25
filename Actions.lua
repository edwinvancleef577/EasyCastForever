-- Store an identity in the profile. Resolve mutable macro indices and pet bar
-- positions outside combat, before installing any secure attributes.
local _,U=...
local L=U.L
local function number(n)
    return not U.private(n) and type(n)=="number" and n>0 and n%1==0
end
local function macro(index)
    if not (number(index) and GetMacroInfo and GetMacroIndexByName) then return end
    local name,tex=GetMacroInfo(index)
    if U.private(name) or type(name)~="string" or name=="" then return end
    local current=GetMacroIndexByName(name)
    if number(current) and current==index then
        return {type="macro",name=name,icon=not U.private(tex) and tex or nil}
    end
end
local function pet(slot)
    if not (GetPetActionInfo and number(slot) and slot<=(NUM_PET_ACTION_SLOTS or 10)) then return end
    local name,tex,token,_,_,_,id=GetPetActionInfo(slot)
    if U.private(name) or type(name)~="string" or name=="" or U.private(token) then return end
    if U.private(tex) then tex=nil end
    local attack=tex=="PET_ATTACK_TEXTURE" or name=="PET_ACTION_ATTACK" or name=="PET_ACTION_NAME_ATTACK"
        or name==PET_ACTION_ATTACK or name==PET_ACTION_NAME_ATTACK
    if token and type(tex)=="string" then tex=_G[tex] or tex end
    return {type="pet",slot=slot,name=name,icon=tex,attack=attack or nil,
        id=not token and number(id) and id or nil,value=(token and _G[name]) or name}
end
local function findPet(v)
    for i=1,NUM_PET_ACTION_SLOTS or 10 do
        local a=pet(i)
        if a and ((v.attack and a.attack) or (v.id and a.id==v.id)
            or (not v.attack and not v.id and v.name and v.name==a.name)) then return a end
    end
end
local function savePet(a)
    if a then return {type="pet",name=a.name,value=a.value,id=a.id,attack=a.attack} end
end
function U.petAttack()
    return savePet(findPet({attack=true}))
end
function U.dropAction()
    local kind,index,bank,id=GetCursorInfo()
    if U.private(kind) or U.private(index) or U.private(bank) or U.private(id) then return end
    if kind=="action" and number(index) and GetActionInfo then
        kind,index,bank=GetActionInfo(index)
        if U.private(kind) or U.private(index) or U.private(bank) then return end
        id=index
    end
    if kind=="macro" then
        local a=macro(index)
        if a then return {type="macro",name=a.name} end
    elseif kind=="petaction" or kind=="pet" then
        if number(id) then
            local a=findPet({id=id})
            if a then return savePet(a) end
        end
        -- Some cursor payloads carry a spell ID and action ID rather than
        -- the pet bar slot. A spellbook ability may be off the bar entirely.
        if number(index) then
            local a=findPet({id=index}) or pet(index)
            if a then return savePet(a) end
            if number(bank) and index>10 then
                local name=U.spell(index)
                if name then return {type="spell",spellID=index,petSpell=true,value=name} end
            end
        end
    elseif kind=="spell" then
        local fromPet=bank=="pet" or (Enum and Enum.SpellBookSpellBank and
            bank~=nil and bank==Enum.SpellBookSpellBank.Pet)
        if fromPet then
            local name
            if number(index) and C_SpellBook and C_SpellBook.GetSpellBookItemInfo
                and Enum and Enum.SpellBookSpellBank then
                local ok,info=pcall(C_SpellBook.GetSpellBookItemInfo,index,Enum.SpellBookSpellBank.Pet)
                if ok and not U.private(info) and info and not U.private(info.name) and not U.private(info.spellID) then
                    name=info.name
                    if not number(id) then id=info.spellID end
                end
            end
            local a=number(id) and findPet({id=id}) or nil
            if not a and not number(id) and name then a=findPet({name=name}) end
            if a then return savePet(a) end
        end
        if number(id) then
            return {type="spell",spellID=id,value=U.spell(id),fixed=IsShiftKeyDown() or nil,petSpell=fromPet or nil}
        end
    end
end

local active={}
function U.extraAction(v) return active[v] end
function U.refreshActions(db)
    local updated,changed={},false
    for _,side in ipairs({"friendly","hostile"}) do
        for _,v in pairs(db.bindings[side]) do
            local a
            if v.type=="macro" and GetMacroIndexByName then
                a=macro(GetMacroIndexByName(v.name))
                if a and a.name~=v.name then a=nil end
            elseif v.type=="pet" then
                a=findPet(v)
            end
            local old=active[v]
            if old and a and old.slot==a.slot and old.icon==a.icon and old.name==a.name then
                updated[v]=old
            else
                updated[v]=a
                if old or a then changed=true end
            end
        end
    end
    active=updated
    return changed
end

-- A route owns only these four attributes. Clear obsolete payloads when
-- switching type, including on recycled unit frames and removed key rows.
function U.setAction(b,route,a,prefix)
    local kind=type(a)=="number" and "spell" or (a and a.type or nil)
    local function write(key,value)
        local attr=(prefix or "*")..key.."-"..route
        if b:GetAttribute(attr)~=value then b:SetAttribute(attr,value) end
    end
    write("spell",kind=="spell" and a or nil)
    write("macro",kind=="macro" and a.name or nil)
    write("action",kind=="pet" and a.slot or nil)
    write("type",kind)
end
function U.actionLabel(b,route)
    if not b then return "-" end
    local kind=b:GetAttribute("*type-"..route)
    if kind=="macro" or kind=="pet" then return kind end
    return b:GetAttribute("*spell-"..route) or "-"
end
function U.actionTip(b,v)
    if not v then return end
    if v.type~="macro" and v.type~="pet" then return U.tooltip(b,v) end
    local a=active[v]
    GameTooltip:SetOwner(b,"ANCHOR_RIGHT")
    if v.type=="pet" and a and GameTooltip.SetPetAction then
        GameTooltip:SetPetAction(a.slot)
    else
        GameTooltip:AddLine(v.value or v.name,1,.85,.55)
    end
    if not a then GameTooltip:AddLine(L("Aktion fehlt","Missing action"),1,.4,.3)
    elseif v.type=="macro" then GameTooltip:AddLine(L("Makro · Eigene Zielregeln","Macro · Uses its own targeting"))
    else GameTooltip:AddLine(L("Pet-Aktion ","Pet action ")..a.slot) end
    GameTooltip:Show()
end
