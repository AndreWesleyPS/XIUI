-- SPDX-License-Identifier: GPL-3.0-only
--[[
The picture of your character for the equipment window (AndreWesleyPS, 2026-12): your race and face with what you
wear now, standing as in the game.

It reads the models of the game (nothing of them is copied here) and draws them itself, pixel by pixel, into a
picture that ImGui shows. It does not touch the 3D device but for that picture, so it works the same on Ashita
and on XI on Anything, and an error here can only leave the frame empty.

How the files are read, how the pieces of gear go together (which hides which) and the numbers of the files of
each race come from xi-model-viewer by vekien (https://github.com/vekien/xi-model-viewer, GPL-3.0), as in the
Journal; the numbers, there, from xi-tools and from Atom0s' tables of gear.

  M.Update(look)              once a frame; look = M.LookOf(target index)
  M.Draw(draw, x, y, w, h)    the picture; false while there is none
  M.Turn(angle)               turns it
]]

local ffi = require('ffi')
local bit = require('bit')

local band, bor, rshift, lshift = bit.band, bit.bor, bit.rshift, bit.lshift
local floor, ceil, max, min, sqrt, cos, sin = math.floor, math.ceil, math.max, math.min, math.sqrt, math.cos, math.sin

local M = {}

M.why = nil -- why there is no picture

-- All the reading and painting is done a little in each frame: the long loops call rest(), and when the share of the
-- frame is used up the work stops there and goes on in the next one (see Update).
local share_ends = nil -- the time the share of this frame ends; nil outside Update (the tests): no stops

local function rest()
    if share_ends ~= nil and os.clock() >= share_ends then coroutine.yield() end
end

-- The files ---------------------------------------------------------------------------------------------

-- [race] = { file of the skeleton, slot = { first file, how many, first file, how many, ... } }: the number of a
-- model counts through its groups. The two Tarutaru share everything but the faces and a few pieces.
local RACES = {
    [1] = { base = 7072, face = { 7080, 32 }, head = { 7112, 256, 63323, 48, 63371, 16, 71247, 256, 98787, 32, 102961, 64 }, body = { 7368, 256, 63387, 48, 63435, 16, 71503, 256, 98819, 32, 103025, 64 }, hands = { 7624, 256, 63451, 48, 63499, 16, 71759, 256, 98851, 32, 103089, 64 }, legs = { 7880, 256, 63515, 48, 63563, 16, 72015, 256, 98883, 32, 103153, 64 }, feet = { 8136, 256, 63579, 48, 63627, 16, 72271, 256, 98915, 32, 103217, 64 }, main = { 8392, 512, 63643, 128, 72527, 256, 107301, 300 }, sub = { 41199, 512, 66459, 128, 81999, 256, 105201, 300 } },
    [2] = { base = 10248, face = { 10256, 32 }, head = { 10288, 256, 63771, 48, 63819, 16, 72783, 256, 98947, 32, 103281, 64 }, body = { 10544, 256, 63835, 48, 63883, 16, 73039, 256, 98979, 32, 103345, 64 }, hands = { 10800, 256, 63899, 48, 63947, 16, 73295, 256, 99011, 32, 103409, 64 }, legs = { 11056, 256, 63963, 48, 64011, 16, 73551, 256, 99043, 32, 103473, 64 }, feet = { 11312, 256, 64027, 48, 64075, 16, 73807, 256, 99075, 32, 103537, 64 }, main = { 11568, 512, 64091, 128, 74063, 256, 107601, 300 }, sub = { 42479, 512, 66587, 128, 82255, 256, 105501, 300 } },
    [3] = { base = 13424, face = { 13432, 32 }, head = { 13464, 256, 64219, 48, 64267, 16, 74319, 256, 99107, 32, 103601, 64 }, body = { 13720, 256, 64283, 48, 64331, 16, 74575, 256, 99139, 32, 103665, 64 }, hands = { 13976, 256, 64347, 48, 64395, 16, 74831, 256, 99171, 32, 103729, 64 }, legs = { 14232, 256, 64411, 48, 64459, 16, 75087, 256, 99203, 32, 103793, 64 }, feet = { 14488, 256, 64475, 48, 64523, 16, 75343, 256, 99235, 32, 103857, 64 }, main = { 14744, 512, 64539, 128, 75599, 256, 107901, 300 }, sub = { 43759, 512, 66715, 128, 82511, 256, 105801, 300 } },
    [4] = { base = 16600, face = { 16608, 32 }, head = { 16640, 256, 64667, 48, 64715, 16, 75855, 256, 99267, 32, 103921, 64 }, body = { 16896, 256, 64731, 48, 64779, 16, 76111, 256, 99299, 32, 103985, 64 }, hands = { 17152, 256, 64795, 48, 64843, 16, 76367, 256, 99331, 32, 104049, 64 }, legs = { 17408, 256, 64859, 48, 64907, 16, 76623, 256, 99363, 32, 104113, 64 }, feet = { 17664, 256, 64923, 48, 64971, 16, 76879, 256, 99395, 32, 104177, 64 }, main = { 17920, 512, 64987, 128, 77135, 256, 108201, 300 }, sub = { 45039, 512, 66843, 128, 82767, 256, 106101, 300 } },
    [5] = { base = 19776, face = { 19784, 32 }, head = { 19816, 256, 65115, 48, 65163, 16, 77391, 256, 99427, 32, 104241, 64 }, body = { 20072, 256, 65179, 48, 65227, 16, 77647, 256, 99459, 32, 104305, 64 }, hands = { 20328, 256, 65243, 48, 65291, 16, 77903, 256, 99491, 32, 104369, 64 }, legs = { 20584, 256, 65307, 48, 65355, 16, 78159, 256, 99523, 32, 104433, 64 }, feet = { 20840, 256, 65371, 48, 65419, 16, 78415, 256, 99555, 32, 104497, 64 }, main = { 21096, 512, 65435, 128, 78671, 256, 108501, 300 }, sub = { 46319, 512, 66971, 128, 83023, 256, 106401, 300 } },
    [6] = { base = 19776, face = { 22952, 32 }, head = { 19816, 256, 65115, 48, 65171, 16, 77391, 256, 99443, 32, 104241, 64 }, body = { 20072, 256, 65179, 48, 65235, 16, 77647, 256, 99475, 32, 104305, 64 }, hands = { 20328, 256, 65243, 48, 65299, 16, 77903, 256, 99507, 32, 104369, 64 }, legs = { 20584, 256, 65307, 48, 65363, 16, 78159, 256, 99539, 32, 104433, 64 }, feet = { 20840, 256, 65371, 48, 65427, 16, 78415, 256, 99571, 32, 104497, 64 }, main = { 21096, 512, 65435, 128, 78671, 256, 108501, 300 }, sub = { 46319, 512, 66971, 128, 83023, 256, 106401, 300 } },
    [7] = { base = 23176, face = { 23184, 32 }, head = { 23216, 256, 65563, 48, 65611, 16, 78927, 256, 99587, 32, 104561, 64 }, body = { 23472, 256, 65627, 48, 65675, 16, 79183, 256, 99619, 32, 104625, 64 }, hands = { 23728, 256, 65691, 48, 65739, 16, 79439, 256, 99651, 32, 104689, 64 }, legs = { 23984, 256, 65755, 48, 65803, 16, 79695, 256, 99683, 32, 104753, 64 }, feet = { 24240, 256, 65819, 48, 65867, 16, 79951, 256, 99715, 32, 104817, 64 }, main = { 24496, 512, 65883, 128, 80207, 256, 108801, 300 }, sub = { 47599, 512, 67099, 128, 83279, 256, 106701, 300 } },
    [8] = { base = 26352, face = { 26360, 32 }, head = { 26392, 256, 66011, 48, 66059, 16, 80463, 256, 99747, 32, 104881, 64 }, body = { 26648, 256, 66075, 48, 66123, 16, 80719, 256, 99779, 32, 104945, 64 }, hands = { 26904, 256, 66139, 48, 66187, 16, 80975, 256, 99811, 32, 105009, 64 }, legs = { 27160, 256, 66203, 48, 66251, 16, 81231, 256, 99843, 32, 105073, 64 }, feet = { 27416, 256, 66267, 48, 66315, 16, 81487, 256, 99875, 32, 105137, 64 }, main = { 27672, 512, 66331, 128, 81743, 256, 109101, 300 }, sub = { 48879, 512, 67227, 128, 83535, 256, 107001, 300 } },
}

-- In this order: the skin first, the gear over it, as the game draws.
local PIECES = { 'face', 'head', 'body', 'hands', 'legs', 'feet', 'main', 'sub' }

local function file_of(race, piece, model)
    local groups = race[piece]

    for i = 1, #groups, 2 do
        if model < groups[i + 1] then return groups[i] + model end
        model = model - groups[i + 1]
    end
    return nil
end

-- What the game shows of someone, or nil when it is not one of the eight races of players.
function M.LookOf(index)
    local e = AshitaCore:GetMemoryManager():GetEntity()
    local race = e and e:GetRace(index) or 0

    if RACES[race] == nil then return nil end
    return {
        race = race,
        face = band(e:GetLookHair(index), 0xFF),
        head = band(e:GetLookHead(index), 0xFFF),
        body = band(e:GetLookBody(index), 0xFFF),
        hands = band(e:GetLookHands(index), 0xFFF),
        legs = band(e:GetLookLegs(index), 0xFFF),
        feet = band(e:GetLookFeet(index), 0xFFF),
        main = band(e:GetLookMain(index), 0xFFF),
        sub = band(e:GetLookSub(index), 0xFFF),
    }
end

-- Reading a file ----------------------------------------------------------------------------------------

local u8p, u16p, u32p = ffi.typeof('const uint8_t*'), ffi.typeof('const uint16_t*'), ffi.typeof('const uint32_t*')
local i32p, f32p = ffi.typeof('const int32_t*'), ffi.typeof('const float*')

-- Every read is checked against the end of its part.
local R = {}
R.__index = R

local function reader(data, from, to)
    return setmetatable({ data = data, bytes = ffi.cast(u8p, data), p = from, from = from, to = to }, R)
end

function R:take(n)
    local p = self.p

    if n < 0 or p < self.from or p + n > self.to then error('the file ends too soon', 0) end
    self.p = p + n
    return self.bytes + p
end

function R:seek(p)
    if p < self.from or p > self.to then error('a wrong place in the file', 0) end
    self.p = p
end

function R:u8() return self:take(1)[0] end
function R:u16() return ffi.cast(u16p, self:take(2))[0] end
function R:u32() return ffi.cast(u32p, self:take(4))[0] end
function R:i32() return ffi.cast(i32p, self:take(4))[0] end
function R:f32() return tonumber(ffi.cast(f32p, self:take(4))[0]) end
function R:word(n)
    return (ffi.string(self:take(n), n):gsub('%z.*', ''):gsub(' +$', ''))
end

local function read_skeleton(r)
    r:take(2)

    local count = r:u8()
    local joints = {}

    r:take(1)
    for i = 1, count do
        local parent = r:u8()

        r:take(1)
        if parent >= count then error('a bone without parent', 0) end
        joints[i] = {
            parent = parent == i - 1 and 0 or parent + 1,
            q = { r:f32(), r:f32(), r:f32(), r:f32() },
            t = { r:f32(), r:f32(), r:f32() },
        }
    end
    return joints
end

-- A pool of vertices: 16 numbers each: p0, p1 (3 + 3), n0, n1 (3 + 3), the two weights and the two bones.
local function flipped(source, count, refs, map)
    local out = ffi.new('float[?]', max(1, count) * 16)

    for i = 0, count - 1 do
        if band(i, 63) == 63 then rest() end

        local a, b = refs[i * 2], refs[i * 2 + 1]
        local at = i * 16

        for k = 0, 13 do
            out[at + k] = source[at + k]
        end

        local fa, fb = rshift(a, 14), rshift(b, 14)

        if fa > 0 then
            out[at + fa - 1] = -out[at + fa - 1]
            out[at + 5 + fa] = -out[at + 5 + fa]
        end
        if fb > 0 then
            out[at + 2 + fb] = -out[at + 2 + fb]
            out[at + 8 + fb] = -out[at + 8 + fb]
        end
        out[at + 14] = map(band(rshift(a, 7), 127))
        out[at + 15] = source[at + 15] > 0 and map(band(rshift(b, 7), 127)) or 0
    end
    return out
end

local function read_mesh(r)
    local base = r.from

    r:take(2)

    local flags = r:u8()
    local normals = band(flags, 1) == 0
    local hides = r:u8()
    local symmetric = r:u8() == 1

    r:take(1)

    local instructions = 2 * r:i32()

    r:take(2)

    local joints_at, joint_count = 2 * r:i32(), r:u16()
    local counts_at, kinds = 2 * r:i32(), r:u16()
    local refs_at = 2 * r:i32()

    r:take(2)

    local data_at = 2 * r:i32()
    local list = {}

    r:seek(base + joints_at)
    for i = 0, joint_count - 1 do
        list[i] = r:u16() + 1
    end

    local function map(i)
        if band(flags, 128) ~= 0 then return list[i] or 1 end
        return i + 1
    end

    if kinds ~= 2 then error('an unknown kind of model', 0) end
    r:seek(base + counts_at)

    local single, double = r:u16(), r:u16()
    local count = single + double
    local refs = ffi.new('uint16_t[?]', max(1, count) * 2)
    local v = ffi.new('float[?]', max(1, count) * 16)

    r:seek(base + refs_at)
    for i = 0, count * 2 - 1 do
        refs[i] = r:u16()
    end

    r:seek(base + data_at)
    for i = 0, count - 1 do
        if band(i, 63) == 63 then rest() end

        local at = i * 16

        v[at + 12] = 1
        v[at + 14] = map(band(refs[i * 2], 127))

        if i < single then
            for k = 0, 2 do
                v[at + k] = r:f32()
            end
            if normals then
                for k = 0, 2 do
                    v[at + 6 + k] = r:f32()
                end
            end
        else
            v[at + 15] = map(band(refs[i * 2 + 1], 127))
            for k = 0, 2 do
                v[at + k], v[at + 3 + k] = r:f32(), r:f32()
            end
            v[at + 12], v[at + 13] = r:f32(), r:f32()
            if normals then
                for k = 0, 2 do
                    v[at + 6 + k], v[at + 9 + k] = r:f32(), r:f32()
                end
            end
        end
    end

    local mesh = { hides = hides, normals = normals, count = count, pools = { v }, parts = {} }

    if symmetric then mesh.pools[2] = flipped(v, count, refs, map) end

    -- The triangles, with the texture of each lot and what it is (hair, wrists...): other gear may hide it.
    local texture, kind = '', 0

    r:seek(base + instructions)
    while true do
        rest()

        local op = r:u16()

        if op == 0xFFFF then
            break
        elseif op == 0x8000 then
            texture = r:word(16)
        elseif op == 0x8010 then
            r:take(13)
            kind = r:u8()
            r:take(30)
        elseif op == 0x5453 or op == 0x0054 or op == 0x0043 or op == 0x4353 then
            local triangles = r:u16()
            local textured, strip = op == 0x5453 or op == 0x0054, op == 0x5453 or op == 0x4353
            local size = strip and triangles + 2 or triangles * 3
            local index, uv = ffi.new('uint16_t[?]', size), ffi.new('float[?]', size * 2)
            local color = 0x80808080
            local n = 0

            for _ = 1, strip and 1 or triangles do
                index[n], index[n + 1], index[n + 2] = r:u16(), r:u16(), r:u16()
                if textured then
                    for k = 0, 5 do
                        uv[n * 2 + k] = r:f32()
                    end
                else
                    color = r:u32()
                end
                n = n + 3
            end
            while n < size do
                index[n] = r:u16()
                if textured then uv[n * 2], uv[n * 2 + 1] = r:f32(), r:f32() end
                n = n + 1
            end
            for i = 0, size - 1 do
                if index[i] >= count then error('a wrong vertex', 0) end
            end

            mesh.parts[#mesh.parts + 1] = {
                index = index, uv = uv, size = size, strip = strip, kind = kind, color = color,
                texture = textured and texture or nil,
            }
        else
            error(('an unknown order %04X in the model'):format(op), 0)
        end
    end
    return mesh
end

local MAX_TEXTURE = 512 -- the HD ones are read at this size: the picture is small

local function clamp_byte(v)
    return v > 255 and 255 or v
end

-- { width, height, texels = 0xAARRGGBB }, both sides a power of two.
local function read_texture(r)
    local kind = r:u8()
    local name = r:word(16)

    r:take(4)

    local w, h = r:i32(), r:i32()

    r:take(2)

    local bits = r:u16()

    r:take(20)

    local palette_bits = r:u32()

    if w <= 0 or h <= 0 or w > 4096 or h > 4096 then error('an unknown size of texture', 0) end

    local step = 1

    while max(w, h) / step > MAX_TEXTURE do
        step = step * 2
    end

    local ow, oh = max(1, floor(w / step)), max(1, floor(h / step))
    local out = ffi.new('uint32_t[?]', ow * oh)

    if kind == 0xA1 then
        local shape = r:word(4)
        local dxt1 = shape == '1TXD'

        if not dxt1 and shape ~= '3TXD' then error('an unknown texture ' .. shape, 0) end
        r:take(8)

        local bw, bh = max(1, math.ceil(w / 4)), max(1, math.ceil(h / 4))
        local block = dxt1 and 8 or 16
        local data = r:take(bw * bh * block)
        local cr, cg, cb = ffi.new('int[4]'), ffi.new('int[4]'), ffi.new('int[4]')

        for y = 0, oh - 1 do
            rest()

            local sy = y * step
            local last = -1

            for x = 0, ow - 1 do
                local sx = x * step
                local at = (rshift(sy, 2) * bw + rshift(sx, 2)) * block
                local co = dxt1 and at or at + 8

                if at ~= last then
                    last = at

                    local a = data[co] + data[co + 1] * 256
                    local b = data[co + 2] + data[co + 3] * 256

                    cr[0], cg[0], cb[0] = band(rshift(a, 11), 31) * 8.226, band(rshift(a, 5), 63) * 4.048, band(a, 31) * 8.226
                    cr[1], cg[1], cb[1] = band(rshift(b, 11), 31) * 8.226, band(rshift(b, 5), 63) * 4.048, band(b, 31) * 8.226
                    if dxt1 and a <= b then
                        cr[2], cg[2], cb[2] = (cr[0] + cr[1]) / 2, (cg[0] + cg[1]) / 2, (cb[0] + cb[1]) / 2
                        cr[3], cg[3], cb[3] = -1, 0, 0
                    else
                        cr[2], cg[2], cb[2] = (2 * cr[0] + cr[1]) / 3, (2 * cg[0] + cg[1]) / 3, (2 * cb[0] + cb[1]) / 3
                        cr[3], cg[3], cb[3] = (cr[0] + 2 * cr[1]) / 3, (cg[0] + 2 * cg[1]) / 3, (cb[0] + 2 * cb[1]) / 3
                    end
                end

                local px, py = band(sx, 3), band(sy, 3)
                local pick = band(rshift(data[co + 4 + py], px * 2), 3)
                local alpha = 255

                if not dxt1 then
                    local four = band(rshift(data[at + py * 2 + rshift(px, 1)], band(px, 1) * 4), 15)

                    alpha = clamp_byte(four * 34)
                end

                if cr[pick] < 0 then
                    out[y * ow + x] = 0
                else
                    out[y * ow + x] = alpha * 16777216 + cr[pick] * 65536 + cg[pick] * 256 + cb[pick]
                end
            end
        end
    elseif kind == 0x01 or kind == 0x05 or kind == 0x81 or kind == 0x91 or kind == 0xB1 then
        if kind == 0xB1 then r:take(4) end
        if bits ~= 8 and bits ~= 32 then error('an unknown texture', 0) end

        local palette = ffi.new('uint32_t[256]')

        local function lit(c)
            return clamp_byte(floor(c / 16777216) * 2) * 16777216 + c % 16777216
        end

        if bits == 8 then
            for i = 0, 255 do
                if palette_bits == 16 then
                    local v = r:u16()

                    palette[i] = (band(v, 32768) ~= 0 and 0xFF000000 or 0) + floor(band(rshift(v, 10), 31) * 8.226) * 65536
                        + floor(band(rshift(v, 5), 31) * 8.226) * 256 + floor(band(v, 31) * 8.226)
                else
                    palette[i] = lit(r:u32())
                end
            end
        end

        -- From the last line to the first.
        local data = r:take(w * h * (bits / 8))
        local wide = ffi.cast(u32p, data)

        for y = 0, oh - 1 do
            rest()
            for x = 0, ow - 1 do
                local from = (h - 1 - y * step) * w + x * step

                out[y * ow + x] = bits == 8 and palette[data[from]] or lit(wide[from])
            end
        end
    else
        error('an unknown kind of texture', 0)
    end
    return name, { width = ow, height = oh, texels = out }
end

-- { [bone] = { frames, values } }: 10 numbers for each frame: the turn (4), the move (3) and the size (3).
local function read_clip(r)
    r:take(2)

    local bones, frames, speed = r:u16(), r:u16(), r:f32()
    local base = r.p
    local tracks = {}

    if frames < 1 or frames > 10000 or speed <= 0 then error('an unknown movement', 0) end

    for _ = 1, bones do
        rest()

        local bone = r:i32() + 1
        local values = ffi.new('float[?]', frames * 10)
        local still = false

        for _, group in ipairs({ { 0, 4 }, { 4, 3 }, { 7, 3 } }) do
            local from, fixed = {}, {}

            for k = 1, group[2] do
                from[k] = r:i32()
                if from[k] < 0 then still = true end
            end
            for k = 1, group[2] do
                fixed[k] = r:f32()
            end
            if not still then
                local back = r.p

                for k = 1, group[2] do
                    if from[k] > 0 then r:seek(base + from[k] * 4) end
                    for f = 0, frames - 1 do
                        values[f * 10 + group[1] + k - 1] = from[k] > 0 and r:f32() or fixed[k]
                    end
                end
                r:seek(back)
            end
        end
        if not still then tracks[bone] = { frames = frames, values = values } end
    end
    return { length = max(frames - 1, 1) / speed, tracks = tracks }
end

local function read_model(data, clips_only)
    local out = { meshes = {}, textures = {}, clips = {}, waist = 0 }
    local p = 0
    local bytes = ffi.cast(u8p, data)

    while p + 16 <= #data do
        rest()

        local meta = ffi.cast(u32p, bytes + p + 4)[0]
        local kind, size = band(meta, 127), band(rshift(meta, 7), 0xFFFFF) * 16

        if size < 16 or p + size > #data then break end

        local id = ffi.string(bytes + p, 4)
        local r = reader(data, p + 16, p + size)

        if kind == 0x2B then
            if id:match('^idl[012]$') then out.clips[id] = read_clip(r) end
        elseif clips_only then
            -- only its movements
        elseif kind == 0x29 then
            out.joints = out.joints or read_skeleton(r)
        elseif kind == 0x2A then
            out.meshes[#out.meshes + 1] = read_mesh(r)
        elseif kind == 0x20 then
            local name, texture = read_texture(r)

            out.textures[name] = texture
        elseif kind == 0x45 and id == 'info' and size >= 32 then
            local waist = r:take(16)[9]

            out.waist = waist == 255 and 0 or waist
        end
        p = p + size
    end
    return out
end

M.ReadModel = read_model -- for the tests

-- Putting it together --------------------------------------------------------------------------------------

local cache = {} -- [file number] = what read_model gave, or false
local plan = nil -- { key =, look =, files = { { number, clips only } }, ready = } the look wanted; ready: it was read
local figure = nil -- the character as it is now
local turn = 0
local TILT = 0.10

local function path_of(id)
    local ok, path = pcall(function() return AshitaCore:GetResourceManager():GetFilePath(id) end)

    return ok and type(path) == 'string' and path ~= '' and path or nil
end

local function load_file(id, clips_only)
    if cache[id] ~= nil then return cache[id] end

    local path = path_of(id)
    local file = path and io.open(path, 'rb')

    if not file then
        cache[id] = false
        return false
    end

    local data = file:read('*a')

    file:close()
    rest()

    local ok, model = pcall(read_model, data, clips_only)

    -- Only now: work left in the middle (other gear put on) must not count as read.
    cache[id] = ok and model or false
    if not ok then M.why = tostring(model) end
    return cache[id]
end

-- What gear says it hides, against what a part is: a helmet hides hair, a glove the wrist, a boot the shin.
local HIDDEN_BY = {
    [1] = { 2, 3, 4, 5, 6 }, [2] = { 4, 5, 6 }, [3] = { 4, 5, 6 }, [4] = { 5 }, [5] = { 0x12 }, [6] = { 0x32 }, [7] = { 0x22 },
}

local function is_hidden(kind, hides)
    for _, one in ipairs(HIDDEN_BY[kind] or {}) do
        if hides[one] then return true end
    end
    return false
end

local pose_figure, bounds_of

local function compose(look, files)
    local race = RACES[look.race]
    local base = cache[race.base]

    if not base or not base.joints then
        M.why = M.why or 'the skeleton of the race was not found'
        return nil
    end

    local out = { joints = base.joints, parts = {}, tracks = {}, length = 1, pools = {} }
    local hides, meshes, textures = {}, {}, {}
    local waist = 0

    for _, piece in ipairs(PIECES) do
        local id = file_of(race, piece, look[piece])
        local model = id and cache[id]

        if model then
            if piece == 'body' then waist = model.waist end
            for name, texture in pairs(model.textures) do
                textures[name] = texture
            end
            for _, mesh in ipairs(model.meshes) do
                meshes[#meshes + 1] = { mesh = mesh, weapon = piece == 'main' or piece == 'sub' }
                hides[mesh.hides] = true
            end
        end
    end
    if #meshes == 0 then
        M.why = M.why or 'no model of this look was found'
        return nil
    end

    for _, one in ipairs(meshes) do
        local places = {}

        for i, source in ipairs(one.mesh.pools) do
            local pool = {
                source = source, count = one.mesh.count, weapon = one.weapon, normals = one.mesh.normals,
                -- x, y, depth and light of each vertex on the picture
                out = ffi.new('float[?]', max(1, one.mesh.count) * 4),
            }

            for v = 0, pool.count - 1 do
                if band(v, 255) == 255 then rest() end
                if source[v * 16 + 14] > #base.joints or source[v * 16 + 15] > #base.joints then
                    source[v * 16 + 14], source[v * 16 + 15] = 1, 0
                end
            end
            places[i] = pool
            out.pools[#out.pools + 1] = pool
        end
        for _, part in ipairs(one.mesh.parts) do
            if not is_hidden(part.kind, hides) then
                for _, pool in ipairs(places) do
                    out.parts[#out.parts + 1] = {
                        part = part, pool = pool, texture = part.texture and textures[part.texture] or nil,
                    }
                end
            end
        end
    end

    -- Standing: the legs, then the arms, then the waist; the later ones win the bones they share.
    local arms, waist_file = cache[race.base + 1], cache[race.base + (waist == 2 and 4 or 3)]

    for _, clip in ipairs({
        base.clips.idl0 or false,
        base.clips.idl1 or arms and arms.clips.idl1 or false, -- of the Elvaan women it is with the legs
        waist_file and waist_file.clips.idl2 or false,
    }) do

        if clip then
            out.length = max(out.length, clip.length)
            for bone, track in pairs(clip.tracks) do
                out.tracks[bone] = track
            end
        end
    end

    rest()
    pose_figure(out, 0)
    bounds_of(out)
    return out
end

-- The pose -------------------------------------------------------------------------------------------------

local bones = ffi.new('float[?]', 257 * 10) -- turn, move, size of each bone in the pose
local done = ffi.new('uint8_t[257]')

local function pose_bone(figure_, i, phase, depth)
    if done[i] == 1 then return end
    if depth > 64 then error('the bones go round', 0) end

    local joint = figure_.joints[i]
    local parent = joint.parent

    if parent > 0 then pose_bone(figure_, parent, phase, depth + 1) end

    local qx, qy, qz, qw = joint.q[1], joint.q[2], joint.q[3], joint.q[4]
    local tx, ty, tz = joint.t[1], joint.t[2], joint.t[3]
    local sx, sy, sz = 1, 1, 1
    local track = figure_.tracks[i]

    if track then
        local v = track.values
        local pos = phase * (track.frames - 1)
        local low = min(floor(pos), max(0, track.frames - 2))
        local f = track.frames > 1 and pos - low or 0
        local a, b = low * 10, min(low + 1, track.frames - 1) * 10
        local g = 1 - f

        if v[a] * v[b] + v[a + 1] * v[b + 1] + v[a + 2] * v[b + 2] + v[a + 3] * v[b + 3] < 0 then f = -f end

        local ax, ay = v[a] * g + v[b] * f, v[a + 1] * g + v[b + 1] * f
        local az, aw = v[a + 2] * g + v[b + 2] * f, v[a + 3] * g + v[b + 3] * f
        local length = sqrt(ax * ax + ay * ay + az * az + aw * aw)

        if length > 0 then
            ax, ay, az, aw = ax / length, ay / length, az / length, aw / length
        else
            ax, ay, az, aw = 0, 0, 0, 1
        end
        f = math.abs(f)

        qx, qy, qz, qw = aw * qx + ax * qw + ay * qz - az * qy, aw * qy - ax * qz + ay * qw + az * qx,
            aw * qz + ax * qy - ay * qx + az * qw, aw * qw - ax * qx - ay * qy - az * qz
        tx, ty, tz = tx + v[a + 4] * g + v[b + 4] * f, ty + v[a + 5] * g + v[b + 5] * f, tz + v[a + 6] * g + v[b + 6] * f
        if i ~= 1 then
            sx, sy, sz = v[a + 7] * g + v[b + 7] * f, v[a + 8] * g + v[b + 8] * f, v[a + 9] * g + v[b + 9] * f
        end
    end

    if i == 1 then tx, tz = -tz, tx end

    if parent > 0 then
        local p = parent * 10
        local x, y, z, w = bones[p], bones[p + 1], bones[p + 2], bones[p + 3]
        local a, b, c = bones[p + 7] * tx, bones[p + 8] * ty, bones[p + 9] * tz
        local cx, cy, cz = y * c - z * b + w * a, z * a - x * c + w * b, x * b - y * a + w * c

        tx = bones[p + 4] + a + 2 * (y * cz - z * cy)
        ty = bones[p + 5] + b + 2 * (z * cx - x * cz)
        tz = bones[p + 6] + c + 2 * (x * cy - y * cx)
        sx, sy, sz = sx * bones[p + 7], sy * bones[p + 8], sz * bones[p + 9]
        qx, qy, qz, qw = w * qx + x * qw + y * qz - z * qy, w * qy - x * qz + y * qw + z * qx,
            w * qz + x * qy - y * qx + z * qw, w * qw - x * qx - y * qy - z * qz
    end

    local at = i * 10

    bones[at], bones[at + 1], bones[at + 2], bones[at + 3] = qx, qy, qz, qw
    bones[at + 4], bones[at + 5], bones[at + 6] = tx, ty, tz
    bones[at + 7], bones[at + 8], bones[at + 9] = sx, sy, sz
    done[i] = 1
end

pose_figure = function(figure_, phase)
    ffi.fill(done, 257)
    for i = 1, #figure_.joints do
        pose_bone(figure_, i, phase, 0)
    end
end

-- A place turned (and sized) by a bone.
local function by_bone(at, a, b, c)
    local x, y, z, w = bones[at], bones[at + 1], bones[at + 2], bones[at + 3]
    local cx, cy, cz = y * c - z * b + w * a, z * a - x * c + w * b, x * b - y * a + w * c

    return a + 2 * (y * cz - z * cy), b + 2 * (z * cx - x * cz), c + 2 * (x * cy - y * cx)
end

local function place(v, at)
    local a, b = v[at + 14] * 10, v[at + 15] * 10
    local x, y, z = by_bone(a, bones[a + 7] * v[at], bones[a + 8] * v[at + 1], bones[a + 9] * v[at + 2])

    if b == 0 then return x + bones[a + 4], y + bones[a + 5], z + bones[a + 6] end

    local x2, y2, z2 = by_bone(b, bones[b + 7] * v[at + 3], bones[b + 8] * v[at + 4], bones[b + 9] * v[at + 5])
    local w0, w1 = v[at + 12], v[at + 13]

    return x + x2 + w0 * bones[a + 4] + w1 * bones[b + 4], y + y2 + w0 * bones[a + 5] + w1 * bones[b + 5],
        z + z2 + w0 * bones[a + 6] + w1 * bones[b + 6]
end

-- The body without its weapons, to keep it in the middle of the frame.
bounds_of = function(figure_)
    local low, high, far = math.huge, -math.huge, 0

    for _, pool in ipairs(figure_.pools) do
        if not pool.weapon then
            for i = 0, pool.count - 1 do
                if band(i, 63) == 63 then rest() end

                local x, y, z = place(pool.source, i * 16)

                low, high = min(low, y), max(high, y)
                far = max(far, x * x + z * z)
            end
        end
    end
    figure_.middle, figure_.tall, figure_.wide = (low + high) / 2, max(0.01, high - low), max(0.01, sqrt(far)) * 2
end

-- Drawing ----------------------------------------------------------------------------------------------------

local canvas = nil -- { w, h, fine =, depth =, out = } fine and depth are twice as big each way

local function canvas_of(w, h)
    if canvas == nil or canvas.w ~= w or canvas.h ~= h then
        canvas = {
            w = w, h = h,
            fine = ffi.new('uint32_t[?]', w * h * 4), depth = ffi.new('float[?]', w * h * 4),
            out = ffi.new('uint32_t[?]', w * h),
        }
    end
    return canvas
end

local LX, LY, LZ = -0.42, 0.62, 0.66 -- where the light comes from: the left, above, in front

local function project(pool, w, h, scale, middle, cy, sy, cp, sp)
    local v, out = pool.source, pool.out
    local normals = pool.normals
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge

    for i = 0, pool.count - 1 do
        if band(i, 63) == 63 then rest() end

        local at, to = i * 16, i * 4
        local px, py, pz = place(v, at)
        local x, y, z = px, middle - py, -pz
        local rx, rz = x * cy + z * sy, -x * sy + z * cy

        out[to] = w * 0.5 + rx * scale
        out[to + 1] = h * 0.5 - (cp * y - sp * rz) * scale
        out[to + 2] = sp * y + cp * rz
        x0, y0 = min(x0, out[to]), min(y0, out[to + 1])
        x1, y1 = max(x1, out[to]), max(y1, out[to + 1])

        local light = 1

        if normals then
            local a, b = v[at + 14] * 10, v[at + 15] * 10
            local nx, ny, nz = by_bone(a, v[at + 6], v[at + 7], v[at + 8])

            if b ~= 0 then
                local mx, my, mz = by_bone(b, v[at + 9], v[at + 10], v[at + 11])

                nx, ny, nz = nx + mx, ny + my, nz + mz
            end

            local length = sqrt(nx * nx + ny * ny + nz * nz)

            if length > 0 then
                x, y, z = nx / length, -ny / length, -nz / length
                rx, rz = x * cy + z * sy, -x * sy + z * cy

                local lit = rx * LX + (cp * y - sp * rz) * LY + (sp * y + cp * rz) * LZ

                light = 0.76 + 0.60 * max(0, lit)
            end
        end
        out[to + 3] = light
    end
    return x0, y0, x1, y1
end

local painted = 0 -- points gone through since the last rest

local function triangle(fine, depth, w, h, o, a, b, c, uv, ua, ub, uc, texels, tw, th, flat)
    local x0, y0, x1, y1, x2, y2 = o[a], o[a + 1], o[b], o[b + 1], o[c], o[c + 1]
    local area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)

    if area > -0.01 and area < 0.01 then return end

    local left, right = max(0, floor(min(x0, x1, x2))), min(w - 1, floor(max(x0, x1, x2)) + 1)
    local top, bottom = max(0, floor(min(y0, y1, y2))), min(h - 1, floor(max(y0, y1, y2)) + 1)

    if left > right or top > bottom then return end

    painted = painted + (right - left + 1) * (bottom - top + 1) + 40
    if painted > 3000 then
        painted = 0
        rest()
    end

    local k = 1 / area
    local z0, z1, z2 = o[a + 2], o[b + 2], o[c + 2]
    local l0, l1, l2 = o[a + 3], o[b + 3], o[c + 3]
    local s0, t0, s1, t1, s2, t2 = uv[ua], uv[ua + 1], uv[ub], uv[ub + 1], uv[uc], uv[uc + 1]
    local e1x, e1y, e2x, e2y = (y2 - y0) * k, (x0 - x2) * k, (y0 - y1) * k, (x1 - x0) * k

    -- Of each line only the points inside: where the three weights are not negative.
    local e0x = -e1x - e2x

    for y = top, bottom do
        local fy = y + 0.5 - y0
        local row = y * w
        local r1, r2 = fy * e1y, fy * e2y
        local r0 = 1 - r1 - r2
        local from, to = left + 0.5 - x0, right + 0.5 - x0

        if e1x > 1e-9 then from = max(from, -r1 / e1x) elseif e1x < -1e-9 then to = min(to, -r1 / e1x) elseif r1 < 0 then to = -1e9 end
        if e2x > 1e-9 then from = max(from, -r2 / e2x) elseif e2x < -1e-9 then to = min(to, -r2 / e2x) elseif r2 < 0 then to = -1e9 end
        if e0x > 1e-9 then from = max(from, -r0 / e0x) elseif e0x < -1e-9 then to = min(to, -r0 / e0x) elseif r0 < 0 then to = -1e9 end

        for x = ceil(from + x0 - 0.5), floor(to + x0 - 0.5) do
            local fx = x + 0.5 - x0
            local b1, b2 = fx * e1x + r1, fx * e2x + r2
            local b0 = 1 - b1 - b2
            local z = b0 * z0 + b1 * z1 + b2 * z2 + 0.0004

            if z >= depth[row + x] then
                local texel = flat

                if tw > 0 then
                    local s, t = b0 * s0 + b1 * s1 + b2 * s2, b0 * t0 + b1 * t1 + b2 * t2

                    texel = texels[band(floor(t * th), th - 1) * tw + band(floor(s * tw), tw - 1)]
                end

                if texel >= 0x60000000 then
                    local light = b0 * l0 + b1 * l1 + b2 * l2
                    local red = band(rshift(texel, 16), 255) * light
                    local green, blue = band(rshift(texel, 8), 255) * light, band(texel, 255) * light

                    depth[row + x] = z - 0.0004
                    fine[row + x] = 0xFF000000 + floor(red > 255 and 255 or red) * 65536
                        + floor(green > 255 and 255 or green) * 256 + floor(blue > 255 and 255 or blue)
                end
            end
        end
    end
end

local no_texels = ffi.new('uint32_t[1]')

-- Four points become one: soft edges, and the alpha is how much of them the body covers.
local function shrink(fine, out, w, h)
    for y = 0, h - 1 do
        if band(y, 3) == 3 then rest() end

        local a = y * 2 * w * 2

        for x = 0, w - 1 do
            local i = a + x * 2
            local p, q, r, s = fine[i], fine[i + 1], fine[i + w * 2], fine[i + w * 2 + 1]
            local n = rshift(p, 31) + rshift(q, 31) + rshift(r, 31) + rshift(s, 31)

            if n == 0 then
                out[y * w + x] = 0
            else
                local red = band(rshift(p, 16), 255) + band(rshift(q, 16), 255) + band(rshift(r, 16), 255) + band(rshift(s, 16), 255)
                local green = band(rshift(p, 8), 255) + band(rshift(q, 8), 255) + band(rshift(r, 8), 255) + band(rshift(s, 8), 255)
                local blue = band(p, 255) + band(q, 255) + band(r, 255) + band(s, 255)

                out[y * w + x] = floor(n * 63.75) * 16777216 + floor(red / n) * 65536 + floor(green / n) * 256 + floor(blue / n)
            end
        end
    end
end

-- The figure into a canvas of w by h; `phase` is the moment of its movement, from 0 to 1.
-- A draft has no soft edges and takes a quarter of the time. Returns the canvas, its points, and the box of the body.
function M.Paint(figure_, w, h, phase, angle, draft)
    local to = canvas_of(w, h)
    local fine = draft and 1 or 2 -- points painted for each one shown, each way
    local fw, fh = w * fine, h * fine
    local x0, y0, x1, y1 = w, h, 0, 0

    ffi.fill(to.fine, fw * fh * 4)
    for y = 0, fh - 1 do
        if band(y, 7) == 7 then rest() end
        for i = y * fw, y * fw + fw - 1 do
            to.depth[i] = -1e9
        end
    end

    pose_figure(figure_, phase)

    local scale = min(fh * 0.86 / figure_.tall, fw * 1.12 / figure_.wide)
    local yaw = angle - math.pi / 2
    local cy, sy, cp, sp = cos(yaw), sin(yaw), cos(TILT), sin(TILT)

    for _, pool in ipairs(figure_.pools) do
        local a, b, c, d = project(pool, fw, fh, scale, figure_.middle, cy, sy, cp, sp)

        x0, y0 = min(x0, floor(a / fine) - 1), min(y0, floor(b / fine) - 1)
        x1, y1 = max(x1, floor(c / fine) + 2), max(y1, floor(d / fine) + 2)
    end

    for _, one in ipairs(figure_.parts) do
        rest()

        local part, o, texture = one.part, one.pool.out, one.texture
        local index, uv = part.index, part.uv
        local texels, tw, th = no_texels, 0, 0
        -- Without a texture: its color, that is twice as bright on the screen.
        local flat = 0xFF000000 + min(255, band(rshift(part.color, 16), 255) * 2) * 65536
            + min(255, band(rshift(part.color, 8), 255) * 2) * 256 + min(255, band(part.color, 255) * 2)

        if texture then texels, tw, th = texture.texels, texture.width, texture.height end

        if part.texture == nil or texture then
            for i = 0, part.size - 3, part.strip and 1 or 3 do
                triangle(to.fine, to.depth, fw, fh, o, index[i] * 4, index[i + 1] * 4, index[i + 2] * 4,
                    uv, i * 2, i * 2 + 2, i * 2 + 4, texels, tw, th, flat)
            end
        end
    end

    if not draft then shrink(to.fine, to.out, w, h) end
    return to, draft and to.fine or to.out, max(0, x0), max(0, y0), min(w, x1), min(h, y1)
end

M.Compose = compose -- for the tests
M.LoadFile = load_file
M.Races = RACES

-- The picture in the window ------------------------------------------------------------------------------------

local texture = nil -- { object, ptr, w, h } a power of two
local shown = nil -- { w, h } the part of it that has the picture
local started = os.clock()
local broken = false
local task = nil -- { run = coroutine, clip = } what is being done: reading a look, or painting a picture of a clip
local SHARE = 0.004 -- seconds of each frame it may take

-- The movement is short and comes round again, so its pictures are painted once, kept, and played as a film: first
-- drafts of them all, then the good ones in their place. A turn, other gear or another size begins a new film.
local clip = nil -- { figure, w, h, turn, rate, count, step, images = { [i] = image }, good = { [i] = true }, left }
local on_texture = nil -- the image shown now
local MAX_CLIP = 120 * 1024 * 1024 -- bytes
local want_w, want_h = nil, nil

local function power(n)
    local p = 64

    while p < n do
        p = p * 2
    end
    return p
end

local function upload(picture)
    local C = ffi.C
    local d3d8 = require('d3d8')
    local tw, th = power(picture.w), power(picture.h)

    if texture == nil or texture.w ~= tw or texture.h ~= th then
        local hr, made = d3d8.get_device():CreateTexture(tw, th, 1, 0, C.D3DFMT_A8R8G8B8, C.D3DPOOL_MANAGED)

        if tonumber(hr) ~= 0 or made == nil then error('no texture for the picture', 0) end
        made = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', made))
        texture = { object = made, ptr = tonumber(ffi.cast('uint32_t', made)), w = tw, h = th }
    end

    local hr, rect = texture.object:LockRect(0, nil, 0)

    if tonumber(hr) ~= 0 then error('the picture could not be written', 0) end
    -- The image has only the box of the body: around it, nothing.
    local bits = ffi.cast('uint8_t*', rect.pBits)

    for y = 0, picture.h - 1 do
        ffi.fill(bits + y * rect.Pitch, picture.w * 4)
    end
    for y = 0, picture.bh - 1 do
        ffi.copy(bits + (picture.y + y) * rect.Pitch + picture.x * 4, picture.points + y * picture.bw, picture.bw * 4)
    end
    texture.object:UnlockRect(0)
    shown, on_texture = { picture.w, picture.h }, picture
end

local function key_of(look)
    local parts = { look.race }

    for _, piece in ipairs(PIECES) do
        parts[#parts + 1] = look[piece]
    end
    return table.concat(parts, ',')
end

local function start(look)
    local race = RACES[look.race]
    local files, wanted = {}, {}

    local function add(id, clips)
        if id and not wanted[id] then
            wanted[id] = true
            files[#files + 1] = { id, clips }
        end
    end

    add(race.base)
    for k = 1, 4 do
        if k ~= 2 then add(race.base + k, true) end
    end
    for _, piece in ipairs(PIECES) do
        add(file_of(race, piece, look[piece]))
    end

    -- What is not worn any more is forgotten.
    for id in pairs(cache) do
        if not wanted[id] then cache[id] = nil end
    end
    -- Someone else, or another face: the last picture is not of them.
    if plan and (plan.look.race ~= look.race or plan.look.face ~= look.face) then shown, figure, clip = nil, nil, nil end

    M.why, task = nil, nil
    plan = { key = key_of(look), look = look, files = files, ready = false }
end

local function read_look(wanted)
    for _, one in ipairs(wanted.files) do
        load_file(one[1], one[2])
        rest()
    end
    figure = compose(wanted.look)
    wanted.ready = true
end

local function new_clip()
    local seconds = figure.length / 30
    local rate = 15

    for _, one in ipairs({ 60, 30, 20 }) do
        -- The body takes about half of the frame.
        if seconds * one * want_w * want_h * 2 <= MAX_CLIP then
            rate = one
            break
        end
    end

    local count = max(1, floor(seconds * rate + 0.5))
    local step = rate == 60 and 2 or 1 -- the drafts are 30 a second: enough until the good ones come

    clip = {
        figure = figure, w = want_w, h = want_h, turn = turn, rate = count / seconds, count = count, step = step,
        images = {}, good = {}, drafts = math.ceil(count / step), next_good = 0,
    }
end

local function paint_image(film, i, draft)
    local _, from, x0, y0, x1, y1 = M.Paint(film.figure, film.w, film.h, i / film.count, film.turn, draft)
    local bw, bh = max(1, x1 - x0), max(1, y1 - y0)
    local image = { w = film.w, h = film.h, x = x0, y = y0, bw = bw, bh = bh, points = ffi.new('uint32_t[?]', bw * bh) }

    for y = 0, min(bh, film.h - y0) - 1 do
        ffi.copy(image.points + y * bw, from + (y0 + y) * film.w + x0, bw * 4)
    end
    if draft then film.drafts = film.drafts - 1 else film.good[i] = true end
    film.images[i] = image
    film.last = image
end

local function painting(i, draft)
    return { run = coroutine.create(paint_image), clip = clip, clip, i, draft }
end

local function image_at(now)
    return floor((now - started) * clip.rate) % clip.count
end

-- What there is to do now, or nil.
local function next_task(now)
    if not plan.ready then return { run = coroutine.create(read_look), plan } end
    if figure == nil or want_w == nil then return nil end
    if clip == nil or clip.figure ~= figure or clip.w ~= want_w or clip.h ~= want_h or clip.turn ~= turn then new_clip() end

    -- A draft of what comes next, then of the others, going round from there.
    if clip.drafts > 0 then
        local i = image_at(now + 0.03)

        i = i - i % clip.step
        for _ = 1, clip.count do
            if clip.images[i] == nil then return painting(i, true) end
            i = i + clip.step
            if i >= clip.count then i = 0 end
        end
    end

    -- The good ones: those that have a draft first, then those between them.
    while clip.next_good < clip.count do
        local many = math.ceil(clip.count / clip.step)
        local n = clip.next_good
        local i = n < many and n * clip.step or (n - many) * clip.step + 1

        clip.next_good = n + 1
        if not clip.good[i] then return painting(i, false) end
    end
    return nil
end

-- The picture of this moment, or the one before it that there is.
local function show(now)
    if clip == nil then return end

    local i = image_at(now)
    local image = nil

    if clip.drafts > 0 then
        image = clip.images[i - i % clip.step] or clip.last
    else
        image = clip.images[i] or clip.images[i - i % clip.step]
    end
    if image and image ~= on_texture then upload(image) end
end

-- Once a frame while the window is open: does a small share of the work, so the game does not stop.
function M.Update(look)
    if broken then return end
    if look == nil then
        M.why = 'no picture for this look'
        figure, plan, task, shown, clip = nil, nil, nil, nil, nil
        return
    end

    local now = os.clock()
    local ok, why = pcall(function()
        if plan == nil or plan.key ~= key_of(look) then start(look) end
        if task and task.clip and (task.clip.w ~= want_w or task.clip.h ~= want_h
            or task.clip.turn ~= turn and not task[3]) then task = nil end
    end)

    share_ends = now + SHARE
    while ok and os.clock() < share_ends do
        if task == nil then
            ok, why = pcall(next_task, now)
            if not ok then break end
            task = why
            if task == nil then break end
        end

        ok, why = coroutine.resume(task.run, unpack(task, 1, 3))
        if ok and coroutine.status(task.run) == 'dead' then
            -- Turned while it was painted: still the newest there is.
            if task.clip and task.clip.turn ~= turn then ok, why = pcall(upload, task.clip.last) end
            task = nil
        end
    end
    share_ends = nil

    if ok and (clip == nil or clip.turn == turn) then ok, why = pcall(show, now) end

    if not ok then
        broken, figure, task, clip = true, nil, nil, nil
        M.why = tostring(why)
        print('[XIUI] Equipment: no picture of the character: ' .. M.why)
    end
end

function M.Turn(angle)
    turn = (turn + angle) % (2 * math.pi)
end

function M.Ready()
    return figure ~= nil and texture ~= nil and shown ~= nil
end

function M.Loading()
    return not broken and plan ~= nil and (not plan.ready or figure ~= nil)
end

function M.Draw(draw, x, y, w, h)
    local pw, ph = min(1024, floor(w)), min(1024, floor(h))

    if pw ~= want_w or ph ~= want_h then want_w, want_h = pw, ph end
    if not M.Ready() then return false end

    draw:AddImage(texture.ptr, { x, y }, { x + w, y + h }, { 0, 0 }, { shown[1] / texture.w, shown[2] / texture.h }, 0xFFFFFFFF)
    return true
end

-- The window closed: the angle goes back to the front. The models and the film stay, so the next opening shows them at
-- once and reads nothing again. After an error, or for a file that could not be read, it tries again.
function M.Close()
    turn = 0
    if task and task.clip then
        -- A picture left in the middle is painted again.
        if not task[3] then task.clip.next_good = max(0, task.clip.next_good - 1) end
    end
    task = nil

    local failed = broken

    for id, model in pairs(cache) do
        if model == false then cache[id], failed = nil, true end
    end
    if failed then plan, figure, shown, broken, clip = nil, nil, nil, false, nil end
end

return M
