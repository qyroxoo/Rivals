--[[
    Nexus | Rivals — Obsidian UI Edition
    Brand: Nexus | Rivals | Nexus
    UI framework: Obsidian (https://github.com/deividcomsono/Obsidian)

    Loadstring:
        loadstring(game:HttpGet("https://raw.githubusercontent.com/qyroxoo/Rivals/main/nexus.lua"))()
]]

local OBSIDIAN_URL = "https://raw.githubusercontent.com/deividcomsono/Obsidian/main/Library.lua"
local SOURCE_URL = "https://raw.githubusercontent.com/qyroxoo/Rivals/main/main.txt"
local VERSION = "1.0.0"

local function fail(message)
    error("[Nexus] " .. tostring(message), 0)
end

local function replaceAll(text, from, to)
    local out, init = {}, 1
    while true do
        local a, b = text:find(from, init, true)
        if a == nil then
            table.insert(out, text:sub(init))
            break
        end
        table.insert(out, text:sub(init, a - 1))
        table.insert(out, to)
        init = b + 1
    end
    return table.concat(out)
end

-- 0. Download and unpack the Nexus -> Obsidian adapter (chunked base64 + zlib)
local DATA_URLS = {
    "https://raw.githubusercontent.com/qyroxoo/Rivals/main/nexus_p1.txt",
    "https://raw.githubusercontent.com/qyroxoo/Rivals/main/nexus_p2.txt",
    "https://raw.githubusercontent.com/qyroxoo/Rivals/main/nexus_p3.txt",
    "https://raw.githubusercontent.com/qyroxoo/Rivals/main/nexus_p4.txt",
}
local dataParts = {}
for i, url in ipairs(DATA_URLS) do
    local okChunk, chunk = pcall(function()
        return game:HttpGet(url)
    end)
    if not okChunk or type(chunk) ~= "string" or #chunk < 100 then
        fail("Could not download the Nexus UI data chunk " .. i .. ": " .. tostring(chunk))
    end
    dataParts[i] = chunk
end
local PACKED = table.concat(dataParts)

-- Base64 decoder + inflate test harness (appended payload comes from compress_test.py).
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64V = {}
for i = 1, #B64 do B64V[string.byte(B64, i)] = i - 1 end

local function b64decode(s)
    local out, n, acc, cnt = {}, 0, 0, 0
    for i = 1, #s do
        local c = string.byte(s, i)
        local v = B64V[c]
        if v ~= nil then
            acc = bit32.bor(bit32.lshift(acc, 6), v)
            cnt += 6
            if cnt >= 8 then
                cnt -= 8
                n += 1
                out[n] = bit32.band(bit32.rshift(acc, cnt), 255)
            end
        end
    end
    local chunks = {}
    local i = 1
    while i <= n do
        local j = i + 2999
        if j > n then j = n end
        chunks[#chunks + 1] = string.char(table.unpack(out, i, j))
        i = j + 1
    end
    return table.concat(chunks)
end

-- Minimal pure-Luau DEFLATE (zlib) decoder for the Nexus loader.
local function nexusInflate(payload)
    -- Skip the 2-byte zlib header; the 4-byte Adler-32 trailer is never reached.
    local State = { pos = 3, buf = 0, cnt = 0 }
    local function bits(n)
        if n == 0 then return 0 end
        while State.cnt < n do
            local b = string.byte(payload, State.pos) or 0
            State.pos += 1
            State.buf = bit32.bor(State.buf, bit32.lshift(b, State.cnt))
            State.cnt += 8
        end
        local v = bit32.band(State.buf, bit32.lshift(1, n) - 1)
        State.buf = bit32.rshift(State.buf, n)
        State.cnt -= n
        return v
    end

    local function buildTree(lens, count)
        local maxLen = 0
        local blCount = {}
        for len = 0, 15 do blCount[len] = 0 end
        for i = 1, count do
            local l = lens[i]
            if l > 0 then
                blCount[l] += 1
                if l > maxLen then maxLen = l end
            end
        end
        local nextCode = {}
        local code = 0
        for len = 1, maxLen do
            code = bit32.lshift(code + blCount[len - 1], 1)
            nextCode[len] = code
        end
        local map = {}
        for sym = 1, count do
            local l = lens[sym]
            if l > 0 then
                local c = nextCode[l]
                nextCode[l] += 1
                local row = map[l]
                if row == nil then
                    row = {}
                    map[l] = row
                end
                row[c] = sym - 1
            end
        end
        return { max = maxLen, map = map }
    end

    local function decodeSym(tree)
        local code = 0
        for len = 1, tree.max do
            code = bit32.bor(bit32.lshift(code, 1), bits(1))
            local row = tree.map[len]
            if row ~= nil then
                local s = row[code]
                if s ~= nil then return s end
            end
        end
        error("bad huffman code")
    end

    local FIXED_LIT, FIXED_DIST
    do
        local litLens, distLens = {}, {}
        for i = 1, 288 do
            if i <= 144 then litLens[i] = 8
            elseif i <= 256 then litLens[i] = 9
            elseif i <= 280 then litLens[i] = 7
            else litLens[i] = 8 end
        end
        for i = 1, 32 do distLens[i] = 5 end
        FIXED_LIT = buildTree(litLens, 288)
        FIXED_DIST = buildTree(distLens, 32)
    end

    local LEN_BASE = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 }
    local LEN_EXTRA = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
    local DIST_BASE = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 }
    local DIST_EXTRA = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
    local CL_ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

    local out = {}
    local outLen = 0

    while true do
        local last = bits(1)
        local btype = bits(2)
        if btype == 0 then
            State.buf = 0
            State.cnt = 0
            local p = State.pos
            local len = (string.byte(payload, p) or 0) + (string.byte(payload, p + 1) or 0) * 256
            State.pos = p + 4
            for _ = 1, len do
                outLen += 1
                out[outLen] = string.byte(payload, State.pos) or 0
                State.pos += 1
            end
        elseif btype == 1 or btype == 2 then
            local litTree, distTree
            if btype == 1 then
                litTree, distTree = FIXED_LIT, FIXED_DIST
            else
                local hlit = bits(5) + 257
                local hdist = bits(5) + 1
                local hclen = bits(4) + 4
                local clLens = {}
                for i = 1, 19 do clLens[i] = 0 end
                for i = 1, hclen do clLens[CL_ORDER[i] + 1] = bits(3) end
                local clTree = buildTree(clLens, 19)
                local lens = {}
                local total = hlit + hdist
                local i = 0
                while i < total do
                    local sym = decodeSym(clTree)
                    if sym < 16 then
                        i += 1
                        lens[i] = sym
                    elseif sym == 16 then
                        local prev = lens[i]
                        if prev == nil then error("bad repeat") end
                        local rep = 3 + bits(2)
                        for _ = 1, rep do i += 1; lens[i] = prev end
                    elseif sym == 17 then
                        local rep = 3 + bits(3)
                        for _ = 1, rep do i += 1; lens[i] = 0 end
                    else
                        local rep = 11 + bits(7)
                        for _ = 1, rep do i += 1; lens[i] = 0 end
                    end
                end
                litTree = buildTree(lens, hlit)
                local distLens = {}
                for d = 1, hdist do distLens[d] = lens[hlit + d] or 0 end
                distTree = buildTree(distLens, hdist)
            end
            while true do
                local sym = decodeSym(litTree)
                if sym < 256 then
                    outLen += 1
                    out[outLen] = sym
                elseif sym == 256 then
                    break
                else
                    local idx = sym - 256
                    if idx < 1 or idx > 29 then error("bad length symbol") end
                    local len = LEN_BASE[idx] + bits(LEN_EXTRA[idx])
                    local dsym = decodeSym(distTree)
                    if dsym < 0 or dsym > 29 then error("bad distance symbol") end
                    local dist = DIST_BASE[dsym + 1] + bits(DIST_EXTRA[dsym + 1])
                    if dist > outLen then error("bad distance") end
                    local src = outLen - dist + 1
                    for k = 0, len - 1 do
                        outLen += 1
                        out[outLen] = out[src + k]
                    end
                end
            end
        else
            error("bad block type")
        end
        if last == 1 then break end
    end

    local chunks = {}
    local i = 1
    while i <= outLen do
        local j = i + 2999
        if j > outLen then j = outLen end
        chunks[#chunks + 1] = string.char(table.unpack(out, i, j))
        i = j + 1
    end
    return table.concat(chunks)
end

local okUnpack, ADAPTER = pcall(function()
    return nexusInflate(b64decode(PACKED))
end)
if not okUnpack or type(ADAPTER) ~= "string" or #ADAPTER < 10000 then
    fail("Nexus adapter could not be unpacked: " .. tostring(ADAPTER))
end

-- 1. Load the Obsidian UI library
local okObsidian, Obsidian = pcall(function()
    local factory = loadstring(game:HttpGet(OBSIDIAN_URL))
    if type(factory) ~= "function" then return nil end
    return factory()
end)
if not okObsidian or Obsidian == nil then
    fail("Could not load the Obsidian UI library: " .. tostring(Obsidian))
end
getgenv().NexusObsidian = Obsidian

-- 2. Download the Nexus source
local okSource, src = pcall(function()
    return game:HttpGet(SOURCE_URL)
end)
if not okSource or type(src) ~= "string" or #src < 100000 then
    fail("Could not download the Nexus source: " .. tostring(src))
end

-- 3. Rebrand everything to Nexus
src = replaceAll(src, "KiciaHook", "Nexus")
src = replaceAll(src, "Kicia Rebuild", "Nexus")
src = replaceAll(src, "KiciaRebuild", "NexusRebuild")
src = replaceAll(src, "kiciarebuild", "nexus")

-- 4. Nexus colour palette (replaces the old default theme palette)
local NEW_THEME = "Theme={Accent=Color3.fromRGB(139,92,246),Outline=Color3.fromRGB(44,45,66),Background=Color3.fromRGB(9,10,16),ElementBackground=Color3.fromRGB(17,18,28),TabButtonSelected=Color3.fromRGB(58,44,102),Unselected=Color3.fromRGB(120,118,145),TextColor=Color3.fromRGB(232,232,244),ToggleCircleUnselected=Color3.fromRGB(120,110,160),ToggleBackgroundUnselected=Color3.fromRGB(26,26,40)}"
local themeStart = src:find("Theme={Accent=Color3.fromRGB(154,213,222)", 1, true)
if themeStart ~= nil then
    local themeClose = src:find("}", themeStart, true)
    if themeClose ~= nil then
        src = src:sub(1, themeStart - 1) .. NEW_THEME .. src:sub(themeClose + 1)
    end
else
    warn("[Nexus] Default theme palette not found, keeping the stored theme")
end

-- 5. Inject the Nexus Obsidian adapter just before the boot call
local BOOT_CALL = "tbl17.j1()(boot)"
local injectPos = nil
local cursor = 1
while true do
    local a, b = src:find(BOOT_CALL, cursor, true)
    if a == nil then break end
    injectPos = a
    cursor = b + 1
end
if injectPos == nil then
    fail("Boot call not found in the Nexus source")
end

local patched = src:sub(1, injectPos - 1) .. "\n" .. ADAPTER .. "\n" .. src:sub(injectPos)

-- 6. Compile and run
local chunk, compileErr = loadstring(patched, "@Nexus")
if type(chunk) ~= "function" then
    fail("Nexus failed to compile: " .. tostring(compileErr))
end

local okRun, runErr = pcall(chunk)
if not okRun then
    fail("Nexus failed to start: " .. tostring(runErr))
end

getgenv().NexusVersion = VERSION
getgenv().NexusUnload = function()
    local current = getgenv().NexusRebuild
    if current ~= nil and current.Unload ~= nil then
        pcall(current.Unload)
    end
end
