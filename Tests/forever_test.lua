-- ReadWeaponSkillsByID -- WoW Forever's skill API (C_SkillInfo), read by skill ID.
-- Run from project root: lua Tests/forever_test.lua

local H = dofile("Tools/HonourBound/harness.lua")
local Engine = dofile("WeaponJourneyEngine.lua")

H.start("Weapon skills by ID (WoW Forever)")

-- A stand-in for C_SkillInfo: answers a row table by ID, nil for a skill the character lacks.
local function client(rows)
    return { GetSkillLineInfoByID = function(id) return rows[id] end }
end
local function row(name, rank, maxRank) return { name = name, rank = rank, maxRank = maxRank } end

-- ── No such API (Classic Era): nil, so the caller takes the legacy path. ─────

H.eq(Engine.ReadWeaponSkillsByID(nil), nil, "no C_SkillInfo -> nil")
H.eq(Engine.ReadWeaponSkillsByID({}), nil, "C_SkillInfo without the by-ID read -> nil")

-- ── The read ─────────────────────────────────────────────────────────────────

local skills = Engine.ReadWeaponSkillsByID(client({
    [43]  = row("Swords", 71, 95),
    [95]  = row("Defense", 90, 95),
    [136] = row("Staves", 95, 95),
    [44]  = row("Axes", 5, 95),
    [185] = row("Cooking", 100, 150),
    [415] = row("Cloth", 1, 1),
}))
local order = {}
for i, s in ipairs(skills) do order[i] = s.name end
H.eq(table.concat(order, ","), "Axes,Defense,Staves,Swords",
    "only learned weapon skills and Defense, sorted by name")
H.eq(skills[4].rank, 71, "rank carried over")
H.eq(skills[4].maxRank, 95, "cap carried over")
H.eq(skills[4].isWeapon, true, "tagged for BuildList")

-- ── Works in any locale, and with nothing loaded yet. ────────────────────────

H.eq(Engine.ReadWeaponSkillsByID(client({ [43] = row("Schwerter", 1, 5) }))[1].name, "Schwerter",
    "matched by ID, not by English name")
H.eq(#Engine.ReadWeaponSkillsByID(client({})), 0, "nothing loaded -> an empty list, not nil")

-- ── Straight into the display pipeline ───────────────────────────────────────

H.ok(Engine.BuildList(skills, { labels = true }):find("Swords: ", 1, true), "BuildList accepts the rows")
H.ok(Engine.IconPath("Feral Combat") ~= Engine.DEFAULT_ICON, "Forever's Feral Combat has its own icon")

H.done()
