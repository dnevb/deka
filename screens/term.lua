local micro = import("micro")
local shell = import("micro/shell")
local os = import("os")

local M = {}

-- Always open a new terminal tab. RunTermEmulator creates a new tab and
-- replaces that tab's buffer with the TermPane, regardless of the current
-- tab/pane layout.
function M.open(bp, args)
    if not bp or not bp.Buf then
        return
    end
    if not shell.TermEmuSupported then
        micro.InfoBar():Error("Terminal emulator not supported on this system")
        return
    end

    local cmd
    if args and #args > 0 then
        cmd = table.concat(args, " ")
    else
        cmd = os.Getenv("SHELL")
        if cmd == nil or cmd == "" then
            micro.InfoBar():Error("Shell environment not found")
            return
        end
    end

    local err = shell.RunTermEmulator(bp, cmd, true, false, nil, nil)
    if err ~= nil then
        micro.InfoBar():Error("term: " .. tostring(err))
        return
    end

    -- The new tab is active. RunTermEmulator started the TermPane with the
    -- old pane's view, which can be a split; resize it to fill the new tab.
    local tab = micro.CurTab()
    if tab then
        tab:Resize()
    end
end

return M
