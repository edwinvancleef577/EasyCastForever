local _,U=...
local L=U.L
local named={SPACE=true,TAB=true,BACKSPACE=true,INSERT=true,DELETE=true,HOME=true,END=true,
    PAGEUP=true,PAGEDOWN=true,UP=true,DOWN=true,LEFT=true,RIGHT=true,NUMPADPLUS=true,
    NUMPADMINUS=true,NUMPADMULTIPLY=true,NUMPADDIVIDE=true,NUMPADDECIMAL=true}
local function normalize(k)
    if type(k)~="string" then return end
    k=k:upper():match("^%s*(.-)%s*$")
    local f=tonumber(k:match("^F(%d+)$"))
    if k:match("^[A-Z0-9]$") or named[k] or k:match("^NUMPAD%d$") or
        (f and f>=1 and f<=24 and k=="F"..f) then return k end
end
-- Stable key names in the profile. The numeric routes are rebuilt whenever
-- a row moves. Clear only the add-on's temporary overrides.
function U.keyRows(db,buttons,input,labels,mods)
    local pageSize=8
    local grid={offset=0,labels={},pageSize=pageSize}
    local confirm,expires
    local list={}
    local function find(k)
        for i,v in ipairs(list) do if v==k then return i end end
    end
    if type(db.extraKeys)=="table" then
        for _,raw in ipairs(db.extraKeys) do
            local k=normalize(raw)
            if k and not find(k) and #list<20 then list[#list+1]=k end
        end
    end
    db.extraKeys=list
    local function rebuild()
        for i=#buttons,8,-1 do buttons[i]=nil;input[i]=nil;labels[i]=nil end
        for j,k in ipairs(list) do
            buttons[7+j]="Key"..k;input[7+j]=k;labels[7+j]=k
        end
    end
    rebuild()
    local function embedded(i)
        for _,mod in ipairs(mods) do
            local k=mod..buttons[i]
            if db.bindings.friendly[k] or db.bindings.hostile[k] then return true end
        end
    end
    function grid.add(raw)
        if U.lock() then return end
        local k=normalize(raw)
        if not k then return U.say(L("Taste eingeben, z. B. F6, F oder NUMPAD1.","Enter a key such as F6, F or NUMPAD1.")) end
        local j=find(k)
        if not j then
            if #list>=20 then return U.say(L("Maximal 20 weitere Tasten.","Up to 20 extra keys.")) end
            j=#list+1;list[j]=k;rebuild()
        end
        confirm=nil
        grid.offset=math.floor((6+j)/pageSize)*pageSize
        grid.refresh()
        if grid.box then grid.box:ClearFocus();grid.box:SetText("") end
    end
    function grid.remove(i)
        if U.lock() or not buttons[i] or i<=7 then return end
        local removed,last=buttons[i],#buttons
        if embedded(i) then
            if confirm~=removed or GetTime()>expires then
                confirm=removed;expires=GetTime()+5
                grid.note:SetText(labels[i]..L(" · Zum Löschen aller Belegungen erneut auf – klicken.",
                    " · Click – again within 5s to remove this key and all its spells."))
                return
            end
            for _,mod in ipairs(mods) do
                db.bindings.friendly[mod..removed]=nil
                db.bindings.hostile[mod..removed]=nil
            end
        end
        confirm=nil
        table.remove(list,i-7);rebuild()
        grid.offset=math.min(grid.offset,math.floor((#buttons-1)/pageSize)*pageSize)
        grid.refresh(removed,last)
    end
    function grid.build(page,glyph,cell,refresh,paint)
        grid.refresh=refresh
        for line=1,pageSize do
            local y=111+(line-1)*38
            local entry={}
            grid.labels[line]=entry
            entry.art=U.icon(page,glyph(line),14,y+6,28)
            entry.text=U.label(page,labels[line],49,y+13,71)
            entry.remove=U.button(page,"–",88,y+7,27,25,function() grid.remove(grid.offset+line) end)
            U.tip(entry.remove,L("Taste entfernen","Remove key"),L("Leere Zeilen sofort entfernen. Bei belegten Tasten zum Bestätigen innerhalb von 5 Sekunden erneut klicken.",
                "Empty rows are removed immediately. Click twice within 5 seconds to remove a key with spells on any modifier."))
            cell("friendly",line,122,y);cell("hostile",line,342,y)
        end
        local box=CreateFrame("EditBox",nil,page,"InputBoxTemplate");grid.box=box
        box:SetAutoFocus(false);box:SetMaxLetters(16);box:SetSize(107,26);box:SetPoint("TOPLEFT",22,-424)
        box:SetScript("OnEnterPressed",function() grid.add(box:GetText()) end)
        box:SetScript("OnEscapePressed",function() box:ClearFocus() end)
        local add=U.button(page,L("+ Taste","+ Add key"),138,424,116,26,function() grid.add(box:GetText()) end)
        U.tip(add,L("Taste hinzufügen","Add key"),L("Freie Taste eingeben, etwa F6 oder NUMPAD1.","Type a free key such as F6 or NUMPAD1."))
        grid.prev=U.button(page,"<",374,424,33,26,function() grid.offset=math.max(0,grid.offset-pageSize);paint() end)
        grid.index=U.small(page,"",407,431,105,U.gold,"CENTER")
        grid.next=U.button(page,">",512,424,33,26,function()
            if grid.offset+pageSize<#buttons then grid.offset=grid.offset+pageSize;paint() end
        end)
        local hint=L("× löscht einen Zauber.   – entfernt die Taste.   Shift beim Ablegen fixiert den Rang.",
            "× clears a spell.   – removes a key.   Shift when dropping locks the rank.")
        grid.note=U.small(page,hint,17,460,526)
        local function reset()
            confirm=nil;grid.note:SetText(hint)
        end
        page:HookScript("OnHide",reset)
        page:HookScript("OnUpdate",function() if confirm and GetTime()>expires then reset() end end)
        function grid.paint()
            reset()
            grid.prev:SetShown(grid.offset>0);grid.next:SetShown(grid.offset+pageSize<#buttons)
            grid.index:SetText((1+grid.offset/pageSize).." / "..math.ceil(#buttons/pageSize))
            for line,r in ipairs(grid.labels) do
                local i=line+grid.offset
                r.art:SetShown(i<=7);r.text:SetShown(buttons[i]~=nil);r.remove:SetShown(i>7 and buttons[i]~=nil)
                r.text:ClearAllPoints();r.text:SetPoint("TOPLEFT",i<=7 and 49 or 15,-124-(line-1)*38)
                r.text:SetText(labels[i] or "")
            end
        end
    end
    return grid
end
