-- Run from the plugin directory with Neovim, Telescope, plenary and rg.
local root = vim.fn.getcwd()
local lazy = vim.fn.stdpath("data") .. "/lazy/"
for _, path in ipairs({ root, lazy .. "plenary.nvim", lazy .. "telescope.nvim" }) do
  vim.opt.runtimepath:prepend(path)
end
-- Keep the real system clipboard untouched.
local copied
local function copy(lines) copied = lines end
local function paste() return { copied or {}, "v" } end
vim.g.clipboard = {
  name = "test", copy = { ["+"] = copy, ["*"] = copy },
  paste = { ["+"] = paste, ["*"] = paste }, cache_enabled = 0,
}
local search = require("search")
search.setup({ ai = { agent = "clipboard" } })
local picker
local function check(at, hits, selected)
  assert(vim.wait(4000, function()
    local s = picker.search_session
    return s.at == at and not s.busy and picker.manager and picker.manager:num_results() == hits
      and s.nodes[at].query == picker:_get_prompt()
  end, 10), ("step %d expected %d hits"):format(at, hits))
  assert(#picker:get_multi_selection() == (selected or 0))
end
local function press(key)
  local binding = vim.fn.maparg(key, "n", false, true)
  assert(binding.buffer == 1, key)
  binding.callback()
end
-- Reproduce the cutoff independently of native fzf and filesystem order.
local function check_file_ranking()
  local config = require("telescope.config").values
  local original = config.file_sorter
  config.file_sorter = function()
    return require("telescope.sorters").new({
      scoring_function = function(_, query, path)
        if not path:find(query, 1, true) then return -1 end
        return path:match("%.bak$") and 0.1 or 0.5
      end,
    })
  end
  local opts = {}
  require("search.session").configure("find_files", opts, {})
  config.file_sorter = original
  local manager = require("telescope.entry_manager"):new(250)
  local function add(path)
    local cost = opts.sorter:scoring_function("index.org", path)
    manager:add_entry(config, cost, { ordinal = path }, "index.org")
  end
  add("index.org.bak")
  for i = 1, 300 do add(("folder-%03d/index.org"):format(i)) end
  add("a/index.org")
  add("index.org")
  assert(manager:num_results() == 303)
  assert(manager:get_ordinal(1) == "index.org")
  assert(manager:get_ordinal(2) == "a/index.org")
  assert(manager:get_ordinal(3) == "folder-001/index.org")
  local function cost(q, path) return opts.sorter:scoring_function(q, path) end
  assert(cost("index", "long/index.bak") < cost("index", "index.org"))
  assert(cost("index", "index.org") < cost("index", "a/index.org"))
  assert(cost("目录", "./目录") < cost("目录", "a/目录"))
  assert(cost("index", "unrelated") == -1 and cost("", "index.org") == 0.5)
end

local function test()
  check_file_ranking()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, "p")
  vim.fn.writefile({ "alpha", "alpha beta", "other" }, tmp .. "/中文 one.txt")
  vim.fn.writefile({ "alpha" }, tmp .. "/two.txt")
  vim.fn.writefile({ "unused" }, tmp .. "/three.txt")
  vim.cmd("cd " .. vim.fn.fnameescape(tmp))
  search.open("grep", { default_text = "alpha" })
  local buf = vim.api.nvim_get_current_buf()
  picker = require("telescope.actions.state").get_current_picker(buf)
  check(1, 3)
  press("y")
  assert(#copied == 3)
  local all = vim.deepcopy(copied)
  table.sort(all)
  assert(vim.deep_equal(all, { "two.txt:1:alpha", "中文 one.txt:1:alpha", "中文 one.txt:2:alpha beta" }))
  local s = picker.search_session
  local context = require("search.context")
  local ctx = assert(context.build(picker, s))
  assert(vim.deep_equal(ctx.results, copied) and ctx.query == "alpha" and ctx.selected == 0)
  assert(#ctx.text > vim.fn.strchars(ctx.text))
  local notify, warning = vim.notify
  vim.notify = function(msg) warning = msg end
  local before = copied
  s.ai.max_results = 2
  press("a")
  assert(copied == before and warning:find("3 条") and warning:find("手动选择"))
  s.ai.max_results, s.ai.max_bytes = 3, #ctx.text - 1
  press("a")
  assert(copied == before and warning:find("字节"))
  s.ai.max_bytes = #ctx.text
  press("a")
  assert(table.concat(copied, "\n") == ctx.text)
  s.ai.max_results, s.ai.max_bytes = nil, nil
  vim.notify = notify
  check(1, 3)
  press("c")
  check(2, 2)
  assert(picker.sorter:scoring_function("two.txt", "two.txt") == 0)
  picker:reset_prompt("one")
  check(2, 1)
  press("y")
  assert(vim.deep_equal(copied, { "中文 one.txt" }))
  press("c")
  check(3, 0)
  local empty, reason = context.build(picker, s)
  assert(not empty and reason:find("没有"))
  picker:reset_prompt("alpha")
  check(3, 2)
  picker:add_selection(picker:get_row(1))
  picker:set_selection(picker:get_row(2))
  local line = picker:get_selection().lnum
  press("y")
  assert(vim.deep_equal(copied, { "中文 one.txt:1:alpha" }))
  check(3, 2, 1)
  assert(picker:get_selection().lnum == line)
  press("/")
  check(4, 1)
  ctx = assert(context.build(picker, s))
  assert(ctx.history[3].selected == 1 and ctx.history[4].selected == 0)
  assert(picker.search_session.nodes[4].mode == "Fuzzy")
  press("<C-o>")
  check(3, 2, 1)
  assert(picker:get_selection().lnum == line)
  ctx = assert(context.build(picker, s))
  assert(ctx.selected == 1 and ctx.matches == 2 and #ctx.results == 1)
  assert(ctx.results[1] == "中文 one.txt:1:alpha")
  assert(#ctx.history == 3 and #s.nodes == 4 and ctx.history[2].query == "one")
  assert(ctx.history[1].matches == 3 and ctx.history[3].selected == 1)
  require("search.telescope").quick_help(buf)
  local help = vim.api.nvim_get_current_buf()
  local text = table.concat(vim.api.nvim_buf_get_lines(help, 0, -1, false), "\n")
  assert(text:match("Actions.*Copy results.*Prepare AI context.*Open.*Navigation.*Context"))
  assert(text:find(s.root, 1, true) and text:find("3/4  alpha → one → [alpha]", 1, true))
  press("gh")
  assert(not vim.api.nvim_buf_is_valid(help) and vim.api.nvim_get_current_buf() == buf)
  check(3, 2, 1)
  assert(picker:get_selection().lnum == line)
  press("<C-i>")
  check(4, 1)
  press("<C-o>")
  check(3, 2, 1)
  press("c")
  check(4, 1)
  assert(picker.search_session.nodes[4].target == "File")
  assert(buf == picker.prompt_bufnr)
  require("telescope.actions").close(buf)
  vim.cmd("cd " .. vim.fn.fnameescape(root))
  vim.fn.delete(tmp, "rf")
  print("Search session OK")
end
test()
