--[[
The bridge of the Skill Book add-on (AndreWesleyPS, 2026-12).

XIUI keeps its hotbar in memory, so only code in here can pin something on it. This file does what the book asks, with
the same functions XIUI uses when an icon is dragged on a slot. It needs one line in XIUI.lua:

    pcall(require, 'modules.skillbook');

The two add-ons talk by events whose NAME carries the message, its fields split by "|" (% and | written as %25 %7C):
  book -> here   skillbook_to_xiui|hello|<1 when the book is open>     every half second
                 ...|arm|type|name|target|id        what a press on the crossbar or on a hotbar key pins
                 ...|pin|place|slot|type|name|target|id     ...|clear|place|slot     ...|undo     ...|look|place
  here -> book   skillbook_from_xiui|here|<hotbar on>|<mode>|<place:slots,...>
                 ...|slots|place|slot~type~name~label ...     ...|done|what|place|slot|name|name of what was there
A place is L2 R2 L2R2 R2L2 L2x2 R2x2 (the crossbar) or the number of a bar.
]]

local data = require('modules.hotbar.data')
local actions = require('modules.hotbar.actions')
local crossbar = require('modules.hotbar.crossbar')
local display = require('modules.hotbar.display')
local macropalette = require('modules.hotbar.macropalette')
local recast = require('modules.hotbar.recast')

local TO, FROM = 'skillbook_to_xiui|', 'skillbook_from_xiui|'
local COMBOS = { L2 = true, R2 = true, L2R2 = true, R2L2 = true, L2x2 = true, R2x2 = true }

local open_until = 0 -- the book is open until then (os.clock)
local was_open = false
local armed = nil
local last = nil -- { place, slot, old }: what the last pin or clear replaced
local queue = {}

local function escape(value)
    return (tostring(value == nil and '' or value):gsub('[%%|~]', function(c) return ('%%%02X'):format(c:byte()) end))
end

local function unescape(value)
    return (value:gsub('%%(%x%x)', function(hex) return string.char(tonumber(hex, 16)) end))
end

local function split(words)
    local out = {}

    for one in (words .. '|'):gmatch('(.-)|') do out[#out + 1] = unescape(one) end
    return out
end

local function tell(...)
    local fields = { ... }

    for i = 1, #fields do fields[i] = escape(fields[i]) end
    AshitaCore:GetPluginManager():RaiseEvent(FROM .. table.concat(fields, '|'), '1', 1)
end

-- The places that are in use ----------------------------------------------------------------------------

local function mode()
    return gConfig.hotbarCrossbar and gConfig.hotbarCrossbar.mode or 'hotbar'
end

local function active()
    return gConfig.hotbarEnabled ~= false and gConfig.showhotbar ~= false
end

local function places()
    local out, now = {}, mode()

    if now == 'crossbar' or now == 'both' then
        local settings = gConfig.hotbarCrossbar

        out[1], out[2] = 'L2:8', 'R2:8'
        if settings.enableExpandedCrossbar ~= false then
            out[#out + 1] = 'L2R2:8'
            if not settings.useSharedExpandedBar then out[#out + 1] = 'R2L2:8' end
        end
        if settings.enableDoubleTap then
            out[#out + 1] = 'L2x2:8'
            out[#out + 1] = 'R2x2:8'
        end
    end
    if now == 'hotbar' or now == 'both' then
        for bar = 1, data.NUM_BARS do
            local settings = gConfig['hotbarBar' .. bar]

            if settings and settings.enabled then out[#out + 1] = bar .. ':' .. data.GetBarSlotCount(bar) end
        end
    end
    return table.concat(out, ',')
end

local function valid(place, slot)
    if slot == nil or slot < 1 or slot % 1 ~= 0 then return false end
    if COMBOS[place] then return slot <= 8 and gConfig.hotbarCrossbar ~= nil end

    local bar = tonumber(place)

    return bar ~= nil and bar >= 1 and bar <= data.NUM_BARS and gConfig['hotbarBar' .. bar] ~= nil and slot <= data.MAX_SLOTS_PER_BAR
end

-- The slots -----------------------------------------------------------------------------------------------

local function read(place, slot)
    if COMBOS[place] then return data.GetCrossbarSlotData(place, slot) end
    return data.GetKeybindForSlot(tonumber(place), slot)
end

local function write(place, slot, what)
    if COMBOS[place] then
        data.SetCrossbarSlotData(place, slot, what)
        crossbar.ClearIconCacheForSlot(place, slot)
    else
        data.SetSlotData(tonumber(place), slot, what)
        display.ClearIconCacheForSlot(tonumber(place), slot)
    end
end

local function label(what)
    return what and (what.displayName or what.action) or ''
end

local function copy(what)
    local out = nil

    if what then
        out = {}
        for key, value in pairs(what) do out[key] = value end
    end
    return out
end

local function put(kind, place, slot, what)
    slot = tonumber(slot)
    if not valid(place, slot) then return tell('done', 'refused', place, slot, '', '') end

    local old = copy(read(place, slot))

    write(place, slot, what)
    last = kind ~= 'undo' and { place, slot, old } or nil
    tell('done', kind, place, slot, label(what), label(old))
end

-- What the slot keeps. Weapon skills and pet commands have no icon of their own in XIUI: one is given to them.
local function bind_of(kind, name, target, id)
    -- Sprint is not an ability of the game: a macro of one line, with the icon of Flee.
    if kind == 'cmd' and name == 'Sprint' then
        return {
            actionType = 'macro', action = 'Sprint', macroText = '/sprint', target = 'me', displayName = 'Sprint',
            customIconType = 'ability', customIconId = 554, alwaysAvailable = true,
        }
    end

    if (kind ~= 'ma' and kind ~= 'ja' and kind ~= 'ws' and kind ~= 'pet') or name == nil or name == '' then return nil end

    local bind = { actionType = kind, action = name, target = target ~= '' and target or 't', displayName = name }
    local root = AshitaCore:GetInstallPath() .. 'addons\\XIUI\\assets\\hotbar\\'

    id = tonumber(id)
    if id and kind == 'ws' and id < 224 then
        local file = ('weapons\\%02d.png'):format(math.floor(id / 16)) -- sixteen for each kind of weapon

        if ashita.fs.exists(root .. file) then bind.customIconType, bind.customIconPath = 'custom', '..\\' .. file end
    elseif id and kind == 'pet' and ashita.fs.exists(root .. ('abilities\\%05d.png'):format(id)) then
        bind.customIconType, bind.customIconId = 'ability', id
    end
    return bind
end

local function look(place)
    local out = {}
    local bar = tonumber(place)

    if not valid(place, 1) then return end
    for slot = 1, bar and data.GetBarSlotCount(bar) or 8 do
        local what = read(place, slot)

        if what then
            out[#out + 1] = table.concat({ slot, escape(what.macroText == '/sprint' and 'cmd' or what.actionType), escape(what.action), escape(label(what)) }, '~')
        end
    end
    AshitaCore:GetPluginManager():RaiseEvent(FROM .. 'slots|' .. escape(place) .. '|' .. table.concat(out, '|'), '1', 1)
end

-- The book ------------------------------------------------------------------------------------------------

local function is_open()
    return os.clock() < open_until
end

local DO = {
    hello = function(open)
        open_until = open == '1' and os.clock() + 1.5 or 0
        tell('here', active() and '1' or '0', mode(), places())
    end,
    arm = function(kind, name, target, id) armed = bind_of(kind, name, target, id) end,
    pin = function(place, slot, kind, name, target, id)
        local bind = bind_of(kind, name, target, id)

        if bind then put('pin', place, slot, bind) end
    end,
    clear = function(place, slot) put('clear', place, slot, nil) end,
    undo = function()
        if last then put('undo', last[1], last[2], last[3]) else tell('done', 'nothing', '', '', '', '') end
    end,
    look = look,
}

-- The recast of Sprint on its slot: 60 s from the moment its icon (161) shows.
local sprint_ready, sprint_had, cooldown_of = 0, false, recast.GetCooldownInfo
local sprint_cooldown = {}

local function watch_sprint()
    local ok, has = pcall(function()
        for _, buff in pairs(AshitaCore:GetMemoryManager():GetPlayer():GetBuffs()) do
            if buff == 161 then return true end
        end
        return false
    end)

    has = ok and has == true
    if has and not sprint_had and os.clock() >= sprint_ready - 1 then sprint_ready = os.clock() + 60 end
    sprint_had = has
end

function recast.GetCooldownInfo(bind)
    if not (bind and bind.macroText == '/sprint') then return cooldown_of(bind) end

    local left = math.max(0, sprint_ready - os.clock())

    sprint_cooldown.isOnCooldown, sprint_cooldown.remaining = left > 0, left
    sprint_cooldown.recastText = left > 0 and recast.FormatRecast(left) or nil
    return sprint_cooldown
end

-- With the book open, a press on a slot pins there what is chosen, and nothing is used.
local use_crossbar, use_key = crossbar.ActivateSlot, actions.HandleKeybind

function crossbar.ActivateSlot(place, slot)
    if not is_open() then return use_crossbar(place, slot) end
    if armed then queue[#queue + 1] = function() put('pin', place, slot, armed) end end
end

function actions.HandleKeybind(bar, slot)
    if not is_open() then return use_key(bar, slot) end
    if armed then queue[#queue + 1] = function() put('pin', tostring(bar), slot, armed) end end
    return true
end

ashita.events.register('plugin_event', 'xiui_skillbook_event', function(e)
    local name = tostring(e.name)

    if name:sub(1, #TO) ~= TO then return end

    local fields = split(name:sub(#TO + 1))
    local run = DO[table.remove(fields, 1)]

    if run then queue[#queue + 1] = function() run(unpack(fields)) end end
end)

-- Before XIUI draws, so that no icon is dropped in the middle of a frame.
ashita.events.register('d3d_present', 'xiui_skillbook_present', function()
    if gConfig == nil then return end

    watch_sprint()

    local now = queue

    queue = {}
    for _, run in ipairs(now) do
        local ok, why = pcall(run)

        if not ok then print('[XIUI Skill Book] ' .. tostring(why)) end
    end

    local open = is_open()

    -- Saving stops the game for a moment, so it waits for the book to close.
    if was_open and not open then
        armed = nil
        macropalette.FlushPendingSave()
    end
    was_open = open
end)

return {}
