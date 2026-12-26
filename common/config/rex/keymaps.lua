---@type Rex
---@diagnostic disable-next-line: undefined-global
local rex = rex

local support = require("support")
local editor = require("editor")
local scrollback = require("scrollback")

-- Shared tmux/Herdr prefix: let the prefix reach programs that use it.
rex.bind("ctrl+q>ctrl+q", "pane.send_key", { key = "ctrl+q" })

-- tmux repeat mode
rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+q>r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")

rex.bind("ctrl+q>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+q>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+q>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+q>l", "pane.focus", { direction = "right" })

rex.bind("ctrl+p", "client.tab.previous")
rex.bind("ctrl+n", "client.tab.next")

rex.bind("ctrl+q>shift+h", "pane.resize", { amount = 5, direction = "left" })
rex.bind("repeat/shift+h", "pane.resize", { amount = 5, direction = "left" })
rex.bind("ctrl+q>shift+j", "pane.resize", { amount = 5, direction = "down" })
rex.bind("repeat/shift+j", "pane.resize", { amount = 5, direction = "down" })
rex.bind("repeat/shift+k", "pane.resize", { amount = 5, direction = "up" })
rex.bind("ctrl+q>shift+l", "pane.resize", { amount = 5, direction = "right" })
rex.bind("repeat/shift+l", "pane.resize", { amount = 5, direction = "right" })

-- Herdr resize mode
rex.mode("resize", { exclusive = true })
rex.bind("resize/enter", "client.mode.exit")
rex.bind("resize/escape", "client.mode.exit")

rex.bind("ctrl+q>shift+4", "session.rename")
rex.bind("ctrl+q>shift+w", "session.new")
rex.bind("ctrl+q>w", "session.switch")
rex.bind("cmd+w", "client.tab.close")
rex.bind("cmd+1", "client.tab.goto", { index = 1 })
rex.bind("cmd+2", "client.tab.goto", { index = 2 })
rex.bind("cmd+3", "client.tab.goto", { index = 3 })
rex.bind("cmd+4", "client.tab.goto", { index = 4 })
rex.bind("cmd+5", "client.tab.goto", { index = 5 })
rex.bind("cmd+6", "client.tab.goto", { index = 6 })
rex.bind("cmd+7", "client.tab.goto", { index = 7 })
rex.bind("cmd+8", "client.tab.goto", { index = 8 })
rex.bind("cmd+9", "client.tab.goto", { index = 9 })
rex.bind("ctrl+q>=", "pane.split", { direction = "right" })
rex.bind("ctrl+q>shift+[Minus]", "pane.split", { direction = "right" })
-- | is shift+[IntlYen] on a JIS keyboard and shift+[Backslash] on US.
rex.bind("ctrl+q>shift+[IntlYen]", "pane.split", { direction = "right" })
rex.bind("ctrl+q>shift+[Backslash]", "pane.split", { direction = "right" })
rex.bind("ctrl+q>-", "pane.split", { direction = "down" })
rex.bind("ctrl+q>x", "pane.close")
rex.bind("ctrl+q>z", "pane.zoom")
rex.bind("ctrl+shift+h", "pane.focus", { direction = "left" })
rex.bind("ctrl+shift+j", "pane.focus", { direction = "down" })
rex.bind("ctrl+shift+k", "pane.focus", { direction = "up" })
rex.bind("ctrl+shift+l", "pane.focus", { direction = "right" })
rex.bind("ctrl+shift+p", "session.switch")
rex.bind("ctrl+q>s", "client.mode.enter", { name = "resize" })
rex.bind("resize/left", "pane.resize", { direction = "left" })
rex.bind("resize/down", "pane.resize", { direction = "down" })
rex.bind("resize/up", "pane.resize", { direction = "up" })
rex.bind("resize/right", "pane.resize", { direction = "right" })

rex.bind("ctrl+q>shift+e", scrollback.open)
rex.bind("ctrl+q>i", editor.open)

if rex.plugin then
    rex.bind("ctrl+q>g", function(ctx)
        rex.session.new_layer({
            bounds = { 0.12, 0.12, 0.76, 0.72 },
            focus = true,
            layout = rex.layout.block({
                flavor = "com.hagatasdelus.picker.ghq",
                label = "Repositories",
                options = { target = ctx.block_id },
            }),
        })
        return true
    end)
end

local function open_popup(command)
    local shell = 'export PATH="'
        .. support.env.PATH
        .. '"; export REX_BIN_DIR="'
        .. support.rex_bin
        .. '"; '
        .. command
        .. '; rex block close "$REX_BLOCK"'
    rex.session.new_layer({
        bounds = { 0.1, 0.1, 0.8, 0.8 },
        focus = true,
        layout = rex.layout.block({
            flavor = "com.superlogical.terminal.shell",
            options = { command = { "/bin/sh", "-c", shell } },
        }),
    })
    return true
end

rex.bind("ctrl+q>m>m", function()
    support.run({ support.scripts_bin .. "/winmax", "maximize" })
    return true
end)

rex.bind("ctrl+q>m>shift+m", function()
    return open_popup(support.scripts_bin .. "/winmax maximize --search")
end)

rex.bind("ctrl+q>m>r", function()
    support.run({ support.scripts_bin .. "/winmax", "restore" })
    return true
end)

rex.bind("ctrl+q>m>shift+r", function()
    return open_popup(support.scripts_bin .. "/winmax restore --search")
end)

rex.bind("ctrl+q>shift+k", function()
    support.run({ support.scripts_bin .. "/keyboard-layout", "toggle" })
    return true
end)

rex.bind("ctrl+q>ctrl+k", function()
    return open_popup(support.scripts_bin .. "/keyboard-layout select")
end)

rex.bind("ctrl+q>shift+c", function()
    return open_popup(support.dotfiles .. "/scripts/darwin/caffeinate.sh")
end)

rex.bind("alt+cmd+d", function(ctx)
    rex.session.new_split({
        anchor_id = ctx.block_id,
        direction = "horizontal",
        side = "after",
        ratio = 0.5,
        focus = true,
        layout = rex.layout.block({
            flavor = "com.superlogical.terminal.shell",
            options = {
                command = {
                    "/bin/sh",
                    "-c",
                    'export PATH="' .. support.env.PATH .. '"; exec terminal-browser',
                },
                cwd = support.pane_cwd(ctx.block_id),
            },
        }),
    })
    return true
end)
