periphemu.create("top", "modem")

package.path = package.path .. ";../shippeteer/modules/?.lua"
local pretty = require("cc.pretty")
local crypto = require("crypto")
local elo_system = require("elo_system")
local game = require("game")
local utils = require("utils")

math.randomseed(crypto.collect_entropy())

local MODEM = peripheral.find("modem")
local INCOMING_CHANNEL, OUTGOING_CHANNEL = 1234, 1234
local MAX_PACKET_TIME_DEVIATION = 0.5
local SERVER_ID_PREFIX = "ttt_server_"
local CLIENT_ID_PREFIX = "ttt_client_"
local MY_ID = SERVER_ID_PREFIX .. os.getComputerID()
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
local SESSION_EXPIRATION_TIME = 108000 -- Half an hour.
local USERDATA_PATH = fs.getDir(shell.getRunningProgram()) .. "./userdata.txt"
-- I want to put a bullet through my skull; unordered entries strike once again.
local USER_FIELDS = { "username", "password_hash", "salt", "elo" }
--- @type table<string, Session>
local sessions = {}
--- @type table<string, User>
local users = {}

--- @param id string
--- @param chacha_key table<integer>
--- @param chacha_counter integer
--- @param hmac_key string
local function create_session(id, chacha_key, chacha_counter, hmac_key)
    --- @class Session
    local session = {
        ["id"] = id,
        ["chacha_key"] = chacha_key,
        ["chacha_counter"] = chacha_counter,
        ["hmac_key"] = hmac_key,
        ["last_active"] = utils.time(),
        ["user"] = nil, -- or string
    }
    sessions[id] = session
end

--- @TODO: store data in a file and reload instead.
--- Note: this WILL overwrite if user has the same name.
--- @param username string
--- @param password string
local function create_user(username, password)
    local salt = crypto.generate_salt(8)
    local password_hash = crypto.sha256_hash(password .. salt)
    --- @class User
    local user = {
        ["username"] = username,
        ["password_hash"] = password_hash,
        ["salt"] = salt,
        ["elo"] = elo_system.STARTING_ELO,
    }
    users[username] = user
end

--- @param user User
--- @return string
local function serialise_user(user)
    local parts = {}
    for _, field in pairs(USER_FIELDS) do
        local val = tostring(user[field])
        table.insert(parts, crypto.base64_encode(val))
    end
    return table.concat(parts, ",")
end

local function unserialise_user(str)
    local usr = {}
    local strings = utils.split(str, ",")
    for i, field in ipairs(USER_FIELDS) do
        usr[field] = crypto.base64_decode(strings[i])
    end
    usr["elo"] = tonumber(usr["elo"])
    return usr
end

--- @param message boolean|number|string|table
--- @param recipient string
--- @param encrypt boolean?
local function send_packet(message, recipient, encrypt)
    local packet = {
        ["id"] = MY_ID,
        ["time"] = utils.time(),
        ["message"] = message,
        ["recipient"] = recipient,
    }
    if encrypt then
        local chacha_key = sessions[recipient]["chacha_key"]
        local chacha_counter = sessions[recipient]["chacha_counter"]
        local hmac_key = sessions[recipient]["hmac_key"]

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

--- Filters out the low hanging fruit.
local function initial_packet_check(packet)
    if type(packet) ~= "table" then return end
    if type(packet["id"]) ~= "string" then return end
    if type(packet["time"]) ~= "number" then return end
    if packet["message"] == nil then return end
    -- With the current architecture, server only talks to clients.
    if not string.find(packet["id"], CLIENT_ID_PREFIX) then return end
    if math.abs(packet["time"] - utils.time()) > MAX_PACKET_TIME_DEVIATION then return end
    -- First time I needed XOR, in like forever. 💀
    if (type(packet["hmac"]) ~= "string") ~= (type(packet["nonce"]) ~= "table") then return end
    return true
end

local function process_ping(packet)
    if packet["message"]["message_type"] == MSG_TYPE.PING then
        send_packet(create_message(MSG_TYPE.PONG), packet["id"], false); return
    end
    return true
end

local function handshake_check(packet)
    local message = packet["message"]
    local message_type = packet["message"]["message_type"]
    local client_id = packet["id"]
    if message_type == MSG_TYPE.HANDSHAKE_REQUEST then
        local client_public_key = message["public_key"]
        if type(client_public_key) ~= "number" then
            send_packet(create_message(MSG_TYPE.HANDSHAKE_FAILURE), client_id, false); return
        end
        local private_key = crypto.dfh_generate_private_key()
        local salt = crypto.generate_salt(16)
        local opk = crypto.hkdf(crypto.int_to_bytes(
            crypto.dfh_generate_shared_key(private_key, client_public_key)
        ), salt, client_id, 68)
        create_session(
            client_id,
            crypto.bytes_to_chacha_words(string.sub(opk, 1, 32), 32),
            table.unpack(crypto.bytes_to_chacha_words(string.sub(opk, 33, 36), 4)),
            string.sub(opk, 37, 68)
        )
        send_packet(create_message(MSG_TYPE.HANDSHAKE_RESPONSE, {
            ["public_key"] = crypto.dfh_generate_public_key(private_key),
            ["salt"] = salt
        }), client_id, false)
        return
    end
    if not sessions[packet["id"]] then
        send_packet(create_message(MSG_TYPE.HANDSHAKE_REQUIRED), packet["id"], false); return
    end
    return true
end

local function encrypted_packet_check(packet)
    if #packet["hmac"] ~= 32 then return end
    if #packet["nonce"] ~= 3 then return end
    -- This dogshit is required because identical table order is not guaranteed.
    -- Fucking unordered table hash keys.
    local hmac_data = packet["id"] .. packet["time"] ..
        packet["message"] .. textutils.serialise(packet["nonce"])

    local chacha_key = sessions[packet["id"]]["chacha_key"]
    local chacha_counter = sessions[packet["id"]]["chacha_counter"]
    local hmac_key = sessions[packet["id"]]["hmac_key"]

    local computed_hmac = crypto.hmac_sha256(hmac_key, hmac_data)
    if packet["hmac"] ~= computed_hmac then return end
    packet["message"] = textutils.unserialise(crypto.chacha8_encrypt(
        chacha_key,
        chacha_counter,
        packet["nonce"], packet["message"]
    ))
    if packet["message"] == nil then return end -- In case unserialisation fails.
    packet["was_encrypted"] = true              -- Handy for processing later.
    return true
end

local function process_packet(packet)
    local client_id = packet["id"]
    local message = packet["message"]
    local message_type = packet["message"]["message_type"]

    -- Make sure active clients stay connected.
    sessions[packet["id"]]["last_active"] = utils.time()

    -- Registering and logging in are slightly different. Keep them separate to allow for
    -- a possible future captcha system to prevent account registry spam.
    if message_type == MSG_TYPE.REGISTER_REQUEST then
        local nm, pw = message["username"], message["password"]
        --- @TODO: validity check should be a function; block some characters like
        --- any escape character, weird bytes and especially commas. Maybe just whitelist some
        --- very common alphanumeric characters instead?
        local is_valid = type(nm) == "string" and type(pw) == "string" and users[nm] == nil
        create_user(nm, pw)
        send_packet(create_message(
            is_valid and MSG_TYPE.REGISTER_SUCCESS or MSG_TYPE.REGISTER_FAILURE
        ), client_id, true)
        return
    end
    if message_type == MSG_TYPE.LOGIN_REQUEST then
        local nm, pw = message["username"], message["password"]
        local is_valid = users[nm]
            and type(nm) == "string"
            and type(pw) == "string"
            and users[nm]["password_hash"] == crypto.sha256_hash(pw .. users[nm]["salt"])
        if not is_valid then
            send_packet(create_message(MSG_TYPE.LOGIN_FAILURE), client_id, true); return
        end
        sessions[client_id]["user"] = nm
        send_packet(create_message(MSG_TYPE.LOGIN_SUCCESS), client_id, true)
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

        if not initial_packet_check(incoming_packet) then goto continue end
        if not process_ping(incoming_packet) then goto continue end
        if not handshake_check(incoming_packet) then goto continue end
        if not encrypted_packet_check(incoming_packet) then goto continue end
        process_packet(incoming_packet)
        ::continue::
    end
end

local function main()
    while true do
        for cli, session in pairs(sessions) do
            -- Remove inactive sessions.
            if utils.time() - session["last_active"] > SESSION_EXPIRATION_TIME then
                sessions[cli] = nil
            end
        end
        os.sleep(0.05)
    end
end

-- for i = 1, 100, 1 do
--     create_user("Test_user", "1234")
--     create_user("Test_user2", "12345")
--     create_user("Test_user3", "1")
--     create_user("Test_user6", "243f,mdfnndfmdkj1")
--     term.clear()
--     print("Before:")
--     pretty.pretty_print(users)

--     local file = fs.open(USERDATA_PATH, "w")
--     for _, usr in pairs(users) do
--         file.write(serialise_user(usr) .. "\n")
--     end
--     file.close()

--     print("After:")
--     local loaded_users = {}
--     local file = fs.open(USERDATA_PATH, "r")

--     while true do
--         local line = file.readLine()
--         if not line then break end
--         local temp_user = unserialise_user(line)
--         loaded_users[temp_user["username"]] = temp_user
--     end

--     file.close()

--     pretty.pretty_print(loaded_users)

--     local r = utils.compare_tables(users, loaded_users)
--     print("Is equal:", r, i)

--     if r == false then break end
-- end

parallel.waitForAll(message_handler, main)

--- @TODO: use the settings api, because we're encoding the values 1 by 1 anyway. So instead of 
--- encode(v), encode(v), ... \n encode(v), encode(v),...
--- we do
--- {
--- 	k1 = encode(v),
---		...
--- },
--- ...
--- @TODO: Unify the server and client messaging code, work out the recipient system. !!!
--- @TODO: How do I adapt this to multiple games at the same time?
--- @TODO: Test if messaging system works with multiple clients at once. Otherwise, we might
--- need more modems or send a singular big packet.
