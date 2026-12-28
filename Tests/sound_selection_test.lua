-- QOL-4 -- "Notification Sound": choosing the skill-up sound, from the right-click submenu to the
-- sound that plays, against a fake Classic Era client.
-- Run from project root: lua Tests/sound_selection_test.lua

local H = dofile("Tools/HonourBound/harness.lua")
H.start("Notification Sound (sound selection)")

-- ── The fake client ──────────────────────────────────────────────────────────

local stubbed = {}
local function stub(name, value)
    stubbed[#stubbed + 1] = { name = name, old = rawget(_G, name) }
    rawset(_G, name, value)
end

local onEvent, feed
local played, submenus, topLevel = {}, nil, nil

stub("tinsert", table.insert)
stub("StaticPopupDialogs", {})
stub("PlaySound", function(id) played[#played + 1] = id end)
stub("C_SkillInfo", nil)
stub("WeaponJourneyDB", nil)
stub("CreateFrame", function()
    return {
        RegisterEvent = function() end,
        SetScript = function(_, _, handler) onEvent = handler end,
    }
end)
stub("LibStub", function(lib)
    if lib ~= "LibDataBroker-1.1" then return nil end
    return { NewDataObject = function(_, name, obj) if name == "WeaponJourney" then feed = obj end; return obj end }
end)
stub("GetNumSkillLines", function() return 0 end)
stub("GetSkillLineInfo", function() end)

-- A menu level: records its choices in order; CreateButton returns the level under it.
local function menuLevel()
    local level = { order = {}, choices = {} }
    function level.CreateTitle() end
    function level.CreateDivider() end
    local function add(_, label, isSelected, select)
        level.order[#level.order + 1] = label
        level.choices[label] = { isSelected = isSelected, pick = select }
    end
    level.CreateCheckbox, level.CreateRadio = add, add
    function level.CreateButton(_, label)
        submenus[label] = menuLevel()
        return submenus[label]
    end
    return level
end
stub("MenuResponse", { Refresh = "refresh" })
stub("MenuUtil", {
    CreateContextMenu = function(frame, build)
        submenus = {}
        topLevel = menuLevel()
        build(frame, topLevel)
    end,
})

for _, file in ipairs({ "WeaponJourneyEngine.lua", "WeaponJourneyDB.lua", "WeaponJourney.lua" }) do dofile(file) end

local function openSubmenu()
    feed.OnClick({}, "RightButton")
    return submenus["Notification Sound"] or menuLevel()
end
local function pick(label)
    local choice = openSubmenu().choices[label]
    return choice and choice.pick()
end
-- The sounds `action` plays, as a comma-separated list of IDs.
local function heard(action)
    played = {}
    action()
    return table.concat(played, ",")
end
local function selected()
    local menu, names = openSubmenu(), {}
    for _, label in ipairs(menu.order) do
        if menu.choices[label].isSelected() then names[#names + 1] = label end
    end
    return table.concat(names, ",")
end
local function skillUp() onEvent(nil, "CHAT_MSG_SKILL") end

-- ── Default: nothing changes for existing players ────────────────────────────

onEvent(nil, "PLAYER_ENTERING_WORLD")
H.eq(table.concat(openSubmenu().order, ","),
    "Wisp,Auction House,Coins,Map Ping,Quest Complete,Raid Warning,Ready Check,Whisper",
    "the right-click menu offers a Notification Sound submenu")
H.eq(selected(), "Wisp", "Wisp starts selected")
H.eq(heard(skillUp), "6518", "a skill-up plays Wisp")

-- ── Choosing ─────────────────────────────────────────────────────────────────

H.eq(heard(function() pick("Quest Complete") end), "878", "picking a sound plays it once, as a preview")
H.eq(pick("Quest Complete"), "refresh", "the menu stays open, to try another")
H.eq(selected(), "Quest Complete", "it becomes the only selected sound")
H.eq(heard(skillUp), "878", "a skill-up plays it")
H.eq(heard(function() onEvent(nil, "PLAYER_LEVEL_UP") end), "878", "so does a level-up")

onEvent(nil, "PLAYER_ENTERING_WORLD")
H.eq(heard(skillUp), "878", "the choice survives the next login")

-- ── Audio Notification stays the on/off switch ───────────────────────────────

topLevel.choices["Audio Notification"].pick()
H.eq(heard(skillUp), "", "Audio Notification off: silent")
H.eq(heard(function() pick("Map Ping") end), "3175", "a pick still previews")
H.eq(heard(skillUp), "", "and does not turn notifications back on")
topLevel.choices["Audio Notification"].pick()
H.eq(heard(skillUp), "3175", "back on: the new choice plays")

-- ── A saved sound this version does not know ─────────────────────────────────

WeaponJourneyDB.settings.NotificationSound = "Gone"
H.eq(heard(skillUp), "6518", "an unknown saved sound falls back to Wisp")
H.eq(selected(), "Wisp", "and the menu shows Wisp selected")

for i = #stubbed, 1, -1 do rawset(_G, stubbed[i].name, stubbed[i].old) end
H.done()
