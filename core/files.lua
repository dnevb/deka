local shell = import("micro/shell")
local strings = import("strings")
local os = import("os")

local M = {}

local function normalize(path)
    if path == "/" or path == "" then
        return path
    end
    return (path:gsub("[/\\]+$", ""))
end

-- Always use the global project root (cwd / git root), never the current
-- buffer's folder. Opening a file should not scope the picker to that file.
function M.root()
    local dir, err = os.Getwd()
    if dir == nil or dir == "" then
        return nil, err
    end

    local root, gerr = shell.ExecCommand("git", "-C", dir, "rev-parse", "--show-toplevel")
    if gerr == nil then
        root = strings.TrimSpace(root)
        if root ~= "" then
            return normalize(root), nil
        end
    end
    return normalize(dir), nil
end

-- Hidden files are included, but .git is always excluded. ripgrep respects
-- .gitignore/.ignore files, so ignored files are omitted.
function M.list(root)
    if root == nil or root == "" then
        return nil, "no root"
    end

    local out, err = shell.ExecCommand("rg", "--files", "--hidden", "--glob", "!.git",
                                       "--no-messages", "-0", root)
    if out == nil or out == "" then
        if err ~= nil then
            return nil, err
        end
        return {}, nil
    end

    local paths = {}
    local plen = #root
    for p in out:gmatch("([^%z]+)%z") do
        local rel = p
        if p:sub(1, plen) == root then
            rel = p:sub(plen + 1)
            rel = rel:gsub("^[/\\]+", "")
        end
        if rel ~= "" then
            paths[#paths + 1] = rel
        end
    end
    table.sort(paths)
    return paths, nil
end

return M
