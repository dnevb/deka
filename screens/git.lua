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

local function getBranch(root)
    local b = shell.ExecCommand("git", "-C", root, "branch", "--show-current")
    b = strings.TrimSpace(b or "")
    if b == "" then
        b = "HEAD"
    end
    return b
end

local function scan(root)
    local out = shell.ExecCommand("git", "-C", root, "status",
        "--porcelain=v1", "-z", "--untracked-files=all", "--renames")
    if out == nil then
        out = ""
    end

    local fields = {}
    for f in out:gmatch("([^%z]+)%z") do
        fields[#fields + 1] = f
    end

    local entries = {}
    local i = 1
    while i <= #fields do
        local rec = fields[i]
        local xy = rec:sub(1, 2)
        local path = rec:sub(4)
        local old

        -- Rename/copy entries are followed by the original path.
        if xy:find("[RC]") then
            i = i + 1
            old = fields[i]
        end

        local text = xy .. " " .. path
        if old and old ~= "" then
            text = xy .. " " .. path .. " ← " .. old
        end

        entries[#entries + 1] = {
            xy = xy,
            path = path,
            old = old,
            text = text,
        }
        i = i + 1
    end

    return entries
end

local function render(bp)
    if not state then
        return
    end

    local total = #state.entries
    local counter = tostring(total) .. (total == 1 and " change" or " changes")
    local bw = util.CharacterCountInString(state.branch)
    local width = bp:BufView().Width
    local pad = width - bw - #counter
    if pad < 1 then
        pad = 1
    end
    local header = state.branch .. string.rep(" ", pad) .. counter

    local res = list.render(bp, {
        kind = "git",
        title = filepath.Base(state.root),
        header = header,
        items = state.entries,
        selected = state.selected,
        offset = state.offset,
    })

    state.offset = res.offset
    state.cursorLine = res.cursorLine
    state.height = res.height
    state.width = res.width
end

local function move(bp, delta)
    if not state or #state.entries == 0 then
        return false
    end

    local n = #state.entries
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

local function openEntry(bp, e)
    if not state or not e then
        return
    end
    if screen.kindOf(bp.Buf) ~= "git" then
        return
    end

    local full = filepath.Join(state.root, e.path)
    local info = os.Stat(full)
    if info == nil or info:IsDir() then
        -- Deleted files and submodule directories: do nothing for now.
        return
    end

    local buf, berr = buffer.NewBufferFromFile(full)
    if berr ~= nil then
        micro.InfoBar():Error("git: " .. tostring(berr))
        return
    end

    local rel, rerr = filepath.Rel(state.root, full)
    if rerr == nil and rel ~= nil and rel ~= "" then
        buf:SetName(rel)
    end

    bp:OpenBuffer(buf)
    bp:GotoLoc(buffer.Loc(0, 0))
    screen.forget("git")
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

function handlers.enter(bp)
    if not state or #state.entries == 0 then
        return false
    end
    local e = state.entries[state.selected]
    if not e then
        return false
    end

    micro.After(0, function()
        openEntry(bp, e)
    end)
    return false
end

function handlers.escape(bp)
    if not state then
        return true
    end
    state = nil
    micro.After(0, function()
        screen.close("git")
    end)
    return false
end

function handlers.quit(bp)
    if not state then
        return true
    end
    state = nil
    micro.After(0, function()
        screen.close("git")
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
    if idx == nil or idx < 1 or idx > #state.entries then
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
        local e = state.entries[idx]
        if e then
            micro.After(0, function()
                openEntry(bp, e)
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
        micro.InfoBar():Error("git: " .. tostring(rerr))
        return
    end

    local check, cerr = shell.ExecCommand("git", "-C", root, "rev-parse", "--is-inside-work-tree")
    if cerr ~= nil or strings.TrimSpace(check) ~= "true" then
        micro.InfoBar():Error("git: not a git repository")
        return
    end

    local entries = scan(root)

    local pane
    if screen.kindOf(bp.Buf) == "git" then
        pane = bp
        screen.track("git", bp)
    else
        pane = screen.openTab(bp, "git", filepath.Base(root))
    end

    state = {
        root = root,
        branch = getBranch(root),
        entries = entries,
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

-- Called from onSave; refreshes the git screen if it is open.
function M.refreshIfOpen()
    if not state then
        return
    end
    local pane = screen.pane("git")
    if not pane then
        return
    end
    local ok, buf = pcall(function()
        return pane.Buf
    end)
    if not ok or not buf or screen.kindOf(buf) ~= "git" then
        return
    end

    state.entries = scan(state.root)
    state.branch = getBranch(state.root)
    state.selected = 1
    state.offset = 1
    render(pane)
end

screen.register("git", "git: ")
screen.setHandler("git", handlers)

return M
