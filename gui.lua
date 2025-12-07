local utils = require("utils")
local mut = require("mut")
local crypto = require("crypto")
local pretty = require("cc.pretty")

local gui = {}

local MAX_KEY_PRESSES = 10 -- How many key inputs we keep track of; completely arbitrary limit.

-- Modified version of:
-- https://github.com/cc-tweaked/CC-Tweaked/blob/00475b9bb091d76708f90dacfb886b4440835cc1/projects/core/src/main/resources/data/computercraft/lua/rom/apis/keys.lua
local KEY_MAP = {
    ["space"] = " ",
    ["apostrophe"] = "'",
    ["comma"] = ",",
    ["minus"] = "-",
    ["period"] = ".",
    ["slash"] = "/",
    ["zero"] = "0",
    ["one"] = "1",
    ["two"] = "2",
    ["three"] = "3",
    ["four"] = "4",
    ["five"] = "5",
    ["six"] = "6",
    ["seven"] = "7",
    ["eight"] = "8",
    ["nine"] = "9",
    ["semicolon"] = ";",
    ["equals"] = "=",
    ["a"] = "a",
    ["b"] = "b",
    ["c"] = "c",
    ["d"] = "d",
    ["e"] = "e",
    ["f"] = "f",
    ["g"] = "g",
    ["h"] = "h",
    ["i"] = "i",
    ["j"] = "j",
    ["k"] = "k",
    ["l"] = "l",
    ["m"] = "m",
    ["n"] = "n",
    ["o"] = "o",
    ["p"] = "p",
    ["q"] = "q",
    ["r"] = "r",
    ["s"] = "s",
    ["t"] = "t",
    ["u"] = "u",
    ["v"] = "v",
    ["w"] = "w",
    ["x"] = "x",
    ["y"] = "y",
    ["z"] = "z",
    ["leftBracket"] = "[",
    ["backslash"] = "\\",
    ["rightBracket"] = "]",
    ["grave"] = "`",
}
local SHIFTED_KEYS = {
    ["`"] = "~",
    ["1"] = "!",
    ["2"] = "@",
    ["3"] = "#",
    ["4"] = "$",
    ["5"] = "%",
    ["6"] = "^",
    ["7"] = "&",
    ["8"] = "*",
    ["9"] = "(",
    ["0"] = ")",
    ["-"] = "_",
    ["="] = "+",
    ["["] = "{",
    ["]"] = "}",
    ["\\"] = "|",
    [";"] = ":",
    ["'"] = "\"",
    [","] = "<",
    ["."] = ">",
    ["/"] = "?",
}

local keys_down, last_keys = {}, {}
local last_scroll = { x = 0, y = 0, dir = 0 }
local last_click = { x = 0, y = 0, screen = nil }

--- @LATER: Don't forget you can have colour sequences.
--- @param win table
--- @param x integer
--- @param y integer
--- @param str string
--- @param text_colour integer?
--- @param background_colour integer?
function gui.blit_at(win, x, y, str, text_colour, background_colour)
    local fgc = colours.toBlit(text_colour or win.getTextColour())
    local bgc = colours.toBlit(background_colour or win.getBackgroundColour())
    win.setCursorPos(x, y)
    win.blit(str, fgc:rep(#str), bgc:rep(#str))
end

--- Run this in parallel.
function gui.input_handler()
    while true do
        local event, p1, p2, p3 = os.pullEvent()
        if event == "mouse_scroll" then last_scroll = { x = p2, y = p3, dir = p1 } end
        if event == "mouse_click" then last_click = { x = p2, y = p3, screen = "computer" } end
        if event == "monitor_touch" then last_click = { x = p2, y = p3, screen = p1 } end
        if event == "key" then
            utils.circular_insert(last_keys, p1, MAX_KEY_PRESSES)
            keys_down[p1] = true
        end
        if event == "key_up" then keys_down[p1] = nil end
    end
end

--- @param val any Initial value
--- @return Binding
function gui.bind(val)
    --- @class Binding
    local self = {}
    self.set = function(v) val = v end
    self.get = function() return val end
    return self
end

function gui.label()
    --- @class Label
    local self = {}

    function self.set_lines(str)
        self.lines = {}
        for line in str:gmatch("[^\r\n]+") do table.insert(self.lines, line) end
        self.width = 0
        for _, line in pairs(self.lines) do self.width = math.max(self.width, #line) end
        -- Pad all lines so that we get a neat rectangle (important for background colour).
        for i, line in ipairs(self.lines) do self.lines[i] = line .. (" "):rep(self.width - #line) end
        self.height = #self.lines
        self.x1 = self.x0 + self.width - 1
        self.y1 = self.y0 + self.height - 1
    end

    --- @param x integer position
    --- @param y integer position
    --- @param content string|function|Binding `self` can be used as function param
    --- @param text_colour integer? 16-bit - 1, 2, 4, ..., 16384, 32768
    --- @param background_colour integer? 16-bit - 1, 2, 4, ..., 16384, 32768
    --- @return Label
    function self.create(x, y, content, text_colour, background_colour)
        self.x0 = x
        self.y0 = y
        self.content = content
        self.text_colour = text_colour
        self.background_colour = background_colour
        if type(self.content) == "string" then self.set_lines(self.content) end
        if type(self.content) == "function" or type(self.content) == "table" then self.update() end
        return self
    end

    function self.draw(window)
        for i, line in ipairs(self.lines) do
            gui.blit_at(window, self.x0, self.y0 + i - 1, line, self.text_colour, self.background_colour)
        end
    end

    function self.update()
        if type(self.content) == "string" then return end
        if type(self.content) == "function" then self.set_lines(tostring(self.content(self))) end
        if type(self.content) == "table" then self.set_lines(tostring(self.content.get())) end
    end

    return self
end

function gui.textbox()
    --- @class TextBox
    local self = {}

    local function is_inside(x, y)
        return self.x0 <= x and x <= self.x1 and self.y0 <= y and y <= self.y1
    end

    --- @param str string
    --- @return table<string>
    local function split_lines(str)
        local strings, cur_pos = {}, 1
        while true do
            local pos = str:find("\n", cur_pos)
            if not pos then
                table.insert(strings, str:sub(cur_pos)); break
            end
            table.insert(strings, str:sub(cur_pos, pos - 1))
            cur_pos = pos + 1
        end
        return strings
    end

    --- @param tbl table<string>
    --- @param len integer
    --- @return table<string>
    local function wrap_lines(tbl, len)
        local result = {}
        for _, line in pairs(tbl) do
            if #line <= len then
                table.insert(result, line)
            else
                local start_pos = 1
                while start_pos <= #line do
                    local end_pos = math.min(start_pos + len - 1, #line)
                    table.insert(result, line:sub(start_pos, end_pos))
                    start_pos = start_pos + len
                end
            end
        end
        return result
    end

    --- @LATER: this seems inefficient, since we'll know n_lines due to wrap_lines anyway, it'd
    --- be better to store wrap_lines(split_lines(content), width) and then just do # directly.
    ---
    --- We need to answer the questions: How many lines does it take to fully represent
    --- all of the content? And can we fit all lines at once inside our textbox?
    --- @param str string
    --- @return boolean needs_scrolling
    --- @return integer? n_lines Number of lines the string needs.
    local function need_scrollbar(str)
        if not (self.scrollbar_thumb_colour and self.scrollbar_track_colour) then return false end
        -- First pass: assume that no scrollbar is needed.
        local n_lines = 0
        for _, line in pairs(split_lines(str)) do
            n_lines = n_lines + math.max(1, math.ceil(#line / self.width))
        end
        if n_lines <= self.height then return false, n_lines end
        -- Second pass: Decrease container width by 1; required scrollbar takes up 1 space.
        n_lines = 0
        for _, line in pairs(split_lines(str)) do
            n_lines = n_lines + math.max(1, math.ceil(#line / (self.width - 1)))
        end
        return true, n_lines
    end

    --- A label but with wrapping and a scrollbar if required.
    --- @param x integer
    --- @param y integer
    --- @param width integer
    --- @param height integer
    --- @param content string|function|Binding
    --- @param text_colour integer?
    --- @param background_colour integer?
    --- @param scrollbar_thumb_colour integer?
    --- @param scrollbar_track_colour integer?
    --- @return TextBox
    function self.create(
        x, y, width, height, content, text_colour, background_colour,
        scrollbar_thumb_colour, scrollbar_track_colour
    )
        self.x0 = x
        self.y0 = y
        self.width = width
        self.height = height
        self.content = content
        self.text_colour = text_colour
        self.background_colour = background_colour
        self.scrollbar_thumb_colour = scrollbar_thumb_colour
        self.scrollbar_track_colour = scrollbar_track_colour

        -- Derived variables
        self.x1 = self.x0 + self.width - 1
        self.y1 = self.y0 + self.height - 1
        -- Ugly, but whatever.
        local displayed_text
        if type(self.content) == "string" then displayed_text = self.content end
        if type(self.content) == "function" then displayed_text = self.content(self) end
        if type(self.content) == "table" then displayed_text = self.content.get() end
        displayed_text = tostring(displayed_text)
        self.needs_scrolling, _ = need_scrollbar(displayed_text)
        self.current_line = 1
        -- Will get called every update anyway
        self.set_lines(displayed_text)
        return self
    end

    function self.draw(window)
        for i, line in ipairs(self.lines) do
            gui.blit_at(window, self.x0, self.y0 + i - 1, line, self.text_colour, self.background_colour)
        end

        -- This took an absolute eternity to code. Thank god I reworked it, as the previous
        -- if-else atrocity was yandev worthy.
        if self.needs_scrolling then
            -- Total number of positions.
            local n_pos = self.content_n_lines * 3
            local visible_pos_s = ((self.current_line - 1) * 3) + 1
            local visible_pos_e = (self.current_line + self.height - 1) * 3

            local resolution = self.height * 3
            local part_size = resolution / n_pos

            --- @LATER: why does this work💀
            local y1 = utils.clamp(utils.round(visible_pos_s * part_size), 1, resolution)
            local y2 = utils.clamp(utils.round(visible_pos_e * part_size), 1, resolution)
            local combos = {
                -- Let: true, false = self.scrollbar_thumb_colour, self.scrollbar_track_colour
                ["TFF"] = { "\131", true, false }, -- 1/3 top
                ["FTF"] = { "\140", true, false }, -- 1/3 middle
                ["FFT"] = { "\143", false, true }, -- 1/3 bottom
                ["TTF"] = { "\143", true, false }, -- 2/3 top
                ["FTT"] = { "\131", false, true }, -- 2/3 bottom
                ["TTT"] = { " ", false, true },    -- 3/3
                ["FFF"] = { " ", false, false },   -- 0/3
            }
            local ins = function(y) return (y1 <= y and y <= y2) and "T" or "F" end
            for i = 1, resolution, 3 do
                local str = ins(i) .. ins(i + 1) .. ins(i + 2)
                local c, t, b = combos[str][1], combos[str][2], combos[str][3]
                local tc = t and self.scrollbar_thumb_colour or self.scrollbar_track_colour
                local bgc = b and self.scrollbar_thumb_colour or self.scrollbar_track_colour
                gui.blit_at(window, self.x0 + self.width - 1, self.y0 + ((i - 1) / 3), c, tc, bgc)
            end
        end
    end

    function self.on_click(x, y)
        if not self.needs_scrolling then return end
        local inside = is_inside(x, y)
        -- We wipe to prevent the buildup of pre-clicked inputs from going through.
        if inside and not self.is_clicked then last_keys = {} end
        self.is_clicked = inside
    end

    --- @LATER: ugly solution; just be glad that self.cur_line gets clamped in update()
    function self.on_scroll(x, y)
        if not self.needs_scrolling then return end
        if not last_scroll then return end
        if not is_inside(x, y) then return end
        self.current_line = self.current_line + last_scroll["dir"]
        last_scroll = nil
    end

    function self.update()
        local displayed_text

        if type(self.content) == "string" then displayed_text = self.content end
        if type(self.content) == "function" then displayed_text = self.content(self) end
        if type(self.content) == "table" then displayed_text = self.content.get() end
        displayed_text = tostring(displayed_text)

        -- Substitute all tabs with 4 spaces.
        displayed_text = displayed_text:gsub("\t", "    ")

        self.needs_scrolling, self.content_n_lines = need_scrollbar(displayed_text)
        -- Scroll functionality; see visuals (more complicated part) in draw()
        if self.needs_scrolling then
            if self.is_clicked then
                for _, _ in pairs(last_keys) do
                    local k = table.remove(last_keys)
                    if k == keys.up then self.current_line = self.current_line - 1 end
                    if k == keys.down then self.current_line = self.current_line + 1 end
                end
                if last_scroll then
                    self.current_line = self.current_line + last_scroll["dir"]
                    last_scroll = nil
                end
            end
            -- We don't need to scroll further if the last line is already showing.
            -- i.e. it does not need to scroll all the way to the first line.
            -- P.S. this needs to be outside of the check due to on_scroll()
            self.current_line = utils.clamp(self.current_line, 1, math.max(1, self.content_n_lines - self.height + 1))
        end

        self.set_lines(displayed_text)
    end

    function self.set_lines(str)
        local width = self.needs_scrolling and self.width - 1 or self.width
        -- Pass 1: split all strings with \n
        local content_lines = split_lines(str)
        -- Pass 2: split all lines that are too long (wrapping)
        content_lines = wrap_lines(content_lines, width)
        self.lines = {}
        for i = self.current_line, self.current_line + self.height - 1 do
            -- line can be nil when #content_lines < self.height
            local line = content_lines[i] or ""
            self.lines[#self.lines + 1] = line .. (" "):rep(width - #line)
        end
    end

    return self
end

function gui.button()
    --- @class Button : Label
    local self = gui.label()
    local super_create = self.create

    --- @param x integer
    --- @param y integer
    --- @param content string|function|Binding
    --- @param text_colour integer?
    --- @param background_colour integer?
    --- @param action function Runs on click (`self` can be used as function param)
    --- @return Button
    function self.create(x, y, content, text_colour, background_colour, action)
        --- @diagnostic disable-next-line: missing-parameter
        super_create(x, y, content, text_colour, background_colour)
        self.action = action
        return self
    end

    function self.on_click(x, y)
        if self.x0 > x or x > self.x1 or self.y0 > y or y > self.y1 then return end
        self.action(self)
        -- Otherwise it will keep triggering until position is changed.
        last_click = nil
    end

    return self
end

function gui.toggle_button()
    --- @class ToggleButton : Label
    local self = gui.label()
    local super_create = self.create
    local super_update = self.update

    local function set_colours(state)
        self.text_colour = state and self.text_colour_on or self.text_colour_off
        self.background_colour = state and self.background_colour_on or self.background_colour_off
    end

    --- @param x integer
    --- @param y integer
    --- @param content string|function|Binding
    --- @param text_colour_off integer? Note that weird shit may happen if you leave it nil.
    --- @param background_colour_off integer?
    --- @param text_colour_on integer?
    --- @param background_colour_on integer?
    --- @param state_binding Binding? Note: binding must contain a boolean
    --- @return ToggleButton
    function self.create(
        x, y, content,
        text_colour_off, background_colour_off, text_colour_on, background_colour_on,
        state_binding
    )
        --- @diagnostic disable-next-line: missing-parameter
        super_create(x, y, content, text_colour_off, background_colour_off)
        self.text_colour_off = text_colour_off
        self.background_colour_off = background_colour_off
        self.text_colour_on = text_colour_on
        self.background_colour_on = background_colour_on
        self.state_binding = state_binding

        self.state = self.state_binding and self.state_binding.get() or false

        set_colours(self.state)
        return self
    end

    function self.on_click(x, y)
        if self.x0 > x or x > self.x1 or self.y0 > y or y > self.y1 then return end
        self.state = not self.state
        if self.state_binding then self.state_binding.set(self.state) end
        set_colours(self.state)
        -- Otherwise it will keep triggering until position is changed.
        last_click = nil
    end

    function self.update()
        super_update()
        if not self.state_binding then return end
        self.state = self.state_binding.get()
        set_colours(self.state)
    end

    return self
end

function gui.input_field()
    --- @class InputField
    local self = {}

    --- @param x integer
    --- @param y integer
    --- @param width integer
    --- @param height integer
    --- @param action function? Runs on submit (`self` can be used as function param)
    --- @param text_colour integer?
    --- @param background_colour integer?
    --- @param placeholder_text string?
    --- @param placeholder_text_colour integer?
    --- @param replacement string?
    --- @return InputField
    function self.create(x, y, width, height, action, text_colour, background_colour,
                         placeholder_text, placeholder_text_colour, replacement)
        self.x0, self.y0 = x, y
        self.width, self.height = width, height
        self.action = action
        self.text_colour = text_colour
        self.background_colour = background_colour
        self.placeholder_text = placeholder_text
        self.placeholder_text_colour = placeholder_text_colour
        self.replacement = replacement
        -- Derived variables
        self.x1 = self.x0 + self.width - 1
        self.y1 = self.y0 + self.height - 1
        self.content = ""
        self.max_chars = self.width * self.height -- = total space because fuck scrolling.
        self.is_clicked = false

        self.last_blinked = 0
        self.cursor_visible = false
        self.blink_rate = 0.5

        self.set_lines(self.placeholder_text)
        return self
    end

    function self.draw(window)
        local clr = (#self.content > 0 or self.is_clicked) and self.text_colour or self.placeholder_text_colour
        for i, line in ipairs(self.lines) do
            gui.blit_at(window, self.x0, self.y0 + i - 1, line, clr, self.background_colour)
        end
    end

    function self.on_click(x, y)
        local is_inside = self.x0 <= x and x <= self.x1 and self.y0 <= y and y <= self.y1
        -- We wipe to prevent the buildup of pre-clicked inputs from going through.
        last_keys = (is_inside and not self.is_clicked) and {} or last_keys
        self.is_clicked = is_inside
    end

    function self.update()
        if not self.is_clicked and #self.content == 0 then
            self.set_lines(self.placeholder_text); return
        end

        local displayed_text = self.replacement and self.replacement:rep(#self.content) or self.content

        if self.is_clicked then
            self.content = self.content:sub(1, self.max_chars) -- Truncate
            for _, _ in pairs(last_keys) do
                --- @LATER: This won't work for multiple input fields at the same time, but
                --- surely you won't ever need multiple activated at the same time... right?
                local k = table.remove(last_keys)
                -- Special cases
                if k == keys.delete then self.reset() end
                if k == keys.backspace then self.content = self.content:sub(1, -2) end
                if k == keys.enter then -- Submit, pass self in case needed. Also unfocus,
                    if self.action then self.action(self) end
                    last_click = nil
                    self.is_clicked = false
                end

                local c = KEY_MAP[keys.getName(k)]
                if not c then goto continue end -- Conveniently, special cases aren't in here.

                local is_shifted = keys_down[keys.leftShift] or keys_down[keys.rightShift]
                if is_shifted then c = c:match("[a-z]") and c:upper() or SHIFTED_KEYS[c] end

                self.content = self.content .. c
                ::continue::
            end
            -- Blinker animation thingy
            if #displayed_text < self.max_chars then
                if utils.time() - self.last_blinked > self.blink_rate then
                    self.cursor_visible = not self.cursor_visible
                    self.last_blinked = utils.time()
                end
                if self.cursor_visible then
                    displayed_text = displayed_text .. "_"
                end
            end
        end

        self.set_lines(displayed_text)
    end

    function self.set_lines(str)
        -- Split the str into [height] chunks of [width] length, and pad to width
        self.lines = {}
        for i = 1, self.max_chars, self.width do
            local chunk = str:sub(i, i + self.width - 1)
            self.lines[#self.lines + 1] = chunk .. (" "):rep(self.width - #chunk)
        end
    end

    function self.reset()
        self.content = ""
    end

    function self.get_value()
        return self.content
    end

    return self
end

--- Heavily, heavily 'inspired' by:
--- https://github.com/MCJack123/PrimeUI/blob/4335f477b0dc9ddfd3eaf65a4327f06b9498a3ec/progressBar.lua
function gui.progress_bar()
    --- @class ProgressBar
    local self = {}

    --- @param x integer
    --- @param y integer
    --- @param width integer
    --- @param height integer
    --- @param fill_colour integer
    --- @param empty_colour integer
    --- @param shade boolean?
    --- @param progress_binding Binding? Note: this should contain a number between 0 and 1.
    --- @return ProgressBar
    function self.create(x, y, width, height, fill_colour, empty_colour, shade, progress_binding)
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.fill_colour = fill_colour
        self.empty_colour = empty_colour
        self.shade = shade
        self.progress_binding = progress_binding

        self.progress = self.progress_binding and self.progress_binding.get() or 0
        return self
    end

    function self.draw(window)
        local active_part = (" "):rep(math.floor(self.width * self.progress))
        local inactive_part = (self.shade and "\x7f" or " "):rep(self.width - #active_part)
        for i = 1, self.height do
            gui.blit_at(window, self.x, self.y + i - 1, active_part, nil, self.fill_colour)
            gui.blit_at(window, self.x + #active_part, self.y + i - 1,
                inactive_part, self.fill_colour, self.empty_colour
            )
        end
    end

    function self.update()
        if not self.progress_binding then return end
        self.set_progress(self.progress_binding.get())
    end

    --- Alternate way of setting progress aside from a variable binding.
    --- @param n number Between 0 and 1
    function self.set_progress(n) self.progress = utils.clamp(n, 0, 1) end

    function self.get_progress() return self.progress end

    return self
end

function gui.screen()
    --- @class Screen
    local self = {}

    --- Limitation: 1 screen per window; due to self.window.clear()
    --- @param window table
    --- @param side nil|string "computer" or monitor side.
    --- @param elements table
    --- @param text_colour integer?
    --- @param background_colour integer?
    --- @return Screen
    function self.create(window, side, elements, text_colour, background_colour)
        self.window = window
        self.screen = side or "computer"
        self.elements = elements
        if text_colour then self.window.setTextColour(text_colour) end
        if background_colour then self.window.setBackgroundColour(background_colour) end
        return self
    end

    --- A window can be located anywhere on screen, so we must convert from absolute
    --- xy to relative xy in order for the collision check to work properly.
    local function rel(ax, ay)
        local wx, wy = self.window.getPosition() -- Window
        local rx, ry = ax - wx + 1, ay - wy + 1  -- Relative
        return rx, ry
    end

    function self.run()
        -- Kind of a dumb way to imitate a framebuffer but whatever.
        self.window.clear()
        for _, elem in pairs(self.elements) do
            if type(elem.on_click) == "function" and last_click and
                self.screen == last_click["screen"]
            then
                elem.on_click(rel(last_click["x"], last_click["y"]))
            end
            if type(elem.on_scroll) == "function" and last_scroll and
                self.screen == "computer"
            then
                elem.on_scroll(rel(last_scroll["x"], last_scroll["y"]))
            end
            if type(elem.update) == "function" then elem.update() end
            elem.draw(self.window) -- Every element should have a draw function.
        end
        self.window.setVisible(true)
        self.window.setVisible(false)
    end

    return self
end

local function test()
    periphemu.create("front", "monitor")
    local monitor = peripheral.find("monitor")
    mut.set_monitor(monitor)

    local test_window = window.create(term.current(), 5, 5, 20, 10)
    test_window.setPaletteColour(colours.red, 0xFF0000)
    test_window.setBackgroundColour(colours.red)

    local bound_text1 = gui.bind(0)
    -- local bound_text2 = gui.bind("1234567890ABCDEFGHIJabcdefghij!@#$%^&*()QWERTYUIOPqwertyuiop")
    -- local bound_text2 = gui.bind("1.345678902.CDEFGHIJ3.cdefghij4.#$%^&*()5.ERTYUIOP6.ertyuiop")
    -- local bound_text2 = gui.bind(crypto.generate_salt(1000))
    local bound_text2 = gui.bind("BB\nAA\n\n\nAA\nCC")
    local bound_bool = gui.bind(true)
    local bound_progress1 = gui.bind(0)
    local bound_input1 = gui.bind("ababa")

    local screen1 = gui.screen().create(test_window, nil, {
        gui.label().create(1, 1, bound_text1, 16, 4),
        gui.button().create(
            1, 3, "hi!!!", nil, 8,
            function() mut.print("button has been pressed") end
        ),
        gui.input_field().create(
            1, 5, 5, 3,
            function(self)
                bound_input1.set(self.get_value()); mut.print(bound_input1.get())
            end,
            colours.black, colours.white, "type here", colours.lightGrey, nil
        ),
        gui.toggle_button().create(
            1, 10, "   ", colours.white, colours.grey, colours.black, colours.green,
            bound_bool
        ),
        gui.progress_bar().create(
            7, 1, 5, 3, colours.green, colours.grey, true, bound_progress1
        ),
        gui.textbox().create(8, 4, 11, 3, "123",
            colours.black, colours.white, colours.blue, colours.lightGrey
        )
    })

    parallel.waitForAny(function()
        while true do
            monitor.clear() --- @TODO: remove later

            screen1.run()
            bound_text1.set(math.random(100000, 999999) .. "\nSt: " .. math.random(1, 99))
            bound_progress1.set(math.random())

            os.sleep(0.05)
        end
    end, gui.input_handler)
end

-- test()

return gui

--- We can't have more than 16 colours active at the same time,
--- but if you have different screens/don't display them at the same time,
--- it is possible to have separate palettes.

--- @LATER: this inheritance diagnostics bs is terrible
