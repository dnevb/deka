local M = {}

local function lastSlash(s)
    local pos = 0
    local i = 1
    while true do
        local p = s:find("/", i, true)
        if not p then
            break
        end
        pos = p
        i = p + 1
    end
    return pos
end

-- Case-insensitive subsequence match. Prefers consecutive runs, segment
-- starts, and matches in the basename; slightly prefers shorter paths.
local function score(path, lower, q)
    local pi, qi = 1, 1
    local n, qn = #lower, #q
    local s = 0
    local last = -2
    local base = lastSlash(lower)

    while pi <= n and qi <= qn do
        if lower:sub(pi, pi) == q:sub(qi, qi) then
            local add = 1
            if pi == last + 1 then
                add = add + 2
            end
            local prev = lower:sub(pi - 1, pi - 1)
            if pi == 1 or prev == "/" or prev == "_" or prev == "-" or prev == "." then
                add = add + 2
            end
            if pi > base then
                add = add + 1
            end
            s = s + add
            last = pi
            qi = qi + 1
        end
        pi = pi + 1
    end

    if qi <= qn then
        return nil
    end
    s = s - math.floor(n / 50)
    return s
end

function M.filter(all, query)
    if query == "" then
        return all
    end

    local q = query:lower()
    local out = {}
    for i = 1, #all do
        local e = all[i]
        local s = score(e.path, e.lower, q)
        if s ~= nil then
            out[#out + 1] = { path = e.path, lower = e.lower, score = s, index = i }
        end
    end

    table.sort(out, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        if #a.path ~= #b.path then
            return #a.path < #b.path
        end
        if a.path ~= b.path then
            return a.path < b.path
        end
        return a.index < b.index
    end)

    return out
end

return M
