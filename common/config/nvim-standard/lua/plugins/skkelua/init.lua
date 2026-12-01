return {
    {
        "https://github.com/kjuq/skkelua.nvim",
        enabled = true,
        event = "VeryLazy",
        cond = not require("hagata.env").is_vscode(),
        keys = {
            {
                "<C-j>",
                "a<Plug>(skkelua-enable)",
                mode = "n",
                remap = true,
                silent = true,
            },
            {
                "<C-j>",
                "<Plug>(skkelua-enable)",
                mode = { "i", "c", "t" },
                remap = true,
                silent = true,
            },
        },
        opts = function()
            local function dict(ext)
                local lazy_root = require("lazy.core.config").options.root
                return vim.fs.joinpath(lazy_root, "dict", "SKK-JISYO." .. ext)
            end

            vim.iter({
                Eiji = "Comment",
                Hira = "String",
                Kata = "Constant",
                Hankata = "Number",
                Zenkaku = "Special",
                Abbrev = "Identifier",
            }):each(function(mode, link)
                vim.api.nvim_set_hl(0, "SkkeluaIndicator" .. mode, { link = link })
            end)

            local azik = require("plugins.skkelua.azik")
            azik.register()

            return {
                kanaTable = "azik",
                eggLikeNewline = true,
                globalDictionaries = vim.tbl_map(dict, {
                    "L",
                    "emoji",
                    "law",
                    "propernoun",
                    "geo",
                    "station",
                    "hukugougo",
                    "jinmei",
                    "fullname",
                    "edict2",
                    "assoc",
                }),
                completionRankFile = vim.fs.joinpath(vim.fn.stdpath("cache"), "rank.json"),
                immediatelyCancel = false,
                markerHenkan = "",
                markerHenkanSelect = "",
                completion = { enabled = false },
                indicator = {
                    border = "none",
                    alwaysShown = true,
                    fadeOutMs = 2000,
                    eijiText = "A",
                    ignoreFt = {
                        "TelescopePrompt",
                        "lazy",
                        "mason",
                        "snacks_dashboard",
                        "snacks_picker_input",
                    },
                },
            }
        end,
        config = function(_, opts)
            local skkelua = require("skkelua")
            skkelua.setup(opts)
            skkelua.initialize()
        end,
    },
    { "https://github.com/skk-dev/dict", lazy = true },
}
