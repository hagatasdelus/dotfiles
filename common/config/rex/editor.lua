-- Open the prompt editor beside the pane, and bring it back when it is already open.
---@type Rex
---@diagnostic disable-next-line: undefined-global
local rex = rex
local support = require("support")

local M = {}

-- The target pane keeps this share of its rows, as in herdr's prefix+i.
local SPLIT_RATIO = 0.85

local function editor_label(target)
    local described = rex.session.describe_block({ block_id = target })
    local name = described and described.block and described.block.label or ""
    if name == "" or name == "shell" then
        name = support.terminal_title(target)
    end
    name = name:gsub("%s+", " "):gsub("^%s*(.-)%s*$", "%1")
    if name == "" then
        name = "pane"
    end

    local prefix = support.EDITOR_LABEL_PREFIX
    local short = prefix .. "(" .. target .. ")"
    local label = prefix .. name .. "(" .. target .. ")"
    if #label > 120 then
        return short
    end
    return label
end

function M.open(ctx)
    -- Focus an editor pane that is already open, or, when pressed from the editor
    -- pane, go back to the target pane.
    local resumed, err = rex.exec({
        support.editprompt,
        "resume",
        "--mux",
        "rex",
        "--target-pane",
        ctx.block_id,
    }, { env = support.env })
    if not resumed then
        -- The command never ran at all, which is not the same as having no editor
        -- pane to go back to. Say so rather than opening a split that would fail
        -- the same way.
        rex.log("error", "editprompt could not be run: " .. tostring(err))
        return true
    end
    if resumed.ok then
        return true
    end

    rex.session.new_split({
        anchor_id = ctx.block_id,
        direction = "vertical",
        side = "after",
        ratio = SPLIT_RATIO,
        focus = true,
        layout = rex.layout.block({
            flavor = "com.superlogical.terminal.shell",
            label = editor_label(ctx.block_id),
            options = {
                command = {
                    support.editprompt,
                    "open",
                    "--mux",
                    "rex",
                    "--target-pane",
                    ctx.block_id,
                    "--env",
                    "EDITPROMPT_TARGET_PANE=" .. ctx.block_id,
                    "--editor",
                    "nvim",
                    "--always-copy",
                },
                cwd = support.pane_cwd(ctx.block_id),
            },
        }),
    })
    return true
end

return M
