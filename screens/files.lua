local screen, files, fuzzy, list = ...

local micro = import("micro")
local buffer = import("micro/buffer")
local filepath = import("path/filepath")
local util = import("micro/util")
local os = import("os")
local time = import("time")

local M = {}
local state = nil
local handlers = {}

local function isUntouchedEmpty(buf)
    return buf ~= nil
        and buf.Path == ""
        and buf.Type.Kind == buffer.BTDefault
        and not buf:Modified()
        and buf:LinesNum() == 1
        and buf:Size() == 0
end

local function render(bp)
    if not state then
        return
    end

    local total = #state.all
    local shown = #state.matches
    local counter = tostring(shown) .. "/" .. tostring(total)
    local qlen = util.CharacterCountInString(state.query)
    local width = bp:BufView().Width
    local pad = width - 2 - qlen - #counter
    if pad < 1 then
        pad = 1
    end
    local header = "> " .. state.query .. string.rep(" ", pad) .. counter

    local res = list.render(bp, {
        kind = "files",
        title = filepath.Base(state.root),
        header = header,
        items = state.matches,
        selected = state.selected,
        offset = state.offset,
    })

    state.offset = res.offset
    state.cursorLine = res.cursorLine
    state.height = res.height
    state.width = res.width
end

local function apply(bp)
    state.matches = fuzzy.filter(state.all, state.query)
    state.selected = 1
    state.offset = 1
    state.lastClickTime = nil
    state.lastClickIndex = nil
    render(bp)
end

local function move(bp, delta)
    if not state or #state.matches == 0 then
        return false
    end

    local n = #state.matches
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

local function openSelected(bp, full)
    if not state then
        return
    end
    if screen.kindOf(bp.Buf) ~= "files" then
        return
    end

    local info, serr = os.Stat(full)
    if info == nil then
        micro.InfoBar():Error("files: " .. tostring(serr))
        return
    end
    if info:IsDir() then
        micro.InfoBar():Error("files: is a directory")
        return
    end

    local buf, berr = buffer.NewBufferFromFile(full)
    if berr ~= nil then
        micro.InfoBar():Error("files: " .. tostring(berr))
        return
    end

    -- Show the path relative to the picker root in the tab/statusline.
    local rel, rerr = filepath.Rel(state.root, full)
    if rerr == nil and rel ~= nil and rel ~= "" then
        buf:SetName(rel)
    end

    -- Open in the picker's own tab: the picker buffer is replaced by the file.
    bp:OpenBuffer(buf)
    screen.forget("files")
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

function handlers.rune(bp, r)
    if not state then
        return true
    end
    state.query = state.query .. r
    apply(bp)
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
        apply(bp)
    end
    return false
end

function handlers.enter(bp)
    if not state or #state.matches == 0 then
        return false
    end
    local m = state.matches[state.selected]
    if not m then
        return false
    end

    local full = filepath.Join(state.root, m.path)
    micro.After(0, function()
        openSelected(bp, full)
    end)
    return false
end

function handlers.escape(bp)
    if not state then
        return true
    end
    state = nil
    micro.After(0, function()
        screen.close("files")
    end)
    return false
end

function handlers.quit(bp)
    if not state then
        return true
    end
    state = nil
    micro.After(0, function()
        screen.close("files")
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

    -- Keep the row highlighted even if a non-intercepted action moved the
    -- cursor or cleared the selection.
    if bp.Buf:NumCursors() > 1 then
        bp.Buf:ClearCursors()
    end
    list.selectRow(bp, state.cursorLine or 0, state.width)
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

function handlers.mousepress(bp, me)
    if not state then
        return true
    end

    local idx = list.itemIndexAt(bp, me, state.offset)
    if idx == nil or idx < 1 or idx > #state.matches then
        return false
    end

    local now = time.Now()
    -- Some terminals emit two press events for one physical click; ignore
    -- presses that arrive almost immediately after the previous one.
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
        local m = state.matches[idx]
        if m then
            local full = filepath.Join(state.root, m.path)
            micro.After(0, function()
                openSelected(bp, full)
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
        micro.InfoBar():Error("files: " .. tostring(rerr))
        return
    end

    local paths, lerr = files.list(root)
    if paths == nil then
        micro.InfoBar():Error("files: " .. tostring(lerr))
        return
    end

    local all = {}
    for i = 1, #paths do
        all[i] = { path = paths[i], lower = string.lower(paths[i]) }
    end

    local pane
    if screen.kindOf(bp.Buf) == "files" then
        pane = bp
        screen.track("files", bp)
    elseif isUntouchedEmpty(bp.Buf) then
        pane = bp
        screen.track("files", bp)
    else
        pane = screen.openTab(bp, "files", filepath.Base(root))
    end

    state = {
        root = root,
        all = all,
        matches = all,
        query = "",
        selected = 1,
        offset = 1,
        cursorLine = 0,
        height = 0,
        width = 0,
        lastClickTime = nil,
        lastClickIndex = nil,
        lastPressTime = nil,
    }
    render(pane)
end

-- Used from postinit: micro was started without a file, so boot into the picker.
function M.openIfEmpty(bp)
    if bp and isUntouchedEmpty(bp.Buf) then
        M.open(bp, {})
    end
end

screen.register("files", "files: ")
screen.setHandler("files", handlers)

return M
