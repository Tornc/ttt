--- @TODO: add the license thingymajig header text

local pretty = require("cc.pretty")
local expect = require "cc.expect"
local expect, field = expect.expect, expect.field

-- Why isn't this functionality included out of the box? 📉📉📉
local mut = {}

local monitor

--- Designates a monitor to be used for functions such as `write()` and `print()`.
--- @param mon table Monitor peripheral
function mut.set_monitor(mon) monitor = mon end

--- REQUIRES `set_monitor(monitor)`!
--- <br> A version of write() with wrapping that works on a monitor too.
--- <br> Adapted (copied) from:
--- <br> https://github.com/cc-tweaked/CC-Tweaked/blob/5a9e21ccc370eb0376922a304a23873ab7bd61e1/projects/core/src/main/resources/data/computercraft/lua/bios.lua#L58
--- @param s_text string|number
--- @return integer n_lines Number of lines written
function mut.write(s_text)
    assert(monitor ~= nil, "Monitor has not been set!")
    expect(1, s_text, "string", "number")

    local w, h = monitor.getSize()
    local x, y = monitor.getCursorPos()

    local n_lines = 0
    local function write_newline()
        monitor.setCursorPos(1, math.min(y + 1, h))
        monitor.scroll(y + 1 <= h and 0 or 1)
        x, y = monitor.getCursorPos()
        n_lines = n_lines + 1
    end

    s_text = tostring(s_text)
    while #s_text > 0 do
        local whitespace = s_text:match("^[ \t]+")
        if whitespace then
            monitor.write(whitespace)
            x, y = monitor.getCursorPos()
            s_text = s_text:sub(#whitespace + 1)
        end

        local newline = s_text:match("^\n")
        if newline then
            write_newline()
            s_text = s_text:sub(2)
        end

        local text = s_text:match("^[^ \t\n]+")
        if text then
            s_text = s_text:sub(#text + 1)
            if #text > w then
                while #text > 0 do
                    if x > w then write_newline() end
                    monitor.write(text)
                    text = text:sub(w - x + 2)
                    x, y = term.getCursorPos()
                end
            else
                if x + #text - 1 > w then write_newline() end
                monitor.write(text)
                x, y = term.getCursorPos()
            end
        end
    end

    return n_lines
end

--- REQUIRES `set_monitor(monitor)`!
--- <br> A version of print() that works on a monitor too.
--- <br> Adapted (copied) from:
--- <br> https://github.com/cc-tweaked/CC-Tweaked/blob/5a9e21ccc370eb0376922a304a23873ab7bd61e1/projects/core/src/main/resources/data/computercraft/lua/bios.lua#L121
--- @param ... any values to print on the monitor.
--- @return integer n_lines Number of lines written
function mut.print(...)
    local n_lines = 0
    local n_limit = select("#", ...)
    for n = 1, n_limit do
        local s = tostring(select(n, ...))
        if n < n_limit then s = s .. "\t" end
        n_lines = n_lines + mut.write(s)
    end
    n_lines = n_lines + mut.write("\n")
    return n_lines
end

--- https://github.com/cc-tweaked/CC-Tweaked/blob/5a9e21ccc370eb0376922a304a23873ab7bd61e1/projects/core/src/main/resources/data/computercraft/lua/rom/modules/main/cc/pretty.lua#L210
local function get_remaining(doc, width)
    local kind = doc.tag
    if kind == "nil" or kind == "line" then return width end
    if kind == "text" then return width - #doc.text end
    if kind == "concat" then
        for i = 1, doc.n do
            width = get_remaining(doc[i], width)
            if width < 0 then break end
        end
        return width
    end
    if kind == "group" or kind == "nest" then return get_remaining(kind[1]) end
    error("Unknown doc " .. kind)
end

--- https://github.com/cc-tweaked/CC-Tweaked/blob/5a9e21ccc370eb0376922a304a23873ab7bd61e1/projects/core/src/main/resources/data/computercraft/lua/rom/modules/main/cc/pretty.lua#L233
function mut.pwrite(doc, ribbon_frac)
    --- @LATER: if getmetatable(doc) ~= Doc then expect(1, doc, "document") end
    --- Expect Doc is borked.
    expect(2, ribbon_frac, "number", "nil")

    local w, h = monitor.getSize()
    local ribbon_width = math.min(w, math.max(0, (ribbon_frac or 0.6) * w))
    local def_colour = monitor.getTextColour()
    local current_colour = def_colour

    local function go(doc, indent, col)
        local kind = doc.tag
        if kind == "nil" then return col end
        if kind == "text" then
            local doc_colour = doc.colour or def_colour
            if doc_colour ~= current_colour then
                monitor.setTextColour(doc_colour)
                current_colour = doc_colour
            end
            mut.write(doc.text)
            return col + #doc.text
        end
        if kind == "line" then
            local _, y = monitor.getCursorPos()
            monitor.setCursorPos(indent + 1, math.min(y + 1, h))
            monitor.scroll(y < h and 0 or 1)
            return indent
        end
        if kind == "concat" then
            for i = 1, doc.n do col = go(doc[i], indent, col) end
            return col
        end
        if kind == "nest" then return go(doc[1], indent + doc.depth, col) end
        if kind == "group" then
            return go(
                doc[
                get_remaining(doc[1], math.min(w, ribbon_width + indent) - col) >= 0 and
                1 or 2
                ], indent, col
            )
        end
        error("Unknown doc " .. kind)
    end

    local col = math.max(monitor.getCursorPos() - 1, 0)
    go(doc, 0, col)
    if current_colour ~= def_colour then monitor.setTextColour(def_colour) end
end

--- https://github.com/cc-tweaked/CC-Tweaked/blob/5a9e21ccc370eb0376922a304a23873ab7bd61e1/projects/core/src/main/resources/data/computercraft/lua/rom/modules/main/cc/pretty.lua#L295
function mut.pprint(doc, ribbon_frac)
    --- @LATER: if getmetatable(doc) ~= Doc then expect(1, doc, "document") end
    --- Expect Doc is borked.
    expect(2, ribbon_frac, "number", "nil")
    mut.pwrite(doc, ribbon_frac)
    mut.write("\n")
end

--- https://github.com/cc-tweaked/CC-Tweaked/blob/5a9e21ccc370eb0376922a304a23873ab7bd61e1/projects/core/src/main/resources/data/computercraft/lua/rom/modules/main/cc/pretty.lua#L501
function mut.pretty_print(obj, options, ribbon_frac)
    expect(2, options, "table", "nil")
    options = options or {}
    expect(3, ribbon_frac, "number", "nil")
    return mut.pprint(pretty.pretty(obj, options), ribbon_frac)
end

return mut
