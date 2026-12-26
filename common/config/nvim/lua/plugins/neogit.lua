return {
    "https://github.com/NeogitOrg/neogit",
    cond = not require("hagata.env").is_vscode(),
    dependencies = {
        "https://github.com/m00qek/baleia.nvim",
    },
    cmd = "Neogit",
    keys = {
        {
            "<Leader>lg",
            function()
                require("neogit").open()
            end,
            desc = "Neogit",
        },
        {
            "<Leader>ll",
            function()
                require("neogit").action("log", "log_current", { "--graph", "--color", "--decorate" })()
            end,
            desc = "Neogit Log",
        },
        {
            "<Leader>lk",
            function()
                local file = vim.api.nvim_buf_get_name(0)
                require("neogit").action("log", "log_current", { "--graph", "--color", "--decorate", "--", file })()
            end,
            desc = "Neogit Log File",
        },
    },
    opts = {
        kind = "floating",
        floating = {
            width = 0.97,
            height = 0.97,
        },
        log_view = {
            kind = "floating",
        },
        commit_editor = {
            kind = "floating",
        },
        log_pager = {
            "delta",
            "--dark",
            "--paging=never",
        },
    },
    config = function(_, opts)
        vim.g.baleia = require("baleia").setup({})
        require("neogit").setup(opts)
    end,
}
