VERSION = "0.8.1"

local micro = import("micro")
local config = import("micro/config")
local shell = import("micro/shell")

-- Plugin lives at <config>/plug/deka (symlinked to this repo during development).
local pluginDir = config.ConfigDir .. "/plug/deka"

-- micro only auto-loads .lua files directly in the plugin root, so modules in
-- subdirectories are loaded explicitly. loadfile (not require) means `> reload`
-- re-reads them.
local function loadmod(name, ...)
    local path = pluginDir .. "/" .. name .. ".lua"
    local chunk, err = loadfile(path)
    if not chunk then
        error("deka: " .. tostring(err))
    end
    return chunk(...)
end

local screen = loadmod("core/screen")
local files = loadmod("core/files")
local fuzzy = loadmod("core/fuzzy")
local list = loadmod("core/list", screen)
local diff = loadmod("screens/diff")
local filepicker = loadmod("screens/files", screen, files, fuzzy, list)
local search = loadmod("screens/search", screen, files, list)
local gitview = loadmod("screens/git", screen, files, list)
local term = loadmod("screens/term")

function init()
    config.AddRuntimeFile("deka", config.RTSyntax, "syntax/deka-list.yaml")
    config.MakeCommand("diff", diff.open, config.NoComplete)
    config.MakeCommand("files", filepicker.open, config.NoComplete)
    config.MakeCommand("search", search.open, config.NoComplete)
    config.MakeCommand("git", gitview.open, config.NoComplete)
    config.MakeCommand("term", term.open, config.NoComplete)
end

function onSave(bp)
    gitview.refreshIfOpen()
end

function postinit()
    if _G.deka_started then
        return
    end
    _G.deka_started = true

    local function openPicker()
        local bp = micro.CurPane()
        if bp then
            filepicker.openIfEmpty(bp)
        end
    end

    -- micro 2.0.15 creates timerChan after postinit, so micro.After cannot be
    -- used here. A trivial shell job gives us a main-loop callback after the
    -- initial resize, so the picker opens at the real window size instead of
    -- the tiny pre-resize layout.
    local ok, cmd = pcall(function()
        return shell.JobStart("", nil, nil, function(output, args)
            openPicker()
        end)
    end)
    if not ok or cmd == nil then
        openPicker()
    end
end

function onSetActive(bp)
    screen.onSetActive(bp)
end

function onAnyEvent()
    screen.onAnyEvent()
end

function preRune(bp, r)
    return screen.dispatch(bp, "rune", r)
end

function preBackspace(bp)
    return screen.dispatch(bp, "backspace")
end

function preCursorUp(bp)
    return screen.dispatch(bp, "up")
end

function preCursorDown(bp)
    return screen.dispatch(bp, "down")
end

function preCursorPageUp(bp)
    return screen.dispatch(bp, "pageup")
end

function preCursorPageDown(bp)
    return screen.dispatch(bp, "pagedown")
end

function preInsertNewline(bp)
    return screen.dispatch(bp, "enter")
end

function preEscape(bp)
    return screen.dispatch(bp, "escape")
end

function preQuit(bp)
    return screen.dispatch(bp, "quit")
end

function preFindNext(bp)
    return screen.dispatch(bp, "findnext")
end

function preFindPrevious(bp)
    return screen.dispatch(bp, "findprev")
end

function preScrollUp(bp)
    return screen.dispatch(bp, "scrollup")
end

function preScrollDown(bp)
    return screen.dispatch(bp, "scrolldown")
end

function preMousePress(bp, me)
    return screen.dispatch(bp, "mousepress", me)
end

function preMouseDrag(bp, me)
    return screen.dispatch(bp, "mousedrag", me)
end

function preMouseRelease(bp, me)
    return screen.dispatch(bp, "mouserelease", me)
end
