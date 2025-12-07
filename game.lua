local game = {}

game.DEFAULT_WIDTH = 5
game.DEFAULT_HEIGHT = 5
game.DEFAULT_PLAYER_COUNT = 2
game.DEFAULT_PLACE_COOLDOWN = 0.5
game.DEFAULT_MAX_DURATION = 60

local function time() return os.epoch("utc") * 0.001 end

--- @param g Game
function game.bot_random(g, p)
    while not g.has_ended do
        -- Wait until allowed to move.
        while true do
            if time() - g.players_states[p] > g.place_cooldown then break end
            os.sleep(0.05)
        end
        local valid_moves = {}
        for i, v in ipairs(g.board_state) do if v == 0 then table.insert(valid_moves, i) end end
        g.place(valid_moves[math.random(#valid_moves)], p)
    end
end

function game.game()
    --- @class Game
    local self = {}

    --- @param width integer?
    --- @param height integer?
    --- @param win_amount integer?
    --- @param player_count integer?
    --- @param place_cooldown number?
    --- @param max_duration number? Defaults to 60 seconds.
    --- @return Game
    function self.create(width, height, win_amount, player_count, place_cooldown, max_duration)
        self.width = width or game.DEFAULT_WIDTH
        self.height = height or game.DEFAULT_HEIGHT
        self.win_amount = win_amount and
            math.min(win_amount, math.max(self.width, self.height)) or
            math.max(self.width, self.height)
        self.player_count = player_count or game.DEFAULT_PLAYER_COUNT
        self.place_cooldown = place_cooldown or game.DEFAULT_PLACE_COOLDOWN
        self.end_time = time() + (max_duration or game.DEFAULT_MAX_DURATION)

        self.board_state = {}
        for i = 1, self.width * self.height do self.board_state[i] = 0 end
        self.players_states = {}
        for i = 1, self.player_count do self.players_states[i] = 0 end

        self.has_ended = false
        self.winner = nil

        return self
    end

    function self.update()
        if time() > self.end_time and not self.has_ended then self.end_game() end
    end

    --- @param pos integer
    --- @param player integer
    --- @return boolean|nil
    function self.place(pos, player)
        if not self.board_state[pos] then return end                                  -- Not on the board
        if player < 1 or player > self.player_count then return end                   -- Not a registered player
        if self.board_state[pos] ~= 0 then return end                                 -- A player is already there
        if self.has_ended then return end                                             -- Game is over
        if time() - self.players_states[player] < self.place_cooldown then return end -- Still on cooldown

        self.board_state[pos] = player
        self.players_states[player] = time()
        if self.is_winning(pos) then
            self.winner = player
            self.end_game()
        elseif self.is_board_full() then
            self.end_game()
        end
        return true
    end

    function self.is_winning(pos)
        local player = self.board_state[pos]
        local dirs = {
            { 1,  0 }, -- Horizontal
            { 0,  1 }, -- Vertical
            { 1,  1 }, -- Diagonal down right
            { -1, 1 }, -- Diagonal down left
        }

        -- Convert 1D position into a 2D point.
        local px, py = ((pos - 1) % self.width) + 1, math.floor((pos - 1) / self.width) + 1
        for _, d in pairs(dirs) do
            local dx, dy, c = d[1], d[2], 1
            -- Positive direction check
            local x, y = px + dx, py + dy
            while 1 <= x and x <= self.width and 1 <= y and y <= self.height do
                local i = (y - 1) * self.width + x
                if self.board_state[i] == player then
                    x, y, c = x + dx, y + dy, c + 1
                else
                    break
                end
            end
            -- Negative direction check
            x, y = px - dx, py - dy
            while 1 <= x and x <= self.width and 1 <= y and y <= self.height do
                local i = (y - 1) * self.width + x
                if self.board_state[i] == player then
                    x, y, c = x - dx, y - dy, c + 1
                else
                    break
                end
            end
            if c >= self.win_amount then return true end
        end

        return false
    end

    function self.is_board_full()
        for i = 1, #self.board_state do
            if self.board_state[i] == 0 then return false end
        end
        return true
    end

    function self.end_game() self.has_ended = true end

    return self
end

local function test()
    local g = game.game().create(5, 5, nil, 3, nil, nil)
    parallel.waitForAll(
        function() game.bot_random(g, 1) end,
        function() game.bot_random(g, 2) end,
        function() game.bot_random(g, 3) end,
        function()
            repeat
                os.sleep(0.05)
                g.update()
                term.clear()
                print(string.rep("_", g.width + 2))
                for i = 1, g.width * g.height, g.width do
                    print("|" .. table.concat(g.board_state, "", i, i + g.width - 1) .. "|")
                end
                print(string.rep("\xaf", g.width + 2))
            until g.has_ended
        end
    )
    print("Winner: " .. tostring(g.winner))
end

-- test()

return game
