-- WeaponJourneyEngine -- the pure-Lua display engine for Weapon Journey.
--
-- No WoW API, frame, event or saved-variable dependency lives here: everything
-- is plain tables and functions, so the formatting rules can be exercised with
-- a standalone Lua interpreter (see Tests/) instead of only by eye in-game.
-- The caller scans the skill lines and owns the settings; this file decides
-- what the resulting string looks like.
--
-- Dual-load contract:
--   * In WoW (Lua 5.1) the file is loaded by WeaponJourney.toc; it publishes
--     the module as the global `WeaponJourney_Engine`.
--   * In tests it is loaded with `dofile`, which returns the module table.
-- Keep this file inside the Lua 5.1 .. 5.4 common subset.

local Engine = {}

-- ── Palette ──────────────────────────────────────────────────────────────────
Engine.COLORS = {
    White     = "|cffffffff",
    Yellow    = "|cffffff00",
    Orange    = "|cffffa500",
    Red       = "|cffff0000",
    Green     = "|cff00ff00",
    LightGray = "|cffbbbbbb",
    Reset     = "|r",
}
local C = Engine.COLORS

-- Blizzard's standard tooltip divider texture. A line of ASCII/box glyphs
-- renders as TOFU in the tooltip font, so a texture is the native fix.
Engine.TOOLTIP_RULE = "|TInterface\\Common\\UI-TooltipDivider-Transparent:8:160|t"

-- ── Icons ────────────────────────────────────────────────────────────────────
-- Keyed by the English skill name with spaces and hyphens folded to underscores
-- (see IconPath). A locale whose names miss the table falls back to the sword.
Engine.DEFAULT_ICON = "Interface\\Icons\\INV_Sword_27"
Engine.ICONS = {
    Axes              = "Interface\\Icons\\inv_axe_06",
    Bows              = "Interface\\Icons\\inv_weapon_bow_04",
    Crossbows         = "Interface\\Icons\\inv_weapon_crossbow_01",
    Daggers           = "Interface\\Icons\\inv_sword_31",
    Feral_Combat      = "Interface\\Icons\\ability_druid_catform",
    Fist_Weapons      = "Interface\\Icons\\inv_gauntlets_28",
    Guns              = "Interface\\Icons\\inv_weapon_rifle_05",
    Maces             = "Interface\\Icons\\inv_mace_36",
    Polearms          = "Interface\\Icons\\inv_axe_30",
    Staves            = "Interface\\Icons\\inv_staff_14",
    Swords            = "Interface\\Icons\\inv_sword_28",
    Thrown            = "Interface\\Icons\\inv_throwingknife_05",
    Two_Handed_Axes   = "Interface\\Icons\\inv_axe_10",
    Two_Handed_Maces  = "Interface\\Icons\\inv_mace_47",
    Two_Handed_Swords = "Interface\\Icons\\inv_sword_21",
    Unarmed           = "Interface\\Icons\\inv_gauntlets_30",
    Wands             = "Interface\\Icons\\inv_wand_06",
}

-- English signal used to identify the weapon-skill category header in any
-- locale (see PickWeaponHeader) and as the fallback name set.
Engine.WEAPON_SKILL_SEED = {
    ["Axes"] = true, ["Bows"] = true, ["Crossbows"] = true, ["Daggers"] = true,
    ["Fist Weapons"] = true, ["Guns"] = true, ["Maces"] = true, ["Polearms"] = true,
    ["Staves"] = true, ["Swords"] = true, ["Thrown"] = true, ["Two-Handed Axes"] = true,
    ["Two-Handed Maces"] = true, ["Two-Handed Swords"] = true, ["Unarmed"] = true,
    ["Wands"] = true,
}

-- ── Formatting ───────────────────────────────────────────────────────────────

-- The colour of a rank, by how close it is to the cap: maxed green, >=90%
-- yellow, >=80% orange, below that red.
local function rankColor(rank, maxRank)
    if rank == maxRank then return C.Green end
    -- Guard the division: a skill line with no cap would otherwise blow up here.
    local ratio = (maxRank and maxRank > 0) and (rank / maxRank) or 0
    if ratio >= 0.90 then return C.Yellow end
    if ratio >= 0.80 then return C.Orange end
    return C.Red
end

-- "245/300" with the current rank in its rankColor. The "/max" half is grey
-- unless the skill is maxed, so a finished skill reads as entirely green.
---@param rank number
---@param maxRank number
function Engine.FormatRank(rank, maxRank)
    local text = rankColor(rank, maxRank) .. rank .. C.Reset
    if rank == maxRank then
        return text .. C.Green .. "/" .. maxRank .. C.Reset
    end
    return text .. C.LightGray .. "/" .. maxRank .. C.Reset
end

-- Skill name -> icon texture. "Two-Handed Axes" and "Fist Weapons" both fold to
-- the underscore form the ICONS table is keyed by.
---@param skillName string
function Engine.IconPath(skillName)
    local key = skillName:gsub("-", "_"):gsub(" ", "_")
    return Engine.ICONS[key] or Engine.DEFAULT_ICON
end

-- Inline texture escape, trailing space included so it butts up against the label.
---@param skillName string
---@param large boolean|nil 24px when set, 16px otherwise
function Engine.IconMarkup(skillName, large)
    local size = large and 24 or 16
    return "|T" .. Engine.IconPath(skillName) .. ":" .. size .. ":" .. size .. ":0:0|t "
end

---@param skillName string
function Engine.FormatName(skillName)
    return C.White .. skillName .. ": " .. C.Reset
end

-- ── Locale-independent weapon-skill detection ────────────────────────────────

-- Score each skill-line header by how much its children look like weapon skills
-- and return the winner. A header scores 10 per English weapon-skill name (the
-- strong signal) and 1 per child merely matching the weapon-skill profile
-- (not abandonable, a cap above 1, trained at all) -- which is what carries a
-- non-English client, where no name matches the seed.
---@param headers table array of { name = string, children = { {name, rank, maxRank, isAbandonable} } }
---@return table|nil header, number score
function Engine.PickWeaponHeader(headers)
    local best, bestScore = nil, 0
    for _, hdr in ipairs(headers) do
        local score = 0
        for _, child in ipairs(hdr.children) do
            if Engine.WEAPON_SKILL_SEED[child.name] then
                score = score + 10
            elseif not child.isAbandonable and child.maxRank and child.maxRank > 1
                and child.rank and child.rank > 0 then
                score = score + 1
            end
        end
        if score > bestScore then
            best, bestScore = hdr, score
        end
    end
    return best, bestScore
end

-- The set of names to treat as weapon skills: the winning header's children, or
-- the English seed when no header scored (skills not loaded yet, odd client).
---@param headers table see PickWeaponHeader
---@return table set of name -> true
function Engine.WeaponSkillNames(headers)
    local best, score = Engine.PickWeaponHeader(headers)
    local names = {}
    if best and score > 0 then
        for _, child in ipairs(best.children) do
            names[child.name] = true
        end
    else
        for name in pairs(Engine.WEAPON_SKILL_SEED) do
            names[name] = true
        end
    end
    return names
end

-- ── Notification sounds ─────────────────────────────────────────────────────

-- The skill-up sounds on offer, in menu order; the first is the default. `key` is
-- what gets saved, so never rename one. Apart from Wisp, every ID is in Blizzard's
-- SoundKitConstants.lua for both Classic Era and WoW Forever.
Engine.SOUNDS = {
    { key = "Wisp",          label = "Wisp",           id = 6518 },
    { key = "AuctionHouse",  label = "Auction House",  id = 5274 },
    { key = "Coins",         label = "Coins",          id = 120 },
    { key = "MapPing",       label = "Map Ping",       id = 3175 },
    { key = "QuestComplete", label = "Quest Complete", id = 878 },
    { key = "RaidWarning",   label = "Raid Warning",   id = 8959 },
    { key = "ReadyCheck",    label = "Ready Check",    id = 8960 },
    { key = "Whisper",       label = "Whisper",        id = 3081 },
}

---@param key string|nil the saved choice
---@return table sound the matching Engine.SOUNDS entry, or the default for an unknown key
function Engine.Sound(key)
    for _, sound in ipairs(Engine.SOUNDS) do
        if sound.key == key then return sound end
    end
    return Engine.SOUNDS[1]
end

-- ── WoW Forever: weapon skills by ID ────────────────────────────────────────

-- The skill lines Blizzard's own Skills panel treats as weapon skills on Forever
-- (Camelot/SkillsFrame.lua), plus Defense, which Classic Era lists beside them.
Engine.WEAPON_SKILL_IDS = {
    43, 44, 45, 46, 54, -- Swords, Axes, Bows, Guns, Maces
    55, 160, 172, -- Two-Handed Swords, Two-Handed Maces, Two-Handed Axes
    136, 162, 173, 176, -- Staves, Fist Weapons / Unarmed, Daggers, Thrown
    226, 228, 229, -- Crossbows, Wands, Polearms
    3014, 95, -- Feral Combat, Defense
}

-- Read the weapon skills through C_SkillInfo (handed in, so this stays testable).
-- By ID rather than by row: no header guessing, any locale, and a collapsed
-- header in the Skills panel cannot hide anything. A skill the character lacks
-- answers nil and is left out.
---@param api table|nil the client's C_SkillInfo
---@return table|nil skills ready for BuildList, sorted by name; nil when the client has no such API
function Engine.ReadWeaponSkillsByID(api)
    if not (api and api.GetSkillLineInfoByID) then return nil end
    local skills = {}
    for _, id in ipairs(Engine.WEAPON_SKILL_IDS) do
        local info = api.GetSkillLineInfoByID(id)
        if info then
            skills[#skills + 1] = {
                name = info.name, rank = info.rank, maxRank = info.maxRank, isWeapon = true,
            }
        end
    end
    table.sort(skills, function(a, b) return a.name < b.name end)
    return skills
end

-- ── Equipped weapons ────────────────────────────────────────────────────────

-- The skill an equipped weapon uses. The client names weapon types and skills
-- separately: an exact match wins ("Two-Handed Swords"), else the longest skill
-- name inside the type name ("Swords" in "One-Handed Swords").
local function skillForWeapon(skills, typeName)
    local wanted = typeName:lower()
    local best = nil
    for _, s in ipairs(skills) do
        local name = s.name:lower()
        if s.isWeapon and wanted:find(name, 1, true) and (not best or #name > #best) then
            best = s.name
        end
    end
    return best
end

-- The names of the skills the equipped weapons use.
---@param skills table see BuildList
---@param equipped table one list of candidate type names per weapon, tried in order
---@return table|nil set of name -> true; nil when a weapon matches no skill
function Engine.EquippedSkillNames(skills, equipped)
    local names = {}
    for _, typeNames in ipairs(equipped) do
        local skill = nil
        for _, typeName in ipairs(typeNames) do
            skill = skill or skillForWeapon(skills, typeName)
        end
        if not skill then return nil end
        names[skill] = true
    end
    return names
end

-- ── The display pipeline ─────────────────────────────────────────────────────

-- Build the display string from scanned skill lines.
--
-- The one function behind both surfaces: the horizontal bar text (entries joined
-- by spaces, honouring every toggle) and the vertical tooltip body (one entry per
-- line, labels and icons forced on, no skill hidden, wrapped in rules).
--
---@param skills table array of { name, rank, maxRank, isWeapon }
---@param opts table|nil { labels, icons, largeIcons, hideMaxed, hidden, only, vertical, footer, empty }
--- `hidden` is a set of skill names the bar leaves out
--- `only` is a set of skill names; the bar then lists no others (nil lists all)
---@return string
function Engine.BuildList(skills, opts)
    opts = opts or {}
    local vertical = opts.vertical
    -- Vertical is the detail view: it overrides the bar's compaction toggles.
    local showLabels = opts.labels or vertical
    local showIcons = opts.icons or vertical

    local entries = {}
    for i = 1, #skills do
        local s = skills[i]
        local maxed = s.rank and s.maxRank and s.rank == s.maxRank
        local unequipped = opts.only and not opts.only[s.name]
        local unwanted = opts.hidden and opts.hidden[s.name]
        local hidden = (not vertical) and ((opts.hideMaxed and maxed) or unequipped or unwanted)
        if s.isWeapon and s.rank and s.rank > 0 and not hidden then
            local icon = showIcons and Engine.IconMarkup(s.name, opts.largeIcons) or ""
            local label = showLabels and Engine.FormatName(s.name) or ""
            -- No tab between label and rank: the tooltip font has no tab glyph
            -- (a stock GameTooltip renders it as TOFU), and the label already
            -- ends in ": " so the rank is separated regardless.
            entries[#entries + 1] = icon .. label .. Engine.FormatRank(s.rank, s.maxRank)
        end
    end

    local list = table.concat(entries, vertical and "\n" or "   ")
    -- Nothing to show (every skill maxed and hidden, skills not loaded yet): a
    -- LibDataBroker display renders an empty feed as a blank gap that reads as
    -- broken, so the caller supplies placeholder text to stand in for the list.
    if #entries == 0 and opts.empty then
        list = opts.empty
    end

    if not vertical then
        return list
    end

    -- Tooltip only: a rule above and below the list, then the caller's footer
    -- (branding lives with the addon, not in the engine).
    local rule = Engine.TOOLTIP_RULE
    list = rule .. "\n" .. list .. "\n" .. rule
    if opts.footer then
        list = list .. "\n" .. opts.footer
    end
    return list
end

-- ── The grid ─────────────────────────────────────────────────────────────────

-- One cell per learned weapon skill, sorted by name, for a display that draws a
-- grid of icons with the rank on each. Hide Maxed is the only bar filter that
-- applies. Colours are numbers (0..1), not escapes.
---@param skills table see BuildList
---@param hideMaxed boolean|nil leave out the skills at their cap
---@return table cells array of { key, label, icon, text, r, g, b }
function Engine.GridCells(skills, hideMaxed)
    local cells = {}
    for _, s in ipairs(skills) do
        local hidden = hideMaxed and s.rank == s.maxRank
        if s.isWeapon and s.rank and s.rank > 0 and not hidden then
            local r, g, b = rankColor(s.rank, s.maxRank):match("^|cff(%x%x)(%x%x)(%x%x)")
            cells[#cells + 1] = {
                key = s.name, label = s.name, icon = Engine.IconPath(s.name), text = "" .. s.rank,
                r = tonumber(r, 16) / 255, g = tonumber(g, 16) / 255, b = tonumber(b, 16) / 255,
            }
        end
    end
    table.sort(cells, function(x, y) return x.key < y.key end)
    return cells
end

-- Publish for the WoW client (global by contract); return for standalone use.
WeaponJourney_Engine = Engine
return Engine
