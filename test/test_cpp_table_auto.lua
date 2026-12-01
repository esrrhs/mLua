-- Automated, non-interactive regression tests for C++ tables.
-- Interactive benchmark/demo: test_cpp_table.lua (kept as-is).
package.cpath = "../?.so;../build/bin/?.so;../build/bin/?.dylib;" .. package.cpath
package.path = "./?.lua;./test/?.lua;../?.lua;" .. package.path

local t = require "test_assert"
require "mLua"
require "cpp_table_proto"

-- Extra layouts used only by regression tests (not part of the demo proto).
_G.CPP_TABLE_PROTO.TypeCoverage = {
    int64s = { type = "array", key = "int64", tag = 1, size = 9, shared = 1, key_size = 9, key_shared = 0 },
    uint64s = { type = "array", key = "uint64", tag = 2, size = 9, shared = 1, key_size = 9, key_shared = 0 },
    floats = { type = "array", key = "float", tag = 3, size = 9, shared = 1, key_size = 5, key_shared = 0 },
    doubles = { type = "array", key = "double", tag = 4, size = 9, shared = 1, key_size = 9, key_shared = 0 },
    flags = { type = "array", key = "bool", tag = 5, size = 9, shared = 1, key_size = 2, key_shared = 0 },
    -- Missing-key nil behavior depends on the *value* type (uint32), not the key type.
    u32_by_i32 = { type = "map", key = "int32", value = "uint32", tag = 6, size = 9, shared = 1 },
    u32_by_str = { type = "map", key = "string", value = "uint32", tag = 7, size = 9, shared = 1 },
    u32_by_i64 = { type = "map", key = "int64", value = "uint32", tag = 8, size = 9, shared = 1 },
}

_G.cpp_table_load_proto(_G.CPP_TABLE_PROTO)

local function gc()
    -- userdata may need several cycles to release (same as the demo)
    for _ = 1, 10 do
        collectgarbage("collect")
    end
end

local function sample_player()
    return {
        name = "jack",
        score = 100,
        is_vip = true,
        experience = 100.5, -- exactly representable in float32
        items = {
            { id = 100000000001, name = "item1", price = 100 },
            { id = 100000000002, name = "item2", price = 200 },
        },
        labels = { 1, -2, 3, -4, 5 },
        pet = { name = "dog", age = 2, breed = "poodle", weight = 10.5 },
        friends = {
            jack = { name = "jack", age = 20, email = "jack@email.com" },
            tom = { name = "tom", age = 22, email = "tom@email.com" },
        },
        params = { [101] = 100, [102] = 200, [103] = 300 },
        emails = { "a@x.com", "b@x.com" },
    }
end

t.case("sink unknown message errors", function()
    t.assert_error(function()
        _G.cpp_table_sink("NoSuchMessage", { name = "x" })
    end, "cpp table sink error, message NoSuchMessage not exist")
end)

t.case("get/set scalar, nested, array, and map fields", function()
    local player = sample_player()
    local cpptable = _G.cpp_table_sink("Player", player)

    t.assert_eq(cpptable.name, "jack")
    t.assert_eq(cpptable.score, 100)
    t.assert_eq(cpptable.is_vip, true)
    t.assert_eq(cpptable.experience, 100.5)

    cpptable.name = "tom!"
    cpptable.score = 200
    cpptable.is_vip = false
    cpptable.experience = 200.5
    t.assert_eq(cpptable.name, "tom!")
    t.assert_eq(cpptable.score, 200)
    t.assert_eq(cpptable.is_vip, false)
    t.assert_eq(cpptable.experience, 200.5)

    t.assert_eq(cpptable.items[1].name, "item1")
    t.assert_eq(cpptable.items[1].id, 100000000001)
    t.assert_eq(cpptable.items[2].price, 200)
    cpptable.items[1].name = "item3!"
    cpptable.items[2].id = 100000000003
    t.assert_eq(cpptable.items[1].name, "item3!")
    t.assert_eq(cpptable.items[2].id, 100000000003)
    t.assert_nil(cpptable.items[3], "out-of-range array item")

    t.assert_eq(cpptable.labels[1], 1)
    t.assert_eq(cpptable.labels[4], -4)
    cpptable.labels[4] = 4
    t.assert_eq(cpptable.labels[4], 4)
    t.assert_nil(cpptable.labels[100], "out-of-range labels index")

    t.assert_eq(cpptable.pet.name, "dog")
    t.assert_eq(cpptable.pet.weight, 10.5)
    cpptable.pet.name = "cat!"
    cpptable.pet.breed = "bulldog!"
    cpptable.pet.age = 3
    cpptable.pet.weight = 11.5
    t.assert_eq(cpptable.pet.name, "cat!")
    t.assert_eq(cpptable.pet.breed, "bulldog!")
    t.assert_eq(cpptable.pet.age, 3)
    t.assert_eq(cpptable.pet.weight, 11.5)

    t.assert_eq(cpptable.friends.jack.name, "jack")
    t.assert_eq(cpptable.friends["tom"].age, 22)
    cpptable.friends.jack.name = "jacky!"
    cpptable.friends["tom"].age = 23
    t.assert_eq(cpptable.friends.jack.name, "jacky!")
    t.assert_eq(cpptable.friends["tom"].age, 23)
    t.assert_nil(cpptable.friends.nobody, "missing map key")

    t.assert_eq(cpptable.params[101], 100)
    cpptable.params[101] = 101
    t.assert_eq(cpptable.params[101], 101)
    t.assert_nil(cpptable.params[999], "missing int map key")

    t.assert_eq(cpptable.emails[1], "a@x.com")
    cpptable.emails[2] = "c@x.com"
    t.assert_eq(cpptable.emails[2], "c@x.com")

    -- Replace a nested message and an array from a plain Lua table.
    cpptable.pet = { name = "bird", age = 1, breed = "parrot", weight = 0.5 }
    t.assert_eq(cpptable.pet.name, "bird")
    t.assert_eq(cpptable.pet.weight, 0.5)
    cpptable.labels = { 9, 8, 7 }
    t.assert_eq(cpptable.labels[1], 9)
    t.assert_eq(cpptable.labels[3], 7)
    t.assert_nil(cpptable.labels[4])

    cpptable = nil
    gc()
end)

t.case("unset fields are nil; empty arrays iterate empty", function()
    local cpptable = _G.cpp_table_sink("Player", { name = "only" })
    t.assert_eq(cpptable.name, "only")
    t.assert_nil(cpptable.score)
    t.assert_nil(cpptable.is_vip)
    t.assert_nil(cpptable.pet)
    t.assert_nil(cpptable.items)
    -- Empty array field after assignment
    cpptable.labels = {}
    local count = 0
    for _ in ipairs(cpptable.labels) do
        count = count + 1
    end
    t.assert_eq(count, 0, "empty labels ipairs count")
    t.assert_nil(cpptable.labels[1])
    cpptable = nil
    gc()
end)

t.case("pairs/ipairs behavior", function()
    local cpptable = _G.cpp_table_sink("Player", sample_player())

    local seen = {}
    local n = 0
    for k, v in pairs(cpptable) do
        seen[k] = v
        n = n + 1
    end
    t.assert_true(n > 0, "pairs should yield members")
    t.assert_eq(seen.name, "jack")
    t.assert_eq(seen.score, 100)
    t.assert_eq(seen.is_vip, true)
    t.assert_true(seen.items ~= nil, "pairs should include items")
    t.assert_true(seen.labels ~= nil, "pairs should include labels")

    -- ipairs is supported on arrays. Use non-zero values: the current
    -- iterator stops on a falsy element (0 / false).
    local labels = {}
    for i, v in ipairs(cpptable.labels) do
        labels[i] = v
    end
    t.assert_eq(labels, { 1, -2, 3, -4, 5 })

    local emails = {}
    for i, v in ipairs(cpptable.emails) do
        emails[i] = v
    end
    t.assert_eq(emails, { "a@x.com", "b@x.com" })

    -- Lua 5.3 honors __ipairs ("ipair error, Player not support ipair");
    -- Lua 5.4 removed __ipairs, so this goes through __index and errors on member 1.
    t.assert_error(function()
        for _ in ipairs(cpptable) do
        end
    end)

    t.assert_error(function()
        for _ in pairs(cpptable.labels) do
        end
    end, "pair error, int32 not support pair")

    cpptable = nil
    gc()
end)

t.case("missing members and type errors", function()
    local cpptable = _G.cpp_table_sink("Player", sample_player())

    t.assert_error(function()
        return cpptable.not_a_field
    end, "index error, Player member not_a_field not exist")

    t.assert_error(function()
        cpptable.not_a_field = 1
    end, "newindex error, Player member not_a_field not exist")

    t.assert_error(function()
        cpptable.score = "bad"
    end, "invalid value type")

    t.assert_error(function()
        cpptable.name = 123
    end, "invalid value type")

    t.assert_error(function()
        cpptable.is_vip = 1
    end, "invalid value type")

    cpptable = nil
    gc()
end)

t.case("simple struct sink and dump_statistic", function()
    local info = {
        a = 1, b = 2, c = 3, d = 4, e = 5, f = 6, g = 7, h = 8, i = 9, j = 10,
        k = 11, l = 12, m = 13, n = 14, o = 15, p = 16, q = 17, r = 18, s = 19,
        t = 20, u = 21, v = 22, w = 23, x = 24, y = 25, z = 26,
    }
    local obj = _G.cpp_table_sink("SimpleStruct", info)
    t.assert_eq(obj.a, 1)
    t.assert_eq(obj.z, 26)
    obj.z = 99
    t.assert_eq(obj.z, 99)

    local str = _G.cpp_table_sink("SimpleStringStruct", { a = "A", z = "Z" })
    t.assert_eq(str.a, "A")
    t.assert_eq(str.z, "Z")
    str.a = "AA"
    t.assert_eq(str.a, "AA")

    local stat = _G.cpp_table_dump_statistic()
    t.assert_type(stat, "table", "dump_statistic should return a table")

    obj = nil
    str = nil
    gc()
end)


t.case("int64/uint64/float/double array read and write", function()
    -- Values that do not fit in int32 / lose precision in float32.
    local big = 100000000001
    local bigger = 2147483648 -- 2^31, would wrap if stored as int32
    local neg_big = -2147483649
    -- Exact in IEEE-754 binary64, not in binary32 (mantissa too short).
    local precise = 1.234567890123
    local obj = _G.cpp_table_sink("TypeCoverage", {
        int64s = { big, bigger, neg_big, 0 },
        uint64s = { 0, 4294967295, 4294967296 },
        floats = { 100.5, -1.5, 0.5 },
        doubles = { precise, 3.141592653589793, 0.1 },
    })

    t.assert_eq(obj.int64s[1], big)
    t.assert_eq(obj.int64s[2], bigger)
    t.assert_eq(obj.int64s[3], neg_big)
    t.assert_eq(obj.int64s[4], 0)
    obj.int64s[1] = 9007199254740993 -- 2^53+1, still an integer in Lua 5.3+
    t.assert_eq(obj.int64s[1], 9007199254740993)

    t.assert_eq(obj.uint64s[1], 0)
    t.assert_eq(obj.uint64s[2], 4294967295)
    t.assert_eq(obj.uint64s[3], 4294967296)
    obj.uint64s[3] = 9007199254740992
    t.assert_eq(obj.uint64s[3], 9007199254740992)

    t.assert_eq(obj.floats[1], 100.5)
    t.assert_eq(obj.floats[2], -1.5)
    t.assert_eq(obj.floats[3], 0.5)
    obj.floats[2] = 2.5
    t.assert_eq(obj.floats[2], 2.5)
    t.assert_nil(obj.floats[4], "out-of-range float array index")

    t.assert_eq(obj.doubles[1], precise)
    t.assert_eq(obj.doubles[2], 3.141592653589793)
    t.assert_eq(obj.doubles[3], 0.1)
    -- Writing a double must not silently store it as float32.
    local as_float32 = string.unpack("f", string.pack("f", precise))
    t.assert_neq(precise, as_float32, "fixture must not be representable as float32")
    obj.doubles[1] = precise
    t.assert_eq(obj.doubles[1], precise)
    t.assert_neq(obj.doubles[1], as_float32, "double array must keep binary64 precision")

    obj = nil
    gc()
end)

t.case("ipairs visits false and zero array elements", function()
    local obj = _G.cpp_table_sink("TypeCoverage", {
        flags = { true, false, true, false },
        int64s = { 0, 1, 0, 2 },
    })

    local flags = {}
    for i, v in ipairs(obj.flags) do
        flags[i] = v
    end
    t.assert_eq(flags, { true, false, true, false }, "boolean ipairs must not stop at false")

    -- 0 is truthy in Lua; keep this as a regression so a truthiness check is
    -- not "fixed" in the wrong direction.
    local zeros = {}
    for i, v in ipairs(obj.int64s) do
        zeros[i] = v
    end
    t.assert_eq(zeros, { 0, 1, 0, 2 }, "ipairs must visit 0")

    -- Also cover the existing bool array field on Pet.
    local pet = _G.cpp_table_sink("Pet", {
        name = "dog",
        is_vaccinated = { false, true, false },
    })
    local shots = {}
    for i, v in ipairs(pet.is_vaccinated) do
        shots[i] = v
    end
    t.assert_eq(shots, { false, true, false })

    obj = nil
    pet = nil
    gc()
end)

t.case("uint32 map missing keys are nil", function()
    local obj = _G.cpp_table_sink("TypeCoverage", {
        u32_by_i32 = { [1] = 10, [2] = 0 },
        u32_by_str = { a = 7 },
        u32_by_i64 = { [100000000001] = 99 },
    })

    t.assert_eq(obj.u32_by_i32[1], 10)
    t.assert_eq(obj.u32_by_i32[2], 0)
    t.assert_nil(obj.u32_by_i32[3], "missing int32->uint32 key")
    t.assert_nil(obj.u32_by_i32[999], "missing int32->uint32 key 999")

    t.assert_eq(obj.u32_by_str.a, 7)
    t.assert_nil(obj.u32_by_str.missing, "missing string->uint32 key")
    t.assert_nil(obj.u32_by_str.b, "missing string->uint32 key b")

    t.assert_eq(obj.u32_by_i64[100000000001], 99)
    t.assert_nil(obj.u32_by_i64[100000000002], "missing int64->uint32 key")

    -- Assignment and subsequent missing lookup still return nil, not a leftover.
    obj.u32_by_i32[3] = 30
    t.assert_eq(obj.u32_by_i32[3], 30)
    t.assert_nil(obj.u32_by_i32[4])

    obj = nil
    gc()
end)

t.finish()
