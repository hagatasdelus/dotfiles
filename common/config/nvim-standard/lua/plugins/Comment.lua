return {
    "https://github.com/numToStr/Comment.nvim",
    keys = {
        { "gcc", mode = "n" },
        { "gc", mode = { "n", "x" } },
        { "gb", mode = { "n", "x" } },
    },
    config = function()
        require("Comment").setup()
    end,
}
