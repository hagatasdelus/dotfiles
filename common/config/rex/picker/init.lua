local Picker = rex.block_type {
    name = "com.hagatasdelus.picker.ghq",
    title = "Repositories",
}

local style = rex.tui.style
local dim = style { fg = "bright_black" }
local bold = style { bold = true }
local accent = style { fg = "#80F2BD", bold = true }
local selected = style { reverse = true }

local function path_env()
    return { PATH = rex.exec.login_path() }
end

local function lines(text)
    local out = {}
    for line in (text or ""):gmatch("[^\n]+") do
        out[#out + 1] = line
    end
    return out
end

local function pad(text, width)
    local w = rex.text.width(text)
    if w >= width then
        return rex.text.truncate(text, width)
    end
    return text .. string.rep(" ", width - w)
end

local function shell_quote(text)
    return "'" .. text:gsub("'", "'\\''") .. "'"
end

local function history_path()
    -- Shared with ghq_fzf so both pickers use the same MRU order.
    local home = os.getenv("HOME") or ""
    local cache = os.getenv("XDG_CACHE_HOME")
    if not cache or cache == "" then
        cache = home .. "/.cache"
    end
    return cache .. "/ghq_fzf/history"
end

local function read_history()
    local data = rex.fs.read(history_path())
    if not data then
        return {}
    end
    local order = {}
    for _, line in ipairs(lines(data)) do
        table.insert(order, 1, line)
    end
    return order
end

local function save_history(label)
    local path = history_path()
    local dir = path:match("^(.*)/[^/]+$")
    if dir then
        rex.fs.mkdir(dir)
    end
    local kept = {}
    for _, line in ipairs(lines(rex.fs.read(path))) do
        if line ~= label then
            kept[#kept + 1] = line
        end
    end
    kept[#kept + 1] = label
    rex.fs.write(path, table.concat(kept, "\n") .. "\n")
end

local function fuzzy_score(text, query)
    local haystack = text:lower()
    local needle = query:lower()
    local found = haystack:find(needle, 1, true)
    if found then
        return 100 - found * 0.1 - (#haystack - #needle) * 0.01
    end
    local score, start, previous = 0, 1, -2
    for i = 1, #needle do
        local at = haystack:find(needle:sub(i, i), start, true)
        if not at then
            return nil
        end
        if at == previous + 1 then
            score = score + 8
        end
        if at == 1 or haystack:sub(at - 1, at - 1):match("[%s/%._%-]") then
            score = score + 4
        end
        score = score - (at - start) * 0.2
        previous = at
        start = at + 1
    end
    return score - (#haystack - #needle) * 0.01
end

local function load_repositories()
    local env = path_env()
    local root_result = rex.exec({ "ghq", "root" }, { env = env })
    local root = root_result and root_result.ok and root_result.stdout:gsub("%s+$", "")
    if not root or root == "" then
        root = (os.getenv("HOME") or "") .. "/ghq"
    end
    local list_result = rex.exec({ "ghq", "list" }, { env = env })
    if not list_result or not list_result.ok then
        return nil, "ghq list failed"
    end
    local by_label = {}
    local rows = {}
    for _, label in ipairs(lines(list_result.stdout)) do
        local row = { label = label, path = root .. "/" .. label }
        rows[#rows + 1] = row
        by_label[label] = row
    end
    local ordered = {}
    local used = {}
    for _, label in ipairs(read_history()) do
        local row = by_label[label]
        if row and not used[label] then
            ordered[#ordered + 1] = row
            used[label] = true
        end
    end
    for _, row in ipairs(rows) do
        if not used[row.label] then
            ordered[#ordered + 1] = row
        end
    end
    return ordered
end

local function repository_preview(path)
    local env = path_env()
    local out = {}
    local status = rex.exec({ "git", "-C", path, "status", "-s" }, { env = env })
    if status and status.ok then
        for _, line in ipairs(lines(status.stdout)) do
            if #out >= 12 then
                break
            end
            out[#out + 1] = line
        end
    end
    if #out > 0 then
        out[#out + 1] = ""
    end
    local listing = rex.exec({ "eza", "-1a", path }, { env = env })
    if not listing or not listing.ok or listing.stdout == "" then
        listing = rex.exec({ "/bin/ls", "-1a", path }, { env = env })
    end
    if listing and listing.ok then
        for _, line in ipairs(lines(listing.stdout)) do
            if #out >= 60 then
                break
            end
            out[#out + 1] = line
        end
    end
    return out
end

function Picker:ensure()
    if self.ready then
        return
    end
    self.ready = true
    self.field = rex.tui.field { text = "" }
    self.query = ""
    self.sel = 1
    self.scroll = 1
    self.preview_cache = {}
    self.target = self.options and self.options.target
    local rows, err = load_repositories()
    if rows then
        self.rows = rows
    else
        self.rows = {}
        self.error = err
    end
    self:refilter()
end

function Picker:refilter()
    local query = self.query or ""
    if query == "" then
        self.view = {}
        for i, row in ipairs(self.rows) do
            self.view[i] = row
        end
    else
        local matches = {}
        for i, row in ipairs(self.rows) do
            local score = fuzzy_score(row.label, query)
            if score then
                matches[#matches + 1] = { row = row, score = score, index = i }
            end
        end
        table.sort(matches, function(a, b)
            if a.score ~= b.score then
                return a.score > b.score
            end
            return a.index < b.index
        end)
        self.view = {}
        for i, match in ipairs(matches) do
            self.view[i] = match.row
        end
    end
    self.sel = 1
    self.scroll = 1
    self:refresh_preview()
end

function Picker:refresh_preview()
    local row = self.view and self.view[self.sel or 1]
    if not row then
        self.preview = nil
        return
    end
    local cached = self.preview_cache[row.path]
    if not cached then
        cached = repository_preview(row.path)
        self.preview_cache[row.path] = cached
    end
    self.preview = cached
end

function Picker:set_query(query)
    self:ensure()
    self.query = query
    self.field.text = query
    self:refilter()
end

function Picker:move(delta)
    self:ensure()
    if #self.view == 0 then
        return
    end
    self.sel = math.max(1, math.min(#self.view, (self.sel or 1) + delta))
    self:refresh_preview()
end

function Picker:accept()
    self:ensure()
    local row = self.view and self.view[self.sel or 1]
    if not row then
        return
    end
    save_history(row.label)
    if self.target then
        local result, err = rex.block(self.target):write { data = "cd " .. shell_quote(row.path) .. "\r" }
        if not result then
            self.error = "Could not send cd: " .. tostring(err)
            return
        end
    end
    self:close()
end

function Picker:draw_list(frame)
    if self.error then
        frame:print(1, 1, dim(self.error))
        return
    end
    if #self.view == 0 then
        frame:print(1, 1, dim("No matching repositories"))
        return
    end
    local height = math.max(1, frame.height)
    local sel = self.sel or 1
    local top = self.scroll or 1
    if sel < top then
        top = sel
    end
    if sel >= top + height then
        top = sel - height + 1
    end
    self.scroll = top
    local width = math.max(1, frame.width)
    for i = top, math.min(#self.view, top + height - 1) do
        local row = self.view[i]
        local y = i - top + 1
        local prefix = i == sel and "› " or "  "
        local text = pad(prefix .. row.label, width)
        if i == sel then
            frame:print(1, y, selected(text))
        else
            frame:print(1, y, text)
        end
    end
end

function Picker:draw_preview(frame)
    local row = self.view and self.view[self.sel or 1]
    if not row then
        return
    end
    frame:print(1, 1, bold(rex.text.truncate(row.label, frame.width)))
    local preview = self.preview or {}
    for i = 1, math.min(#preview, frame.height - 1) do
        local line = preview[i]
        if rex.text.width(line) > frame.width then
            line = rex.text.truncate(line, frame.width)
        end
        frame:print(1, i + 1, dim(line))
    end
end

function Picker:draw(screen)
    self:ensure()
    if screen.width < 32 or screen.height < 6 then
        screen:print(1, 1, "Expand the repository picker")
        return
    end
    local title_row, rest = screen:cut_top(1)
    local query_row, body = rest:cut_top(1)
    local main, footer = body:cut_bottom(1)
    title_row:print(1, 1, accent("Repositories"))
    title_row:print_right(1, dim(#self.view .. " / " .. #self.rows))
    local prompt, field_area = query_row:cut_left(2)
    prompt:print(1, 1, bold(">"))
    field_area:field(self.field)
    local list_area = main
    local preview_area = nil
    if main.width >= 80 then
        list_area, preview_area = main:cut_right(math.min(44, math.floor(main.width * 0.45)))
    end
    self:draw_list(list_area)
    if preview_area then
        self:draw_preview(preview_area)
    end
    footer:hints {
        { key = "enter", label = "cd" },
        { key = "↑↓", label = "move" },
        { key = "esc", label = "close" },
    }
end

function Picker:create()
    self:ensure()
end

local function insert_text(self, text)
    self:ensure()
    self:set_query((self.query or "") .. text)
end

for code = 33, 126 do
    local ch = string.char(code)
    Picker.keys[ch] = function(self)
        insert_text(self, ch)
    end
end

Picker.keys.space = function(self)
    insert_text(self, " ")
end

Picker.keys.backspace = function(self)
    self:ensure()
    local query = self.query or ""
    if query == "" then
        return
    end
    local start = utf8.offset(query, -1)
    self:set_query(start and query:sub(1, start - 1) or "")
end

Picker.keys.down = function(self)
    self:move(1)
end

Picker.keys.up = function(self)
    self:move(-1)
end

Picker.keys.enter = function(self)
    self:accept()
end

Picker.keys.escape = function(self)
    self:close()
end

Picker.keys["ctrl+u"] = function(self)
    self:set_query("")
end

Picker.on = Picker.on or {}
Picker.on["paste"] = function(self, ev)
    if ev and ev.text and ev.text ~= "" then
        insert_text(self, ev.text)
    end
end
