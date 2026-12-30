--[[
Gear sets of the equipment window (AndreWesleyPS, 2026-12).

A set is what you wore when you saved it: a name, the job, and for each slot the item and where it was. Kept in
a file of each character, Ashita\config\addons\xiui\gearsets\<name>_<server id>.lua, apart from the XIUI settings
(an update of XIUI does not touch it). Characters can share a name, so the id is part of it; a file with the name only
(as before 30/12) is copied to each character that has none yet. The file before the last save is kept as .bak, and
one that cannot be read is kept as .broken.

Putting a set on is the game's equip-set request (0x051): every piece in one go. A piece moved since the set was
saved is found again by its item, in the inventory or a wardrobe. The request and the finding again are the way
XI:HQ does it (NaturalGhast, https://github.com/NaturalGhast/xihq, GPL-3.0-or-later).
]]

local M = {}

local EQUIP_BAGS = { 0, 8, 10, 11, 12, 13, 14, 15, 16 }
local MAX_NAME = 15

local sets = {} -- { { name, job, items = { [slot] = { id, bag, index } } } }
local owner = nil -- the character the sets above are of
local old_owner = nil -- the name only, as the files were before

M.warning = nil -- something about the file that the window should say

local function mm()
    return AshitaCore:GetMemoryManager()
end

local function character()
    local ok, name, id = pcall(function()
        local party = mm():GetParty()

        return party:GetMemberName(0), party:GetMemberServerId(0)
    end)

    if not ok or type(name) ~= 'string' or name == '' or not tonumber(id) or tonumber(id) == 0 then return nil end
    name = name:gsub('[^%w_%-]', '')
    return ('%s_%d'):format(name, tonumber(id)), name
end

local function folder()
    return AshitaCore:GetInstallPath() .. 'config\\addons\\xiui\\gearsets\\'
end

local function quote(s)
    return ('%q'):format(tostring(s))
end

local function write()
    if owner == nil then return false end

    local dir = folder()

    pcall(function()
        if not ashita.fs.exists(dir) then ashita.fs.create_directory(dir) end
    end)

    local lines = { '-- Gear sets of ' .. owner .. ' (XIUI equipment window).', 'return {' }

    for _, set in ipairs(sets) do
        local pieces = {}

        for slot = 0, 15 do
            local it = set.items[slot]

            if it then
                pieces[#pieces + 1] = ('[%d] = { id = %d, bag = %d, index = %d%s }'):format(slot, it.id, it.bag or 0, it.index or 0,
                    it.extra and (', extra = ' .. quote(it.extra)) or '')
            end
        end
        lines[#lines + 1] = ('    { name = %s, job = %d, items = { %s } },'):format(
            quote(set.name), set.job or 0, table.concat(pieces, ', '))
    end
    lines[#lines + 1] = '}'

    -- A new file first, then it takes the place of the old one: a cut write never spoils what was there.
    local path = dir .. owner .. '.lua'
    local file = io.open(path .. '.tmp', 'w')

    if file == nil then return false end

    local wrote = file:write(table.concat(lines, '\n'), '\n')
    local closed = file:close()

    if not wrote or not closed then
        os.remove(path .. '.tmp')
        return false
    end

    local there = io.open(path, 'r')

    if there then
        there:close()
        os.remove(path .. '.bak')
        if not os.rename(path, path .. '.bak') then return false end
    end
    return os.rename(path .. '.tmp', path) and true or false
end

-- The table in a file, or nil and 'missing' or 'damaged'.
local function load(path)
    local file = io.open(path, 'rb')

    if file == nil then return nil, 'missing' end

    local words = file:read('*a')

    file:close()

    local chunk = loadstring(words or '')

    if chunk == nil then return nil, 'damaged', words end

    setfenv(chunk, {})

    local ok, data = pcall(chunk)

    if not ok or type(data) ~= 'table' then return nil, 'damaged', words end
    return data
end

local function keep(path, words)
    local n, name = 1, path .. '.broken'

    local there = io.open(name, 'rb')

    while there do
        there:close()
        n = n + 1
        name = path .. '.broken' .. n
        there = io.open(name, 'rb')
    end

    local file = io.open(name, 'wb')

    if file == nil then return false end

    local wrote = file:write(words or '')

    return file:close() and wrote and true or false
end

local function read(name)
    local list = {}
    local path = folder() .. name .. '.lua'
    local data, why, words = load(path)

    if data == nil then
        local old, old_why = load(path .. '.bak')

        if why == 'damaged' then
            -- Once kept, it goes: the .bak must not be replaced by it on the next save.
            if keep(path, words) then os.remove(path) end
            M.warning = old and 'Sets file damaged: the last copy is back.' or 'Sets file damaged: kept as .broken.'
        end
        data = old
        -- The first time of this character: the sets of the file that had the name only.
        if data == nil and why == 'missing' and old_why == 'missing' and old_owner then
            data = load(folder() .. old_owner .. '.lua')
        end
    end
    if data == nil then return list end

    for _, set in ipairs(data) do
        if type(set) == 'table' and type(set.items) == 'table' then
            local items = {}

            for slot = 0, 15 do
                local it = set.items[slot]

                if type(it) == 'table' and tonumber(it.id) then
                    items[slot] = { id = tonumber(it.id), bag = tonumber(it.bag) or 0, index = tonumber(it.index) or 0,
                        extra = type(it.extra) == 'string' and it.extra or nil }
                end
            end
            list[#list + 1] = { name = tostring(set.name or 'Set'):sub(1, MAX_NAME), job = tonumber(set.job) or 0, items = items }
        end
    end
    return list
end

-- The sets of the character playing now (read once for each character).
function M.List()
    local name, plain = character()

    if name ~= owner then
        owner, old_owner, M.warning = name, plain, nil
        sets = name and read(name) or {}
    end
    return sets
end

-- What tells two copies of an item apart (its augments), as hex.
local function extra_of(it)
    local extra = it.Extra

    if type(extra) ~= 'string' or extra == '' then return nil end
    return (extra:gsub('.', function(c) return ('%02x'):format(c:byte()) end))
end

local function worn_now()
    local inv = mm():GetInventory()
    local items = {}

    for slot = 0, 15 do
        local eq = inv and inv:GetEquippedItem(slot)

        if eq and eq.Index and eq.Index ~= 0 then
            local bag, index = bit.rshift(bit.band(eq.Index, 0xFF00), 8), bit.band(eq.Index, 0xFF)
            local it = inv:GetContainerItem(bag, index)

            if it and it.Id ~= 0 and it.Id ~= 65535 then items[slot] = { id = it.Id, bag = bag, index = index, extra = extra_of(it) } end
        end
    end
    return items
end

local function job_now()
    local ok, job = pcall(function() return mm():GetPlayer():GetMainJob() end)

    return ok and tonumber(job) or 0
end

-- A name not taken yet: "WAR 1", "WAR 2"...
function M.FreeName(job_short)
    local taken = {}

    for _, set in ipairs(M.List()) do
        taken[set.name] = true
    end

    for n = 1, 999 do
        local name = ('%s %d'):format(job_short ~= '' and job_short or 'Set', n)

        if not taken[name] then return name end
    end
    return 'Set'
end

-- Saves what is worn as a new set. Returns its number, or nil with why.
function M.SaveNew(name)
    M.List()
    if owner == nil then return nil, 'Not in the world.' end

    local items = worn_now()

    if next(items) == nil then return nil, 'Nothing is worn.' end

    sets[#sets + 1] = { name = tostring(name):sub(1, MAX_NAME), job = job_now(), items = items }
    if not write() then
        table.remove(sets)
        return nil, 'Could not save the file.'
    end
    return #sets
end

-- What is worn now goes into set n.
function M.Overwrite(n)
    local set = M.List()[n]

    if set == nil then return false end
    set.items, set.job = worn_now(), job_now()
    return write()
end

function M.Rename(n, name)
    local set = M.List()[n]

    name = tostring(name or ''):gsub('^%s+', ''):gsub('%s+$', '')
    if set == nil or name == '' then return false end
    set.name = name:sub(1, MAX_NAME)
    return write()
end

function M.Delete(n)
    if M.List()[n] == nil then return false end
    table.remove(sets, n)
    return write()
end

-- Moves set n one place up (-1) or down (+1).
function M.Move(n, step)
    local list = M.List()
    local m = n + step

    if list[n] == nil or list[m] == nil then return n end
    list[n], list[m] = list[m], list[n]
    write()
    return m
end

-- Where a piece of a set is now: its place if the item is still there, else the first of that item in the
-- inventory or a wardrobe that is not taken by another piece. nil when it is not with you.
-- With `exact`, only the very copy that was saved (the same augments).
local function search(it, taken, exact)
    local inv = mm():GetInventory()

    if not inv then return nil end

    local function fits(x)
        return x and x.Id == it.id and (not exact or extra_of(x) == it.extra)
    end

    if fits(inv:GetContainerItem(it.bag or 0, it.index or 0)) and not taken[(it.bag or 0) * 1000 + (it.index or 0)] then
        for _, bag in ipairs(EQUIP_BAGS) do
            if bag == it.bag then return it.bag, it.index end
        end
    end

    for _, bag in ipairs(EQUIP_BAGS) do
        local max = inv:GetContainerCountMax(bag) or 0

        for i = 1, max do
            local x = inv:GetContainerItem(bag, i)

            if fits(x) and not taken[bag * 1000 + i] then return bag, i end
        end
    end
    return nil
end

-- The saved copy first; an item whose extra data changed (charges, timers) is still found by its id.
local function find(it, taken)
    if it.extra then
        local bag, index = search(it, taken, true)

        if bag then return bag, index end
    end
    return search(it, taken, false)
end

-- The pieces of set n as they can be put on now ({ slot, bag, index, id }), and the slots of those missing.
function M.Resolve(n)
    local set = M.List()[n]
    local pieces, missing, taken = {}, {}, {}

    if set == nil then return pieces, missing end

    for slot = 0, 15 do
        local it = set.items[slot]

        if it then
            local bag, index = find(it, taken)

            if bag then
                taken[bag * 1000 + index] = true
                pieces[#pieces + 1] = { slot = slot, bag = bag, index = index, id = it.id }
            else
                missing[slot] = true
            end
        end
    end
    return pieces, missing
end

-- Puts set n on. Returns how many pieces were asked for and how many are not with you.
function M.Equip(n)
    local pieces, missing = M.Resolve(n)
    local lost = 0

    for _ in pairs(missing) do
        lost = lost + 1
    end
    if #pieces == 0 then return 0, lost end

    -- 0x051: a header of 4 bytes, the count, then 16 places of 4 bytes { index, slot, bag, 0 }: 72 bytes.
    local packet = {}

    for i = 1, 0x48 do
        packet[i] = 0
    end
    packet[1], packet[2] = 0x51, bit.lshift(0x48 / 4, 1)
    packet[5] = math.min(16, #pieces)

    for k, p in ipairs(pieces) do
        local o = 0x08 + (k - 1) * 4

        packet[o + 1], packet[o + 2], packet[o + 3] = p.index, p.slot, p.bag
    end

    local pm = AshitaCore:GetPacketManager()

    if pm then pm:AddOutgoingPacket(0x51, packet) end
    return #pieces, lost
end

-- For the tests.
function M.Forget()
    sets, owner, M.warning = {}, nil, nil
end

return M
