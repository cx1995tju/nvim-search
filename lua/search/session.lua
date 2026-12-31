-- Session state is captured by attach_mappings, which Telescope also invokes
-- on resume. Never retain a closed picker or install global key bindings.
local M = {}
local history = require("search.history")

local function cut(text, width)
  if vim.fn.strdisplaywidth(text) <= width then return text end
  local lo, hi = 0, vim.fn.strchars(text)
  while lo < hi do
    local mid = math.ceil((lo + hi) / 2)
    if vim.fn.strdisplaywidth(vim.fn.strcharpart(text, 0, mid)) < width then
      lo = mid
    else
      hi = mid - 1
    end
  end
  return vim.fn.strcharpart(text, 0, lo) .. "…"
end

function M.trail(s, width)
  local function crumb(i)
    local q = s.nodes[i].query
    if q == "" then q = "∅" end
    return width and cut(q, 20) or q
  end
  local at, n = s.at, #s.nodes
  local text = "[" .. crumb(at) .. "]"
  local pos = ("%d/%d"):format(at, n)
  for distance = 1, n - 1 do
    local left, right = at - distance, at + distance
    local both = text
    if left >= 1 then both = crumb(left) .. " → " .. both end
    if right <= n then both = both .. " → " .. crumb(right) end
    if width and vim.fn.strdisplaywidth(both) + (distance < math.max(at - 1, n - at) and #pos + 1 or 0) > width then
      if #pos + 4 > width then return pos end
      return pos .. " " .. cut(text, width - #pos - 1)
    end
    text = both
  end
  return text
end

local function titles(p, s)
  local node = s.nodes[s.at]
  local width = vim.api.nvim_win_get_width(p.results_win) - 4
  local info = node.scope
  if #s.nodes > 1 then
    local room = width - vim.fn.strdisplaywidth(info) - 3
    if room >= 3 then info = info .. " · " .. M.trail(s, room) end
  end
  local prompt = node.target .. " · " .. node.mode
  local function set(part, value)
    local border = p.layout[part].border
    if p[part .. "_title"] ~= value then
      p[part .. "_title"] = value
      if border then border:change_title(value) end
    end
  end
  set("prompt", prompt)
  set("results", cut(info, width))
end

-- Telescope skips tiebreak for late entries equal to the visible cutoff.
-- Encode the tie in the score itself. Lower scores rank first.
local function file_sorter(opts)
  local sorter = require("telescope.config").values.file_sorter(opts)
  local score = sorter.scoring_function
  function sorter:scoring_function(query, line, ...)
    local cost = score(self, query, line, ...)
    if query == "" or cost < 0 then return cost end

    local path = line:sub(1, 2) == "./" and line:sub(3) or line
    if path == query then return 0 end
    local exact_name = not query:find("/", 1, true) and path:sub(-#query - 1) == "/" .. query
    -- Compress the original cost to [0, 1), then break ties by path bytes.
    local tier = exact_name and 1 or 2
    return tier + cost / (1 + cost) + #path * 2 ^ -50
  end
  return sorter
end

local function visit(p, s, to, child)
  local node = child or s.nodes[to]
  if not node then return end
  history.save(p, s.nodes[s.at])
  if child then
    for i = #s.nodes, to, -1 do s.nodes[i] = nil end
    s.nodes[to] = child
  end
  s.at, s.busy = to, true
  p.sorter:_destroy()
  if node.target == "File" then
    p.sorter = file_sorter({})
  elseif node.mode == "Fuzzy" then
    p.sorter = require("telescope.config").values.generic_sorter({})
  else
    p.sorter = require("telescope.sorters").highlighter_only({})
  end
  p.sorter:_init()
  p:reset_selection()
  -- Change finder and prompt together. refresh + reset_prompt schedules two
  -- completions, the second one would reset the restored cursor.
  p.finder:close()
  p.finder = node.finder
  p._multi = require("telescope.pickers.multi"):new()
  p:reset_prompt(node.query)
  if child then vim.cmd("startinsert!") end
end

local function attach(p, s, map)
  p.search_session = s
  s.interrupted = s.busy
  -- Never convert a partial result list. Wait for this exact prompt, and
  -- discard the pending operation if the user keeps typing.
  local function ready(action)
    local query = p:_get_prompt()
    if s.busy or not p.manager or query ~= s.nodes[s.at].query then
      p.search_pending = { query = query, action = action }
    else
      action()
    end
  end
  local function advance(convert)
    ready(function()
      local child = history.child(p, s, convert)
      if child then visit(p, s, s.at + 1, child) end
    end)
  end
  local function navigate(delta)
    ready(function() visit(p, s, s.at + delta) end)
  end
  map("n", "/", function() advance(false) end, { desc = "二次模糊筛选" })
  map("i", "<C-Space>", function() advance(false) end, { desc = "二次模糊筛选" })
  map("n", "c", function() advance(true) end, { nowait = true, desc = "文件 ↔ 内容" })
  map("n", "y", function()
    ready(function() require("search.scope").copy(p, s) end)
  end, { nowait = true, desc = "复制搜索结果" })
  map("n", "a", function()
    ready(function() require("search.agent").open(p, s) end)
  end, { nowait = true, desc = "准备 AI 上下文" })
  map("n", "<C-o>", function() navigate(-1) end, { desc = "搜索后退" })
  map("n", "<C-i>", function() navigate(1) end, { desc = "搜索前进" })
  if s.nodes[1].buffer then
    -- current_buffer_fuzzy_find's Enter moves inside the original buffer.
    -- Once converted, entries require normal Telescope file navigation.
    map({ "n", "i" }, "<CR>", function(buf)
      if s.nodes[s.at].buffer == vim.api.nvim_win_get_buf(p.original_win_id) then
        return require("telescope.actions").select_default(buf)
      end
      return require("telescope.actions.set").select(buf, "default")
    end, { desc = "打开选中条目" })
  end
  p._on_input_filter_cb = function(prompt)
    local node = s.nodes[s.at]
    if p.search_pending and p.search_pending.query ~= prompt then p.search_pending = nil end
    if prompt ~= node.query then
      node.selection = nil
      p._multi = require("telescope.pickers.multi"):new()
    end
    node.query, s.busy = prompt, true
    titles(p, s)
    if s.at == 1 and s.filter then return s.filter(prompt) end
  end
  if not s.attached then
    s.attached = true
    p:register_completion_callback(function(current)
      if current.search_session ~= s then return end
      s.busy = false
      s.processed, s.filtered = current.stats.processed, current.stats.filtered
      history.restore(current, s.nodes[s.at])
      local pending = current.search_pending
      current.search_pending = nil
      if pending and pending.query == current:_get_prompt() then pending.action() end
    end)
  elseif p.cache_picker and p.cache_picker.is_cached then
    -- A cached picker has entries but Telescope starts its counters at zero.
    vim.api.nvim_create_autocmd("User", {
      pattern = "TelescopeResumePost", once = true,
      callback = function()
        if p.closed then return end
        if s.interrupted then
          s.interrupted = false
          p:refresh(nil, { reset_prompt = false })
          return
        end
        s.busy = false
        p.stats.processed, p.stats.filtered = s.processed, s.filtered
        p:get_status_updater(p.prompt_win, p.prompt_bufnr)({ completed = true })
        titles(p, s)
      end,
    })
  end
end

function M.configure(name, opts, config, literal)
  local files = name == "find_files"
  local buffer = name == "current_buffer_fuzzy_find"
  local root = opts.cwd or vim.fn.getcwd()
  if not buffer then opts.cwd = root end
  if files and not opts.sorter then opts.sorter = file_sorter(opts) end
  local node = {
    scope = buffer and "Buffer" or (not literal and opts.prompt_title) or "CWD",
    target = files and "File" or "Content",
    mode = (files or buffer) and "Fuzzy" or (literal and "Grep · Literal" or "Grep"),
    query = opts.default_text or "", buffer = buffer and vim.api.nvim_get_current_buf(),
  }
  local s = {
    at = 1, nodes = { node }, root = root, program = config.grep_program,
    ignore_case = type(opts.additional_args) == "table" and vim.tbl_contains(opts.additional_args, "--ignore-case"),
    filter = opts.on_input_filter_cb, ai = config.ai or {},
    source = buffer and require("search.context").source() or nil,
  }
  -- Only the active manager is cached. Truncation would silently narrow the
  -- next scope when using / or c immediately after resuming.
  opts.cache_picker = { limit_entries = 0 }
  opts.only_sort_text = true
  local mappings = opts.attach_mappings
  opts.attach_mappings = function(buf, map)
    local defaults = not mappings or mappings(buf, map)
    attach(require("telescope.actions.state").get_current_picker(buf), s, map)
    return defaults
  end
end

return M
