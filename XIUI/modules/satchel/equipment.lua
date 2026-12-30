--[[
The equipment window (AndreWesleyPS, 2026-12), with the look of the game's menus and made for the controller.

What it does is the Character window of XI:HQ (NaturalGhast, https://github.com/NaturalGhast/xihq,
GPL-3.0-or-later): your attributes on the left, your gear, and the gear you could put on in its place. Only the
idea and the way the game is asked (the equip request 0x050, the bags gear is worn from) come from there; the
window is drawn anew: your character in the middle, with what you wear (character.lua), the armor on its left, the
accessories on its right and the weapons at its feet.

  R2 + Create (Back)   opens and closes it          /xiui satchel gear does the same
  D-pad                the slot                     Cross    the gear for that slot (Cross again puts it on)
  Square               takes off what is there      Circle   back, then closes
  L1 / R1 (held)       turn the character, each its way; so does the mouse     Triangle   Gear or Sets on the right

  Sets: Up Down choose, Cross puts the set on (on "Save what I wear" it makes a new set), Square its options
  (save what I wear in it, rename, move up or down, delete), Circle back to Gear.
  Rename: a keyboard on the screen. D-pad and Cross type, Square erases, Triangle big or small letters, Circle
  cancels; OK is a key. The real keyboard works too, in the box under it.

The mouse: a click on a slot or on a piece of gear does what Cross does, a right click on a slot what Square does;
on a set, a click puts it on and a right click opens its options.
]]

local imgui = require('imgui')
local ffxi = require('modules.satchel.ffxistyle')
local icons = require('modules.satchel.icons')
local gearsets = require('modules.satchel.gearsets')
local buttons = require('modules.satchel.buttons')
local character = require('modules.satchel.character')

local M = {}

M.visible = { false }

local C = ffxi.C

-- The slots as the game numbers them.
local SLOT_NAMES = {
    [0] = 'Main', 'Sub', 'Ranged', 'Ammo', 'Head', 'Body', 'Hands', 'Legs', 'Feet', 'Neck', 'Waist',
    'Ear 1', 'Ear 2', 'Ring 1', 'Ring 2', 'Back',
}
-- Where they are around the character: six on its left (1 to 6), six on its right (7 to 12), four under it (13 to 16).
local GRID = { 4, 5, 6, 7, 8, 15, 9, 11, 12, 13, 14, 10, 0, 1, 2, 3 }
local EQUIP_BAGS = { 0, 8, 10, 11, 12, 13, 14, 15, 16 } -- the inventory and the wardrobes
local JOBS = {
    [0] = '', 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG',
    'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN',
}
local STATS = { 'STR', 'DEX', 'VIT', 'AGI', 'INT', 'MND', 'CHR' }
local ELEMENTS = {
    { 'Fire', { 1.00, 0.45, 0.35, 1 } }, { 'Ice', { 0.55, 0.85, 1.00, 1 } }, { 'Wind', { 0.50, 0.95, 0.55, 1 } },
    { 'Earth', { 0.90, 0.75, 0.40, 1 } }, { 'Lightning', { 0.85, 0.60, 1.00, 1 } },
    { 'Water', { 0.45, 0.60, 1.00, 1 } }, { 'Light', { 1.00, 1.00, 0.85, 1 } }, { 'Dark', { 0.70, 0.55, 0.85, 1 } },
}
local GREEN, RED = { 0.55, 0.95, 0.55, 1 }, { 1.00, 0.50, 0.50, 1 }
local HP_COLOR, MP_COLOR = { 0.85, 0.55, 0.45, 1 }, { 0.55, 0.75, 1.00, 1 }

local iconbox = { icons = {} } -- the textures of the items, for icons.lua
local cursor = 1 -- the slot under the cursor (in GRID)
local picking = false -- the cursor is on the list of gear
local at = 1 -- the line of the list under the cursor
local scroll = 0
local cache = { slot = -1, time = -10, list = {} }
local note = nil -- { text, until }
local was_open = false

-- The Sets page: its line (1 is "Save what I wear", then the sets), and what is open over it.
local page = 'gear'
local set_at = 1
local set_scroll = 0
local menu = nil -- { n, at, confirm } the options of set n; confirm: asking before Delete
local renaming = nil -- { n, buffer = { name }, row, col, small }
local KEYS = {
    { 'A', 'B', 'C', 'D', 'E', 'F', 'G' }, { 'H', 'I', 'J', 'K', 'L', 'M', 'N' }, { 'O', 'P', 'Q', 'R', 'S', 'T', 'U' },
    { 'V', 'W', 'X', 'Y', 'Z', '-', "'" }, { '0', '1', '2', '3', '4', '5', '6' }, { '7', '8', '9', '.', '+', '&', '/' },
    { 'Aa', 'Space', 'Erase', 'Clear', 'OK' },
}
local MENU = { 'Equip', 'Save what I wear here', 'Rename', 'Move up', 'Move down', 'Delete' }

-- Reading the game -----------------------------------------------------------------------------------

local function mm()
    return AshitaCore:GetMemoryManager()
end

local function text_of(field)
    if type(field) == 'string' then return field end
    if field ~= nil then
        local ok, v = pcall(function() return field[1] end)
        if ok and type(v) == 'string' then return v end
    end
    return ''
end

local ELEMENT_CODES = { [0x1F] = 'Fire', 'Ice', 'Wind', 'Earth', 'Lightning', 'Water', 'Light', 'Dark' }

-- The game's text without its control bytes; the element signs become their names.
local function clean(s)
    s = s:gsub('\239([\031-\038])', function(c) return '[' .. (ELEMENT_CODES[c:byte()] or '?') .. '] ' end)
    s = s:gsub('[\128-\255]', '')
    return s
end

local resources = {}
-- The first time an item is seen, its words and its icon are read from the game's files. Only so many seconds of that
-- in a frame; the rest comes in the next ones.
local READ_SHARE = 0.003
local read_spent = 0
local unread = false -- something was left for the next frame

local function res_of(id)
    if not id or id == 0 or id == 65535 then return nil end

    local r = resources[id]

    if r == nil then
        if read_spent >= READ_SHARE then
            unread = true
            return nil
        end

        local from = os.clock()
        local ok, got = pcall(function() return AshitaCore:GetResourceManager():GetItemById(id) end)

        r = (ok and got) or false
        resources[id] = r
        read_spent = read_spent + os.clock() - from
    end
    return r or nil
end

local function me()
    local p, party = mm():GetPlayer(), mm():GetParty()

    if not p or not party or (party:GetMemberTargetIndex(0) or 0) == 0 then return nil end
    return {
        name = party:GetMemberName(0) or '',
        hp = party:GetMemberHP(0) or 0, hp_max = p:GetHPMax() or 0,
        mp = party:GetMemberMP(0) or 0, mp_max = p:GetMPMax() or 0,
        job = p:GetMainJob() or 0, level = p:GetMainJobLevel() or 0,
        sub = p:GetSubJob() or 0, sub_level = p:GetSubJobLevel() or 0,
        player = p,
    }
end

-- What is worn in a slot: { id, bag, index, name, res } or nil.
local function worn(slot)
    local inv = mm():GetInventory()
    local eq = inv and inv:GetEquippedItem(slot)

    if not eq or not eq.Index or eq.Index == 0 then return nil end

    local bag, index = bit.rshift(bit.band(eq.Index, 0xFF00), 8), bit.band(eq.Index, 0xFF)
    local it = inv:GetContainerItem(bag, index)

    if not it or it.Id == 0 or it.Id == 65535 then return nil end

    local r = res_of(it.Id)

    return { id = it.Id, bag = bag, index = index, name = r and text_of(r.Name) or '', res = r }
end

local function goes_in(r, slot)
    return r ~= nil and (r.Slots or 0) ~= 0 and bit.band(r.Slots, bit.lshift(1, slot)) ~= 0
end

-- Why `you` cannot wear it, or nil.
local function cannot(r, you)
    if you == nil then return 'Not in the world.' end
    if (r.Jobs or 0) ~= 0 and bit.band(r.Jobs, bit.lshift(1, you.job)) == 0 then return "Your job can't wear this." end
    if (r.Level or 0) > you.level then return ('Needs level %d.'):format(r.Level) end
    return nil
end

-- Everything in the inventory and the wardrobes that goes in a slot: wearable first, then by level and name.
local function gear_for(slot, you)
    local inv = mm():GetInventory()
    local out = {}

    if not inv then return out end

    local on = {}

    for s = 0, 15 do
        local w = worn(s)

        if w then on[w.bag * 1000 + w.index] = s end
    end

    for _, bag in ipairs(EQUIP_BAGS) do
        local max = inv:GetContainerCountMax(bag) or 0

        for i = 1, max do
            local it = inv:GetContainerItem(bag, i)

            if it and it.Id ~= 0 and it.Id ~= 65535 then
                local r = res_of(it.Id)

                if goes_in(r, slot) then
                    out[#out + 1] = {
                        id = it.Id, bag = bag, index = i, res = r, name = text_of(r.Name),
                        why = cannot(r, you), on = on[bag * 1000 + i],
                    }
                end
            end
        end
    end

    table.sort(out, function(a, b)
        if (a.why == nil) ~= (b.why == nil) then return a.why == nil end
        local la, lb = a.res.Level or 0, b.res.Level or 0

        if la ~= lb then return la > lb end
        return a.name < b.name
    end)
    return out
end

local function list_for(slot, you)
    if cache.slot ~= slot or os.clock() - cache.time > 0.5 then
        unread = false
        cache.slot, cache.time = slot, os.clock()
        cache.list = gear_for(slot, you)
        if unread then cache.time = -10 end -- some items were left: again in the next frame
    end
    return cache.list
end

-- Doing ------------------------------------------------------------------------------------------------

local function say(text)
    note = { text, os.clock() + 2.5 }
end

local function equip_request(slot, bag, index)
    local pm = AshitaCore:GetPacketManager()

    if pm then pm:AddOutgoingPacket(0x50, { 0x50, 0x04, 0x00, 0x00, index or 0, slot, bag or 0, 0x00 }) end
    cache.time = -10
end

local function put_on(slot, it)
    if it.why then return say(it.why) end
    if it.on == slot then return end
    equip_request(slot, it.bag, it.index)
end

local function take_off(slot)
    if worn(slot) then equip_request(slot, 0, 0) end
end

function M.Open()
    M.visible[1] = true
    picking, at, scroll, note = false, 1, 0, nil
    was_open = true
    menu, renaming = nil, nil
    cache.time = -10
end

function M.Close()
    M.visible[1] = false
    picking, menu, renaming = false, nil, nil
    was_open = false
    character.Close()
end

-- Sets ---------------------------------------------------------------------------------------------------

local function wear_set(n)
    local set = gearsets.List()[n]

    if set == nil then return end

    local asked, lost = gearsets.Equip(n)

    cache.time = -10
    if asked == 0 then
        say(('%s: none of it is with you.'):format(set.name))
    elseif lost > 0 then
        say(('%s: %d piece(s) not with you.'):format(set.name, lost))
    else
        say(set.name .. ' is on.')
    end
end

local function new_set(you)
    local n, why = gearsets.SaveNew(gearsets.FreeName(JOBS[you and you.job or 0] or ''))

    if n == nil then return say(why) end
    set_at = n + 1
    say(gearsets.List()[n].name .. ' saved.')
end

local function start_rename(n)
    local set = gearsets.List()[n]

    if set then renaming = { n = n, buffer = { set.name }, row = 1, col = 1, small = false } end
end

local function end_rename(keep)
    if renaming and keep and not gearsets.Rename(renaming.n, renaming.buffer[1]) then say('The name was not changed.') end
    renaming = nil
end

local function key_label(key)
    if renaming.small and #key == 1 then return key:lower() end
    return key
end

local function press_key(key)
    local name = renaming.buffer[1]

    if key == 'OK' then return end_rename(true) end
    if key == 'Aa' then
        renaming.small = not renaming.small
        return
    end
    if key == 'Erase' then
        renaming.buffer[1] = name:sub(1, -2)
    elseif key == 'Clear' then
        renaming.buffer[1], renaming.small = '', false
    elseif #name < 15 then
        renaming.buffer[1] = name .. (key == 'Space' and ' ' or key_label(key))
        if name == '' then renaming.small = true end -- a big first letter, then small ones
    end
end

local function on_key_button(name)
    local row = KEYS[renaming.row]

    if name == 'LEFT' then
        renaming.col = (renaming.col - 2) % #row + 1
    elseif name == 'RIGHT' then
        renaming.col = renaming.col % #row + 1
    elseif name == 'UP' or name == 'DOWN' then
        local to = (renaming.row - 1 + (name == 'UP' and -1 or 1)) % #KEYS + 1

        -- The last row has fewer, wider keys: go to the one under or over.
        renaming.col = math.min(#KEYS[to], math.floor((renaming.col - 0.5) / #row * #KEYS[to]) + 1)
        renaming.row = to
    elseif name == 'A' then
        press_key(row[renaming.col])
    elseif name == 'X' then
        press_key('Erase')
    elseif name == 'Y' then
        press_key('Aa')
    elseif name == 'B' then
        end_rename(false)
    end
end

-- What the options do. Returns nothing; may close the menu.
local function pick_option(n, option)
    local set = gearsets.List()[n]

    if set == nil then menu = nil return end

    if option == 1 then
        menu = nil
        wear_set(n)
    elseif option == 2 then
        menu.confirm = 'save'
    elseif option == 3 then
        menu = nil
        start_rename(n)
    elseif option == 4 or option == 5 then
        local m = gearsets.Move(n, option == 4 and -1 or 1)

        menu.n, set_at = m, m + 1
    elseif option == 6 then
        menu.confirm = 'delete'
    end
end

local function overwrite_set(n)
    local set = gearsets.List()[n]

    if set then
        say(gearsets.Overwrite(n) and (set.name .. ': what you wear is saved in it.') or 'Could not save the file.')
    end
    menu = nil
end

local function delete_set(n)
    local set = gearsets.List()[n]

    if set then
        gearsets.Delete(n)
        say(set.name .. ' deleted.')
    end
    menu = nil
    set_at = math.max(1, math.min(set_at, #gearsets.List() + 1))
end

local function on_set_button(name, you)
    local count = #gearsets.List() + 1

    if renaming then return on_key_button(name) end

    if menu then
        if menu.confirm then
            if name == 'A' then
                if menu.confirm == 'save' then overwrite_set(menu.n) else delete_set(menu.n) end
            elseif name == 'B' then
                menu.confirm = nil
            end
        elseif name == 'UP' then
            menu.at = (menu.at - 2) % #MENU + 1
        elseif name == 'DOWN' then
            menu.at = menu.at % #MENU + 1
        elseif name == 'A' then
            pick_option(menu.n, menu.at)
        elseif name == 'B' or name == 'X' then
            menu = nil
        end
        return
    end

    if name == 'UP' then
        set_at = (set_at - 2) % count + 1
    elseif name == 'DOWN' then
        set_at = set_at % count + 1
    elseif name == 'A' then
        if set_at == 1 then new_set(you) else wear_set(set_at - 1) end
    elseif name == 'X' and set_at > 1 then
        menu = { n = set_at - 1, at = 1 }
    elseif name == 'B' then
        page = 'gear'
    end
end

function M.Toggle()
    if M.visible[1] then M.Close() else M.Open() end
end

-- The controller -----------------------------------------------------------------------------------------

local BUTTON = { UP = 0, DOWN = 1, LEFT = 2, RIGHT = 3, START = 4, BACK = 5, LB = 8, RB = 9, A = 12, B = 13, X = 14, Y = 15 }
local NAMES = {}

for name, id in pairs(BUTTON) do
    NAMES[id] = name
end

local REPEATS = { UP = true, DOWN = true, LEFT = true, RIGHT = true, LB = true, RB = true }
local queue, held, ours = {}, nil, {}

-- `api.left`, `api.right`: L2 and R2 are held. True when the game must not see the button.
function M.OnButton(e, api)
    local name = NAMES[e.button]

    if name == nil then return false end

    if e.state ~= 1 then
        if held and held.name == name then held = nil end

        local mine = ours[name] == true

        ours[name] = nil
        return mine
    end

    if name == 'BACK' and api.right and not api.left then
        ours[name] = true
        M.Toggle()
        queue, held = {}, nil
        return true
    end

    if not M.visible[1] then return false end
    if name == 'START' then
        M.Close()
        return false
    end
    if api.left or api.right then return false end

    ours[name] = true
    queue[#queue + 1] = name
    held = REPEATS[name] and { name = name, at = os.clock() + 0.32 } or nil
    return true
end

local function next_button()
    local now = table.remove(queue, 1)

    if now == nil and held and os.clock() >= held.at then
        now, held.at = held.name, os.clock() + 0.07
    end
    return now
end

-- The slot beside slot i of GRID. Left and Right cross to the other side; the sides end at the weapons and begin
-- again at the top.
local function beside(i, name)
    if i > 12 then
        local n = i - 12

        if name == 'LEFT' then return 12 + (n - 2) % 4 + 1 end
        if name == 'RIGHT' then return 12 + n % 4 + 1 end
        if name == 'UP' then return n <= 2 and 6 or 12 end
        return n <= 2 and 1 or 7
    end

    local right = i > 6
    local row = right and i - 6 or i

    if name == 'LEFT' or name == 'RIGHT' then return right and row or row + 6 end
    row = row + (name == 'UP' and -1 or 1)
    if row < 1 or row > 6 then return right and 16 or 13 end
    return right and row + 6 or row
end

local function on_button(name, list, you)
    local slot = GRID[cursor]

    if name == 'LB' or name == 'RB' then return character.Turn(name == 'RB' and 0.26 or -0.26) end
    if name == 'Y' and not menu and not renaming then
        page, picking = page == 'gear' and 'sets' or 'gear', false
        return
    end
    if page == 'sets' then return on_set_button(name, you) end

    if picking then
        if name == 'UP' and #list > 0 then
            at = (at - 2) % #list + 1
        elseif name == 'DOWN' and #list > 0 then
            at = at % #list + 1
        elseif name == 'A' and list[at] then
            put_on(slot, list[at])
            picking = false
        elseif name == 'B' or name == 'LEFT' then
            picking = false
        elseif name == 'X' then
            take_off(slot)
            picking = false
        end
        return
    end

    local moved = cursor

    if name == 'LEFT' or name == 'RIGHT' or name == 'UP' or name == 'DOWN' then
        moved = beside(cursor, name)
    elseif name == 'A' then
        if #list > 0 then
            picking, at = true, 1
        else
            say('No gear for this slot.')
        end
    elseif name == 'X' then
        take_off(slot)
    elseif name == 'B' then
        M.Close()
    end

    if moved ~= cursor then
        cursor, at, scroll = moved, 1, 0
    end
end

-- Drawing ------------------------------------------------------------------------------------------------

local draw, unit = nil, 1

local function u32(color, alpha)
    return imgui.GetColorU32({ color[1], color[2], color[3], (color[4] or 1) * (alpha or 1) })
end

local function text(x, y, words, color)
    draw:AddText({ x, y }, u32(color or C.white), words)
end

local function width_of(words)
    local w = imgui.CalcTextSize(words)

    return type(w) == 'number' and w or 0
end

local function text_right(x, y, words, color)
    text(x - width_of(words), y, words, color)
end

-- A block inside the window: the darker violet, a thin line.
local function box(x, y, w, h)
    draw:AddRectFilled({ x, y }, { x + w, y + h }, u32(C.inner, 0.75), 3)
    draw:AddRect({ x, y }, { x + w, y + h }, u32(C.line_inner), 3, 0, 1)
end

local function heading(x, y, w, words)
    text(x, y, words, C.gold)
    draw:AddLine({ x, y + 17 * unit }, { x + w, y + 17 * unit }, u32(C.line_inner), 1)
    return y + 22 * unit
end

local function bar(x, y, w, label, cur, max, color)
    text(x, y, label, C.dim)
    text_right(x + w, y, ('%d / %d'):format(cur, max), C.white)

    local by = y + 17 * unit
    local f = max > 0 and math.max(0, math.min(1, cur / max)) or 0

    draw:AddRectFilled({ x, by }, { x + w, by + 4 * unit }, u32(C.shade))
    draw:AddRectFilled({ x, by }, { x + w * f, by + 4 * unit }, u32(color))
    return y + 28 * unit
end

local function attributes(you, x, y, w, h)
    box(x, y, w, h)
    x, y, w = x + 10 * unit, y + 8 * unit, w - 20 * unit

    local row = 24 * unit
    local p = you.player

    text(x, y, you.name, C.gold)
    y = y + 20 * unit
    text(x, y, ('%s %d'):format(JOBS[you.job] or '?', you.level) .. (you.sub > 0
        and ('  /  %s %d'):format(JOBS[you.sub] or '?', you.sub_level) or ''), C.white)
    y = y + row + 6 * unit

    y = bar(x, y, w, 'HP', you.hp, you.hp_max, HP_COLOR)
    y = bar(x, y, w, 'MP', you.mp, you.mp_max, MP_COLOR) + 4 * unit

    y = heading(x, y, w, 'Attributes')
    for i, name in ipairs(STATS) do
        local base = p:GetStat(i - 1) or 0
        local bonus = p:GetStatModifier(i - 1) or 0

        text(x + 4 * unit, y, name, C.dim)
        if bonus ~= 0 then
            local b = (bonus > 0 and '+' or '') .. bonus

            text_right(x + w, y, b, bonus > 0 and GREEN or RED)
            text_right(x + w - 44 * unit, y, tostring(base), C.white)
        else
            text_right(x + w - 44 * unit, y, tostring(base), C.white)
        end
        y = y + row
    end
    y = y + 4 * unit

    local half = (w - 12 * unit) / 2

    text(x + 4 * unit, y, 'Attack', C.dim)
    text_right(x + half, y, tostring(p:GetAttack() or 0), C.white)
    text(x + half + 12 * unit, y, 'Defense', C.dim)
    text_right(x + w, y, tostring(p:GetDefense() or 0), C.white)
    y = y + row + 6 * unit

    y = heading(x, y, w, 'Resistances')
    for i, one in ipairs(ELEMENTS) do
        local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
        local ex, ey = x + 4 * unit + col * (half + 12 * unit), y + line * row

        draw:AddCircleFilled({ ex + 5 * unit, ey + 8 * unit }, 4 * unit, u32(one[2]), 12)
        text(ex + 14 * unit, ey, one[1], C.dim)
        text_right(ex + half - 4 * unit, ey, tostring(p:GetResist(i - 1) or 0), C.white)
    end
end

-- The golden frame and the arrow of the chosen thing, as the Journal's.
local function chosen(x, y, w, h, arrow)
    draw:AddRect({ x - 1, y - 1 }, { x + w + 1, y + h + 1 }, u32(C.shade), 3, 0, 4)
    draw:AddRect({ x, y }, { x + w, y + h }, u32(C.cursor), 3, 0, 2)

    if arrow then
        local cy = y + h / 2
        local shift = math.floor(math.sin(os.clock() * 6) * 2 + 0.5)
        local left = x - 13 * unit + shift

        draw:AddTriangleFilled({ left - 1, cy - 8 * unit }, { left + 11 * unit, cy }, { left - 1, cy + 8 * unit }, u32(C.shade))
        draw:AddTriangleFilled({ left, cy - 6 * unit }, { left + 9 * unit, cy }, { left, cy + 6 * unit }, u32(C.cursor))
    end
end

local function icon(id, x, y, size, alpha)
    if iconbox.icons[id] == nil and read_spent >= READ_SHARE then return false end

    local from = os.clock()
    local tex = icons.load_item_icon(iconbox, id)

    read_spent = read_spent + os.clock() - from

    local ptr = tex and icons.tex_ptr(tex)

    if ptr then
        draw:AddImage(ptr, { x, y }, { x + size, y + size }, { 0, 0 }, { 1, 1 }, u32({ 1, 1, 1, 1 }, alpha))
        return true
    end
    return false
end

-- The frame of the character: a light behind it, the ground under its feet, and the picture.
local function portrait(you, x, y, w, h)
    local bands = 24

    for i = 0, bands - 1 do
        local t = i / (bands - 1)
        local glow = 1 - math.abs(t - 0.42) * 1.5

        draw:AddRectFilled({ x, y + h * i / bands }, { x + w, y + h * (i + 1) / bands + 1 },
            u32({ 0.07 + 0.11 * math.max(0, glow), 0.06 + 0.09 * math.max(0, glow), 0.16 + 0.17 * math.max(0, glow), 1 }))
    end

    local cx, ground = x + w / 2, y + h * 0.925

    for i = 1, 5 do
        local ry = (6 - i) * 3 * unit
        local steps = 6

        for k = -steps, steps - 1 do
            local wide = math.sqrt(math.max(0, 1 - ((k + 0.5) / steps) ^ 2)) * ry * 5.2

            draw:AddRectFilled({ cx - wide, ground + k * ry / steps }, { cx + wide, ground + (k + 1) * ry / steps }, u32({ 0.02, 0.01, 0.07, 0.16 }))
        end
    end

    local ok, look = pcall(character.LookOf, mm():GetParty():GetMemberTargetIndex(0))

    character.Update(ok and look or nil)
    if not character.Draw(draw, x + 1, y + 1, w - 2, h - 2) then
        local words = character.Loading() and 'Loading...' or 'No picture of this look'

        text(cx - width_of(words) / 2, y + h / 2, words, C.dim)
    end

    draw:AddRect({ x, y }, { x + w, y + h }, u32(C.line), 4, 0, 1)
    draw:AddRect({ x + 3, y + 3 }, { x + w - 3, y + h - 3 }, u32(C.line_inner), 3, 0, 1)

    imgui.SetCursorScreenPos({ x, y })
    imgui.InvisibleButton('##equip_character', { w, h })
    return imgui.IsItemActive() == true
end

-- The slots around the character, in a place of w by h; the character gets what they leave. Returns the slot the
-- mouse is on, the slot it clicked and the one it right-clicked, and whether it is dragging the character.
local function slots(you, x, y, w, h, size)
    local hovered, clicked, cleared = nil, nil, nil
    local side = 10 * unit
    local tall = h - size - 14 * unit
    local gap = (tall - 6 * size) / 5
    local under = (w - 4 * size) / 5
    local dragging = portrait(you, x + size + side, y, w - 2 * (size + side), tall)

    for i, slot in ipairs(GRID) do
        local sx, sy

        if i <= 12 then
            sx, sy = i <= 6 and x or x + w - size, y + ((i - 1) % 6) * (size + gap)
        else
            sx, sy = x + under + (i - 13) * (size + under), y + h - size
        end

        local w = worn(slot)

        draw:AddRectFilled({ sx, sy }, { sx + size, sy + size }, u32(C.locked), 3)
        draw:AddRect({ sx, sy }, { sx + size, sy + size }, u32(w and C.line or C.line_inner), 3, 0, 1)

        if not (w and icon(w.id, sx + 4 * unit, sy + 4 * unit, size - 8 * unit)) then
            local label = SLOT_NAMES[slot]
            local lw = width_of(label)

            text(sx + (size - lw) / 2, sy + size / 2 - 7 * unit, label, { C.dim[1], C.dim[2], C.dim[3], 0.55 })
        end

        imgui.SetCursorScreenPos({ sx, sy })
        imgui.InvisibleButton('##equip_slot_' .. slot, { size, size })
        if imgui.IsItemHovered() then hovered = i end
        if imgui.IsItemClicked(0) then clicked = i end
        if imgui.IsItemClicked(1) then cleared = i end

        if i == cursor then chosen(sx, sy, size, size, not picking) end
    end
    return hovered, clicked, cleared, dragging
end

-- Lines of at most `w` pixels.
local function wrap(words, w)
    local lines = {}

    for paragraph in (words .. '\n'):gmatch('(.-)\n') do
        local line = ''

        for word in paragraph:gmatch('%S+') do
            local try = line == '' and word or (line .. ' ' .. word)

            if width_of(try) > w and line ~= '' then
                lines[#lines + 1] = line
                line = word
            else
                line = try
            end
        end
        lines[#lines + 1] = line
    end
    return lines
end

-- What the cursor is on: its name, level, jobs and words.
local function about(it, slot, x, y, w, h)
    box(x, y, w, h)
    x, y, w = x + 10 * unit, y + 8 * unit, w - 20 * unit

    local bottom = y + h - 16 * unit

    if note and os.clock() < note[2] then
        text(x, bottom - 16 * unit, note[1], C.pink)
        bottom = bottom - 20 * unit
    end

    if it == nil then
        text(x, y, SLOT_NAMES[slot], C.gold)
        text(x, y + 20 * unit, 'Nothing is worn here.', C.dim)
        return
    end

    if it.res == nil then return end -- its words are still to be read

    text(x, y, it.name, C.gold)
    if (it.res.Level or 0) > 0 then text_right(x + w, y, 'Lv.' .. it.res.Level, C.white) end
    y = y + 22 * unit

    for _, line in ipairs(wrap(clean(text_of(it.res.Description)), w)) do
        if y > bottom then break end
        text(x, y, line, C.white)
        y = y + 17 * unit
    end
end

-- The gear that goes in the slot. Returns the line the mouse is on and the one it clicked.
local function gear_list(list, slot, x, y, w, h)
    box(x, y, w, h)

    local top = heading(x + 10 * unit, y + 8 * unit, w - 20 * unit, SLOT_NAMES[slot])
    local row = 28 * unit
    local view = y + h - 6 * unit - top
    local total = #list * row
    local hovered, clicked = nil, nil

    if #list == 0 then
        text(x + 14 * unit, top + 4 * unit, 'Nothing for this slot.', C.dim)
        return nil, nil
    end

    if picking then
        local chosen_y = (at - 1) * row

        scroll = math.min(scroll, chosen_y)
        scroll = math.max(scroll, chosen_y + row - view)
    end
    scroll = math.max(0, math.min(scroll, math.max(0, total - view)))

    local mx, my = imgui.GetMousePos()

    if type(mx) == 'number' and mx >= x and mx <= x + w and my >= top and my <= top + view then
        local wheel = imgui.GetIO().MouseWheel or 0

        if wheel ~= 0 then scroll = math.max(0, math.min(scroll - wheel * row * 2, math.max(0, total - view))) end
    end

    draw:PushClipRect({ x, top }, { x + w, top + view }, true)

    local lx = x + 18 * unit
    local lw = w - 28 * unit

    for i, it in ipairs(list) do
        local ly = top + (i - 1) * row - scroll

        if ly + row >= top and ly <= top + view then
            local dim = it.why ~= nil
            local on = picking and i == at
            local color = dim and { C.dim[1], C.dim[2], C.dim[3], 0.6 } or (on and C.pink or C.white)

            if on then draw:AddRectFilled({ lx - 4 * unit, ly + 1 }, { lx + lw, ly + row - 1 }, u32(C.button_on, 0.8), 3) end
            icon(it.id, lx, ly + 3 * unit, row - 6 * unit, dim and 0.45 or 1)
            text(lx + row, ly + 6 * unit, it.name, color)
            if it.on ~= nil then
                text_right(lx + lw - 4 * unit, ly + 6 * unit, 'E', C.gold)
            elseif (it.res.Level or 0) > 0 then
                text_right(lx + lw - 4 * unit, ly + 6 * unit, tostring(it.res.Level), dim and color or C.dim)
            end

            if on then
                draw:PushClipRect({ x - 20 * unit, top }, { x + w, top + view }, false)
                local cy, shift = ly + row / 2, math.floor(math.sin(os.clock() * 6) * 2 + 0.5)
                local left = lx - 16 * unit + shift

                draw:AddTriangleFilled({ left, cy - 6 * unit }, { left + 9 * unit, cy }, { left, cy + 6 * unit }, u32(C.cursor))
                draw:PopClipRect()
            end

            imgui.SetCursorScreenPos({ lx - 4 * unit, math.max(top, ly) })
            imgui.InvisibleButton('##equip_gear_' .. i, { lw + 4 * unit, math.max(1, math.min(ly + row, top + view) - math.max(top, ly)) })
            if imgui.IsItemHovered() then hovered = i end
            if imgui.IsItemClicked(0) then clicked = i end
        end
    end

    draw:PopClipRect()

    if total > view then
        local size = math.max(row, view * view / total)
        local from = top + (view - size) * scroll / (total - view)

        draw:AddRectFilled({ x + w - 6 * unit, from }, { x + w - 3 * unit, from + size }, u32(C.grab), 2)
    end
    return hovered, clicked
end

-- Gear and Sets over the right column, beside the button that changes them; the one shown is pink. Returns the page
-- clicked, if any.
local function tabs(x, y, w)
    local clicked = nil
    local size = imgui.GetTextLineHeight() + 4 * unit
    local edge = buttons.Width('triangle', size) + 6 * unit
    local half = (w - edge) / 2
    local by = y + (22 * unit - size) / 2

    buttons.Glyph(draw, 'triangle', x, by, size)

    for i, one in ipairs({ { 'gear', 'Gear' }, { 'sets', 'Sets' } }) do
        local tx = x + edge + (i - 1) * half
        local on = page == one[1]

        draw:AddRectFilled({ tx + 1, y }, { tx + half - 1, y + 22 * unit }, u32(on and C.button_on or C.button), 3)
        text(tx + (half - width_of(one[2])) / 2, y + 4 * unit, one[2], on and C.pink or C.dim)
        imgui.SetCursorScreenPos({ tx, y })
        imgui.InvisibleButton('##equip_page_' .. one[1], { half, 22 * unit })
        if imgui.IsItemClicked(0) then clicked = one[1] end
    end
    return clicked
end

-- The list of sets. Returns the line the mouse is on, the one it clicked and the one it right-clicked.
local function sets_list(you, x, y, w, h)
    box(x, y, w, h)

    local list = gearsets.List()
    local top = heading(x + 10 * unit, y + 8 * unit, w - 20 * unit, 'Gear sets')
    local row = 28 * unit
    local view = y + h - 6 * unit - top
    local count = #list + 1
    local total = count * row
    local hovered, clicked, opened = nil, nil, nil

    set_at = math.max(1, math.min(set_at, count))

    local chosen_y = (set_at - 1) * row

    set_scroll = math.min(set_scroll, chosen_y)
    set_scroll = math.max(set_scroll, chosen_y + row - view)
    set_scroll = math.max(0, math.min(set_scroll, math.max(0, total - view)))

    draw:PushClipRect({ x, top }, { x + w, top + view }, true)

    local lx, lw = x + 18 * unit, w - 28 * unit

    for i = 1, count do
        local ly = top + (i - 1) * row - set_scroll
        local set = list[i - 1]

        if ly + row >= top and ly <= top + view then
            local on = i == set_at

            if on then draw:AddRectFilled({ lx - 4 * unit, ly + 1 }, { lx + lw, ly + row - 1 }, u32(C.button_on, 0.8), 3) end

            if set == nil then
                text(lx + 4 * unit, ly + 6 * unit, '+  Save what I wear', on and C.pink or C.gold)
            else
                local main = set.items[0] or set.items[1] or set.items[2]

                if main then icon(main.id, lx, ly + 3 * unit, row - 6 * unit) end
                text(lx + row, ly + 6 * unit, set.name, on and C.pink or C.white)
                text_right(lx + lw - 4 * unit, ly + 6 * unit, JOBS[set.job] or '', C.dim)
            end

            if on then
                draw:PushClipRect({ x - 20 * unit, top }, { x + w, top + view }, false)
                local cy, shift = ly + row / 2, math.floor(math.sin(os.clock() * 6) * 2 + 0.5)
                local left = lx - 16 * unit + shift

                draw:AddTriangleFilled({ left, cy - 6 * unit }, { left + 9 * unit, cy }, { left, cy + 6 * unit }, u32(C.cursor))
                draw:PopClipRect()
            end

            imgui.SetCursorScreenPos({ lx - 4 * unit, math.max(top, ly) })
            imgui.InvisibleButton('##equip_set_' .. i, { lw + 4 * unit, math.max(1, math.min(ly + row, top + view) - math.max(top, ly)) })
            if imgui.IsItemHovered() then hovered = i end
            if imgui.IsItemClicked(0) then clicked = i end
            if imgui.IsItemClicked(1) then opened = i end
        end
    end

    draw:PopClipRect()
    return hovered, clicked, opened
end

-- In the place of the list of sets while one is renamed.
local function keyboard(x, y, w, h)
    box(x, y, w, h)

    local top = heading(x + 10 * unit, y + 8 * unit, w - 20 * unit, 'New name')
    local left, wide = x + 10 * unit, w - 20 * unit

    text(left, top, renaming.buffer[1] .. (os.clock() % 1 < 0.5 and '_' or ''), C.white)
    top = top + 28 * unit

    local clicked = nil

    for r, row in ipairs(KEYS) do
        local kw, ky = wide / #row, top + (r - 1) * 32 * unit

        for c, key in ipairs(row) do
            local kx = left + (c - 1) * kw
            local on = r == renaming.row and c == renaming.col
            local label = key_label(key)

            draw:AddRectFilled({ kx + 1, ky }, { kx + kw - 1, ky + 28 * unit }, u32(on and C.button_on or C.button), 3)
            text(kx + (kw - width_of(label)) / 2, ky + 14 * unit - 7, label, on and C.pink or C.white)
            if on then draw:AddRect({ kx + 1, ky }, { kx + kw - 1, ky + 28 * unit }, u32(C.cursor), 3, 0, 2) end
            imgui.SetCursorScreenPos({ kx, ky })
            imgui.InvisibleButton('##equip_key_' .. r .. '_' .. c, { kw, 28 * unit })
            if imgui.IsItemClicked(0) then clicked = key end
        end
    end
    if clicked then press_key(clicked) end
end

-- Under the list, on the Sets page: the set's pieces, or its options, or its new name.
local function set_about(x, y, w, h)
    box(x, y, w, h)
    x, y, w = x + 10 * unit, y + 8 * unit, w - 20 * unit

    local bottom = y + h - 16 * unit
    local list = gearsets.List()

    if note and os.clock() < note[2] then
        text(x, bottom - 16 * unit, note[1], C.pink)
        bottom = bottom - 20 * unit
    end

    if renaming then
        local set = list[renaming.n]

        text(x, y, 'New name of ' .. (set and set.name or '?'), C.gold)
        imgui.SetCursorScreenPos({ x, y + 24 * unit })
        imgui.PushItemWidth(w)

        local entered = imgui.InputText('##equip_set_name', renaming.buffer, 16, ImGuiInputTextFlags_EnterReturnsTrue or 0)

        imgui.PopItemWidth()
        text(x, y + 56 * unit, ('%d / 15'):format(#renaming.buffer[1]), C.dim)
        if entered then end_rename(true) end
        return
    end

    if menu then
        local set = list[menu.n]

        text(x, y, set and set.name or '?', C.gold)
        y = y + 22 * unit

        if menu.confirm then
            local save = menu.confirm == 'save'

            text(x, y, save and 'Replace it with what you wear?' or 'Delete this set?', C.white)
            buttons.Row(draw, x, y + 26 * unit, { { 'cross', save and 'Replace' or 'Delete' }, { 'circle', 'Keep' } }, C.dim)
            return
        end

        local clicked = nil

        for i, option in ipairs(MENU) do
            local oy = y + (i - 1) * 18 * unit
            local on = i == menu.at

            if on then
                local cy = oy + 8 * unit

                draw:AddTriangleFilled({ x, cy - 5 * unit }, { x + 7 * unit, cy }, { x, cy + 5 * unit }, u32(C.cursor))
            end
            text(x + 14 * unit, oy, option, on and C.pink or C.white)
            imgui.SetCursorScreenPos({ x, oy })
            imgui.InvisibleButton('##equip_option_' .. i, { w, 18 * unit })
            if imgui.IsItemHovered() then menu.at = i end
            if imgui.IsItemClicked(0) then clicked = i end
        end
        if clicked then pick_option(menu.n, clicked) end
        return
    end

    local set = list[set_at - 1]

    if set == nil then
        text(x, y, 'A new set', C.gold)
        text(x, y + 22 * unit, 'What you wear now, as a new set.', C.white)
        buttons.Row(draw, x, y + 48 * unit, { { 'cross', 'Save' } }, C.dim)
        return
    end

    text(x, y, set.name, C.gold)
    text_right(x + w, y, JOBS[set.job] or '', C.dim)
    y = y + 22 * unit

    -- Its pieces, in two rows; a missing one has a red line.
    local _, missing = gearsets.Resolve(set_at - 1)
    local gap = 4 * unit
    local size = math.min((w - 7 * gap) / 8, (bottom - y - gap) / 2)
    local left = x + (w - (8 * size + 7 * gap)) / 2

    for slot = 0, 15 do
        local sx, sy = left + (slot % 8) * (size + gap), y + 4 * unit + math.floor(slot / 8) * (size + gap)
        local it = set.items[slot]

        draw:AddRectFilled({ sx, sy }, { sx + size, sy + size }, u32(C.locked), 2)
        if it then
            icon(it.id, sx + 2, sy + 2, size - 4, missing[slot] and 0.35 or 1)
        end
        draw:AddRect({ sx, sy }, { sx + size, sy + size }, u32(missing[slot] and RED or C.line_inner), 2, 0, 1)
    end
end

local function help(x, y, w)
    local hints

    if page == 'sets' then
        hints = renaming and { { 'dpad', 'Letter' }, { 'cross', 'Type' }, { 'square', 'Erase' }, { 'triangle', 'Aa' }, { 'circle', 'Cancel' } }
            or menu and (menu.confirm and { { 'cross', 'Yes' }, { 'circle', 'Keep' } }
                or { { 'updown', 'Option' }, { 'cross', 'OK' }, { 'circle', 'Back' } })
            or {
                { 'updown', 'Set' }, { 'cross', 'Equip' }, { 'square', 'Options' }, { 'L1', '' }, { 'R1', 'Turn' },
                { 'triangle', 'Gear' }, { 'circle', 'Back' },
            }
    else
        hints = picking and { { 'updown', 'Gear' }, { 'cross', 'Equip' }, { 'square', 'Remove' }, { 'L1', '' }, { 'R1', 'Turn' }, { 'circle', 'Back' } }
            or {
                { 'dpad', 'Slot' }, { 'cross', 'Change' }, { 'square', 'Remove' }, { 'L1', '' }, { 'R1', 'Turn' },
                { 'triangle', 'Sets' }, { 'circle', 'Close' },
            }
    end
    buttons.Center(draw, x, y, w, hints)
end

local mouse_at = nil

-- When a frame of this window takes long it is written down, in config\\addons\\xiui\\equipment-slow.txt: when, how
-- long, and how long after the opening. At most 20 lines each time the addon is loaded.
local SLOW = 0.030
local slow_lines, opened_at = 0, 0

local function note_slow(took)
    if took < SLOW or slow_lines >= 20 then return end
    slow_lines = slow_lines + 1
    pcall(function()
        local file = io.open(AshitaCore:GetInstallPath() .. 'config\\addons\\xiui\\equipment-slow.txt', 'a')

        if file then
            file:write(('%s  %.0f ms, %.1f s after opening\n'):format(os.date('%Y-%m-%d %H:%M:%S'), took * 1000, os.clock() - opened_at))
            file:close()
        end
    end)
end

function M.Draw()
    if not M.visible[1] then
        queue, held = {}, nil
        if was_open then M.Close() end -- closed by the mouse
        opened_at = 0
        return
    end

    local began = os.clock()

    if opened_at == 0 then opened_at = began end
    read_spent = 0

    local you = me()

    if you == nil then return M.Close() end

    unit = (gConfig and tonumber(gConfig.globalScale)) or 1.0

    -- Never bigger than the screen.
    local screen = imgui.GetIO().DisplaySize
    local sw, sh = screen and tonumber(screen.x), screen and tonumber(screen.y)

    if sw and sh and sw > 0 and sh > 0 then
        unit = math.max(0.6, math.min(unit, (sw - 16) / 934, (sh - 40) / 572))
    end

    local pad_w, gap = 12 * unit, 10 * unit
    local left_w, slot_size, middle_w, list_w = 240 * unit, 58 * unit, 380 * unit, 270 * unit
    local body_h = 510 * unit
    local width = pad_w * 2 + left_w + gap + middle_w + gap + list_w

    imgui.SetNextWindowSize({ width, body_h + 62 * unit }, ImGuiCond_Always)
    imgui.SetNextWindowPos({
        sw and math.max(0, math.min(120, sw - width)) or 120,
        sh and math.max(0, math.min(80, sh - body_h - 62 * unit)) or 80,
    }, ImGuiCond_FirstUseEver)

    local colors = {
        { ImGuiCol_WindowBg, C.panel }, { ImGuiCol_TitleBg, C.inner }, { ImGuiCol_TitleBgActive, C.button },
        { ImGuiCol_TitleBgCollapsed, C.inner }, { ImGuiCol_Border, C.line }, { ImGuiCol_Text, C.white },
    }

    for _, one in ipairs(colors) do
        imgui.PushStyleColor(one[1], one[2])
    end
    imgui.PushStyleVar(ImGuiStyleVar_WindowRounding, 5.0)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { pad_w, 8 * unit })

    local flags = bit.bor(
        ImGuiWindowFlags_NoResize or 0, ImGuiWindowFlags_NoSavedSettings or 0, ImGuiWindowFlags_NoScrollbar or 0,
        ImGuiWindowFlags_NoScrollWithMouse or 0, ImGuiWindowFlags_NoCollapse or 0, ImGuiWindowFlags_NoDocking or 0
    )

    local ok, why = true, nil

    if imgui.Begin('Equipment##xiui_equipment', M.visible, flags) then
        ok, why = pcall(M.Body, you, width, pad_w, gap, left_w, slot_size, middle_w, list_w, body_h)
    end
    imgui.End()
    imgui.PopStyleVar(2)
    imgui.PopStyleColor(#colors)

    note_slow(os.clock() - began)
    if not ok then error(why, 0) end
end

function M.Body(you, width, pad_w, gap, left_w, slot_size, middle_w, list_w, body_h)
    do
        ffxi.Backdrop(true)
        draw = imgui.GetWindowDrawList()

        local ox, oy = imgui.GetCursorScreenPos()

        gearsets.List()
        if gearsets.warning then
            note = { gearsets.warning, os.clock() + 8 }
            gearsets.warning = nil
        end

        local slot = GRID[cursor]
        local list = list_for(slot, you)

        local name = next_button()

        if name then
            on_button(name, list, you)
            slot = GRID[cursor]
            list = list_for(slot, you)
        end
        at = math.max(1, math.min(at, math.max(1, #list)))

        attributes(you, ox, oy, left_w, body_h)

        local over, clicked, cleared, dragging = slots(you, ox + left_w + gap, oy, middle_w, body_h, slot_size)
        local lx = ox + left_w + gap + middle_w + gap
        local tab_h, about_h = 28 * unit, 146 * unit
        local list_h = body_h - tab_h - about_h - gap
        local page_clicked = tabs(lx, oy, list_w)
        local line_over, line_clicked, line_opened = nil, nil, nil

        if clicked then renaming = nil end
        if page == 'sets' and renaming then
            keyboard(lx, oy + tab_h, list_w, list_h)
        elseif page == 'sets' then
            line_over, line_clicked, line_opened = sets_list(you, lx, oy + tab_h, list_w, list_h)
        else
            line_over, line_clicked = gear_list(list, slot, lx, oy + tab_h, list_w, list_h)
        end

        -- The mouse: what it moves over is chosen, as the cursor would.
        local mx, my = imgui.GetMousePos()
        local moved = mouse_at ~= nil and (math.abs(mx - mouse_at[1]) > 2 or math.abs(my - mouse_at[2]) > 2)
        local busy = menu ~= nil or renaming ~= nil

        if dragging and mouse_at then character.Turn((mx - mouse_at[1]) * 0.012) end
        mouse_at = { mx, my }
        if page_clicked and not busy then page, picking = page_clicked, false end
        if moved and over and over ~= cursor then cursor, at, scroll, picking = over, 1, 0, false end
        if clicked then
            page, cursor, picking, at = 'gear', clicked, #list_for(GRID[clicked], you) > 0, 1
        end
        if cleared then take_off(GRID[cleared]) end

        if page == 'sets' then
            if moved and line_over and not busy then set_at = line_over end
            if line_clicked and not busy then
                set_at = line_clicked
                if line_clicked == 1 then new_set(you) else wear_set(line_clicked - 1) end
            end
            if line_opened and line_opened > 1 and not renaming then
                set_at, menu = line_opened, { n = line_opened - 1, at = 1 }
            end
        else
            if moved and line_over and picking then at = line_over end
            if line_clicked and list[line_clicked] then
                put_on(slot, list[line_clicked])
                picking = false
            end
        end

        slot = GRID[cursor]
        list = list_for(slot, you)

        local ax, ay, aw, ah = lx, oy + body_h - about_h, list_w, about_h

        if page == 'sets' then
            set_about(ax, ay, aw, ah)
        else
            about(picking and list[at] or worn(slot), slot, ax, ay, aw, ah)
        end
        help(ox, oy + body_h + 10 * unit, width - pad_w * 2)

        imgui.SetCursorScreenPos({ ox, oy })
        imgui.Dummy({ width - pad_w * 2, body_h + 28 * unit })
    end
end

return M
