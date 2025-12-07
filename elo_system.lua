local elo = {}

elo.STARTING_ELO = 100
local MIN_ELO = 10
local K_FACTOR = 32
local DRAW_MODIFIER = 0.5

local function expected_score(elo_a, elo_b)
    return 1 / (1 + 10 ^ ((elo_a - elo_b) / 400))
end

-- --- @param players table<User>
-- --- @param winner User?
-- local function update_elo(players, winner)
--     local ratings = {}
--     for _, player in pairs(players) do ratings[player.name] = player.elo end
--     local changes = {}
--     if winner then
--         for _, player in pairs(players) do
--             if player == winner then
--                 local total_expected = 0
--                 for _, opp in pairs(players) do
--                     if opp ~= player then
--                         total_expected = total_expected + expected_score(ratings[player.name], ratings[opp.name])
--                     end
--                 end
--                 changes[player.name] = K_FACTOR * (1 - total_expected / (#players - 1))
--             else
--                 changes[player.name] = K_FACTOR * -expected_score(ratings[player.name], ratings[winner.name])
--             end
--         end
--     else
--         for _, player in pairs(players) do
--             local total_expected = 0
--             for _, opp in pairs(players) do
--                 if opp ~= player then
--                     total_expected = total_expected + expected_score(ratings[player.name], ratings[opp.name])
--                 end
--             end
--             local avg_expected = total_expected / (#players - 1)
--             changes[player.name] = K_FACTOR * DRAW_MODIFIER * (0.5 - avg_expected)
--         end
--     end

--     for name, change in pairs(changes) do
--         users[name].elo = math.max(MIN_ELO, ratings[name] + change)
--     end
-- end

return elo