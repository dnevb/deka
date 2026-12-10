local screen = ...

local buffer = import("micro/buffer")
local util = import("micro/util")

local M = {}

local function textWidth(s)
    return util.CharacterCountInString(s)
end

local function pad(s, w)
    local n = textWidth(s)
    if n < w then
        return s .. string.rep(" ", w - n)
    end
    return s
end

local function truncate(s, n)
    local out = {}
    for i = 0, n - 1 do
        out[#out + 1] = util.RuneAt(s, i)
    end
    return table.concat(out)
end

-- One row: name (plus trailing / for directories), padded to the full width,
-- with an optional right-aligned status column (git status).
local function itemLine(item, w)
    local text = item.text or item.path or ""
    if item.isDir and text:sub(-1) ~= "/" then
        text = text .. "/"
    end

    local status = item.status or ""
    if status == "" then
        return pad(text, w)
    end

    local sw = textWidth(status)
    local maxText = w - sw - 1
    if maxText < 1 then
        maxText = 1
    end
    if textWidth(text) > maxText then
        text = truncate(text, maxText)
    end

    local tw = textWidth(text)
    local gap = w - tw - sw
    if gap < 1 then
        gap = 1
    end
    return text .. string.rep(" ", gap) .. status
end

-- Puts the cursor on the selected row but makes it invisible by selecting the
-- full row. micro hides the cursor glyph when the cursor has a selection, and
-- the theme's `selection` style provides the row background.
function M.selectRow(bp, line, width)
    local c = bp.Buf:GetActiveCursor()
    if not c then
        return
    end

    if line and line > 0 then
        if width < 1 then
            width = 1
        end
        c:GotoLoc(buffer.Loc(0, line))
        c:SetSelectionStart(buffer.Loc(0, line))
        c:SetSelectionEnd(buffer.Loc(width, line))
    else
        c:GotoLoc(buffer.Loc(0, 0))
        c:ResetSelection()
    end

    local v = bp:GetView()
    v.StartLine = buffer.SLoc(0, 0)
    v.StartCol = 0
end

-- Shared list rendering. Caller owns state (selected/offset/items).
-- Returns the clamped offset/cursor position so the caller can keep them.
function M.render(bp, opts)
    local view = bp:BufView()
    local w = view.Width
    local h = view.Height

    local items = opts.items or {}
    local n = #items
    local visible = h - 1
    if visible < 1 then
        visible = 1
    end
    -- On a startup render micro may not have processed its initial resize yet,
    -- giving a 1-2 line viewport. Fill the buffer anyway so the list is not
    -- truncated to a single row after the resize.
    if visible < 4 then
        visible = 50
    end

    local selected = opts.selected or 1
    local offset = opts.offset or 1
    if n == 0 then
        selected = 1
        offset = 1
    else
        if selected < 1 then
            selected = 1
        elseif selected > n then
            selected = n
        end
        if selected < offset then
            offset = selected
        end
        if selected > offset + visible - 1 then
            offset = selected - visible + 1
        end
        if offset < 1 then
            offset = 1
        end
    end

    local last = offset + visible - 1
    if last > n then
        last = n
    end

    local lines = { pad(opts.header or "", w) }
    for i = offset, last do
        lines[#lines + 1] = itemLine(items[i], w)
    end

    local cursorLine = 0
    if n > 0 then
        cursorLine = selected - offset + 1
    end

    screen.render(bp, opts.kind or "list", opts.title or "", lines, {
        filetype = opts.filetype or "deka-list",
        cursorLine = cursorLine,
        cursorCol = 0,
    })
    M.selectRow(bp, cursorLine, w)

    return {
        offset = offset,
        cursorLine = cursorLine,
        height = h,
        width = w,
    }
end

-- Maps a mouse event to an item index in the full list. Returns nil for the
-- header, the statusline, or empty space below the rendered window.
function M.itemIndexAt(bp, me, offset)
    local mx, my = me:Position()
    local loc = bp:LocFromVisual(buffer.Loc(mx, my))
    local visible = bp:BufView().Height - 1
    if visible < 1 or loc.Y < 1 or loc.Y > visible then
        return nil
    end
    return offset + loc.Y - 1
end

return M
