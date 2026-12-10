local micro = import("micro")
local buffer = import("micro/buffer")
local shell = import("micro/shell")
local filepath = import("path/filepath")
local strings = import("strings")
local os = import("os")

local M = {}

local DIFF_NAME = "diff: "

local function isDiffBuffer(buf)
    return buf.Type.Scratch and strings.HasPrefix(buf:GetName(), DIFF_NAME)
end

-- Prefer the absolute path; fall back to cwd for unnamed buffers.
local function startDir(bp)
    local path = bp.Buf.Path
    if path ~= nil and path ~= "" then
        local abs = bp.Buf.AbsPath
        if abs == nil or abs == "" then
            abs = path
        end
        return filepath.Dir(abs), nil
    end
    return os.Getwd()
end

local function repoRoot(bp)
    local dir, err = startDir(bp)
    if err ~= nil or dir == nil or dir == "" then
        return nil, err
    end

    local root, gerr = shell.ExecCommand("git", "-C", dir, "rev-parse", "--show-toplevel")
    if gerr ~= nil then
        return nil, gerr
    end
    root = strings.TrimSpace(root)
    if root == "" then
        return nil, "empty git root"
    end
    return root, nil
end

-- git diff HEAD covers staged and unstaged changes to tracked files
-- (modified, deleted, renamed). Untracked files need --no-index.
-- --no-ext-diff is required because a user's diff.external (e.g. difftastic)
-- would otherwise replace the unified diff with its own format.
local function append(text, chunk)
    if chunk == nil or chunk == "" then
        return text
    end
    if text ~= "" and text:sub(-1) ~= "\n" then
        text = text .. "\n"
    end
    return text .. chunk
end

local function collect(root)
    local text = ""

    -- A repo without commits has no HEAD; fall back to index + worktree.
    -- ExecCommand includes stderr, so use the exit status, not the text.
    local head, herr = shell.ExecCommand("git", "-C", root, "rev-parse", "--verify", "HEAD")
    if herr == nil and head ~= nil and strings.TrimSpace(head) ~= "" then
        local out, derr = shell.ExecCommand("git", "-C", root, "diff",
                                            "--no-color", "--no-ext-diff", "HEAD")
        if derr == nil then
            text = out or ""
        end
    else
        local staged, serr = shell.ExecCommand("git", "-C", root, "diff",
                                               "--cached", "--no-color", "--no-ext-diff")
        if serr == nil then
            text = append(text, staged)
        end
        local unstaged, uerr = shell.ExecCommand("git", "-C", root, "diff",
                                                 "--no-color", "--no-ext-diff")
        if uerr == nil then
            text = append(text, unstaged)
        end
    end

    local others, oerr = shell.ExecCommand("git", "-C", root, "ls-files",
                                           "--others", "--exclude-standard", "-z")
    if oerr == nil and others ~= nil and others ~= "" then
        for rel in others:gmatch("([^%z]+)%z") do
            local patch = shell.ExecCommand("git", "-C", root, "diff",
                                            "--no-index", "--no-color", "--no-ext-diff",
                                            "--", "/dev/null", rel)
            -- --no-index exits 1 when the files differ; the output is still valid.
            text = append(text, patch)
        end
    end

    return text
end

function M.open(bp, args)
    local root, err = repoRoot(bp)
    if root == nil then
        return
    end

    local text = collect(root)
    if text == "" then
        return
    end

    local buf = buffer.NewBuffer(text, "")
    buf.Type.Readonly = true
    buf.Type.Scratch = true
    buf:SetName(DIFF_NAME .. filepath.Base(root))
    buf:SetOption("filetype", "patch")
    buf:UpdateRules()

    if isDiffBuffer(bp.Buf) then
        -- Re-running the command refreshes the existing screen in place.
        bp:OpenBuffer(buf)
    else
        bp:AddTab()
        micro.CurPane():OpenBuffer(buf)
    end
end

return M
