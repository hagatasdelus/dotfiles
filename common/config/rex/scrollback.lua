-- Show a pane's earlier output in an editor layer, where it can be quoted.
--
-- A full-screen program keeps its own history and the terminal keeps none, so
-- the transcript comes from the agent's session file when the pane runs a known
-- agent, and falls back to the terminal's own scrollback otherwise.
---@type Rex
---@diagnostic disable-next-line: undefined-global
local rex = rex
local support = require("support")

local M = {}

-- Keep the newest part of a long transcript; older messages are rarely quoted.
local TRANSCRIPT_LINES = 2000

local function temp_path(prefix, target, extension)
    return support.tmpdir()
        .. "/"
        .. prefix
        .. target:gsub("[^%w_-]", "-")
        .. extension
end

local function load_transcript(target, path)
    local process = support.foreground(target)
    if not process or not process.pid then
        return false
    end
    local result = rex.exec({
        "/bin/sh",
        "-c",
        '"$1" --pid "$2" --name "$3" --path "$4" --dir "$5" --lines "$6" > "$7"',
        "sh",
        support.dotfiles .. "/scripts/darwin/agent-transcript.sh",
        tostring(process.pid),
        process.name or "",
        process.invoked_path or "",
        process.cwd or "",
        tostring(TRANSCRIPT_LINES),
        path,
    }, { env = support.env })
    if not result or not result.ok or (support.file_size(path) or 0) == 0 then
        os.remove(path)
        return false
    end
    return true
end

local function capture_scrollback(target, path)
    local result = rex.exec({
        "/bin/sh",
        "-c",
        '"$1" capture -b "$2" --trim --unwrap > "$3"',
        "sh",
        support.rex,
        target,
        path,
    }, { env = support.env })
    if not result then
        return nil, "rex capture could not be run"
    end
    if not result.ok then
        os.remove(path)
        return nil, result.stderr ~= "" and result.stderr or "rex capture failed"
    end
    return true
end

local function open_editor(target, path, return_to)
    -- Start at the end: the newest output is what a scrollback is opened for.
    local script = 'NVIM_NOTTYFAST=1 EDITPROMPT_TARGET_PANE="$3" nvim + "$1"; rm -f "$1"; "$2" block focus "$4"; "$2" block close "$REX_BLOCK"'
    local created, create_err = rex.session.new_layer({
        bounds = { 0, 0, 1, 1 },
        focus = true,
        layout = rex.layout.block({
            flavor = "com.superlogical.terminal.shell",
            label = "📜 Scrollback (" .. target .. ")",
            options = {
                command = { "/bin/sh", "-c", script, "sh", path, support.rex, target, return_to },
                cwd = support.pane_cwd(target),
            },
        }),
    })
    if not created then
        os.remove(path)
        rex.log("error", "scrollback: " .. tostring(create_err))
    end
end

function M.open(ctx)
    local target, from_editor = support.resolve_target(ctx.block_id)
    -- Closing the scrollback goes back to the pane the key was pressed in. That
    -- is the editor pane when the key came from one, and the target otherwise.
    local return_to = from_editor and ctx.block_id or target
    local path = temp_path("rex-scrollback-", target, ".txt")
    local saved = load_transcript(target, path)
    if not saved then
        local ok, err = capture_scrollback(target, path)
        if not ok then
            rex.log("error", "scrollback: " .. tostring(err))
            return true
        end
    end

    if (support.file_size(path) or 0) <= 1 then
        os.remove(path)
        return true
    end
    open_editor(target, path)
    return true
end

return M
