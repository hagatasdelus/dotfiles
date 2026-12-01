-- What the key handlers share: where the tools live, and how to run them.
---@type Rex
---@diagnostic disable-next-line: undefined-global
local rex = rex

local M = {}

M.home = os.getenv("HOME") or ""
M.rex_bin = M.home
    .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS"
M.rex = M.rex_bin .. "/rex"
M.dotfiles = M.home .. "/ghq/github.com/hagatasdelus/dotfiles"
M.scripts_bin = M.dotfiles .. "/scripts/darwin/bin"
M.editprompt = M.home .. "/.bun/bin/editprompt"

-- Key handlers run in the server, whose PATH has neither the user's bin nor rex.
M.env = {
    PATH = M.scripts_bin .. ":/opt/homebrew/bin:" .. M.home .. "/.bun/bin:"
        .. M.home .. "/.local/bin:" .. M.rex_bin .. ":" .. (os.getenv("PATH") or ""),
    REX_BIN_DIR = M.rex_bin,
}

function M.run(argv)
    local result, err = rex.exec(argv, { env = M.env })
    if result == nil then
        rex.log("error", argv[1] .. ": " .. tostring(err))
    end
    return result
end

-- The directory the pane last reported. A shell that uses OSC 7, such as
-- nushell, reports it as a file:// URL.
function M.pane_cwd(block_id)
    local result = rex.block.call("com.superlogical.terminal", "pwd", { block_id = block_id })
    local pwd = result and result.pwd
    if not pwd then
        return nil
    end
    return (pwd:gsub("^file://[^/]*", ""))
end

function M.foreground(block_id)
    local process = rex.block.call("com.superlogical.terminal", "process", { block_id = block_id })
    return process and process.foreground
end

M.EDITOR_LABEL_PREFIX = "📝 Prompting for "

function M.terminal_title(block_id)
    local title = rex.block.call("com.superlogical.terminal", "title", { block_id = block_id })
    return title and title.title or ""
end

function M.target_from_label(label)
    if not label or not label:find(M.EDITOR_LABEL_PREFIX, 1, true) then
        return nil
    end
    return label:match("%(([^()]+)%)$")
end

-- Keys pressed in an editor layer act on the pane the editor was opened for.
-- The second result says whether the keys came from such a layer.
function M.resolve_target(block_id)
    local described = rex.session.describe_block({ block_id = block_id })
    local label = described and described.block and described.block.label
    local target = M.target_from_label(label)
    if target then
        return target, true
    end
    return block_id, false
end

function M.tmpdir()
    return (os.getenv("TMPDIR") or "/tmp"):gsub("/+$", "")
end

function M.file_size(path)
    local file = io.open(path, "rb")
    if not file then
        return nil
    end
    local size = file:seek("end")
    file:close()
    return size
end

return M
