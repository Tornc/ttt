periphemu.create("top", "modem")
periphemu.create("front", "monitor")

package.path = package.path .. ";./modules2/?.lua"
local pretty = require("cc.pretty")
local crypto = require("crypto")
local gui = require("gui")
local mut = require("mut")
local utils = require("utils")

math.randomseed(crypto.collect_entropy())

local MONITOR = peripheral.find("monitor")
local MODEM = peripheral.find("modem")
local INCOMING_CHANNEL, OUTGOING_CHANNEL = 1234, 1234
local MAX_PACKET_TIME_DEVIATION = 0.5
local SERVER_ID_PREFIX = "ttt_server_"
local CLIENT_ID_PREFIX = "ttt_client_"
local MY_ID = CLIENT_ID_PREFIX .. os.getComputerID()
local MSG_TYPE = {
    PING = 1,
    PONG = 2,
    HANDSHAKE_REQUEST = 1001,
    HANDSHAKE_RESPONSE = 1002,
    HANDSHAKE_FAILURE = 1003,
    HANDSHAKE_REQUIRED = 1004,
    DECRYPTION_FAILURE = 1005,
    LOGIN_REQUEST = 2001,
    LOGIN_SUCCESS = 2002,
    LOGIN_FAILURE = 2003,
    REGISTER_REQUEST = 3001,
    REGISTER_SUCCESS = 3002,
    REGISTER_FAILURE = 3003,
}
local VERSION = "0.1-dev"

local dh_private_key, chacha_key, chacha_counter, hmac_key
local active_screen
local connection_status = 2 -- 0: no server, 1: not authenticated yet, 2: handshake completed


local news_string = "blablabla"
local chat_string = crypto.generate_salt(34)
local binding_remember = gui.bind(false)

local username = nil
local password = nil

local screen_width, screen_height = 26, 20

--- @param message boolean|number|string|table
--- @param encrypt boolean?
local function send_packet(message, encrypt)
    local packet = {
        ["id"] = MY_ID,
        ["time"] = utils.time(),
        ["message"] = message,
    }
    if encrypt then
        assert(chacha_key, "Missing ChaCha8 key!")
        assert(chacha_counter, "Missing ChaCha8 counter!")
        assert(hmac_key, "Missing HMAC key!")

        local msg_plaintext = textutils.serialise(packet["message"])
        local nonce = crypto.bytes_to_chacha_words(crypto.generate_salt(12), 12)
        -- Encrypt
        packet["message"] = crypto.chacha8_encrypt(
            chacha_key, chacha_counter, nonce, msg_plaintext
        )
        packet["nonce"] = nonce
        -- This dogshit is required because identical table order is not guaranteed.
        -- Fucking unordered table hash keys.
        local hmac_data = packet["id"] .. packet["time"] ..
            packet["message"] .. textutils.serialise(packet["nonce"])
        packet["hmac"] = crypto.hmac_sha256(hmac_key, hmac_data)
    end
    MODEM.transmit(OUTGOING_CHANNEL, INCOMING_CHANNEL, packet)
end

--- @param msg_type integer
--- @param msg table<string, any>?
--- @return table<string, any>
local function create_message(msg_type, msg)
    assert(utils.contains(MSG_TYPE, msg_type), tostring(msg_type) .. " is not as message type!")
    if not msg then msg = {} end
    msg["message_type"] = msg_type
    return msg
end

local function validate_packet(packet)
    if type(packet) ~= "table" then return end
    if type(packet["id"]) ~= "string" then return end
    if packet["recipient"] ~= MY_ID then return end
    if type(packet["time"]) ~= "number" then return end
    if math.abs(packet["time"] - utils.time()) > MAX_PACKET_TIME_DEVIATION then return end
    if packet["message"] == nil then return end
    -- First time I needed XOR, in like forever. 💀
    if (type(packet["hmac"]) ~= "string") ~= (type(packet["nonce"]) ~= "table") then return end
    return true
end

local function validate_encrypted_packet(packet)
    if #packet["hmac"] ~= 32 then return end
    if #packet["nonce"] ~= 3 then return end
    -- This dogshit is required because identical table order is not guaranteed.
    -- Fucking unordered table hash keys.
    local hmac_data = packet["id"] .. packet["time"] ..
        packet["message"] .. textutils.serialise(packet["nonce"])
    local computed_hmac = crypto.hmac_sha256(hmac_key, hmac_data)
    if packet["hmac"] ~= computed_hmac then return end
    packet["message"] = textutils.unserialise(crypto.chacha8_encrypt(
        chacha_key, chacha_counter, packet["nonce"], packet["message"]
    ))
    if packet["message"] == nil then return end -- In case unserialisation fails.
    packet["was_encrypted"] = true              -- Handy for processing later.
    return true
end

local function process_packet(packet)
    -- With the current architecture, client only talks to the server.
    if not string.find(packet["id"], SERVER_ID_PREFIX) then return end

    local message = packet["message"]
    local message_type = packet["message"]["message_type"]
    if message_type == MSG_TYPE.HANDSHAKE_REQUIRED then
        dh_private_key = crypto.dfh_generate_private_key()
        send_packet(create_message(MSG_TYPE.HANDSHAKE_REQUEST, {
            ["public_key"] = crypto.dfh_generate_public_key(dh_private_key)
        }), false)
    end
    if message_type == MSG_TYPE.HANDSHAKE_RESPONSE then
        local server_public_key = message["public_key"]
        if type(server_public_key) ~= "number" then return end
        -- 32 bytes for ChaCha8 key, 32 for HMAC, 4 for counter. Counter is set once because
        -- I don't want to bother with synchronising counters and dealing with dropped packets.
        local opk = crypto.hkdf(
            crypto.int_to_bytes(
                crypto.dfh_generate_shared_key(dh_private_key, server_public_key)
            ), message["salt"], MY_ID, 68
        )
        chacha_key = crypto.bytes_to_chacha_words(string.sub(opk, 1, 32), 32)
        chacha_counter = table.unpack(crypto.bytes_to_chacha_words(string.sub(opk, 33, 36), 4))
        hmac_key = string.sub(opk, 37, 68)
        return
    end
    -- Expect encryption here.
    if not packet["was_encrypted"] then return end
    if message_type == MSG_TYPE.REGISTER_SUCCESS then
        print("account registered")
    end
    if message_type == MSG_TYPE.REGISTER_FAILURE then
        print("register failure")
    end
    if message_type == MSG_TYPE.LOGIN_SUCCESS then
        --- @TODO
        print("yay!")
        return
    end
end

local function message_handler()
    MODEM.open(INCOMING_CHANNEL)
    while true do
        local _, _, channel, _, incoming_packet, _
        repeat
            _, _, channel, _, incoming_packet, _ = os.pullEvent("modem_message")
        until channel == INCOMING_CHANNEL
        pretty.pretty_print(incoming_packet)
        if not validate_packet(incoming_packet) then goto continue end
        if incoming_packet["hmac"] and not validate_encrypted_packet(incoming_packet) then goto continue end
        process_packet(incoming_packet)
        ::continue::
    end
end

local function test()
    -- send_packet(create_message(MSG_TYPE.PING), false)
    dh_private_key = crypto.dfh_generate_private_key()
    send_packet(create_message(MSG_TYPE.HANDSHAKE_REQUEST, {
        ["public_key"] = crypto.dfh_generate_public_key(dh_private_key)
    }), false)
    os.sleep(0.25)
    -- for i = 1, 20, 1 do
    send_packet(create_message(MSG_TYPE.REGISTER_REQUEST, {
        ["username"] = "Baby",
        ["password"] = "32u4i8943dsjk",
    }), true)
    os.sleep(0.25)
    -- end
    send_packet(create_message(MSG_TYPE.LOGIN_REQUEST, {
        ["username"] = "Baby",
        ["password"] = "32u4i8943dsjk"
    }), true)
    os.sleep(0.25)
end

local function shuffle(t)
    local s = {}
    for i = 1, #t do s[i] = t[i] end
    for i = #t, 2, -1 do
        local j = math.random(i)
        s[i], s[j] = s[j], s[i]
    end
    return s
end

--- @param duration number actual_duration = #rounds * max(duration / #rounds, 0.05)
--- @param switch_next_screen function
local function create_splash_screen(duration, switch_next_screen)
    local board_size = screen_width - 1 -- (5x5)
    local x0, y0 = 4, 2
    local sq_w, sq_h, spacing = 3, 2, 1 -- Terminal means that 1x1 is rectangular, not square.
    local squares = {}
    -- Assume square board
    for i = 1, math.sqrt(board_size) do
        for j = 1, math.sqrt(board_size) do
            local x = x0 + ((j - 1) * (sq_w + spacing))
            local y = y0 + ((i - 1) * (sq_h + spacing))
            table.insert(squares,
                gui.label().create(x, y, "   \n   ", nil, colours.black)
            )
        end
    end
    -- It is CRUCIAL to place the squares first; otherwise animation will be borked.
    -- This will ensure indices 1-9 are the squares.
    local elems = squares
    table.insert(elems, gui.label().create(
        1, screen_height - 2, utils.center_string("Tic-Tac-Toe", screen_width))
    )
    table.insert(elems, gui.label().create(
        1, screen_height - 1, utils.center_string(VERSION, screen_width))
    )

    -- Because it's an animation with a duration (i.e. we need to sleep),
    -- we need to override run() and use a coroutine.
    local screen = gui.screen().create(
        window.create(term.current(), 1, 1, screen_width, screen_height), nil, elems, colours.black, colours.white
    )

    -- Animation parameters
    local clrs = { colours.green, colours.red, colours.blue }
    local rounds = math.ceil(board_size / #clrs)
    -- Otherwise it'll take a decent bit longer than `duration`
    -- because os.sleep()'s minimum interval in-game is 0.05.
    local dt = utils.round_increment(duration / rounds, 0.05)
    -- Animation coroutine; go through all squares in random order
    -- and give them a random colour.
    local co = utils.run_async(function()
        local idxs = {}; for i = 1, board_size do idxs[i] = i end
        -- Fisher-Yates shuffle
        idxs = shuffle(idxs)
        for group = 1, board_size, #clrs do
            for i = 0, #clrs - 1 do
                local idx = idxs[group + i]
                if idx then screen.elements[idx].background_colour = clrs[i + 1] end
            end
            local end_time = utils.time() + dt
            repeat coroutine.yield() until utils.time() > end_time
        end
        switch_next_screen()
    end)

    -- Inject extra behaviour: make it resume every update cycle.
    local original_run = screen.run
    screen.run = function()
        if coroutine.status(co) ~= "dead" then coroutine.resume(co) end
        original_run()
    end

    return screen
end

--- @param switch_next_screen function
--- @return Screen
local function create_login_screen(switch_next_screen)
    local label_status = gui.label().create(screen_width - 2, 1, "nil", nil, nil)
    local statuses = {
        [0] = "eff", -- red, black
        [1] = "11f", -- orange, black
        [2] = "555", -- green
    }
    --- @TODO: instead of connection_status, latency would be more interesting
    label_status.draw = function(win)
        win.setCursorPos(label_status.x0, label_status.y0)
        win.blit("\143\131 ", colours.toBlit(colours.white):rep(3), statuses[connection_status])
    end
    local label_topline = gui.label().create(1, 2, ("\131"):rep(screen_width), colours.black, nil)

    local label_logo = gui.label().create(3, 3, "nil", nil, nil)
    local cls = { "e", "5", "b" } -- r, g, b in blit representation
    local shfl = function() return table.concat(shuffle(cls)) end
    local r1, r2, r3, last_shuffled = shfl(), shfl(), shfl(), 0
    label_logo.draw = function(win)
        if utils.time() - last_shuffled > 1.5 then
            r1, r2, r3 = shfl(), shfl(), shfl()
            last_shuffled = utils.time()
        end
        win.setCursorPos(label_logo.x0, label_logo.y0)
        win.blit("\143\143\143", r1, r2)
        win.setCursorPos(label_logo.x0, label_logo.y0 + 1)
        win.blit("\131\131\131", r2, r3)
    end

    local fw = 18                -- Field width
    local fp = screen_width - fw -- Fields will be located to the right, with 1 space left.
    local field_username = gui.input_field().create(fp, 3, fw, 1,
        nil, colours.lightGrey, colours.black, "username", colours.grey)
    local field_password = gui.input_field().create(fp, 5, fw, 1,
        nil, colours.lightGrey, colours.black, "password", colours.grey, "*")

    local toggle_remember = gui.toggle_button().create(fp, 6,
        function(self) return self.state and "[\xD7]" or "[ ]" end,
        colours.black, nil, colours.blue, nil, binding_remember
    )
    local label_remember = gui.label().create(
        fp + toggle_remember.width + 1, 6, "Remember me?", colours.black, nil
    )

    --- @LATER: ugly code
    local button_login = gui.button().create(fp, 7, " Login ", colours.black, colours.green,
        function(self)
            if not self.is_enabled then return end
            mut.print("LOGIN:", field_username.get_value(), field_password.get_value())
            username = field_username.get_value()
            password = field_password.get_value()
            switch_next_screen()
        end)
    local bl_ori_u = button_login.update
    button_login.update = function()
        --- @diagnostic disable-next-line: inject-field
        button_login.is_enabled = connection_status == 2
        button_login.background_colour = button_login.is_enabled and colours.green or colours.grey
        bl_ori_u()
    end
    local button_register = gui.button().create(
        fp + button_login.width + 1, 7, " Register ", colours.black, colours.green,
        function(self)
            if not self.is_enabled then return end
            mut.print("register:", field_username.get_value(), field_password.get_value())
            switch_next_screen()
        end)
    local br_ori_u = button_register.update
    button_register.update = function()
        --- @diagnostic disable-next-line: inject-field
        button_register.is_enabled = connection_status == 2
        button_register.background_colour = button_register.is_enabled and colours.green or colours.grey
        br_ori_u()
    end

    local label_news = gui.label().create(
        1, 9, utils.center_string("News", screen_width), colours.black
    )
    local textbox_news = gui.textbox().create(
        2, 10, screen_width - 2, screen_height - 10, function() return news_string end,
        colours.white, colours.black, colours.blue, colours.lightGrey)

    return gui.screen().create(
        window.create(term.current(), 1, 1, screen_width, screen_height),
        nil, {
            label_status, label_topline,
            label_logo, field_username, field_password,
            toggle_remember, label_remember,
            button_login, button_register,
            label_news,
            textbox_news
        }, colours.black, colours.white
    )
end

local function create_lobby_screen()
    local w = 24
    local xp, yp = screen_width - w, 5
    --- @TODO: auto-scroll after receiving texts, but only if you're at the last line?
    local textbox_chat = gui.textbox().create(xp, yp, w, 10,
        function() return chat_string end,
        colours.white, colours.black, colours.blue, colours.lightGrey
    )
    local input_field_chat = gui.input_field().create(xp, yp + textbox_chat.height, w, 1,
        function(self)
            local msg = self.get_value()
            if #msg == 0 then return end
            --- @TODO: rework packet system now, for real, can't dodge it now!
            local ln = "[" .. username .. "]: " .. msg
            chat_string = chat_string .. "\n" .. ln
            self.reset()
        end, colours.white, colours.grey,
        "Send message", colours.lightGrey
    )
    return gui.screen().create(
        window.create(term.current(), 1, 1, screen_width, screen_height),
        nil, {
            textbox_chat,
            input_field_chat
        }, colours.black, colours.white
    )
end

local function main()
    term.setPaletteColour(colours.white, 0xFFF4F4)
    term.setPaletteColour(colours.lightGrey, 0xCDCDCD)
    term.setPaletteColour(colours.grey, 0x808080)
    term.setPaletteColour(colours.black, 0x1C2826)
    term.setPaletteColour(colours.red, 0xEF626C)
    term.setPaletteColour(colours.green, 0x46AA67)
    term.setPaletteColour(colours.blue, 0x4059AD)
    term.setPaletteColour(colours.purple, 0x854798)

    mut.set_monitor(MONITOR)

    local splash_screen, login_screen, lobby_screen

    splash_screen = create_splash_screen(math.random(),
        function() active_screen = login_screen end
    )
    login_screen = create_login_screen(function() active_screen = lobby_screen end)
    lobby_screen = create_lobby_screen()

    active_screen = splash_screen
    while true do
        if active_screen then active_screen.run() end

        -- connection_status = utils.round(utils.time()) % 3
        -- chat_string = crypto.generate_salt(math.random(1, 50))

        os.sleep(0.05)
    end
end

parallel.waitForAny(main, message_handler, gui.input_handler)

-- 2x2 monitors have a resolution of 15x10
-- Pocket computers have a resolution of 26x20

--- @TODO: recipient checking, unify messaging system with server (networking module v2?)
