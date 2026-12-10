local screen, files, list = ...

local micro = import("micro")
local buffer = import("micro/buffer")
local shell = import("micro/shell")
local filepath = import("path/filepath")
local util = import("micro/util")
local strings = import("strings")
local os = import("os")
local time = import("time")

local M = {}
local state = nil
local handlers = {}

local function render(bp)
    if not state then
        return
    end

    local total = #state.results
    local counter
    if state.query == "" then
        counter = "type to search"
    else
        counter = tostring(total) .. (total == 1 and " result" or " results")
    end

    local qlen = util.CharacterCountInString(state.query)
    local width = bp:BufView().Width
    local pad = width - 2 - qlen - #counter
    if pad < 1 then
        pad = 1
    end
    local header = "> " .. state.query .. string.rep(" ", pad) .. counter

    local res = list.render(bp, {
        kind = "search",
        title = filepath.Base(state.root),
        header = header,
        items = state.results,
        selected = state.selected,
        offset = state.offset,
    })

    state.offset = res.offset
    state.cursorLine = res.cursorLine
    state.height = res.height
    state.width = res.width
end

local function runSearch(bp)
    local q = state.query
    if q == "" then
        state.results = {}
        state.selected = 1
        state.offset = 1
        return
    end

    local out = shell.ExecCommand("rg",
        "--vimgrep", "--ignore-case", "--hidden", "--glob", "!.git",
        "--max-count", "50", "--color", "never",
        "--no-messages", "--", q, state.root)
    if out == nil then
        out = ""
    end

    local results = {}
    local plen = #state.root
    for line in out:gmatch("[^\n]+") do
        local s, e, ln, col = line:find(":(%d+):(%d+):")
        if s then
            local path = line:sub(1, s - 1)
            local text = line:sub(e + 1)

            if path:sub(1, plen) == state.root then
                path = path:sub(plen + 1)
                path = path:gsub("^[/\\]+", "")
            end

            text = strings.TrimSpace(text)
            results[#results + 1] = {
                path = path,
                line = tonumber(ln),
                col = tonumber(col),
                text = path .. ":" .. tostring(ln) .. " " .. text,
            }
            if #results >= 1000 then
                break
            end
        end
    end

    state.results = results
    state.selected = 1
    state.offset = 1
end

-- Run rg shortly after typing stops, so a burst of keystrokes only searches
-- once. Each keystroke bumps the generation; stale timers do nothing.
local function schedule(bp)
    if not state then
        return
    end
    state.gen = state.gen + 1
    local gen = state.gen
    micro.After(80 * time.Millisecond, function()
        if state and state.gen == gen then
            runSearch(bp)
            state.searchedGen = gen
            render(bp)
        end
    end)
end

local function move(bp, delta)
    if not state or #state.results == 0 then
        return false
    end

    local n = #state.results
    local sel = state.selected + delta
    if sel < 1 then
        sel = 1
    end
    if sel > n then
        sel = n
    end
    if sel ~= state.selected then
        state.selected = sel
        render(bp)
    end
    return false
end

local function openResult(bp, r)
    if not state or not r then
        return
    end
    if screen.kindOf(bp.Buf) ~= "search" then
        return
    end

    local full = filepath.Join(state.root, r.path)
    local info, serr = os.Stat(full)
    if info == nil then
        micro.InfoBar():Error("search: " .. tostring(serr))
        return
    end
    if info:IsDir() then
        micro.InfoBar():Error("search: is a directory")
        return
    end

    local buf, berr = buffer.NewBufferFromFile(full)
    if berr ~= nil then
        micro.InfoBar():Error("search: " .. tostring(berr))
        return
    end

    local rel, rerr = filepath.Rel(state.root, full)
    if rerr == nil and rel ~= nil and rel ~= "" then
        buf:SetName(rel)
    end

    bp:OpenBuffer(buf)
    bp:GotoLoc(buffer.Loc((r.col or 1) - 1, (r.line or 1) - 1))
    screen.forget("search")
    screen.rememberEditor(bp)
    state = nil
end

function handlers.up(bp)
    return move(bp, -1)
end

function handlers.down(bp)
    return move(bp, 1)
end

function handlers.findprev(bp)
    return move(bp, -1)
end

function handlers.findnext(bp)
    return move(bp, 1)
end

function handlers.pageup(bp)
    if not state then
        return true
    end
    return move(bp, -math.max(1, state.height - 1))
end

function handlers.pagedown(bp)
    if not state then
        return true
    end
    return move(bp, math.max(1, state.height - 1))
end

function handlers.scrollup(bp)
    if not state then
        return true
    end
    return move(bp, -3)
end

function handlers.scrolldown(bp)
    if not state then
        return true
    end
    return move(bp, 3)
end

function handlers.rune(bp, r)
    if not state then
        return true
    end
    state.query = state.query .. r
    render(bp)
    schedule(bp)
    return false
end

function handlers.backspace(bp)
    if not state then
        return true
    end

    local q = state.query
    if #q > 0 then
        local i = #q
        while i > 1 do
            local b = q:byte(i)
            if b >= 128 and b < 192 then
                i = i - 1
            else
                break
            end
        end
        state.query = q:sub(1, i - 1)
        render(bp)
        schedule(bp)
    end
    return false
end

function handlers.enter(bp)
    if not state then
        return false
    end

    if state.gen ~= state.searchedGen then
        runSearch(bp)
        state.searchedGen = state.gen
        render(bp)
    end

    if #state.results == 0 then
        return false
    end
    local r = state.results[state.selected]
    if not r then
        return false
    end

    micro.After(0, function()
        openResult(bp, r)
    end)
    return false
end

function handlers.escape(bp)
    if not state then
        return true
    end
    state = nil
    micro.After(0, function()
        screen.close("search")
    end)
    return false
end

function handlers.quit(bp)
    if not state then
        return true
    end
    state = nil
    micro.After(0, function()
        screen.close("search")
    end)
    return false
end

function handlers.tick(bp)
    if not state then
        return
    end
    local h = bp:BufView().Height
    if h ~= state.height then
        state.height = h
        render(bp)
    end

    if bp.Buf:NumCursors() > 1 then
        bp.Buf:ClearCursors()
    end
    list.selectRow(bp, state.cursorLine or 0, state.width)
end

function handlers.mousepress(bp, me)
    if not state then
        return true
    end

    local idx = list.itemIndexAt(bp, me, state.offset)
    if idx == nil or idx < 1 or idx > #state.results then
        return false
    end

    local now = time.Now()
    if state.lastPressTime ~= nil
        and state.lastClickIndex == idx
        and time.Since(state.lastPressTime) < 50 * time.Millisecond then
        return false
    end

    local doubleClick = state.lastClickTime ~= nil
        and state.lastClickIndex == idx
        and time.Since(state.lastClickTime) < 300 * time.Millisecond

    state.lastPressTime = now
    state.lastClickTime = now
    state.lastClickIndex = idx
    state.selected = idx
    render(bp)

    if doubleClick then
        local r = state.results[idx]
        if r then
            micro.After(0, function()
                openResult(bp, r)
            end)
        end
    end
    return false
end

function handlers.mousedrag(bp, me)
    if not state then
        return true
    end
    return false
end

function handlers.mouserelease(bp, me)
    if not state then
        return true
    end
    return false
end

function M.open(bp, args)
    if not bp or not bp.Buf then
        return
    end

    local root, rerr = files.root()
    if root == nil then
        micro.InfoBar():Error("search: " .. tostring(rerr))
        return
    end

    local pane
    if screen.kindOf(bp.Buf) == "search" then
        pane = bp
        screen.track("search", bp)
    else
        pane = screen.openTab(bp, "search", filepath.Base(root))
    end

    state = {
        root = root,
        query = "",
        results = {},
        selected = 1,
        offset = 1,
        cursorLine = 0,
        height = 0,
        width = 0,
        gen = 0,
        searchedGen = 0,
        lastClickTime = nil,
        lastClickIndex = nil,
        lastPressTime = nil,
    }
    render(pane)
end

screen.register("search", "search: ")
screen.setHandler("search", handlers)

return M
