return {
    {
        "https://github.com/rebelot/kanagawa.nvim",
        event = { "UiEnter", "ColorScheme" },
        cond = not require("hagata.env").is_vscode(),
        priority = 1000,
        build = ":KanagawaCompile",
        opts = function()
            return {
                background = {
                    dark = "dragon",
                    light = "lotus",
                },
                compile = false,
                transparent = true,
                dimInactive = false,
                colors = {
                    theme = {
                        all = {
                            ui = {
                                bg_gutter = "none",
                            },
                        },
                    },
                },
                overrides = function(colors)
                    local theme = colors.theme
                    return {
                        StatusLine = { link = "Normal" },
                        StatusLineNC = { link = "Normal" },

                        NormalFloat = { bg = "none" },
                        FloatBorder = { bg = "none" },
                        FloatTitle = { bg = "none" },

                        TelescopeTitle = { fg = theme.ui.special, bold = true },
                        TelescopePromptNormal = { bg = theme.ui.bg_p1 },
                        TelescopePromptBorder = { fg = theme.ui.bg_p1, bg = theme.ui.bg_p1 },
                        TelescopeResultsNormal = { fg = theme.ui.fg_dim, bg = theme.ui.bg_m1 },
                        TelescopeResultsBorder = { fg = theme.ui.bg_m1, bg = theme.ui.bg_m1 },
                        TelescopePreviewNormal = { bg = theme.ui.bg_dim },
                        TelescopePreviewBorder = { bg = theme.ui.bg_dim, fg = theme.ui.bg_dim },

                        NoiceVirtualText = { bg = theme.ui.bg_search },
                    }
                end,
            }
        end,
        config = function(_, opts)
            local kanagawa = require("kanagawa")
            kanagawa.setup(opts)

            vim.api.nvim_create_autocmd("ColorSchemePre", {
                group = vim.api.nvim_create_augroup("KanagawaTransparent", { clear = true }),
                pattern = "kanagawa*",
                callback = function(args)
                    local scheme = args.match

                    if scheme == "kanagawa-lotus" then
                        kanagawa.setup({ transparent = false })
                    else
                        kanagawa.setup({ transparent = true })
                    end
                end,
            })
            vim.cmd.colorscheme("kanagawa-dragon")
        end,
    },
}
