local M = {}

-- Native fzf matches bytes. Use whole characters for non-ASCII queries.
function M.sorter(opts)
  local ok, sorter = pcall(function()
    return require("telescope").extensions.fzf.native_fzf_sorter()
  end)
  if not ok then sorter = require("telescope.sorters").get_fzy_sorter(opts) end

  local score, highlight = sorter.scoring_function, sorter.highlighter
  local previous, unicode, first
  function sorter:scoring_function(query, line, ...)
    if query ~= previous then
      previous = query
      unicode = query:find("[\128-\255]")
      -- Cheap rejection before calling matchfuzzypos for every path.
      first = query:match("[\228-\233][\128-\191][\128-\191]")
    end
    if not unicode then return score(self, query, line, ...) end
    if first and not line:find(first, 1, true) then return -1 end
    local value = vim.fn.matchfuzzypos({ line }, query)[3][1]
    return value and 1 / (1 + math.exp(value / 100)) or -1
  end

  function sorter:highlighter(query, line)
    if not query:find("[\128-\255]") then return highlight(self, query, line) end
    if self.__highlight_prefilter then query = self:__highlight_prefilter(query) end
    local ranges = {}
    for _, i in ipairs(vim.fn.matchfuzzypos({ line }, query)[2][1] or {}) do
      ranges[#ranges + 1] = {
        start = vim.str_byteindex(line, "utf-32", i) + 1,
        finish = vim.str_byteindex(line, "utf-32", i + 1),
      }
    end
    return ranges
  end
  return sorter
end

-- Selections belong to the current query. Reset before Telescope rebuilds
-- the result list, including entries which the next query will hide.
local function track_query(event)
  local picker = require("telescope.actions.state").get_current_picker(event.buf)
  if not picker then return end
  local multi = require("telescope.pickers.multi")
  local function query()
    local line = vim.api.nvim_buf_get_lines(event.buf, 0, 1, false)[1] or ""
    return line:sub(#picker.prompt_prefix + 1)
  end
  local previous = query()
  vim.api.nvim_buf_attach(event.buf, false, {
    on_lines = function()
      local current = query()
      if current ~= previous then
        previous = current
        picker._multi = multi:new()
      end
    end,
  })
end

local function status_text(picker, opts)
  local total = picker.stats.processed or 0
  local hits = total - (picker.stats.filtered or 0)
  local busy = opts and not opts.completed and "*" or ""
  local count = #picker:get_multi_selection()
  local text = ("%s%d selected  %d/%d"):format(busy, count, hits, total)
  local width = vim.api.nvim_win_get_width(picker.prompt_win)
  local col = vim.api.nvim_win_get_cursor(picker.prompt_win)[2]
  return width - col > #text + 2 and text or ""
end

function M.toggle_all(buf)
  local picker = require("telescope.actions.state").get_current_picker(buf)
  if not picker.manager or picker.manager:num_results() == 0 then return end
  local actions = require("telescope.actions")
  if #picker:get_multi_selection() == picker.manager:num_results() then
    actions.drop_all(buf)
  else
    actions.select_all(buf)
  end
end

function M.quick_help(buf)
  require("search.help").open(buf)
end

function M.setup(mappings)
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("SearchQuerySelection", { clear = true }),
    pattern = "TelescopePrompt",
    callback = track_query,
  })
  local telescope = require("telescope")
  telescope.setup({
    defaults = {
      layout_config = {
        horizontal = { prompt_position = "top" },
        vertical = { prompt_position = "top" },
      },
      sorting_strategy = "ascending",
      get_status_text = status_text,
      file_sorter = M.sorter,
      generic_sorter = M.sorter,
      mappings = mappings,
    },
    extensions = { fzf = { override_file_sorter = false, override_generic_sorter = false } },
  })
  local ok, err = pcall(telescope.load_extension, "fzf")
  if not ok then vim.notify("Using Lua fuzzy matching: " .. tostring(err), vim.log.levels.WARN) end
end

return M
