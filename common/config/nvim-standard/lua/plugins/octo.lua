return {
    "pwntester/octo.nvim",
    cond = not require("hagata.env").is_vscode(),
    dependencies = {
        "https://github.com/nvim-lua/plenary.nvim",
        "https://github.com/folke/snacks.nvim",
        "https://github.com/nvim-tree/nvim-web-devicons",
    },
    cmd = "Octo",
    event = "BufReadCmd octo://*",
    keys = {
        {
            "<Leader>oi",
            "<Cmd>Octo issue list<CR>",
            desc = "List GitHub Issues",
        },
        {
            "<Leader>op",
            "<Cmd>Octo pr list<CR>",
            desc = "List GitHub Pull Requests",
        },
        {
            "<Leader>os",
            function()
                require("octo.utils").create_base_search_command({ include_current_repo = true })
            end,
            desc = "Search GitHub",
        },
    },
    opts = {
        picker = "snacks",
        enable_builtin = true,
    },
    init = function()
        vim.api.nvim_create_autocmd("FileType", {
            pattern = "octo",
            callback = function()
                vim.keymap.set("n", "K", function()
                    require("octo").on_cursor_hold()
                end, { buffer = true, desc = "Show details under cursor" })
            end,
        })
    end,
    config = function(_, opts)
        vim.treesitter.language.register("markdown", "octo")
        require("octo").setup(opts)

        -- Neovim 0.12 can crash when undo history is cleared with a global
        -- undolevels=-1 and an autocmd writes to a new buffer in between.
        -- Octo calls clear_history on every render, so keep the change local.
        local octo_utils = require("octo.utils")
        ---@diagnostic disable-next-line: duplicate-set-field
        function octo_utils.clear_history()
            local old_undolevels = vim.bo.undolevels
            vim.bo.undolevels = -1
            vim.cmd([[exe "normal a \<BS>"]])
            vim.bo.undolevels = old_undolevels
        end
    end,
}
