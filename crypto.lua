-- Written by Ton (more like AI 💀), with love. Feel free to modify, consider this under the MIT license.

--[[
    SHITTY CRYPTOGRAPHY MODULE

    Can we use proper cryptography?
    No, we have cryptography at home.
    'Cryptography' at home:

    Features:
    - Shitty entropy source
    - Shitty salt generator
    - ChaCha8
    - Diffie-Hellman
    - SHA-256
    - HMAC-SHA256
    - HKDF
    - Base64 encode/decode
]]

local crypto = {}

--- @TODO: Fix this tiny 24-bit safe prime number; it can be cracked within 3 milliseconds...
--- But the issue of integer overflow needs to be solved in order to do that.
local DFH_P = 14914247 -- prime
local DFH_G = 2        -- generator
local SHA256_H = {
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
}
local SHA256_K = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5,
    0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
    0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
    0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
    0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
    0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
}
local BASE64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

--[[ UTILITY FUNCTIONS ]]

local function add32(x, y, ...)
    -- Ensure result stays 32-bit.
    local s = (x + y) % 0x100000000
    if ... then return add32(s, ...) end
    return s
end

-- n-bit left rotation (towards the high bits)
local function rotl32(x, n)
    n = n % 32
    return bit32.bor(bit32.lshift(x, n), bit32.rshift(x, 32 - n))
end

local function rotr32(x, n) return bit32.bor(bit32.rshift(x, n), bit32.lshift(x, 32 - n)) end

local function hex_to_bin(hex)
    return (hex:gsub('..', function(cc) return string.char(tonumber(cc, 16)) end))
end

local function bin_to_hex(bin)
    return (bin:gsub('.', function(c) return string.format('%02x', c:byte()) end))
end

--- Converts an integer into bytes. Can be in big endian or little endian.
--- @param n integer Non-negative
--- @param little_endian boolean?
--- @return string byte_string
function crypto.int_to_bytes(n, little_endian)
    local bytes = {}
    while n > 0 do
        table.insert(bytes, little_endian and 1 or #bytes + 1, string.char(n % 256))
        n = math.floor(n / 256)
    end
    return table.concat(bytes)
end

--[[ IMPLEMENTATION: Shitty random generators ]]

--- Usage: `math.randomseed(crypto.collect_entropy())`
--- @return number entropy
function crypto.collect_entropy()
    return bit32.bxor(
        os.time(),
        os.epoch("utc"),
        bit32.bxor(math.floor(os.clock() * 1e6), 0xAAAAAAAA)
    )
end

--- @param length integer 1 char = 1 byte
--- @return string byte_string
function crypto.generate_salt(length)
    local s = {}
    for i = 1, length do s[i] = string.char(math.random(0, 255)) end
    return table.concat(s)
end

--[[ IMPLEMENTATION: ChaCha8 Cipher ]]

--- From: https://pastebin.com/GPzf9JSa <br>
--- By: Anavrins <br>
--- I genuinely have no clue what is going on here.
local function chacha_serialise(state)
    local r = {} -- Byte array
    for i = 1, 16 do
        r[#r + 1] = bit32.band(state[i], 0xFF)
        r[#r + 1] = bit32.band(bit32.arshift(state[i], 8), 0xFF)
        r[#r + 1] = bit32.band(bit32.arshift(state[i], 16), 0xFF)
        r[#r + 1] = bit32.band(bit32.arshift(state[i], 24), 0xFF)
    end
    return r
end

local function chacha_quarter_round(a, b, c, d)
    -- 1
    a = add32(a, b)      -- a += b
    d = bit32.bxor(d, a) -- d ^= a
    d = rotl32(d, 16)    -- d <<<= 16
    -- 2
    c = add32(c, d)      -- c += d
    b = bit32.bxor(b, c) -- b ^= c
    b = rotl32(b, 12)    -- b <<<= 12
    -- 3
    a = add32(a, b)      -- a += b
    d = bit32.bxor(d, a) -- d ^= a
    d = rotl32(d, 8)     -- d <<<= 8
    -- 4
    c = add32(c, d)      -- c += d
    b = bit32.bxor(b, c) -- b ^= c
    b = rotl32(b, 7)     -- b <<<= 7

    return a, b, c, d
end

local function chacha_inner_block(s)
    -- s = state
    s[1], s[5], s[9], s[13] = chacha_quarter_round(s[1], s[5], s[9], s[13])
    s[2], s[6], s[10], s[14] = chacha_quarter_round(s[2], s[6], s[10], s[14])
    s[3], s[7], s[11], s[15] = chacha_quarter_round(s[3], s[7], s[11], s[15])
    s[4], s[8], s[12], s[16] = chacha_quarter_round(s[4], s[8], s[12], s[16])
    s[1], s[6], s[11], s[16] = chacha_quarter_round(s[1], s[6], s[11], s[16])
    s[2], s[7], s[12], s[13] = chacha_quarter_round(s[2], s[7], s[12], s[13])
    s[3], s[8], s[9], s[14] = chacha_quarter_round(s[3], s[8], s[9], s[14])
    s[4], s[5], s[10], s[15] = chacha_quarter_round(s[4], s[5], s[10], s[15])

    return s
end

local function chacha_block(key, counter, nonce)
    -- Initialise state
    local state = {
        0x61707865, 0x3320646e, 0x79622d32, 0x6b206574, -- constants
        key[1], key[2], key[3], key[4],                 -- key (8 words)
        key[5], key[6], key[7], key[8],
        counter,                                        -- block counter
        nonce[1], nonce[2], nonce[3]                    -- nonce (3 words)
    }

    local working_state = { table.unpack(state) }

    -- 10 iterations = 20 rounds
    -- We do 8 rounds because we're using this for a
    -- goddamn block game. ChaCha8 is good enough™️
    for _ = 1, 4 do working_state = chacha_inner_block(working_state) end

    -- Add the working state to the state
    for i = 1, 16 do state[i] = add32(state[i], working_state[i]) end

    return chacha_serialise(state)
end

--- I don't know what the fuck I'm doing. So. Much. Jargon.
--- See: https://datatracker.ietf.org/doc/html/rfc7539
--- @param key table<integer> 256-bit (32 bytes)
--- @param counter integer 32-bit (4 bytes)
--- @param nonce table<integer> 96-bit (12 bytes)
--- @param plaintext string
--- @return string ciphertext
function crypto.chacha8_encrypt(key, counter, nonce, plaintext)
    local key_stream, block
    local encr_msg = {}

    for i = 0, math.floor(#plaintext / 64) - 1 do
        key_stream = chacha_block(key, counter + i, nonce)
        block = { string.byte(plaintext, i * 64 + 1, i * 64 + 64) }
        for j = 1, #block do encr_msg[#encr_msg + 1] = bit32.bxor(block[j], key_stream[j]) end
    end

    if #plaintext % 64 ~= 0 then
        local i = math.floor(#plaintext / 64)
        key_stream = chacha_block(key, counter + i, nonce)
        block = { string.byte(plaintext, i * 64 + 1, #plaintext) }
        for j = 1, #block do encr_msg[#encr_msg + 1] = bit32.bxor(block[j], key_stream[j]) end
    end

    return string.char(table.unpack(encr_msg))
end

--- Converts raw bytes into a suitable key/nonce for chacha8_encrypt(...)
--- @param byte_string string
--- @param len integer Expected length in bytes, must be divisible by 4.
--- @return table<integer> words Table of 4-byte words in little-endian format.
function crypto.bytes_to_chacha_words(byte_string, len)
    assert(#byte_string == len, "\"" .. byte_string .. "\" is not " .. len .. " bytes!")
    assert(len % 4 == 0, "Byte length is not is not divisible by 4.")
    local words = {}
    for i = 1, #byte_string, 4 do
        local b1, b2, b3, b4 = string.byte(byte_string, i, i + 4)
        table.insert(words, b1 + bit32.lshift(b2, 8) + bit32.lshift(b3, 16) + bit32.lshift(b4, 24))
    end
    return words
end

--[[ (not) IMPLEMENTATION: Poly1305 ]]

local function poly1305_generate_key(key, nonce)
    return { string.byte(string.char(table.unpack(chacha_block(key, 0, nonce))), 1, 32) }
end

local function poly1305_clamp_key(r)
    -- Clear top 4 bits
    r[4]  = bit32.band(r[4], 0x0F)
    r[8]  = bit32.band(r[8], 0x0F)
    r[12] = bit32.band(r[12], 0x0F)
    r[16] = bit32.band(r[16], 0x0F)
    -- Clear bottom 2 bits
    r[5]  = bit32.band(r[5], 0xFC)
    r[9]  = bit32.band(r[9], 0xFC)
    r[13] = bit32.band(r[13], 0xFC)
    return r
end

local function poly1305_mac(msg, key)
    return error("I give up!")
end

--[[ IMPLEMENTATION: Diffie-Hellman key exchange helper functions ]]

-- https://en.wikipedia.org/wiki/Modular_exponentiation#Pseudocode
local function mod_pow(b, e, m)
    if m == 1 then return 0 end
    local r = 1
    b = b % m
    while e > 0 do
        if e % 2 == 1 then r = (r * b) % m end
        b = (b * b) % m
        e = math.floor(e / 2) -- e = e >> 1
    end
    return r
end

--- @return integer
function crypto.dfh_generate_private_key() return math.random(2, DFH_P - 2) end

--- @param ur_priv_k integer
--- @return integer
function crypto.dfh_generate_public_key(ur_priv_k) return mod_pow(DFH_G, ur_priv_k, DFH_P) end

--- @param ur_priv_k integer
--- @param their_pub_k integer
--- @return integer
function crypto.dfh_generate_shared_key(ur_priv_k, their_pub_k) return mod_pow(their_pub_k, ur_priv_k, DFH_P) end

--[[ IMPLEMENTATION: SHA-256 hash function ]]

-- ROTR^7(x) ⊕ ROTR^18(x) ⊕ SHR^3(x)
local function sigma_0(x) return bit32.bxor(rotr32(x, 7), rotr32(x, 18), bit32.rshift(x, 3)) end
-- ROTR^17(x) ⊕ ROTR^19(x) ⊕ SHR^10(x)
local function sigma_1(x) return bit32.bxor(rotr32(x, 17), rotr32(x, 19), bit32.rshift(x, 10)) end
-- ROTR^2(x) ⊕ ROTR^13(x) ⊕ ROTR^22(x)
local function SIGMA_0(x) return bit32.bxor(rotr32(x, 2), rotr32(x, 13), rotr32(x, 22)) end
-- ROTR^6(x) ⊕ ROTR^11(x) ⊕ ROTR^25(x)
local function SIGMA_1(x) return bit32.bxor(rotr32(x, 6), rotr32(x, 11), rotr32(x, 25)) end
-- (x ∧ y) ⊕ (¬x ∧ z)
local function choose(x, y, z) return bit32.bxor(bit32.band(x, y), bit32.band(bit32.bnot(x), z)) end
-- (x ∧ y) ⊕ (x ∧ z) ⊕ (y ∧ z)
local function major(x, y, z) return bit32.bxor(bit32.band(x, y), bit32.band(x, z), bit32.band(y, z)) end

--- ### Dumbed down code/explanation:
--- Output text format:
--- <br> `[original text] + [a single 1 bit] + [zero padding] + [original text length in bytes]`
--- <br> SHA-256 works on 512-bit chunks, so the output text must be rounded up to the nearest
--- multiple of 512 bits, hence the zero padding.
--- ```lua
--- -- Single '1' bit (0x80 in hex, binary 10000000)
--- local one_bit = "\x80"
--- -- Length in bits; strings are 8-bit
--- local len_bits = #text * 8
--- -- Pack the length in bits as an 8-byte big-endian integer.
--- local len_bytes = string.pack(">I8", len_bits)
--- -- We need to figure out how many zeros to pad. Remember, strings are 8-bits/1 byte.
--- -- - +1 byte for the 1-bit.
--- -- - +8 bytes for the 64-bit length field.
--- -- - %64 to round up to the nearest 512-bit (8 * 64 bytes) size.
--- local padding = string.rep("\0", (-(#text + 1 + 8)) % 64)
--- -- Final output
--- local result = text .. one_bit .. padding .. len_bytes
--- ```
--- @param text string
--- @return string
local function sha256_preprocess(text)
    return text .. "\x80" .. string.rep("\0", (-(#text + 9)) % 64) .. string.pack(">I8", #text * 8)
end

local function sha256_process_chunk(chunk, _H)
    -- Prepare message schedule by expanding, 512-bit -> 64 x 32 = 2048 bit data.
    local w = {}
    -- w_0...w_15 = m_0...m_15
    for t = 0, 15 do
        w[t] = string.unpack(">I4", chunk, t * 4 + 1)
    end
    -- w_t = σ_1(w_t-2) + w_t-7 + σ_0(w_t-15) + w_t-16
    for t = 16, 63 do
        w[t] = add32(sigma_1(w[t - 2]), w[t - 7], sigma_0(w[t - 15]), w[t - 16])
    end
    -- Initialise the 8 working variables.
    local a, b, c, d = _H[1], _H[2], _H[3], _H[4]
    local e, f, g, h = _H[5], _H[6], _H[7], _H[8]
    for t = 0, 63 do
        -- K[t + 1] because K is 1-indexed, while w isn't.
        local T1 = add32(h, SIGMA_1(e), choose(e, f, g), SHA256_K[t + 1], w[t])
        local T2 = add32(SIGMA_0(a), major(a, b, c))
        h = g
        g = f
        f = e
        e = add32(d, T1)
        d = c
        c = b
        b = a
        a = add32(T1, T2)
    end
    -- Compute i-th intermediate hash
    _H[1] = add32(_H[1], a)
    _H[2] = add32(_H[2], b)
    _H[3] = add32(_H[3], c)
    _H[4] = add32(_H[4], d)
    _H[5] = add32(_H[5], e)
    _H[6] = add32(_H[6], f)
    _H[7] = add32(_H[7], g)
    _H[8] = add32(_H[8], h)
end

--- Explainer video (I still don't understand):
--- https://youtu.be/orIgy2MjqrA?si=C_NlNcTu7measP9O
--- <br>
--- Standard specification:
--- https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.180-4.pdf
--- @param text string
--- @return string byte_string
function crypto.sha256_hash(text)
    local padded_text = sha256_preprocess(text)
    local H_copy = { unpack(SHA256_H) }

    for i = 1, #padded_text, 64 do sha256_process_chunk(padded_text:sub(i, i + 63), H_copy) end

    local result = ""
    for i = 1, 8 do
        local word = H_copy[i]
        result = result ..
            string.char(
                bit32.extract(word, 24, 8),
                bit32.extract(word, 16, 8),
                bit32.extract(word, 8, 8),
                bit32.extract(word, 0, 8)
            )
    end
    return result
end

--[[ IMPLEMENTATION: HMAC-SHA-256 ]]

local function xor_strings(x, y)
    local result = {}
    for i = 1, math.min(#x, #y) do
        result[i] = string.char(bit32.bxor(x:byte(i), y:byte(i)))
    end
    return table.concat(result)
end

--- ⚠️ Don't forget: encrypt THEN MAC ⚠️ <br>
--- HMAC(K, m) = H((K ⊕ opad) || H((K ⊕ ipad) || m))
--- @param key string byte_string
--- @param msg string
--- @return string byte_string
function crypto.hmac_sha256(key, msg)
    local block_size = 64
    if #key > block_size then key = crypto.sha256_hash(key) end
    if #key < block_size then key = key .. string.rep('\0', block_size - #key) end

    local opad = string.rep('\x5c', block_size)
    local ipad = string.rep('\x36', block_size)

    local inner = xor_strings(key, ipad) .. msg
    local inner_hash = crypto.sha256_hash(inner)
    local outer = xor_strings(key, opad) .. inner_hash

    return crypto.sha256_hash(outer)
end

--- @param ikm string byte_string
--- @param salt string byte_string
--- @param info string byte_string
--- @param length integer amount of bytes
--- @return string byte_string
function crypto.hkdf(ikm, salt, info, length)
    local hash_length = 32
    if salt == nil or #salt == 0 then salt = string.rep("\0", hash_length) end
    local prk = crypto.hmac_sha256(salt, ikm)
    local t = ""
    local okm = ""
    for i = 1, math.ceil(length / hash_length) do
        t = crypto.hmac_sha256(prk, t .. info .. string.char(i))
        okm = okm .. t
    end
    return okm:sub(1, length)
end

--- Not encryption but where am I going to put this code otherwise ;-;
--- @param str string
--- @return string
function crypto.base64_encode(str)
    local bytes = {}
    for i = 1, #str do bytes[i] = string.byte(str, i) end

    local result = {}
    for i = 1, #bytes, 3 do
        local b1 = bytes[i]
        local b2 = bytes[i + 1]
        local b3 = bytes[i + 2]

        local chunk = (b1 or 0) * 0x10000 + (b2 or 0) * 0x100 + (b3 or 0)

        local c1 = bit32.rshift(chunk, 18) % 64 + 1
        local c2 = bit32.rshift(chunk, 12) % 64 + 1
        local c3 = bit32.rshift(chunk, 6) % 64 + 1
        local c4 = chunk % 64 + 1

        table.insert(result, BASE64_CHARS:sub(c1, c1))
        table.insert(result, BASE64_CHARS:sub(c2, c2))

        if not b2 then
            table.insert(result, '=')
            table.insert(result, '=')
        elseif not b3 then
            table.insert(result, BASE64_CHARS:sub(c3, c3))
            table.insert(result, '=')
        else
            table.insert(result, BASE64_CHARS:sub(c3, c3))
            table.insert(result, BASE64_CHARS:sub(c4, c4))
        end
    end

    return table.concat(result)
end

--- @param str string
--- @return string
function crypto.base64_decode(str)
    local map = {}
    for i = 1, 64 do map[BASE64_CHARS:sub(i, i)] = i - 1 end

    local result = {}
    for i = 1, #str, 4 do
        local s1 = str:sub(i, i)
        local s2 = str:sub(i + 1, i + 1)
        local s3 = str:sub(i + 2, i + 2)
        local s4 = str:sub(i + 3, i + 3)

        local c1 = map[s1] or 0
        local c2 = map[s2] or 0
        local c3 = s3 ~= '=' and (map[s3] or 0) or 0
        local c4 = s4 ~= '=' and (map[s4] or 0) or 0

        local chunk = c1 * 0x40000 + c2 * 0x1000 + c3 * 0x40 + c4

        local b1 = bit32.rshift(chunk, 16) % 0x100
        local b2 = bit32.rshift(chunk, 8) % 0x100
        local b3 = chunk % 0x100

        table.insert(result, string.char(b1))
        if s3 ~= '=' then table.insert(result, string.char(b2)) end
        if s4 ~= '=' then table.insert(result, string.char(b3)) end
    end

    return table.concat(result)
end

--- Test all of the implementations
function crypto.test()
    local function print_status(text, outcome)
        local otc, obc = term.getTextColour(), term.getBackgroundColour()
        local str = text .. " - "

        str = str .. (outcome and "passed" or "failed") .. "!"
        term.setTextColour((outcome and colours.green or colours.red))
        print(str)
        term.setTextColour(otc)
        term.setBackgroundColour(obc)
    end
    -- ChaCha8 test vector inputs
    local cc8_k_1 = {
        0x03020100, 0x07060504, 0x0b0a0908, 0x0f0e0d0c,
        0x13121110, 0x17161514, 0x1b1a1918, 0x1f1e1d1c
    }
    local cc8_nonce_1 = { 0x00000000, 0x4a000000, 0x00000000 }
    local cc8_counter_1 = 1
    local cc8_txt_1 =
    "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
    local cc8_cipher_1 = crypto.chacha8_encrypt(cc8_k_1, cc8_counter_1, cc8_nonce_1, cc8_txt_1)
    local cc8_decrypt_1 = crypto.chacha8_encrypt(cc8_k_1, cc8_counter_1, cc8_nonce_1, cc8_cipher_1)
    print_status("ChaCha8 test #1", cc8_decrypt_1 == cc8_txt_1)
    -- Diffie-Hellman test
    local dfh_prk_a_1 = crypto.dfh_generate_private_key()
    local dfh_pbk_a_1 = crypto.dfh_generate_public_key(dfh_prk_a_1) -- Exchange #1
    local dfh_prk_b_1 = crypto.dfh_generate_private_key()
    local dfh_srk_b_1 = crypto.dfh_generate_shared_key(dfh_prk_b_1, dfh_pbk_a_1)
    local dfh_pbk_b_1 = crypto.dfh_generate_public_key(dfh_prk_b_1) -- Exchange #2
    local dfh_srk_a_1 = crypto.dfh_generate_shared_key(dfh_prk_a_1, dfh_pbk_b_1)
    print_status("Diffie-Hellman test #1", dfh_srk_a_1 == dfh_srk_b_1)
    -- SHA-256 test vector inputs
    local sha_hash_1 = crypto.sha256_hash("abc")
    print_status("SHA-256 test #1",
        bin_to_hex(sha_hash_1) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    )
    local sha_hash_2 = crypto.sha256_hash(
        "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"
    )
    print_status("SHA-256 test #2",
        bin_to_hex(sha_hash_2) == "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1"
    )
    -- HMAC test vector inputs
    local hmac_sha_key_1 = string.rep("\x0b", 20) -- 20 bytes of 0x0b
    local hmac_sha_msg_1 = "Hi There"
    local hmac_sha_1 = crypto.hmac_sha256(hmac_sha_key_1, hmac_sha_msg_1)
    print_status("HMAC-SHA256 test #1",
        bin_to_hex(hmac_sha_1) == "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7"
    )
    -- HKDF test vector inputs
    local hkdf_ikm_1 = string.rep("\x0b", 22)
    local hkdf_salt_1 = "\x00\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c"
    local hkdf_info_1 = "\xf0\xf1\xf2\xf3\xf4\xf5\xf6\xf7\xf8\xf9"
    local hkdf_length_1 = 42
    local hkdf_okm_1 = crypto.hkdf(hkdf_ikm_1, hkdf_salt_1, hkdf_info_1, hkdf_length_1)
    print_status("HKDF test #1",
        bin_to_hex(hkdf_okm_1) == "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865"
    )
    -- Base64 test
    local base64_txt_1 = "Hello, world!"
    local base64_enc_1 = crypto.base64_encode(base64_txt_1)
    local base64_dec_1 = crypto.base64_decode(base64_enc_1)
    print_status("Base64 test #1", base64_dec_1 == base64_txt_1)
end

-- crypto.test()

return crypto
