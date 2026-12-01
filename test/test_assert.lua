-- Shared assertions for mLua automated tests (not a benchmark/demo).
local M = {
    passed = 0,
    failed = 0,
}

local function is_nan(x)
    return type(x) == "number" and x ~= x
end

function M.deep_equal(a, b)
    if type(a) ~= type(b) then
        return false
    end
    -- Check number subtypes before using == (1 == 1.0 is true in Lua).
    if type(a) == "number" then
        if math.type and math.type(a) ~= math.type(b) then
            return false
        end
        if a == b then
            return true
        end
        return is_nan(a) and is_nan(b)
    end
    if a == b then
        return true
    end
    if type(a) ~= "table" then
        return false
    end
    local n = 0
    for k, v in pairs(a) do
        n = n + 1
        if not M.deep_equal(v, b[k]) then
            return false
        end
    end
    for _ in pairs(b) do
        n = n - 1
    end
    return n == 0
end

local function dump(v, depth)
    depth = depth or 0
    if depth > 6 then
        return "..."
    end
    local tv = type(v)
    if tv == "string" then
        return string.format("%q", v)
    elseif tv == "number" then
        if math.type then
            return tostring(v) .. "/" .. math.type(v)
        end
        return tostring(v)
    elseif tv == "table" then
        local parts = {}
        for k, val in pairs(v) do
            parts[#parts + 1] = "[" .. dump(k, depth + 1) .. "]=" .. dump(val, depth + 1)
            if #parts >= 12 then
                parts[#parts + 1] = "..."
                break
            end
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    else
        return tv .. ":" .. tostring(v)
    end
end

function M.assert_true(cond, msg)
    if not cond then
        error(msg or "assertion failed", 2)
    end
end

function M.assert_eq(actual, expected, msg)
    if not M.deep_equal(actual, expected) then
        error((msg or "values not equal") .. "\n  expected: " .. dump(expected) .. "\n  actual:   " .. dump(actual), 2)
    end
end

function M.assert_neq(actual, expected, msg)
    if M.deep_equal(actual, expected) then
        error((msg or "values unexpectedly equal") .. "\n  value: " .. dump(actual), 2)
    end
end

function M.assert_nil(actual, msg)
    if actual ~= nil then
        error((msg or "expected nil") .. "\n  actual: " .. dump(actual), 2)
    end
end

function M.assert_type(actual, expected_type, msg)
    if type(actual) ~= expected_type then
        error((msg or "type mismatch") .. "\n  expected type: " .. expected_type .. "\n  actual: " .. dump(actual), 2)
    end
end

-- Expect fn() to raise a Lua error. substring is optional (plain find).
function M.assert_error(fn, substring, msg)
    local ok, err = pcall(fn)
    if ok then
        error(msg or "expected error, but call succeeded", 2)
    end
    if substring then
        local text = tostring(err)
        if not text:find(substring, 1, true) then
            error((msg or "error message mismatch") .. "\n  expected to contain: " .. substring .. "\n  actual: " .. text, 2)
        end
    end
end

function M.case(name, fn)
    local ok, err = xpcall(fn, debug.traceback)
    if ok then
        M.passed = M.passed + 1
        print("PASS  " .. name)
    else
        M.failed = M.failed + 1
        print("FAIL  " .. name)
        print(err)
    end
end

function M.finish()
    print(string.format("Result: %d passed, %d failed", M.passed, M.failed))
    if M.failed > 0 then
        os.exit(1)
    end
end

return M
