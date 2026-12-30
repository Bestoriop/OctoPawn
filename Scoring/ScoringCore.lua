-------------------------------------------------
-- OctoPawn Scoring/ScoringCore.lua
-------------------------------------------------

-- Caps PAR PROFIL (sur le total de l'équipement porté) :
--   OctoPawnDB.caps[profil][stat] = { softCap = X, postValue = Y }
--   softCap   = plafond de la stat (ex. 9 pour 9 % de hit)
--   postValue = valeur par point AU-DELÀ du plafond (remplace le poids du profil)
-- Aucun cap par défaut : à définir dans l'onglet Weights (case "Show caps").
function OctoPawn_GetDefaultDR()
    return {}
end

-- caps nil = caps du profil actif
local function ResolveCaps(caps)
    if caps then return caps end
    if OctoPawn_GetCapsForRole and OctoPawnDB then
        return OctoPawn_GetCapsForRole(OctoPawnDB.role) or {}
    end
    return {}
end

-- Renvoie la config de cap d'une stat, ou nil si pas de cap actif
function OctoPawn_GetDR(stat, caps)
    caps = ResolveCaps(caps)
    local d = caps[stat]
    if not d then return nil end
    local cap = tonumber(d.softCap)
    local post = tonumber(d.postValue)
    if not cap or cap <= 0 or not post then return nil end
    return d
end

-- Valeur d'un total "total" pour une stat : poids jusqu'au cap, postValue au-delà
local function CapValue(stat, total, weight, caps)
    local d = OctoPawn_GetDR(stat, caps)
    if not d then return total * weight end
    local cap = tonumber(d.softCap)
    local post = tonumber(d.postValue)
    if total <= cap then return total * weight end
    return cap * weight + (total - cap) * post
end

-- Vrai si au moins un profil possède un cap (sinon inutile de scanner l'équipement)
local function HasCaps()
    if not (OctoPawnDB and type(OctoPawnDB.caps) == "table") then return false end
    local role, caps, stat
    for role, caps in pairs(OctoPawnDB.caps) do
        if type(caps) == "table" then
            for stat in pairs(caps) do
                if OctoPawn_GetDR(stat, caps) then return true end
            end
        end
    end
    return false
end

-- baseTotals : totaux de stats de l'équipement "de base" pour le calcul des caps
--   nil   = déterminé automatiquement d'après l'emplacement de l'objet survolé
--   false = aucun cap (utilisé pour les scans internes)
--   table = totaux fournis par l'appelant
-- Renvoie : score, results, totals (stats brutes de l'objet)
function OctoPawn_ScoreTooltip(tooltip, overrideWeights, baseTotals, caps)
    local weights = overrideWeights
    if not weights then
        weights = (OctoPawnDB and OctoPawnDB.weights) or (OctoPawn_GetDefaultWeights and OctoPawn_GetDefaultWeights()) or {}
    end
    local patterns = OctoPawn_StatPatterns or {}
    local totals = {}
    local pastDPS = false
    local ignoreEnchants = OctoPawnDB and OctoPawnDB.ignoreEnchants
    local numLines = tooltip:NumLines()
    local i
    for i = 1, numLines do
        local lineObj = getglobal(tooltip:GetName() .. "TextLeft" .. i)
        if lineObj then
            local line = lineObj:GetText()
            if line then
                local upper = string.upper(line)
                local isChanceOnHit = string.find(upper, "CHANCE ON HIT") ~= nil
                local isThorns = string.find(upper, "TO THE ATTACKER") ~= nil
                local isMeleeBonus = string.find(upper, "DAMAGE TO YOUR MELEE ATTACKS") ~= nil
                -- Lignes "Allows X% of your Mana/Health regeneration to ..." : ne comptent que pour leur stat dédiée
                -- (sinon le "Mana"/"Health" de la phrase serait compté en plus comme MANA / HEALTH bruts)
                -- Lignes "... health/mana per 5 sec" : comptent pour HEALTH PER 5 / MANA PER 5, pas en plus comme HEALTH / MANA bruts
                local isPer5 = (string.find(upper, "HEALTH PER 5") or string.find(upper, "MANA PER 5")) ~= nil
                local isRegenPct = (string.find(upper, "REGENERATION TO CONTINUE WHILE CASTING") or string.find(upper, "REGENERATION TO WORK WHILE IN COMBAT")) ~= nil
                -- Option "Ignore enchants" : on saute les lignes d'enchant
                -- (la ligne 1 est le nom de l'objet, vert sur les objets inhabituels)
                local isEnchant = false
                if ignoreEnchants and i > 1 and OctoPawn_IsEnchantLine then
                    local r, g, b = lineObj:GetTextColor()
                    isEnchant = OctoPawn_IsEnchantLine(upper, r, g, b)
                end
                if not isEnchant and not (OctoPawn_IsSetBonusLine and OctoPawn_IsSetBonusLine(upper)) then
                    if string.find(upper, "DAMAGE PER SECOND") or string.find(upper, "DPS") then pastDPS = true end
                    if pastDPS or not string.find(upper, "DAMAGE") or string.find(upper, "PER SECOND") or string.find(upper, "SPELLS") or string.find(upper, "SPELL DAMAGE") or string.find(upper, "RETURNED AS HEALING") or isThorns or isMeleeBonus then
                        if not string.find(upper, "REQUIRES") and not string.find(upper, "SOULBOUND") and
                           not string.find(upper, "UNIQUE") and not string.find(upper, "LEVEL") and
                           not string.find(upper, "BIND") and not string.find(upper, "MADE BY") then
                            local matchedThisLine = {}
                            local _, entry
                            for _, entry in ipairs(patterns) do
                                if string.find(upper, entry.pattern) and not matchedThisLine[entry.stat] then
                                    local skip = false
                                    if (isThorns and entry.stat ~= "THORNS") or (isMeleeBonus and entry.stat ~= "MAGIC MELEE DMG") then skip = true  -- ligne de dégâts renvoyés : ne compte que pour THORNS (pas comme dégâts de sorts)
                                    elseif isRegenPct and entry.stat ~= "CASTING REGEN" and entry.stat ~= "COMBAT HEALTH REG" then skip = true
                                    elseif isPer5 and (entry.stat == "HEALTH" or entry.stat == "MANA") then skip = true
                                    elseif entry.stat == "CRIT" and string.find(upper, "SPELL") and not string.find(upper, "SPELLS AND ATTACKS") then skip = true
                                    elseif entry.stat == "CRIT" and string.find(upper, "CRITICAL STRIKE WITH RANGED") then skip = true
                                    elseif entry.stat == "HIT" and isChanceOnHit then skip = true
                                    elseif entry.stat == "HIT" and string.find(upper, "SPELL") and not string.find(upper, "SPELLS AND ATTACKS") then skip = true
                                    elseif isChanceOnHit and (entry.stat == "HIT" or entry.stat == "CRIT"
                                        or entry.stat == "STRENGTH" or entry.stat == "AGILITY"
                                        or entry.stat == "STAMINA" or entry.stat == "INTELLECT"
                                        or entry.stat == "SPIRIT" or entry.stat == "ARMOR"
                                        or entry.stat == "ARMOR BONUS") then
                                        skip = true
                                    elseif entry.stat == "ARMOR" or entry.stat == "ARMOR BONUS" then
                                        -- Armure de base : ligne blanche "123 Armor" (nombre puis Armor, rien d'autre)
                                        -- Bonus : toute autre ligne avec ARMOR (ex. "Reinforced Armor +32", "+32 Armor")
                                        local isBaseArmor = string.find(upper, "^%s*%d+%s+ARMOR%s*$") ~= nil
                                        if string.find(upper, "PENETRATION") or string.find(upper, "IGNORE") then
                                            skip = true
                                        elseif entry.stat == "ARMOR" and not isBaseArmor then
                                            skip = true
                                        elseif entry.stat == "ARMOR BONUS" and isBaseArmor then
                                            skip = true
                                        end
                                    elseif (entry.stat == "SPELL DAMAGE" or entry.stat == "SPELL POWER") then
                                        if matchedThisLine["NATURE DAMAGE"] or matchedThisLine["FIRE DAMAGE"]
                                            or matchedThisLine["FROST DAMAGE"] or matchedThisLine["SHADOW DAMAGE"]
                                            or matchedThisLine["ARCANE DAMAGE"] or matchedThisLine["HOLY DAMAGE"]
                                            or (entry.stat == "SPELL DAMAGE" and matchedThisLine["SPELL POWER"]) then
                                            skip = true
                                        end
                                    elseif entry.stat == "ATTACK POWER" then
                                        -- Feral / ranged / undead AP lines contain "ATTACK POWER" but are not melee AP
                                        if matchedThisLine["FERAL ATTACK POWER"]
                                            or matchedThisLine["RANGED ATTACK POWER"]
                                            or matchedThisLine["ATTACK POWER UNDEAD"]
                                            or string.find(upper, "FERAL")
                                            or string.find(upper, "IN CAT")
                                            or string.find(upper, "IN BEAR")
                                            or string.find(upper, "MOONKIN")
                                            or string.find(upper, "RANGED ATTACK POWER")
                                            or string.find(upper, "VERSUS UNDEAD")
                                            or string.find(upper, "AGAINST UNDEAD")
                                            then
                                            skip = true
                                        end
                                    end
                                    if not skip then
                                        local num = OctoPawn_ExtractNumberNearStat and OctoPawn_ExtractNumberNearStat(line, upper, entry.pattern)
                                        if not num then
                                            local _, _, captured = string.find(line, "([%+%-]?%d+%.?%d*)")
                                            if captured then num = tonumber(captured) end
                                        end
                                        if not num and entry.stat == "LIFESTEAL" then
                                            local _, _, captured = string.find(line, "([%+%-]?%d+)%s*%%")
                                            if captured then num = tonumber(captured) end
                                        end
                                        -- Prefer the % chance number on extra-attack proc lines
                                        -- e.g. "2% chance to get 1 extra attack" → 2, not 1
                                        if entry.stat == "EXTRA ATTACK" then
                                            local _, _, pct = string.find(line, "([%+%-]?%d+%.?%d*)%s*%%")
                                            if pct then num = tonumber(pct) end
                                        end
                                        if num then
                                            matchedThisLine[entry.stat] = true
                                            totals[entry.stat] = (totals[entry.stat] or 0) + num
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    if baseTotals == nil and OctoPawn_AutoBase then
        baseTotals = OctoPawn_AutoBase(tooltip)
    end
    local score, results = OctoPawn_ScoreTotals(totals, weights, baseTotals or nil, caps)
    return score, results, totals
end

-- Score d'un jeu de totaux de stats, avec caps évalués sur (base + totals)
-- Le gain d'une stat = valeur(base + totals) - valeur(base)
function OctoPawn_ScoreTotals(totals, overrideWeights, base, caps)
    local weights = overrideWeights
    if not weights then
        weights = (OctoPawnDB and OctoPawnDB.weights) or (OctoPawn_GetDefaultWeights and OctoPawn_GetDefaultWeights()) or {}
    end
    local results = {}
    local totalScore = 0
    local stat, value
    for stat, value in pairs(totals or {}) do
        local weight = weights[stat]
        -- Sans poids dédié, le bonus d'armure hérite du poids de l'armure
        if weight == nil and stat == "ARMOR BONUS" then
            weight = weights["ARMOR"]
        end
        if weight == nil then weight = 1.0 end
        local b = (base and base[stat]) or 0
        local contribution = CapValue(stat, b + value, weight, caps) - CapValue(stat, b, weight, caps)
        local effective = value
        if weight ~= 0 then effective = contribution / weight end
        totalScore = totalScore + contribution
        table.insert(results, {
            stat = stat,
            value = value,
            effective = effective,
            weight = weight,
            score = contribution,
        })
    end
    return totalScore, results
end


local function GetScanTooltip()
    if not OctoPawnScanTooltip then
        OctoPawnScanTooltip = CreateFrame("GameTooltip", "OctoPawnScanTooltip", nil, "GameTooltipTemplate")
        OctoPawnScanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    end
    return OctoPawnScanTooltip
end

function OctoPawn_GetScanTooltip()
    return GetScanTooltip()
end

-- Totaux de stats par emplacement équipé (mis en cache tant que le lien de l'objet
-- et l'option "Ignore enchants" ne changent pas)
local equipCache = {}

function OctoPawn_SlotTotals(slot)
    local link = GetInventoryItemLink("player", slot)
    if not link then
        equipCache[slot] = nil
        return nil
    end
    local ign = (OctoPawnDB and OctoPawnDB.ignoreEnchants) and 1 or 0
    local c = equipCache[slot]
    if c and c.link == link and c.ign == ign then return c.totals end
    local tip = GetScanTooltip()
    tip:SetOwner(UIParent, "ANCHOR_NONE")
    tip:ClearLines()
    tip.octoPawnScored = nil
    tip:SetInventoryItem("player", slot)
    tip:Show()
    local _, _, t = OctoPawn_ScoreTooltip(tip, nil, false)
    tip:Hide()
    t = t or {}
    -- Tooltip encore vide (objet pas chargé) : on ne met pas en cache
    if next(t) then equipCache[slot] = { link = link, ign = ign, totals = t } end
    return t
end

-- Totaux de stats de tout l'équipement porté SAUF l'emplacement donné
-- (nil si aucun cap n'est défini : inutile de scanner)
function OctoPawn_BaseExcluding(excludeSlot)
    if not HasCaps() then return nil end
    local base = {}
    local slot
    for slot = 1, 19 do
        if slot ~= excludeSlot and slot ~= 4 and slot ~= 19 then
            local t = OctoPawn_SlotTotals(slot)
            if t then
                local k, v
                for k, v in pairs(t) do base[k] = (base[k] or 0) + v end
            end
        end
    end
    return base
end

-- Base automatique pour un tooltip d'objet : l'équipement porté moins l'objet qu'il remplacerait
function OctoPawn_AutoBase(tooltip)
    if not tooltip or not tooltip.GetName then return nil end
    local name = tooltip:GetName()
    if not name or name == "OctoPawnScanTooltip" then return nil end
    if not HasCaps() then return nil end
    if not OctoPawn_GetCompareSlotsFromTooltip then return nil end
    local slots = OctoPawn_GetCompareSlotsFromTooltip(tooltip)
    if not slots then return nil end
    local chosen = nil
    local link = tooltip.itemLink
    local _, s
    for _, s in ipairs(slots) do
        local eq = GetInventoryItemLink("player", s)
        if eq and link and eq == link then chosen = s end
    end
    if not chosen then chosen = slots[1] end
    return OctoPawn_BaseExcluding(chosen)
end

function OctoPawn_ScoreUnitEquipped(unit, weights, caps)
    if not unit or not UnitExists(unit) then return 0 end
    local tip = GetScanTooltip()
    local merged = {}
    local slot
    for slot = 1, 19 do
        if GetInventoryItemLink(unit, slot) then
            tip:SetOwner(UIParent, "ANCHOR_NONE")
            tip:ClearLines()
            tip.octoPawnScored = nil
            tip:SetInventoryItem(unit, slot)
            tip:Show()
            local _, _, t = OctoPawn_ScoreTooltip(tip, weights, false)
            tip:Hide()
            if t then
                local k, v
                for k, v in pairs(t) do merged[k] = (merged[k] or 0) + v end
            end
        end
    end
    -- Les caps s'appliquent au total de l'équipement inspecté
    local total = OctoPawn_ScoreTotals(merged, weights, nil, caps)
    return total
end

function OctoPawn_TooltipItemName(tip)
    local fs = getglobal(tip:GetName() .. "TextLeft1")
    if fs then
        local t = fs:GetText()
        if t and t ~= "" then return t end
    end
    return "Unknown item"
end

function OctoPawn_PrintBreakdown(title, score, results)
    DEFAULT_CHAT_FRAME:AddMessage("|cFF00FF00----- " .. title .. " -----|r")
    if not results or table.getn(results) == 0 then
        DEFAULT_CHAT_FRAME:AddMessage("|cFFFF9900No scored stats.|r")
        return
    end
    local _, r
    for _, r in ipairs(results) do
        local label = (OctoPawn_StatLabel and OctoPawn_StatLabel(r.stat)) or r.stat
        if r.effective and r.effective ~= r.value then
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "|cFFFFFFFF%s|r: %.1f (eff %.1f) × %.2f = |cFF00FF00%.1f|r",
                label, r.value, r.effective, r.weight, r.score
            ))
        else
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "|cFFFFFFFF%s|r: %.1f × %.2f = |cFF00FF00%.1f|r",
                label, r.value, r.weight, r.score
            ))
        end
    end
    DEFAULT_CHAT_FRAME:AddMessage("|cFF00FF00Total: " .. string.format("%.1f", score) .. "|r")
end

local function FormatSpecDiff(diff)
    if diff > 0.05 then
        return string.format("|cFF00FF00(+%.1f)|r", diff)
    elseif diff < -0.05 then
        return string.format("|cFFFF0000(%.1f)|r", diff)
    else
        return "|cFFAAAAAA(+0.0)|r"
    end
end

-- Short labels for multi-slot compares (rings/trinkets/weapons)
local SHORT_SLOT_LABEL = {
    [11] = "1",   -- Finger 1
    [12] = "2",   -- Finger 2
    [13] = "1",   -- Trinket 1
    [14] = "2",   -- Trinket 2
    [16] = "MH",  -- Main Hand
    [17] = "OH",  -- Off Hand
}

-- Return list of {score, diff, label, slot} for every equipped item in the slot set
-- diff = score de l'objet survolé - score de l'objet équipé, caps évalués sans l'objet équipé
local function EquippedScoresForSlots(slots, weights, candTotals, caps)
    if not slots then return nil end
    local list = {}
    local s
    for _, s in ipairs(slots) do
        if GetInventoryItemLink("player", s) then
            local eqTotals = OctoPawn_SlotTotals(s) or {}
            local base = OctoPawn_BaseExcluding(s)
            local eqScore = OctoPawn_ScoreTotals(eqTotals, weights, base, caps)
            local cScore = OctoPawn_ScoreTotals(candTotals or {}, weights, base, caps)
            table.insert(list, { score = eqScore or 0, diff = (cScore or 0) - (eqScore or 0), label = SHORT_SLOT_LABEL[s], slot = s })
        end
    end
    if table.getn(list) == 0 then return nil end
    return list
end

local function AddAllSpecsToTooltip(tooltip)
    local class = OctoPawn_GetClass and OctoPawn_GetClass()
    if not class then return end
    local roles = OctoPawn_GetRolesForClass and OctoPawn_GetRolesForClass(class) or {}
    local currentRole = OctoPawnDB and OctoPawnDB.role
    local slots = OctoPawn_GetCompareSlotsFromTooltip and OctoPawn_GetCompareSlotsFromTooltip(tooltip)
    local compareOn = not (OctoPawnDB and OctoPawnDB.compareEnabled == false)
    local _, _, candTotals = OctoPawn_ScoreTooltip(tooltip, nil, false)

    local ri
    for ri = 1, table.getn(roles) do
        local role = roles[ri]
        local show = OctoPawn_IsTipSpec and OctoPawn_IsTipSpec(role)
        if show then
            local weights = OctoPawn_GetWeightsForRole and OctoPawn_GetWeightsForRole(class, role) or {}
            local roleCaps = OctoPawn_GetCapsForRole and OctoPawn_GetCapsForRole(role) or {}
            local score = OctoPawn_ScoreTooltip(tooltip, weights, nil, roleCaps) or 0
            local line = string.format("%s: |cFFFFFFFF%.1f|r", role, score)
            if compareOn and slots then
                local eqList = EquippedScoresForSlots(slots, weights, candTotals, roleCaps)
                if eqList then
                    local ei
                    for ei = 1, table.getn(eqList) do
                        local eq = eqList[ei]
                        local diffStr = FormatSpecDiff(eq.diff)
                        if eq.label then
                            line = line .. " " .. diffStr .. eq.label
                        else
                            line = line .. " " .. diffStr
                        end
                    end
                end
            end
            if currentRole and role == currentRole then
                line = line .. " |cFF00FF00(Current)|r"
            end
            tooltip:AddLine(line)
        end
    end
end


-- Last tooltip that successfully received an OP Score (for /op breakdown)
local lastScoredTooltip = nil

-- Slot / armor markers that only appear on item tooltips (not spells/abilities)
local ITEM_SLOT_MARKERS = {
    ["Head"] = true, ["Neck"] = true, ["Shoulder"] = true, ["Shirt"] = true,
    ["Chest"] = true, ["Waist"] = true, ["Legs"] = true, ["Feet"] = true,
    ["Wrist"] = true, ["Hands"] = true, ["Finger"] = true, ["Trinket"] = true,
    ["Back"] = true, ["One-Hand"] = true, ["Main Hand"] = true, ["Off Hand"] = true,
    ["Two-Hand"] = true, ["Held In Off-hand"] = true, ["Ranged"] = true,
    ["Wand"] = true, ["Thrown"] = true, ["Gun"] = true, ["Bow"] = true,
    ["Crossbow"] = true, ["Relic"] = true, ["Tabard"] = true, ["Shield"] = true,
    ["Cloth"] = true, ["Leather"] = true, ["Mail"] = true, ["Plate"] = true,
}
-- Also accept localized INVTYPE_* globals if present
do
    local keys = {
        "INVTYPE_HEAD", "INVTYPE_NECK", "INVTYPE_SHOULDER", "INVTYPE_BODY",
        "INVTYPE_CHEST", "INVTYPE_ROBE", "INVTYPE_WAIST", "INVTYPE_LEGS",
        "INVTYPE_FEET", "INVTYPE_WRIST", "INVTYPE_HAND", "INVTYPE_FINGER",
        "INVTYPE_TRINKET", "INVTYPE_CLOAK", "INVTYPE_WEAPON", "INVTYPE_WEAPONMAINHAND",
        "INVTYPE_WEAPONOFFHAND", "INVTYPE_2HWEAPON", "INVTYPE_SHIELD", "INVTYPE_HOLDABLE",
        "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT", "INVTYPE_THROWN", "INVTYPE_RELIC",
        "INVTYPE_TABARD",
    }
    local i
    for i = 1, table.getn(keys) do
        local v = getglobal(keys[i])
        if v and type(v) == "string" then ITEM_SLOT_MARKERS[v] = true end
    end
end

-- True only for gear/item tooltips — blocks spells, abilities, talents, units, etc.
local function IsItemTooltip(tooltip)
    if not tooltip or not tooltip.NumLines then return false end

    local num = tooltip:NumLines()
    if not num or num < 1 then return false end

    local hasEquipSlot = false
    local hasEquipEvidence = false
    local isRecipeOrConsume = false
    local isMeterOrUnit = false

    local i
    for i = 1, num do
        local fs = getglobal(tooltip:GetName() .. "TextLeft" .. i)
        if fs then
            local txt = fs:GetText()
            if txt and txt ~= "" then
                if ITEM_SLOT_MARKERS[txt] then
                    hasEquipSlot = true
                end
                local u = string.upper(txt)
                -- Damage/heal/threat meters and unit-style tips
                if string.find(u, "STILL ALIVE")
                    or string.find(u, "STILL DEAD")
                    or string.find(u, "^DAMAGE:")
                    or string.find(u, "^HEALING:")
                    or string.find(u, "^DPS:")
                    or string.find(u, "^TPS:")
                    or string.find(u, "^THREAT:")
                    or string.find(u, "^DURATION:")
                    or string.find(u, "BY SPELL")
                    or string.find(u, "^PET:")
                    or string.find(u, "CURRENT MODE")
                    then
                    isMeterOrUnit = true
                end
                -- Recipes / profession books
                if string.find(u, "TEACHES YOU HOW")
                    or string.find(u, "TEACHES YOU TO")
                    or string.find(u, "^PATTERN:")
                    or string.find(u, "^PLANS:")
                    or string.find(u, "^FORMULA:")
                    or string.find(u, "^SCHEMATIC:")
                    or string.find(u, "^MANUAL:")
                    or string.find(u, "^RECIPE:")
                    or string.find(u, "^DESIGN:")
                    then
                    isRecipeOrConsume = true
                end
                -- Item class lines that are not gear
                if u == "CONSUMABLE" or u == "PROJECTILE" or u == "REAGENT"
                    or u == "TRADE GOODS" or u == "QUEST" or u == "KEY"
                    or u == "RECIPE" or u == "JUNK"
                    then
                    isRecipeOrConsume = true
                end
                -- Equippable evidence that meters never have
                if string.find(u, "DURABILITY")
                    or string.find(u, "^EQUIP:")
                    or string.find(u, "CHANCE ON HIT")
                    or string.find(u, "UNIQUE%-EQUIPPED")
                    then
                    hasEquipEvidence = true
                end
            end
        end
    end

    -- Meters/unit tips must never get an OP Score, even if GameTooltip is reused
    if isMeterOrUnit then
        return false
    end
    if isRecipeOrConsume and not hasEquipSlot then
        return false
    end
    -- Equippable gear: slot line (Head/Finger/Main Hand/…) or Equip:/Durability
    if hasEquipSlot or hasEquipEvidence then
        return true
    end
    return false
end

local function AddScoreToTooltip(tooltip)
    if not tooltip or tooltip.octoPawnScored then return end
    -- Never score our private scan tooltip
    local name = tooltip.GetName and tooltip:GetName()
    if name == "OctoPawnScanTooltip" then return end

    -- Only items — never spells, abilities, talents, or unit tips
    if not IsItemTooltip(tooltip) then
        return
    end

    tooltip.octoPawnScored = true
    local score, results = OctoPawn_ScoreTooltip(tooltip)
    if not results or table.getn(results) == 0 then
        -- No stats found yet (lines may still be loading). Allow a later retry.
        tooltip.octoPawnScored = nil
        return
    end

    lastScoredTooltip = tooltip

    tooltip:AddLine(" ")
    local multi = OctoPawn_AnyTipSpecsEnabled and OctoPawn_AnyTipSpecsEnabled()
    if multi then
        AddAllSpecsToTooltip(tooltip)
    else
        local compact = OctoPawnDB and OctoPawnDB.compactTooltips
        if compact then
            local line = "|cFF00FF00OP Score: " .. string.format("%.1f", score) .. "|r"
            if OctoPawn_FormatCompactDiffs then
                line = line .. (OctoPawn_FormatCompactDiffs(tooltip, score) or "")
            end
            tooltip:AddLine(line)
        else
            tooltip:AddLine("|cFF00FF00OP Score: " .. string.format("%.1f", score) .. "|r")
            if OctoPawn_ShowComparison then OctoPawn_ShowComparison(tooltip, score) end
        end
    end
    tooltip:Show()
end


-- Find any currently-visible tooltip that has (or can produce) an item OP Score.
-- Used by /op so breakdown works on Aux, Atlas-CFM, ItemRef, etc.
function OctoPawn_GetActiveItemTooltip()
    -- Prefer the one we most recently scored, if still visible and still an item
    if lastScoredTooltip and lastScoredTooltip:IsVisible() and IsItemTooltip(lastScoredTooltip) then
        local _, results = OctoPawn_ScoreTooltip(lastScoredTooltip)
        if results and table.getn(results) > 0 then
            return lastScoredTooltip
        end
    end

    -- Fall back: scan known tooltip frames for a visible ITEM with stats
    local names = {
        "GameTooltip",
        "ItemRefTooltip",
        "AtlasCFMLootTooltip",
        "AtlasCFMLootTooltip2",
        "AtlasLootTooltip",
        "AtlasLootTooltip2",
        "ShoppingTooltip1",
        "ShoppingTooltip2",
        "ComparisonTooltip1",
        "ComparisonTooltip2",
        "AtlasTooltip",
        "LinkWrangler",
    }
    local i
    for i = 1, table.getn(names) do
        local tip = getglobal(names[i])
        if tip and tip.IsVisible and tip:IsVisible() and tip.NumLines then
            local tipName = tip:GetName()
            if tipName ~= "OctoPawnScanTooltip" and IsItemTooltip(tip) then
                local _, results = OctoPawn_ScoreTooltip(tip)
                if results and table.getn(results) > 0 then
                    return tip
                end
            end
        end
    end
    return nil
end

-------------------------------------------------
-- Universal tooltip registration (OnShow path)
-- Catches Aux (manual fill), Atlas-CFM custom
-- frames, ItemRefTooltip, shopping tips, etc.
-------------------------------------------------
local registeredTooltips = {}

local function RegisterTooltip(tip)
    if not tip or type(tip) ~= "table" then return end
    if registeredTooltips[tip] then return end
    -- Only GameTooltip-like frames (have NumLines + TextLeft1)
    if not tip.NumLines or not tip.GetName then return end
    local tipName = tip:GetName()
    if not tipName or tipName == "OctoPawnScanTooltip" then return end
    if not getglobal(tipName .. "TextLeft1") then return end

    registeredTooltips[tip] = true

    local oldShow = tip:GetScript("OnShow")
    tip:SetScript("OnShow", function()
        if oldShow then oldShow() end
        -- Deferred one-frame retry covers addons that Show() before all lines are written
        if this.octoPawnScored then return end
        AddScoreToTooltip(this)
        if not this.octoPawnScored then
            local f = this
            local delay = CreateFrame("Frame")
            local elapsed = 0
            delay:SetScript("OnUpdate", function()
                elapsed = elapsed + arg1
                if elapsed > 0.05 then
                    delay:SetScript("OnUpdate", nil)
                    if f and f:IsVisible() and not f.octoPawnScored then
                        AddScoreToTooltip(f)
                    end
                end
            end)
        end
    end)

    local oldHide = tip:GetScript("OnHide")
    tip:SetScript("OnHide", function()
        this.octoPawnScored = nil
        if lastScoredTooltip == this then
            lastScoredTooltip = nil
        end
        if oldHide then oldHide() end
    end)
end

-- Known tooltip frame names used by Blizzard + common 1.12 addons
local KNOWN_TOOLTIP_NAMES = {
    "GameTooltip",
    "ItemRefTooltip",
    "ShoppingTooltip1",
    "ShoppingTooltip2",
    "AtlasCFMLootTooltip",
    "AtlasCFMLootTooltip2",
    "AtlasLootTooltip",
    "AtlasLootTooltip2",
    "AtlasTooltip",
    "LinkWrangler",
    "ComparisonTooltip1",
    "ComparisonTooltip2",
}

local function RegisterKnownTooltips()
    local i
    for i = 1, table.getn(KNOWN_TOOLTIP_NAMES) do
        local tip = getglobal(KNOWN_TOOLTIP_NAMES[i])
        if tip then RegisterTooltip(tip) end
    end
end

RegisterKnownTooltips()

-- Re-scan after other addons load (Atlas-CFM, Aux, etc. may create frames late)
local regFrame = CreateFrame("Frame")
regFrame:RegisterEvent("ADDON_LOADED")
regFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
regFrame:SetScript("OnEvent", function()
    RegisterKnownTooltips()
end)

-- Lightweight periodic discovery for late-created custom tooltips (first 30s only)
do
    local discover = CreateFrame("Frame")
    local t = 0
    local ticks = 0
    discover:SetScript("OnUpdate", function()
        t = t + arg1
        if t < 2 then return end
        t = 0
        ticks = ticks + 1
        RegisterKnownTooltips()
        if ticks >= 15 then
            discover:SetScript("OnUpdate", nil)
        end
    end)
end

-------------------------------------------------
-- Keep classic Set* hooks for itemLink + early score
-- (still the fastest path for bags / paperdoll / links)
-------------------------------------------------
local function hook(method, after)
    local orig = GameTooltip[method]
    if not orig then return end
    GameTooltip[method] = function(self, a1, a2, a3, a4, a5)
        self.octoPawnScored = nil
        local result = orig(self, a1, a2, a3, a4, a5)
        if after then after(self, a1, a2) end
        AddScoreToTooltip(self)
        return result
    end
end

hook("SetBagItem", function(self, bag, slot)
    self.itemLink = GetContainerItemLink(bag, slot)
end)
hook("SetInventoryItem", function(self, unit, slot)
    self.itemLink = GetInventoryItemLink(unit, slot)
end)
if GameTooltip.SetHyperlink then
    hook("SetHyperlink", function(self, link) self.itemLink = link end)
end
if GameTooltip.SetAuctionItem then
    hook("SetAuctionItem", function(self, type, index)
        if GetAuctionItemLink then self.itemLink = GetAuctionItemLink(type, index) end
    end)
end
if GameTooltip.SetAuctionSellItem then hook("SetAuctionSellItem") end
if GameTooltip.SetLootRollItem then hook("SetLootRollItem") end
if GameTooltip.SetQuestItem then hook("SetQuestItem") end
if GameTooltip.SetQuestLogItem then hook("SetQuestLogItem") end
if GameTooltip.SetMerchantItem then
    hook("SetMerchantItem", function(self, slot)
        if GetMerchantItemLink then self.itemLink = GetMerchantItemLink(slot) end
    end)
end
if GameTooltip.SetLootItem then
    hook("SetLootItem", function(self, slot)
        if GetLootSlotLink then self.itemLink = GetLootSlotLink(slot) end
    end)
end
if GameTooltip.SetInboxItem then hook("SetInboxItem") end
if GameTooltip.SetTradeSkillItem then hook("SetTradeSkillItem") end
if GameTooltip.SetCraftItem then hook("SetCraftItem") end

print("|cFF00FF00OctoPawn|r scoring core loaded")

