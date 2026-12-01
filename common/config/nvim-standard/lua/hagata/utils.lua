local M = {}

---@param file_path string
M.open_file_with_quicklook = function(file_path)
    if vim.fn.executable("qlmanage") == 1 then
        local command = { "silent", "!qlmanage", "-p", vim.fn.shellescape(file_path), "&" }
        vim.cmd(table.concat(command, " "))
    else
        vim.notify("QuickLook is not available on this system.", vim.log.levels.ERROR)
    end
end

---@param func function
---@param ms number
function M.debounce(func, ms)
    local timer = assert(vim.uv.new_timer())
    local wrapped_func = vim.schedule_wrap(func)

    return function(...)
        local args = { ... }

        timer:stop()

        timer:start(ms, 0, function()
            wrapped_func(unpack(args))
        end)
    end
end

return M
