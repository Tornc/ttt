-- Written by Ton, with love. Feel free to modify, consider this under the MIT license.

--[[
    UTILITY MODULE

    Honestly, some of these should have been included in base Lua, smh.
]]

local utils = {}

--- Centers a string within a given width by padding it with spaces.
--- @param str string The string to be centered.
--- @param width integer The total width to center the string within.
--- @return string padded_string The centered string with padding.
function utils.center_string(str, width)
    local padding = width - #str
    local left_pad = math.floor(padding / 2)
    local right_pad = padding - left_pad
    return string.rep(" ", left_pad) .. str .. string.rep(" ", right_pad)
end

--- Inserts normally, but acts as a FIFO queue when full.
--- @param tbl table
--- @param val any
--- @param max integer
function utils.circular_insert(tbl, val, max)
    if #tbl >= max then table.remove(tbl, 1) end
    table.insert(tbl, val)
end

--- Clamps a number within a specified range.
--- @param value number The number to clamp.
--- @param min number The minimum allowed value.
--- @param max number The maximum allowed value.
--- @return number result The clamped number within the specified range.
function utils.clamp(value, min, max)
    return math.min(max, math.max(min, value))
end

--- Compare the values of n tables and check if they're the same.
--- @param ... table Tables you want to compare.
--- @return boolean
function utils.compare_tables(...)
    local function is_equal(table_1, table_2)
        if type(table_1) ~= "table" or type(table_2) ~= "table" then
            return table_1 == table_2
        end

        local keys1, keys2 = 0, 0
        for _ in pairs(table_1) do keys1 = keys1 + 1 end
        for _ in pairs(table_2) do keys2 = keys2 + 1 end
        if keys1 ~= keys2 then return false end

        for k, v1 in pairs(table_1) do
            local v2 = table_2[k]
            if not is_equal(v1, v2) then
                return false
            end
        end

        return true
    end

    local tables = { ... }
    local count = #tables
    if count < 2 then return true end
    for i = 1, count - 1 do
        if not is_equal(tables[i], tables[i + 1]) then return false end
    end
    return true
end

--- Checks if a table contains a specific value.
--- @param tbl table The table to search within.
--- @param value any The value to search for.
--- @return boolean `true` if the value is found, otherwise `false`.
function utils.contains(tbl, value)
    for _, v in pairs(tbl) do
        if v == value then return true end
    end
    return false
end

--- Get the number of keys of a dict.
--- @param dict table
--- @return integer
function utils.count_keys(dict)
    local count = 0
    for _ in pairs(dict) do count = count + 1 end
    return count
end

--- The current time in seconds with 3 digits of precision.
--- @return number time Time since 1 January 1970 in the UTC timezone.
function utils.time()
    return os.epoch("utc") * 0.001
end

--- If `variable` is not a table, wrap it in {...}. May come in handy when iterating over things.
--- @param variable any
--- @return table
function utils.ensure_is_table(variable)
    return type(variable) == "table" and variable or { variable }
end

--- Formats a time duration in seconds to a readable format.
--- @param seconds number The duration in seconds.
--- @return string time_string A formatted string representing the time in seconds (s), minutes (m), or hours (h).
function utils.format_time(seconds)
    if seconds < 1000 then
        return string.format("%ds", seconds)
    elseif seconds < 60000 then
        local minutes = math.floor(seconds / 60)
        return string.format("%dm", minutes)
    else
        local hours = math.floor(seconds / 3600)
        return string.format("%dh", hours)
    end
end

--- Gets an element from a table given an index, but also wraps around.
--- @param tbl table
--- @param i number
--- @return any element
function utils.get_element(tbl, i)
    return tbl[((i - 1) % #tbl) + 1]
end

--- Finds the index of a specified value in a table.
--- @param table table The table to search within.
--- @param value any The value to find.
--- @return any result  The index of the value if found, or `nil` if not found.
function utils.index_of(table, value)
    for i, v in ipairs(table) do
        if v == value then return i end
    end
    return nil
end

--- Merge 2 or more tables together. Basically `table.insert()`, but in bulk.
--- @param ... table Tables you want to merge.
--- @return table merged_tables
function utils.merge_tables(...)
    local tables = { ... }
    local first_table = table.remove(tables, 1)
    for _, tbl in pairs(tables) do
        for _, elem in pairs(tbl) do
            table.insert(first_table, elem)
        end
    end
    return first_table
end

--- Rounds a number to the nearest integer or to a specified decimal place.
--- @param num number The number to round.
--- @param decimal number? The number of decimal places to round to. If omitted, rounds to the nearest integer.
--- @return integer|number result The rounded number.
function utils.round(num, decimal)
    local mult = 10 ^ (decimal or 0)
    return math.floor(num * mult + 0.5) / mult
end

--- Rounds a number to the nearest increment.
--- @param number number The number to round.
--- @param increment number The increment to round to.
--- @return number result The rounded number to the nearest specified increment.
function utils.round_increment(number, increment)
    return utils.round(number * (1 / increment)) / (1 / increment)
end

--- Round a bunch of numbers to a whole number.
--- @param ... number of numbers.
function utils.round_nrs(...)
    local args = { ... }
    for i = 1, #args do args[i] = utils.round(args[i]) end
    return table.unpack(args)
end

--- Runs a function asynchronously using coroutines. Also returns the coroutine handle.
--- <br> <sub> Fuck you, Create peripherals!!! </sub>
--- <br> Addendum for the pedantic: it's not actually asynchronous, coroutines are *collaborative*.
--- But run_async is a better name than `non_blocking_call` and I'm too lazy to change all occurences.
--- Maybe in the future.
--- @param func function The function to run asynchronously.
--- @param ... any Arguments of the function.
--- @return thread co Handle of the resulting coroutine.
function utils.run_async(func, ...)
    local args = { ... }
    local co = coroutine.create(
        function()
            func(unpack(args))
        end
    )
    coroutine.resume(co)
    return co
end

--- Only copies the top-level items, nested tables are still references.
--- @param tbl table
--- @return table copied_table
function utils.shallow_copy(tbl)
    local copy = {}
    for key, value in pairs(tbl) do copy[key] = value end
    return copy
end

--- Split a string into separate elements, based on a separator character.
--- @param str string
--- @param separator string? Defaults to a space.
--- @return table<string>
function utils.split(str, separator)
    local fields = {}
    local pattern = string.format("([^%s]+)", separator or " ")
    string.gsub(str, pattern, function(c) fields[#fields + 1] = c end)
    return fields
end

--- Converts a table to a vector. Assumes table has keys or values representing `x`, `y`, and `z`.
--- @param tbl table The table containing x, y, z values (either as keys or as an indexed array).
--- @return table vector A vector constructed with x, y, and z components.
function utils.tbl_to_vec(tbl)
    return vector.new(
        tbl.x or tbl[1],
        tbl.y or tbl[2],
        tbl.z or tbl[3]
    )
end

--- Drops an axis. Maybe the CC:Tweaked's vector implementation will get updated in the future, but
--- at the time of writing, setting an axis as nil upon creation, means it becomes 0.
--- @param vec table Vector
--- @param axis string `x`, `y`, `z`
--- @return table vector A vector of which at least one of its axes is 0.
function utils.vec_drop_axis(vec, axis)
    vec[axis] = nil
    return vector.new(vec.x, vec.y, vec.z)
end

return utils
