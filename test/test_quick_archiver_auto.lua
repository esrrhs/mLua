-- Automated, non-interactive regression tests for quick_archiver.
-- Interactive / memory demo: test_quick_archiver.lua (kept as-is).
package.cpath = "../?.so;../build/bin/?.so;../build/bin/?.dylib;" .. package.cpath
package.path = "./?.lua;./test/?.lua;../?.lua;" .. package.path

local t = require "test_assert"
require "mLua"

-- Keep most cases uncompressed; compression is covered in its own case.
_G.quick_archiver_set_lz_threshold(0)

local function nest_tables(depth)
    local root = {}
    local cur = root
    for _ = 2, depth do
        cur.child = {}
        cur = cur.child
    end
    cur.leaf = depth
    return root
end

local function roundtrip(value, msg)
    local bin = _G.quick_archiver_save(value)
    t.assert_type(bin, "string", (msg or "save") .. ": expected binary string")
    t.assert_true(#bin > 0, (msg or "save") .. ": empty binary")
    local loaded = _G.quick_archiver_load(bin)
    t.assert_eq(loaded, value, msg or "roundtrip mismatch")
    return loaded, bin
end

t.case("empty table", function()
    local loaded = roundtrip({}, "empty table")
    t.assert_eq(next(loaded), nil, "empty table should have no keys")
end)

t.case("nested tables and mixed keys", function()
    roundtrip({
        empty = {},
        arr = { 1, 2, 3 },
        hole = { 1, nil, 3 },
        hash = { a = 1, b = { c = 2, d = { e = 3 } } },
        mixed = { 10, 20, named = "x", [100] = "y" },
        [""] = "empty-key",
    }, "nested/mixed")
end)

t.case("primitive types", function()
    -- Integers at the int8/int16/int32/int64 boundaries used by the encoder.
    local ints = {
        0, 1, -1, 127, 128, -128, -129,
        32767, 32768, -32768, -32769,
        2147483647, -2147483648,
        2147483648, -- needs int64
    }
    if math.maxinteger and math.maxinteger >= 9007199254740992 then
        -- Use integer literals; 2^53 would be a float because ^ returns a float.
        ints[#ints + 1] = 9007199254740992
        ints[#ints + 1] = -9007199254740992
    end
    roundtrip({
        ints = ints,
        floats = { 0.1, -0.5, 1.5, 1.0, 3.141592653589793 },
        bools = { true, false, flag = true, off = false },
        strings = {
            "",
            "abc",
            "中文",
            string.char(0, 1, 2, 255, 0),
            "hello\0world",
        },
        shared = { a = "same", b = "same", c = { d = "same" } },
        nil_root_neighbor = { keep = 1 },
    }, "typed fields")

    -- Top-level non-table values are supported by the C API.
    roundtrip(0, "top-level 0")
    roundtrip(42, "top-level int")
    roundtrip(-7, "top-level neg")
    roundtrip(1.25, "top-level float")
    roundtrip(true, "top-level true")
    roundtrip(false, "top-level false")
    roundtrip("", "top-level empty string")
    roundtrip("plain", "top-level string")
    roundtrip(string.char(0, 0, 9), "top-level binary")
    local nil_bin = _G.quick_archiver_save(nil)
    t.assert_type(nil_bin, "string", "top-level nil should save to a payload")
    t.assert_nil(_G.quick_archiver_load(nil_bin), "top-level nil should load as nil")

    if math.type then
        local loaded_int, loaded_float = _G.quick_archiver_load(_G.quick_archiver_save(1)), _G.quick_archiver_load(_G.quick_archiver_save(1.0))
        t.assert_eq(math.type(loaded_int), "integer", "integer 1 type")
        t.assert_eq(math.type(loaded_float), "float", "float 1.0 type")
    end
end)

t.case("binary string length is preserved", function()
    local src = { bin = "A" .. string.char(0, 0, 0) .. "B" }
    local loaded = roundtrip(src, "binary with NULs")
    t.assert_eq(#loaded.bin, #src.bin, "binary length")
    t.assert_eq({ loaded.bin:byte(1, #loaded.bin) }, { src.bin:byte(1, #src.bin) }, "binary bytes")
end)

t.case("array hole roundtrip", function()
    local src = { 1, nil, 2 }
    local loaded = roundtrip(src, "hole array")
    t.assert_eq(loaded[1], 1)
    t.assert_nil(loaded[2])
    t.assert_eq(loaded[3], 2)
    t.assert_eq(#{ loaded[1], loaded[3] }, 2)
end)

t.case("lz4 threshold still roundtrips", function()
    local src = { text = string.rep("mLua-archive-payload-", 40), arr = {} }
    for i = 1, 50 do
        src.arr[i] = "k" .. i
    end
    _G.quick_archiver_set_lz_threshold(16)
    local loaded, bin = roundtrip(src, "lz threshold=16")
    t.assert_eq(loaded.text, src.text)
    -- Compression is opportunistic; only require a usable payload.
    t.assert_true(bin:byte(1) == string.byte("N") or bin:byte(1) == string.byte("Z"),
        "payload magic should be N or Z")
    _G.quick_archiver_set_lz_threshold(0)
end)

t.case("supported depth 32", function()
    roundtrip(nest_tables(32), "depth 32")
end)

t.case("invalid or unsupported input returns nil (no throw)", function()
    local function expect_nil(fn, msg)
        local ok, result = pcall(fn)
        t.assert_true(ok, (msg or "call") .. " should not throw, got: " .. tostring(result))
        t.assert_nil(result, msg)
    end

    expect_nil(function()
        return _G.quick_archiver_load("")
    end, "load empty string")

    expect_nil(function()
        return _G.quick_archiver_load("Xgarbage")
    end, "load unknown magic")

    expect_nil(function()
        return _G.quick_archiver_load("N")
    end, "load truncated uncompressed payload")

    expect_nil(function()
        return _G.quick_archiver_load("Zxxx")
    end, "load invalid lz payload")

    expect_nil(function()
        return _G.quick_archiver_save(function()
        end)
    end, "save function")

    local thread = coroutine.create(function()
    end)
    expect_nil(function()
        return _G.quick_archiver_save(thread)
    end, "save thread")

    -- Depth 100 is well above MAX_TABLE_DEPTH (32). Cycles are not tested;
    -- the encoder has no cycle handling and would hit the same depth limit.
    expect_nil(function()
        return _G.quick_archiver_save(nest_tables(100))
    end, "save over-deep table")
end)

t.case("tiny max buffer does not throw", function()
    -- Restore a large buffer afterwards: the archiver is a process-wide singleton.
    _G.quick_archiver_set_max_buffer_size(64)
    local ok, result = pcall(function()
        return _G.quick_archiver_save({ blob = string.rep("x", 1024) })
    end)
    _G.quick_archiver_set_max_buffer_size(16 * 1024 * 1024)
    t.assert_true(ok, "small buffer should not throw, got: " .. tostring(result))
    t.assert_nil(result, "small buffer save should fail closed")
    -- Confirm the singleton still works after restoring the buffer.
    roundtrip({ ok = true }, "after restore buffer")
end)


t.case("truncated payloads fail closed", function()
    local function expect_nil(payload, msg)
        local ok, result = pcall(_G.quick_archiver_load, payload)
        t.assert_true(ok, (msg or "load") .. " should not throw, got: " .. tostring(result))
        t.assert_nil(result, msg)
    end

    -- Magic only, or magic plus an incomplete value/table header.
    expect_nil("N", "truncated: magic only")
    expect_nil("N" .. string.char(1), "truncated: number without payload")
    expect_nil("N" .. string.char(2 + (8 * 16)), "truncated: int64 without payload")
    expect_nil("N" .. string.char(7), "truncated: hash table without count")
    expect_nil("N" .. string.char(8), "truncated: array table without count")
    expect_nil("Z", "truncated: compressed magic only")

    -- Prefixes of a real saved table should not throw; short ones are incomplete.
    local bin = _G.quick_archiver_save({ a = 1, b = { "x", "y" }, c = true })
    t.assert_true(#bin > 4, "saved payload should have a body")
    for _, n in ipairs({ 1, 2, 3, 4 }) do
        expect_nil(bin:sub(1, n), "truncated saved payload len=" .. n)
    end
end)

t.case("oversized uncompressed payload fails closed", function()
    -- Shrink the singleton buffer, then try to load more data than it can hold.
    local saved = _G.quick_archiver_save({ ok = true, blob = string.rep("q", 200) })
    t.assert_true(#saved > 64, "fixture payload should exceed the tiny buffer")

    local function load_with_tiny_buffer(payload)
        _G.quick_archiver_set_max_buffer_size(64)
        local ok, result = pcall(_G.quick_archiver_load, payload)
        _G.quick_archiver_set_max_buffer_size(16 * 1024 * 1024)
        t.assert_true(ok, "oversized load should not throw, got: " .. tostring(result))
        t.assert_nil(result, "oversized load should fail closed")
    end

    load_with_tiny_buffer(saved)
    -- Explicit uncompressed payload larger than the max buffer (magic + body).
    load_with_tiny_buffer("N" .. string.rep("x", 512))

    -- Singleton must still work after the oversized attempts.
    roundtrip({ ok = true, n = 7 }, "after oversized load")
end)

t.finish()
