local micro = import("micro")
local buffer = import("micro/buffer")
local strings = import("strings")

local M = {}

local prefixes = {}
local handlers = {}

local state = {
    tabs = {},     -- kind -> id of the tab's first pane
    prev = {},     -- kind -> stack of tab ids to return to
    lastEditor = nil,
}

function M.register(kind, prefix)
    prefixes[prefix] = kind
end

function M.setHandler(kind, h)
    handlers[kind] = h
end

function M.kindOf(buf)
    if not buf or not buf.Type.Scratch then
        return nil
    end
    local name = buf:GetName()
    for prefix, kind in pairs(prefixes) do
        if strings.HasPrefix(name, prefix) then
            return kind
        end
    end
    return nil
end

local function tabs()
    return micro.Tabs()
end

local function findTabByPaneID(id)
    local tl = tabs()
    if not tl or not id then
        return nil
    end
    for i = 1, #tl.List do
        local t = tl.List[i]
        if t.Panes and #t.Panes > 0 and t.Panes[1]:ID() == id then
            return i, t
        end
    end
    return nil
end

local function tabID(bp)
    local t = bp:Tab()
    if t and t.Panes and #t.Panes > 0 then
        return t.Panes[1]:ID()
    end
    return nil
end

function M.rememberEditor(bp)
    if not bp then
        return
    end
    local id = tabID(bp)
    if id then
        state.lastEditor = id
    end
end

function M.onSetActive(bp)
    if not bp or not bp.Buf then
        return
    end
    if not M.kindOf(bp.Buf) then
        M.rememberEditor(bp)
    end
end

function M.track(kind, bp)
    local id = tabID(bp)
    if id then
        state.tabs[kind] = id
    end
end

-- Returns the pane for an open screen kind, or nil.
function M.pane(kind)
    local id = state.tabs[kind]
    if not id then
        return nil
    end
    local idx, t = findTabByPaneID(id)
    if not idx then
        return nil
    end
    return t.Panes[1]
end

function M.openTab(bp, kind, title)
    local id = state.tabs[kind]
    if id then
        local idx, t = findTabByPaneID(id)
        if idx then
            tabs():SetActive(idx - 1)
            return t.Panes[1]
        end
        state.tabs[kind] = nil
    end

    local prev = tabID(bp)
    if prev then
        state.prev[kind] = state.prev[kind] or {}
        table.insert(state.prev[kind], prev)
    end

    bp:AddTab()
    local pane = micro.CurPane()
    state.tabs[kind] = pane:ID()
    return pane
end

function M.forget(kind)
    state.tabs[kind] = nil
    state.prev[kind] = nil
end

function M.close(kind)
    local id = state.tabs[kind]
    state.tabs[kind] = nil

    local stack = state.prev[kind]
    local prevID
    if stack and #stack > 0 then
        prevID = table.remove(stack)
    end
    if prevID == id then
        prevID = nil
    end
    if not prevID then
        prevID = state.lastEditor
    end
    if prevID == id then
        prevID = nil
    end
    state.prev[kind] = nil

    local idx, t
    if id then
        idx, t = findTabByPaneID(id)
    end

    local tl = tabs()
    local prevIdx = prevID and findTabByPaneID(prevID) or nil
    if idx and tl and #tl.List == 1 and not prevIdx then
        -- The picker is the only tab (startup without a file): create an
        -- editor tab first so closing the picker doesn't quit micro.
        t.Panes[1]:AddTab()
        prevID = tabID(micro.CurPane())
    end

    if idx then
        t.Panes[1]:ForceQuit()
    end

    if prevID then
        local pidx = findTabByPaneID(prevID)
        if pidx then
            tabs():SetActive(pidx - 1)
        end
    end
end

function M.render(bp, kind, title, lines, opts)
    opts = opts or {}
    local text = table.concat(lines, "\n")

    local buf = buffer.NewBuffer(text, "")
    buf.Type.Readonly = true
    buf.Type.Scratch = true
    buf:SetName(kind .. ": " .. title)
    buf:SetOption("filetype", opts.filetype or "off")
    buf:SetOptionNative("softwrap", false)
    buf:SetOptionNative("ruler", opts.ruler == true)
    buf:SetOptionNative("diffgutter", false)
    buf:SetOptionNative("cursorline", true)
    buf:UpdateRules()

    bp:OpenBuffer(buf)
    bp:GotoLoc(buffer.Loc(opts.cursorCol or 0, opts.cursorLine or 0))

    -- The buffer already contains exactly the visible window (header + items).
    -- GotoLoc can scroll the view when the measured height is tiny (startup),
    -- which hides the search header. Keep the view anchored at the header.
    local view = bp:GetView()
    view.StartLine = buffer.SLoc(0, 0)
    view.StartCol = 0
end

function M.dispatch(bp, event, ...)
    if not bp or not bp.Buf then
        return true
    end
    local kind = M.kindOf(bp.Buf)
    if not kind then
        return true
    end
    local h = handlers[kind]
    if not h or not h[event] then
        return true
    end
    local ret = h[event](bp, ...)
    if ret == nil then
        return true
    end
    return ret
end

function M.onAnyEvent()
    local bp = micro.CurPane()
    if not bp or not bp.Buf then
        return
    end
    local kind = M.kindOf(bp.Buf)
    if not kind then
        return
    end
    local h = handlers[kind]
    if h and h.tick then
        h.tick(bp)
    end
end

return M
