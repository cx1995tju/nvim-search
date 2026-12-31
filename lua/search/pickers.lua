local M = {}

local function location(lnum, col)
  return {
    bufnr = vim.api.nvim_get_current_buf(),
    lnum = lnum, col = col,
    text = vim.fn.getline(lnum),
  }
end

local function locations(title, entries, opts)
  local conf = require("telescope.config").values
  opts.path_display = { "hidden" }
  require("telescope.pickers").new(opts, {
    prompt_title = title,
    finder = require("telescope.finders").new_table({
      results = entries,
      entry_maker = require("telescope.make_entry").gen_from_quickfix(opts),
    }),
    previewer = conf.qflist_previewer(opts),
    sorter = conf.generic_sorter(opts),
  }):find()
end

local function functions(opts)
  -- Keep the same Universal Ctags source as LeaderF, including unsaved edits.
  local path = vim.api.nvim_buf_get_name(0)
  local temp = vim.bo.modified or vim.fn.filereadable(path) == 0
  if temp then
    local ext = vim.fn.expand("%:e")
    path = vim.fn.tempname() .. "." .. (ext ~= "" and ext or vim.bo.filetype)
    vim.fn.writefile(vim.api.nvim_buf_get_lines(0, 0, -1, false), path)
  end
  local cmd = { "ctags", "--output-format=json", "--fields=+n", "--sort=no",
    "--kinds-C=+p", "--kinds-C++=+p", "-f", "-", path }
  local ok, result = pcall(function() return vim.system(cmd, { text = true }):wait() end)
  if temp then vim.fn.delete(path) end
  if not ok or result.code ~= 0 then
    return vim.notify(ok and result.stderr or tostring(result), vim.log.levels.ERROR)
  end
  local entries = {}
  local kinds = { ["function"] = true, method = true, prototype = true, generator = true,
    subroutine = true, procedure = true, singletonMethod = true, constructor = true }
  for line in result.stdout:gmatch("[^\n]+") do
    local tag = vim.json.decode(line)
    if tag.line and kinds[tag.kind] then
      local item = location(tag.line, 1)
      if tag.name and not item.text:find(tag.name, 1, true) then
        item.text = tag.name .. "  " .. item.text
      end
      table.insert(entries, item)
    end
  end
  locations("Functions", entries, opts)
end

-- Run Git once per picker. A table finder avoids yielding for each path on
-- every keystroke in Telescope's one-shot job finder.
local function git_files(opts)
  local conf = require("telescope.config").values
  local finders = require("telescope.finders")
  opts.cwd = opts.cwd or vim.fn.getcwd()
  local picker = require("telescope.pickers").new(opts, {
    prompt_title = "Find Files",
    finder = finders.new_table({ results = {} }),
    previewer = conf.grep_previewer(opts),
    sorter = conf.file_sorter(opts),
  })
  picker:find()
  local cmd = { "git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", "." }
  vim.system(cmd, { cwd = opts.cwd }, vim.schedule_wrap(function(result)
    if picker.closed or not vim.api.nvim_buf_is_valid(picker.prompt_bufnr) then return end
    if result.code ~= 0 then return vim.notify(result.stderr, vim.log.levels.ERROR) end
    picker:refresh(finders.new_table({
      results = vim.split(result.stdout, "\0", { plain = true, trimempty = true }),
      entry_maker = function(path)
        return { value = path, ordinal = path, display = path, path = opts.cwd .. "/" .. path }
      end,
    }), { reset_prompt = false })
  end))
end

-- Telescope prompts are single-line. Keep multiline selections editable and
-- return one entry per match, at its starting line, from ripgrep JSON.
local function multiline_literal(opts, text)
  opts.default_text = text:gsub("\\", "\\\\"):gsub("\n", "\\n")
  opts.additional_args = { "--fixed-strings", "--multiline", "--json" }
  opts.on_input_filter_cb = function(prompt)
    return { prompt = prompt:gsub("\\([\\n])", { n = "\n", ["\\"] = "\\" }) }
  end
  local make_entry = require("telescope.make_entry").gen_from_vimgrep(opts)
  opts.entry_maker = function(line)
    local event = vim.json.decode(line)
    if event.type ~= "match" then return end
    local m = event.data
    if not m.path.text or not m.lines.text then return end
    local display = m.lines.text:gsub("\r?\n$", ""):gsub("\r?\n", " ↵ ")
    return make_entry(("%s:%d:%d:%s"):format(m.path.text, m.line_number, m.submatches[1].start + 1, display))
  end
end

local function literal(visual)
  local text
  if visual then
    local mode = vim.fn.mode()
    local kind = ({ s = "v", S = "V", ["\19"] = "\22" })[mode] or mode
    text = table.concat(vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), { type = kind }), "\n")
    vim.cmd("normal! " .. vim.keycode("<Esc>"))
  else
    text = vim.fn.expand("<cword>")
  end
  if text == "" then
    vim.notify("No word or selection", vim.log.levels.INFO)
    return
  end
  local opts = {
    cwd = vim.fn.getcwd(),
    prompt_title = "Grep · Literal",
    only_sort_text = true,
    default_text = text,
    additional_args = { "--fixed-strings" },
  }
  if text:find("\n", 1, true) then multiline_literal(opts, text) end
  return opts
end

function M.open(name, opts, config)
  local builtin = require("telescope.builtin")
  local fixed = name == "literal"
  if fixed then
    opts = literal(opts.visual)
    if not opts then return end
    name = "live_grep"
  end
  if config.mappings and not opts.attach_mappings then
    opts.attach_mappings = function(_, map)
      for mode, bindings in pairs(config.mappings()) do
        for key, action in pairs(bindings) do map(mode, key, action) end
      end
      return true
    end
  end
  if name == "functions" then return functions(opts) end
  if name == "changes" then
    local entries = {}
    local changes = vim.fn.getchangelist(0)[1]
    for i = #changes, 1, -1 do
      table.insert(entries, location(changes[i].lnum, changes[i].col + 1))
    end
    return locations("Changes", entries, opts)
  end
  if name == "find_files" or name == "live_grep" or name == "current_buffer_fuzzy_find" then
    require("search.session").configure(name, opts, config, fixed)
  end
  if name == "find_files" and vim.fn.executable("git") == 1 and vim.fs.root(opts.cwd or vim.fn.getcwd(), ".git") then
    return git_files(opts)
  elseif name == "live_grep" and not opts.vimgrep_arguments then
    local program = config.grep_program
    if program and vim.fn.executable(program) == 1 then
      opts.vimgrep_arguments = vim.deepcopy(require("telescope.config").values.vimgrep_arguments)
      opts.vimgrep_arguments[1] = program
    end
  end
  return builtin[name](opts)
end

return M
