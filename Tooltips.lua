-- CraftScout tooltips for crafting mats and skinning.
--
-- Item tooltips: for any crafting profession you have (Leatherworking, Tailoring,
-- Enchanting, ...), list the known recipes that still give skill-ups and use this
-- item, with how many you have vs need.
--
-- Unit tooltips: on beasts / dragonkin, if you have Skinning, show the skinning
-- skill needed, your skill-up chance color and the leather they typically drop.
-- Skinning rules are Classic's (not confirmed on Forever).

local CS = CraftScout
if not CS then return end
local S, try = CS.S, CS.try

local SKINNING = 393

-------------------------------------------------------------------------------
-- reagent -> skill-up recipes, per crafting profession (cached)
-------------------------------------------------------------------------------
local usesCache, usesAt = nil, 0
function CS.InvalidateUses() usesCache = nil end

local function buildUses()
    local out = {}  -- [itemId] = { { profId, profName, recipes = { {id, r, color, need} } } }
    local lib, cdb = CS.Lib(), CS.CharDB()
    if not (lib and cdb) then return out end
    out.unscanned = {}
    for _, p in ipairs(CS.GetPlayerProfessions()) do
        local recipes = lib:GetRecipes(p.id)
        if recipes then
            local known = cdb.known[p.id]
            if not known then out.unscanned[#out.unscanned + 1] = p.name or CS.PROF_NAMES[p.id] end
            known = known or {}
            for rid, r in pairs(recipes) do
                local isKnown = known[rid] or (lib.IsAutoTaughtRecipe and lib:IsAutoTaughtRecipe(rid))
                local col = isKnown and CS.KnownColor(p.id, rid, r, p.rank or 0) or "locked"
                if isKnown and (col == "orange" or col == "yellow" or col == "green") and type(r.reagents) == "table" then
                    for mat, n in pairs(r.reagents) do
                        local byProf = out[mat] or {}
                        out[mat] = byProf
                        local e = byProf[p.id]
                        if not e then
                            e = { profId = p.id, profName = p.name or CS.PROF_NAMES[p.id], recipes = {} }
                            byProf[p.id] = e
                        end
                        e.recipes[#e.recipes + 1] = { id = rid, r = r, color = col, need = n }
                    end
                end
            end
        end
    end
    local CO = CS.COLOR_ORDER
    for mat, byProf in pairs(out) do
        if type(mat) == "number" then
            for _, e in pairs(byProf) do
                table.sort(e.recipes, function(a, b)
                    if a.color ~= b.color then return CO[a.color] < CO[b.color] end
                    return a.need < b.need
                end)
            end
        end
    end
    return out
end

function CS.MatUses()
    if usesCache and GetTime() - usesAt < 10 then return usesCache end
    usesCache, usesAt = buildUses(), GetTime()
    return usesCache
end

local function addMatLines(tt, itemId)
    local ui = CS.GetUI and CS.GetUI()
    if not (ui and ui.matTooltip) or type(itemId) ~= "number" then return end
    local uses = CS.MatUses()
    local byProf = uses[itemId]
    if not byProf then return end
    local have = CS.ItemCount(itemId, ui.includeBank)
    for _, e in pairs(byProf) do
        local n = #e.recipes
        tt:AddLine(("%s: used by %d skill-up%s (you have %d)"):format(e.profName, n, n == 1 and "" or "s", have), 0.9, 0.6, 0.2)
        for i, rec in ipairs(e.recipes) do
            if i > 4 then
                tt:AddLine(("    +%d more"):format(n - 4), 0.6, 0.6, 0.6)
                break
            end
            local enough = have >= rec.need
            tt:AddLine(("    |c%s%s|r  %s%d|r"):format(CS.COLOR_HEX[rec.color] or "ffffffff",
                CS.RecipeName(e.profId, rec.id, rec.r), enough and "|cff40c040x" or "|cffff6060x", rec.need), 1, 1, 1)
        end
    end
end

-------------------------------------------------------------------------------
-- skinning (Classic rules)
-------------------------------------------------------------------------------
local function skinningReq(level)
    if level <= 10 then return 1 end
    if level <= 20 then return (level - 10) * 10 end
    return level * 5
end

local function skinningColor(skill, req)
    if skill < req then return "locked" end
    if skill >= req + 100 then return "gray" end
    if skill >= req + 50 then return "green" end
    if skill >= req + 25 then return "yellow" end
    return "orange"
end

-- typical leather by mob level (approximate, Classic)
local LEATHER = {
    { 19, 2318 },  -- Light Leather
    { 29, 2319 },  -- Medium Leather
    { 39, 4234 },  -- Heavy Leather
    { 49, 4304 },  -- Thick Leather
    { 99, 8170 },  -- Rugged Leather
}
local LEATHER_NAMES = { [2318] = "Light Leather", [2319] = "Medium Leather", [4234] = "Heavy Leather",
                        [4304] = "Thick Leather", [8170] = "Rugged Leather" }
local SKINNABLE_TYPES = { Beast = true, Dragonkin = true }

local function skinningSkill()
    for _, p in ipairs(CS.GetPlayerProfessions()) do
        if p.id == SKINNING then return p.rank or 0 end
    end
end

local function addSkinningLines(tt, unit)
    local ui = CS.GetUI and CS.GetUI()
    if not (ui and ui.skinTooltip) or not unit then return end
    if S(try(UnitIsPlayer, unit)) ~= false then return end
    local skill = skinningSkill()
    if not skill then return end
    local ctype = S(try(UnitCreatureType, unit))
    if not (ctype and SKINNABLE_TYPES[ctype]) then return end
    local level = S(try(UnitLevel, unit))
    if type(level) ~= "number" then return end
    if level < 1 then
        tt:AddLine("Skinning: level unknown (??)", 0.9, 0.6, 0.2)
        return
    end
    local req = skinningReq(level)
    local col = skinningColor(skill, req)
    local label
    if col == "locked" then
        label = ("|cffff6060needs %d (you have %d)|r"):format(req, skill)
    else
        label = ("|c%s%s|r (needs %d)"):format(CS.COLOR_HEX[col], col == "gray" and "no skill-up" or col, req)
    end
    tt:AddLine("Skinning: " .. label, 0.9, 0.6, 0.2)
    for _, band in ipairs(LEATHER) do
        if level <= band[1] then
            local id = band[2]
            local name = CS.ItemName(id) or LEATHER_NAMES[id]
            local line = "    typically " .. name
            -- tie it back to crafting: is this leather used by your skill-ups?
            local uses = CS.MatUses()[id]
            if uses then
                local n = 0
                for _, e in pairs(uses) do n = n + #e.recipes end
                line = line .. (" |cff40c040(used by %d skill-up%s)|r"):format(n, n == 1 and "" or "s")
            end
            tt:AddLine(line, 0.8, 0.8, 0.8)
            break
        end
    end
end

-------------------------------------------------------------------------------
-- hooks
-------------------------------------------------------------------------------
local function onItem(tt, data)
    if not tt or not tt.AddLine or (tt.IsForbidden and tt:IsForbidden()) then return end
    local ok, err = pcall(function()
        local itemId = data and S(data.id)
        if type(itemId) ~= "number" and tt.GetItem then
            local _, link, id = try(tt.GetItem, tt)
            itemId = S(id) or (S(link) and tonumber(link:match("item:(%d+)")))
        end
        addMatLines(tt, itemId)
    end)
    if not ok then CS.LogError("mattooltip", err) end
end

local function onUnit(tt)
    if not tt or not tt.AddLine or (tt.IsForbidden and tt:IsForbidden()) then return end
    local ok, err = pcall(function()
        local unit
        if tt.GetUnit then
            local _, u = try(tt.GetUnit, tt)
            unit = S(u)
        end
        unit = unit or "mouseover"
        if not S(try(UnitExists, unit)) then return end
        addSkinningLines(tt, unit)
    end)
    if not ok then CS.LogError("unittooltip", err) end
end

local TDP = TooltipDataProcessor
if TDP and TDP.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    if Enum.TooltipDataType.Item then TDP.AddTooltipPostCall(Enum.TooltipDataType.Item, onItem) end
    if Enum.TooltipDataType.Unit then TDP.AddTooltipPostCall(Enum.TooltipDataType.Unit, onUnit) end
elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tt) onItem(tt) end)
    GameTooltip:HookScript("OnTooltipSetUnit", function(tt) onUnit(tt) end)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED", "TRADE_SKILL_LIST_UPDATE" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function() usesCache = nil end)
