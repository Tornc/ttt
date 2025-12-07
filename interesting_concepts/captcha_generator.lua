local zero = "zero"
local digits = { "one", "two", "three", "four",
    "five", "six", "seven", "eight", "nine" }
local teens = { "ten", "eleven", "twelve", "thirteen", "fourteen",
    "fifteen", "sixteen", "seventeen", "eighteen", "nineteen" }
local tens = { "", "twenty", "thirty", "forty",
    "fifty", "sixty", "seventy", "eighty", "ninety" }
local operations = { "+", "-", "*", "/" }
local operations_words = {
    ["+"] = "plus",
    ["-"] = "minus",
    ["*"] = "times",
    ["/"] = "divided by"
}

local function num_to_words(n)
    assert(type(n) == "number", tostring(n) .. " is not a number!")
    assert(n >= -999, tostring(n) .. " is smaller than -999!")
    assert(n <= 999, tostring(n) .. " is larger than 999!")
    if n == 0 then return zero end
    local parts = {}

    if n < 0 then
        table.insert(parts, "negative")
        n = math.abs(n)
    end

    if n >= 100 then
        local hundred = math.floor(n / 100)
        table.insert(parts, digits[hundred] .. " hundred")
        n = n % 100
    end

    if n >= 20 then
        local ten = math.floor(n / 10)
        local unit = n % 10
        if unit > 0 then
            table.insert(parts, tens[ten] .. "-" .. digits[unit])
        else
            table.insert(parts, tens[ten])
        end
        n = 0
    elseif n >= 10 then
        table.insert(parts, teens[n - 10 + 1])
        n = 0
    end

    if n > 0 then table.insert(parts, digits[n]) end

    return table.concat(parts, " ")
end

local function generate_word_math_question()
    local op = operations[math.random(#operations)]
    local x, y, answer
    if op == "+" or op == "-" then
        x = math.random(-25, 25)
        y = math.random(-25, 25)
        answer = (op == "+") and (x + y) or (x - y)
    elseif op == "*" then
        x = math.random(-10, 10)
        y = math.random(-10, 10)
        answer = x * y
    elseif op == "/" then
        answer = math.random(1, 10) -- Whole numbers only.
        y = math.random(1, 10)
        x = answer * y
    end

    local question = "What is " ..
        num_to_words(x) .. " " .. operations_words[op] .. " " .. num_to_words(y) .. "? Answer in digits."
    return { question, answer }
end

local function generate_sequence_question()
    local inc = math.random(1, 5)
    local len = math.random(4, 6)
    local st = math.random(1, 50)
    local hidden_i = math.random(2, len - 1)

    local sequence = {}
    for i = 1, len do
        local num = st + (i - 1) * inc
        sequence[i] = tostring(num)
    end
    local answer = sequence[hidden_i]
    sequence[hidden_i] = "?"
    local question = "Complete the sequence: " .. table.concat(sequence, ", ")
    return { question, answer }
end

if arg[1] then
    print(num_to_words(tonumber(arg[1])))
else
    local q, a = table.unpack(generate_word_math_question())
    print(q)
    write("> ")
    local input = tonumber(read())
    print((input == a and "Correct!" or "Incorrect! The answer was " .. tostring(a) .. "."))
end

--- @TODO: vary phrasing, short stories would be goofy, like:
--- There are 12 lemons in a box. You buy 6. How many are left?
--- A classroom has X students, a gunman shoots Y. How many students are left?
