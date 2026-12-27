-- One learned-spell index for drag, text entry and rank upgrades. Only
-- IDs from the spellbook are eligible for a new typed assignment.
local _,U=...
local L=U.L
local book={}
U.book=book
local byID,byName,names={},{},{}
local function read(fn,...)
    if type(fn)~="function" then return end
    local ok,a,b,c,d=pcall(fn,...)
    if ok and not U.private(a) and not U.private(b) and not U.private(c) and not U.private(d) then
        return a,b,c,d
    end
end
local function number(v)
    return not U.private(v) and type(v)=="number" and v>0 and v%1==0
end
local function trim(text)
    return (text or ""):match("^%s*(.-)%s*$")
end
local function fold(text)
    local s=trim(text):gsub("Ä","ä"):gsub("Ö","ö"):gsub("Ü","ü"):gsub("ẞ","ß")
    return (strlower or string.lower)(s)
end
local function rankNumber(text)
    if not U.private(text) and type(text)=="string" then return tonumber(text:match("%d+")) end
end
local function subtext(id)
    local text=read(C_Spell and C_Spell.GetSpellSubtext,id)
    if not text then local _,rank=read(GetSpellInfo,id);text=rank end
    return text
end
local function modern(add)
    local api=C_SpellBook
    local bank=Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    if not api or not bank or not api.GetSpellBookItemInfo then return end
    local n=read(api.GetNumSpellBookSkillLines)
    if not number(n) then return end
    for i=1,n do
        local line=read(api.GetSpellBookSkillLineInfo,i)
        if line and not U.private(line.offSpecID) and (not line.offSpecID or line.offSpecID==0)
            and not U.private(line.itemIndexOffset) and type(line.itemIndexOffset)=="number" and number(line.numSpellBookItems) then
            for slot=line.itemIndexOffset+1,line.itemIndexOffset+line.numSpellBookItems do
                local info=read(api.GetSpellBookItemInfo,slot,bank)
                if info and number(info.spellID) and not U.private(info.isPassive) and not info.isPassive
                    and not U.private(info.isOffSpec) and not info.isOffSpec and not U.private(info.itemType)
                    and (not Enum.SpellBookItemType or info.itemType==Enum.SpellBookItemType.Spell)
                    and (not api.IsSpellKnown or read(api.IsSpellKnown,info.spellID,bank)) then
                    local name,rank=info.name,info.subName
                    if U.private(name) or U.private(rank) or not name or name=="" or not rank or rank=="" then
                        local n,r=read(api.GetSpellBookItemName,slot,bank)
                        if U.private(name) or not name or name=="" then name=n end
                        if U.private(rank) or not rank or rank=="" then rank=r end
                    end
                    add(info.spellID,name,rank,info.iconID,
                        read(api.IsSpellBookItemLowRank,slot,bank))
                end
            end
        end
    end
end
local function legacy(add)
    local getName=GetSpellBookItemName or GetSpellName
    if not getName then return end
    local bank=BOOKTYPE_SPELL or "spell"
    for slot=1,2048 do
        local name,rank,id=read(getName,slot,bank)
        if not name then break end
        local kind,action,spell=read(GetSpellBookItemInfo,slot,bank)
        if (not kind or kind=="SPELL") and not read(IsPassiveSpell,slot,bank) then
            if not number(id) then id=number(spell) and spell or action end
            if not number(id) then
                local link=read(GetSpellLink,slot,bank)
                if type(link)=="string" then id=tonumber(link:match("spell:(%d+)")) end
            end
            if number(id) then add(id,name,rank,read(GetSpellTexture,slot,bank)) end
        end
    end
end
function book.refresh()
    local ids,groups,list={},{},{}
    local function add(id,name,rank,icon,low)
        if ids[id] or U.private(name) or U.private(icon) or U.private(rank) then return end
        if not name or name=="" or not icon then
            local spell,art=read(U.spell,id)
            if not name or name=="" then name=spell end
            icon=icon or art
        end
        if type(name)~="string" or name=="" then return end
        if not rank or rank=="" then rank=subtext(id) end
        local n=rankNumber(rank)
        local key=fold(name)
        local group=groups[key]
        if not group then
            group={name=name,key=key,rows={},ranks={}}
            groups[key]=group;list[#list+1]=group
        end
        local row={name=name,id=id,rank=n,icon=icon or 134400,low=low,group=group}
        ids[id]=row;group.rows[#group.rows+1]=row
        if n then
            row.label=name.." ("..(rank or tostring(n))..")"
            if group.ranks[n]==nil then group.ranks[n]=row else group.ranks[n]=false end
        end
    end
    modern(add)
    if not next(ids) then legacy(add) end
    for _,g in ipairs(list) do
        table.sort(g.rows,function(a,b) return (a.rank or 0)>(b.rank or 0) end)
        local highest,topCount=nil,0
        for _,r in ipairs(g.rows) do
            if r.low==false then highest=r;topCount=topCount+1 end
        end
        local first=g.rows[1]
        if topCount==1 then g.best=highest
        elseif #g.rows==1 or (first.rank and g.ranks[first.rank]) then g.best=first end
    end
    table.sort(list,function(a,b) return a.key<b.key end)
    byID,byName,names=ids,groups,list
end
function book.entry(id) return byID[id] end
function book.resolve(v)
    if not v or not v.spellID then return end
    local id=v.spellID
    if v.fixed or v.petSpell then return id end
    local row=byID[id]
    local name=not row and next(byName) and read(U.spell,id)
    local g=row and row.group or name and byName[fold(name)]
    local best=g and g.best
    if best and best.id~=id then
        if row and row.low and best.low==false then return best.id end
        local rank=row and row.rank or rankNumber(subtext(id))
        if rank and best.rank and best.rank>rank then return best.id end
    end
    return id
end
local function choice(row,fixed) return {row=row,fixed=fixed} end
function book.match(text)
    local query=fold(text)
    local result,exact={},nil
    if query=="" then return result end
    local base,suffix=query:match("^(.-)%s*%((.*)$")
    if base and not byName[query] then
        local g=byName[base]
        if g then
            suffix=trim(suffix:gsub("%)$",""))
            if suffix=="" and g.best then result[1]=choice(g.best) end
            for _,r in ipairs(g.rows) do
                if r.rank and g.ranks[r.rank] then
                    local n=tostring(r.rank)
                    local localized=fold(r.label):match("%(([^()]*)%)$") or ""
                    local typed=suffix:match("^rank%s*(%d*)$") or suffix:match("^rang%s*(%d*)$") or suffix
                    if n:find(typed,1,true)==1 or localized:find(suffix,1,true)==1 then
                        local item=choice(r,true)
                        result[#result+1]=item
                        if n==typed or localized==suffix then exact=item end
                    end
                end
            end
        end
    else
        local other={}
        for _,g in ipairs(names) do
            local at=g.key:find(query,1,true)
            if at and g.best then
                local item=choice(g.best)
                local dest=at==1 and result or other
                dest[#dest+1]=item
                if query==g.key then exact=item end
            end
        end
        for _,v in ipairs(other) do result[#result+1]=v end
    end
    if exact and result[1]~=exact then
        for i,item in ipairs(result) do
            if item==exact then table.remove(result,i);table.insert(result,1,exact);break end
        end
    end
    return result,exact
end

-- Identify a required shaman tool from the spell's own requirement
-- line. A spell name, school or general usability failure is insufficient.
local tools={
    [5175]={"Earth Totem","Erdtotem","Totem der Erde"},
    [5176]={"Fire Totem","Feuertotem","Totem des Feuers"},
    [5177]={"Water Totem","Wassertotem","Totem des Wassers"},
    [5178]={"Air Totem","Lufttotem","Totem der Luft"},
}
local requirements={}
local headings={tools=true,tool=true,requires=true,werkzeug=true,werkzeuge=true,["benötigt"]=true,totems=true}
local function toolLine(line)
    if U.private(line) or type(line)~="table" then return end
    local raw=line.leftText
    if U.private(raw) or type(raw)~="string" then return end
    local right=line.rightText
    local paired=raw:match(":%s*$") and not U.private(right) and type(right)=="string"
    if paired then raw=raw.." "..right end
    local text=fold(raw:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|H.-|h",""):gsub("|h",""):gsub("[%[%]]",""))
    local head,name=text:match("^(.-):%s*(.*)$")
    if head and not headings[trim(head)] then return end
    name=name or text:gsub("^requires%s+",""):gsub("^benötigt%s+","")
    name=trim(name:gsub("%s*%(%d+%)$",""))
    for item,names in pairs(tools) do
        for _,tool in ipairs(names) do
            if name==fold(tool) then
                local c=line.leftColor
                if paired then c=line.rightColor end
                local red=raw:lower():find("|cffff2020",1,true)
                if not U.private(c) and type(c)=="table" and not U.private(c.r) and not U.private(c.g)
                    and type(c.r)=="number" and type(c.g)=="number" then red=red or (c.r>.8 and c.g<.35) end
                return item,L(names[2],names[1]),red
            end
        end
    end
end
local playerClass
function U.missingTotem(id,unavailable)
    if not C_TooltipInfo or not C_TooltipInfo.GetSpellByID then return end
    if not playerClass then playerClass=select(2,read(UnitClass,"player")) end
    if playerClass and playerClass~="SHAMAN" then return end
    local now=GetTime()
    local entry=requirements[id]
    if not entry or now>=entry.expires then
        entry={expires=now+1};requirements[id]=entry
        local info=read(C_TooltipInfo.GetSpellByID,id)
        local lines=type(info)=="table" and info.lines
        if U.private(lines) or type(lines)~="table" then return end
        for i=2,math.min(12,#lines) do
            local item,name,red=toolLine(lines[i])
            if item then entry.item,entry.name,entry.red=item,name,red;break end
        end
        if not entry.item then entry.expires=now+30 end
    end
    if entry.item then
        local count=read(C_Item and C_Item.GetItemCount or GetItemCount,entry.item,false)
        if count==0 or (count==nil and entry.red and unavailable) then return entry.name end
    end
end

-- Only one slot can be edited. Capture its route on entry, so changing
-- modifiers, paging or learning a new spell cannot redirect an edit.
function U.spellEditor(page,note)
    local f=U.inset(page,0,0,150,30)
    f:SetFrameLevel(page:GetFrameLevel()+32);f:Hide()
    local box=CreateFrame("EditBox",nil,f,"InputBoxTemplate")
    box:SetPoint("TOPLEFT",8,-2);box:SetSize(138,26);box:SetAutoFocus(false)
    box:SetMaxLetters(120);box:SetMultiLine(false);box.spellInput=true
    local list=U.inset(f,0,0,258,1)
    list:EnableMouse(true);list:EnableMouseWheel(true);list:Hide()
    local choices,buttons,offset,exact={}, {},0,nil
    local current,commit,start,blur
    local function close()
        if not current then return end
        current=nil;commit=nil;blur=nil
        box:ClearFocus();list:Hide();f:Hide()
        note:SetText(start.note)
    end
    local function accept(item)
        if not current or not item then return end
        local apply=commit
        close()
        if U.lock() then return end
        local r=item.row
        if byID[r.id]==r then
            apply({type="spell",value=r.name,spellID=r.id,fixed=item.fixed})
        end
    end
    local previous,nextPage,count
    local function draw()
        if not current then return end
        local total=#choices
        list:SetShown(total>0)
        if total==0 then return end
        offset=math.max(0,math.min(offset,math.floor((total-1)/6)*6))
        for i,b in ipairs(buttons) do
            local item=choices[offset+i]
            b.item=item;b:SetShown(item~=nil)
            if item then
                local rank=item.row.rank
                b.art:SetTexture(item.row.icon);b.text:SetText(item.row.name)
                b.text:SetWidth(rank and 151 or 217)
                b.rank:SetText(rank and ((item.fixed and "R" or "Auto · ")..rank) or "")
                U.active(b,i==1)
            end
        end
        previous:SetShown(offset>0);nextPage:SetShown(offset+6<total)
        count:SetShown(total>6);count:SetText(1+offset/6 .." / "..math.ceil(total/6))
        list:SetHeight(6+math.min(6,total)*26+(total>6 and 25 or 0))
    end
    local function turn(step)
        blur=nil;box:SetFocus();offset=offset+step*6;draw()
    end
    for i=1,6 do
        local b=U.choice(list,"",3,3+(i-1)*26,252,25,function(self) accept(self.item) end)
        b.art=U.icon(b,nil,3,2,21,true)
        b.rank=U.small(b,"",183,7,63,U.gold,"RIGHT")
        b.text:ClearAllPoints();b.text:SetPoint("TOPLEFT",30,-6);b.text:SetWidth(217);b.text:SetJustifyH("LEFT")
        b.spellChoice=i;buttons[i]=b
    end
    previous=U.choice(list,"<",3,159,44,23,function() turn(-1) end)
    nextPage=U.choice(list,">",211,159,44,23,function() turn(1) end)
    count=U.small(list,"",51,165,155,U.gold,"CENTER")
    list:SetScript("OnMouseWheel",function(_,d) turn(d>0 and -1 or 1) end)
    local function search()
        if not current then return end
        choices,exact=book.match(box:GetText())
        offset=0;draw()
        if not next(names) then
            note:SetText(L("Zauberbuch nicht lesbar. Zauber aus dem Buch ablegen.",
                "Spellbook unavailable. Drag a spell from the book."))
        elseif #choices==0 and trim(box:GetText())~="" then
            note:SetText(L("Kein erlernter Zauber gefunden. Belegung bleibt erhalten.",
                "No learned spell matches. Your assignment is unchanged."))
        else
            note:SetText(L("Tab übernimmt den Vorschlag. Für einen festen Rang ( eingeben. Esc bricht ab.",
                "Tab accepts a match. Type ( to choose a rank. Esc cancels."))
        end
    end
    box:SetScript("OnTextChanged",search)
    box:SetScript("OnTabPressed",function() accept(choices[offset+1]) end)
    box:SetScript("OnEnterPressed",function()
        if exact then accept(exact)
        elseif trim(box:GetText())=="" then close()
        else note:SetText(L("Vollständigen Namen eingeben oder einen Vorschlag wählen.",
            "Enter a full spell name or choose a suggestion.")) end
    end)
    box:SetScript("OnEscapePressed",close)
    box:SetScript("OnEditFocusLost",function() if current then blur=true end end)
    box:SetScript("OnEditFocusGained",function() blur=nil end)
    -- Let a click on a suggestion finish before considering focus loss.
    f:SetScript("OnUpdate",function()
        if InCombatLockdown() then close()
        elseif blur and not list:IsMouseOver() then
            if exact and box:GetText()~=start.text then accept(exact) else close() end
        end
    end)
    function f.open(slot,id,fixed,ranks,apply)
        close();GameTooltip:Hide()
        local row=byID[id]
        local name=row and row.name or id and read(U.spell,id) or ""
        local text=ranks and name.."(" or fixed and row and row.label or name
        current=slot;commit=apply;start={text=text,note=note:GetText()}
        f:ClearAllPoints();f:SetPoint("TOPLEFT",slot,"TOPLEFT",35,-3)
        list:ClearAllPoints()
        local down=slot.line<=4
        local side=slot.group=="friendly" and "LEFT" or "RIGHT"
        list:SetPoint((down and "TOP" or "BOTTOM")..side,slot,(down and "BOTTOM" or "TOP")..side,0,0)
        f:Show();box:SetText(text);box:SetFocus()
        if ranks then box:HighlightText(0,0);box:SetCursorPosition(#text)
        else box:HighlightText() end
        search()
    end
    f.close=close
    return f
end
