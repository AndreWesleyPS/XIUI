--[[
The satchel by controller (AndreWesleyPS, 2026-12).

  L2 + Create (Back)  opens and closes the satchel (XIUI.lua hands every xinput_button here first)
  D-pad               the cursor           L1 / R1   the bag before and after
  A (Cross)           the item's menu      B (Circle) back, then closes
  X (Square)          moves the item between the Inventory and the Satchel

The mouse works as before: moving it hides the controller's cursor until the next button.

A button only puts something in `queue`. Once a frame Frame() takes one of them out, and whatever is open then
(a dialog, the item's menu or the grid) uses it. While the satchel is open these buttons are not the game's.
]]

local imgui = require('imgui')
local buttons = require('modules.satchel.buttons')

local M = {}

local BUTTON = { UP = 0, DOWN = 1, LEFT = 2, RIGHT = 3, START = 4, BACK = 5, LB = 8, RB = 9, A = 12, B = 13, X = 14, Y = 15 }
local NAMES = {}

for name, id in pairs(BUTTON) do
    NAMES[id] = name
end

local REPEATS = { UP = true, DOWN = true, LEFT = true, RIGHT = true }
local REPEAT_DELAY, REPEAT_EVERY = 0.32, 0.07
local GOLD = { 0.96, 0.85, 0.54, 1.0 }
local SHADE = { 0.0, 0.0, 0.0, 1.0 }

M.active = false -- the controller was the last thing used
M.index = 1 -- the slot under the cursor
M.moved = false -- the cursor moved in this frame: a grid that scrolls follows it
M.tab_moved = false -- L1 or R1 changed the bag in this frame: the list of bags follows it

local queue = {}
local now = nil -- the button of this frame
local held = nil -- { name =, at = }
local ours = {} -- buttons whose press was taken from the game: their release is too
local mouse = nil
local open_scope, next_scope = nil, nil -- what is over the grid: 'menu', 'split', 'drop', 'bazaar'
local scope_state = {}
local count, columns = 0, 1
local anchor = nil -- the slot under the cursor on the screen

-- Buttons ---------------------------------------------------------------------------------------

-- `api`: visible(), toggle(), close(). Returns true when the game must not see the button.
function M.OnButton(e, left_trigger_held, api)
    local name = NAMES[e.button]

    if name == nil then
        return false
    end

    if e.state ~= 1 then
        if held and held.name == name then
            held = nil
        end
        local mine = ours[name] == true
        ours[name] = nil
        return mine
    end

    if name == 'BACK' and left_trigger_held and not api.right then
        ours[name] = true
        api.toggle()
        M.active, M.index = api.visible(), 1
        queue, held, open_scope, next_scope = {}, nil, nil, nil
        return true
    end

    if not api.visible() then
        return false
    end

    -- Start is the Journal's; with L2 or R2 held the buttons are the crossbar's.
    if name == 'START' then
        api.close()
        return false
    end
    if left_trigger_held or api.right then
        return false
    end

    ours[name] = true
    M.active = true
    queue[#queue + 1] = name
    held = REPEATS[name] and { name = name, at = os.clock() + REPEAT_DELAY } or nil
    return true
end

function M.Reset()
    queue, held, now, open_scope, next_scope, anchor = {}, nil, nil, nil, nil, nil
    M.active, M.index = false, 1
end

-- Once a frame, before anything of the satchel is drawn.
function M.Frame()
    local x, y = imgui.GetMousePos()

    if mouse and M.active and (math.abs(x - mouse[1]) > 3 or math.abs(y - mouse[2]) > 3) then
        M.active = false
    end
    mouse = { x, y }

    open_scope, next_scope = next_scope, nil
    M.moved = false
    M.tab_moved = false
    now = table.remove(queue, 1)

    if now == nil and held and os.clock() >= held.at then
        now, held.at = held.name, os.clock() + REPEAT_EVERY
    end
end

-- True once, for whoever asks first, when `name` is the button of this frame.
local function take(name)
    if M.active and now == name then
        now = nil
        return true
    end
    return false
end

-- The grid --------------------------------------------------------------------------------------

function M.OverGrid()
    return open_scope == nil
end

-- The bag to show: L1 and R1 go around the list.
function M.PickTab(tabs, current)
    if open_scope ~= nil or #tabs == 0 then
        return current
    end

    local step = take('LB') and -1 or (take('RB') and 1 or 0)

    if step == 0 then
        return current
    end
    for i, tab in ipairs(tabs) do
        if tab == current then
            M.index = 1
            M.tab_moved = true
            return tabs[(i - 1 + step) % #tabs + 1]
        end
    end
    return tabs[1]
end

-- Moves the cursor over `total` slots in rows of `per_row`. Returns the slot under it, nil without the pad.
function M.Walk(total, per_row)
    count, columns = total, math.max(1, per_row)

    if not M.active or count == 0 then
        return nil
    end
    M.index = math.max(1, math.min(M.index, count))

    if open_scope ~= nil then
        return M.index
    end

    local before = M.index
    local row, column = math.floor((M.index - 1) / columns), (M.index - 1) % columns
    local rows = math.ceil(count / columns)

    if take('LEFT') then
        column = (column - 1) % columns
    elseif take('RIGHT') then
        column = (column + 1) % columns
    elseif take('UP') then
        row = (row - 1) % rows
    elseif take('DOWN') then
        row = (row + 1) % rows
    end

    M.index = math.min(row * columns + column + 1, count)
    M.moved = M.index ~= before
    return M.index
end

-- What the buttons do to the slot under the cursor.
function M.Act(slot, ctx, close)
    if open_scope ~= nil then
        return
    end

    local full = slot and slot.id and slot.id > 0 and not slot.locked

    if take('A') then
        if full and ctx.on_slot_right_click then
            scope_state = {}
            ctx.on_slot_right_click(slot)
        end
    elseif take('X') then
        if full and not slot.read_only and ctx.on_slot_double_click then
            ctx.on_slot_double_click(slot)
        end
    elseif take('B') then
        close()
    end
    take('Y')
end

function M.DrawCursor(draw_list, x1, y1, x2, y2)
    anchor = { x1, y1, x2, y2 }
    draw_list:AddRect({ x1 - 1, y1 - 1 }, { x2 + 1, y2 + 1 }, imgui.GetColorU32(SHADE), 0, 0, 4)
    draw_list:AddRect({ x1, y1 }, { x2, y2 }, imgui.GetColorU32(GOLD), 0, 0, 2)
end

-- Before a tooltip or a menu of the slot: beside the slot and not at the mouse, on the side with more room.
function M.PlaceBySlot()
    if not M.active or anchor == nil then
        return
    end

    local size = imgui.GetIO().DisplaySize
    local right = (anchor[1] + anchor[3]) / 2 > size.x / 2
    local low = (anchor[2] + anchor[4]) / 2 > size.y / 2

    imgui.SetNextWindowPos(
        { right and anchor[1] - 6 or anchor[3] + 6, low and anchor[4] or anchor[2] },
        ImGuiCond_Always,
        { right and 1 or 0, low and 1 or 0 }
    )
end

-- What each button does, under the window.
local HINTS = {
    grid = {
        { 'dpad', 'Move' }, { 'cross', 'Menu' }, { 'square', 'Inventory / Satchel' }, { 'L1', '' }, { 'R1', 'Bag' },
        { 'circle', 'Close' },
    },
    bazaar = { { 'leftright', 'Digit' }, { 'updown', 'Change' }, { 'cross', 'OK' }, { 'circle', 'Cancel' } },
    split = { { 'updown', '1' }, { 'leftright', '10' }, { 'cross', 'Split' }, { 'circle', 'Cancel' } },
    drop = { { 'leftright', 'Choose' }, { 'cross', 'Select' }, { 'circle', 'Back' } },
    menu = { { 'updown', 'Choose' }, { 'cross', 'Select' }, { 'circle', 'Back' } },
}

function M.DrawHelp(x, y, w)
    if not M.active then
        return
    end

    buttons.Strip(x, y + 4, w, HINTS[open_scope or 'grid'] or HINTS.menu)
end

-- The menu of an item and the dialogs --------------------------------------------------------------

-- `scope` is being drawn, over the grid.
function M.Begin(scope)
    next_scope = scope

    if scope_state.scope ~= scope then
        scope_state = { scope = scope, at = 1, digit = 0 }
    end
    scope_state.count = 0
end

-- True when B closes it.
function M.Cancelled()
    return take('B')
end

-- A line of the menu. Drawn as before with the mouse.
function M.MenuItem(label)
    scope_state.count = scope_state.count + 1

    local mine = M.active and scope_state.at == scope_state.count
    local clicked

    if mine then
        clicked = imgui.Selectable(label, true)
        clicked = take('A') or clicked
    else
        clicked = imgui.MenuItem(label)
    end
    return clicked
end

function M.EndMenu()
    local total = scope_state.count

    if total > 0 then
        if take('UP') then
            scope_state.at = (scope_state.at - 2) % total + 1
        elseif take('DOWN') then
            scope_state.at = scope_state.at % total + 1
        end
        scope_state.at = math.min(scope_state.at, total)
    end
end

-- The two buttons of a question, side by side; `start` is where the cursor begins.
function M.Button(label, size, start)
    scope_state.count = scope_state.count + 1

    if scope_state.first == nil and start then
        scope_state.first = true
        scope_state.at = scope_state.count
    end

    local mine = M.active and scope_state.at == scope_state.count

    if mine then
        imgui.PushStyleColor(ImGuiCol_Button, { 0.62, 0.50, 0.22, 1.0 })
    end
    local clicked = imgui.Button(label, size)
    if mine then
        imgui.PopStyleColor(1)
        clicked = take('A') or clicked
    end
    return clicked
end

function M.EndButtons()
    if take('LEFT') or take('RIGHT') then
        scope_state.at = scope_state.at % math.max(1, scope_state.count) + 1
    end
end

-- A number with one step and a step of ten.
function M.Quantity(value, low, high)
    local step = take('UP') and 1 or take('DOWN') and -1 or take('RIGHT') and 10 or take('LEFT') and -10 or 0

    return math.max(low, math.min(value + step, high))
end

-- A number digit by digit.
function M.Digits(value, high)
    if take('LEFT') then
        scope_state.digit = math.min(scope_state.digit + 1, 8)
    elseif take('RIGHT') then
        scope_state.digit = math.max(scope_state.digit - 1, 0)
    end

    local size = 10 ^ scope_state.digit

    if take('UP') then
        value = value + size
    elseif take('DOWN') then
        value = value - size
    end
    if M.active then
        imgui.Text(('Step: %d'):format(size))
    end
    return math.max(0, math.min(value, high))
end

return M
