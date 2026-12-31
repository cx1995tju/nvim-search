-- A scope owns candidates, never a copy of every intermediate result list.
local M = {}

function M.path(entry, root)
  local path = entry.filename or entry.path or entry.value
  if type(path) ~= "string" or path == "" then return nil end
  if path:sub(1, 1) == "/" then return path end
  return root:gsub("/+$", "") .. "/" .. path:gsub("^%./", "")
end

local function relative(path, root)
  local prefix = root:gsub("/+$", "") .. "/"
  if vim.startswith(path, prefix) then return path:sub(#prefix + 1) end
  -- fl may be visiting a file outside the working directory.
  local up = ""
  while prefix ~= "/" and not vim.startswith(path, prefix) do
    prefix = prefix:gsub("[^/]+/$", "")
    up = up .. "../"
  end
  return up .. path:sub(#prefix + 1)
end

function M.collect(picker, root, files)
  local rows, seen = {}, {}
  local selected = #picker:get_multi_selection() > 0
  for e in picker.manager:iter() do
    if not selected or picker._multi:is_selected(e) then
      if files then
        local path = M.path(e, root)
        if path and not seen[path] then
          seen[path] = true
          local rel = relative(path, root)
          rows[#rows + 1] = { path = path, ordinal = rel, display = rel, value = rel }
        end
      else
        rows[#rows + 1] = e
      end
    end
  end
  return rows
end

-- Copy in display order. The cursor is independent of the selected set.
function M.lines(picker, session)
  local node = session.nodes[session.at]
  local lines = M.collect(picker, session.root, false)
  for i, entry in ipairs(lines) do
    local path = not node.buffer and M.path(entry, session.root)
    if not node.buffer and not path then return nil, "结果缺少路径" end
    local text = path and relative(path, session.root)
    if node.target == "Content" then
      local prefix = text and (text .. ":") or ""
      text = prefix .. entry.lnum .. ":" .. entry.text
    end
    lines[i] = text:gsub("\r?\n", " ↵ ")
  end
  return lines
end

function M.clipboard(lines)
  return vim.fn.has("clipboard") == 1 and vim.fn.setreg("+", lines, "v") == 0
end

function M.copy(picker, session)
  local lines, err = M.lines(picker, session)
  if not lines then return vim.notify(err, vim.log.levels.WARN) end
  if #lines == 0 then return vim.notify("没有可复制的结果", vim.log.levels.INFO) end
  if not M.clipboard(lines) then
    return vim.notify("无法写入系统剪贴板", vim.log.levels.WARN)
  end
  vim.notify(("已复制 %d 条结果"):format(#lines))
end

-- Telescope's job finder streams results and cancels the previous prompt.
-- Partition argv by bytes so large file sets never become one shell command.
function M.grep(rows, root, program, ignore_case)
  local conf = require("telescope.config").values
  local base = vim.list_slice(conf.vimgrep_arguments)
  if program and vim.fn.executable(program) == 1 then base[1] = program end
  if ignore_case then table.insert(base, "--ignore-case") end
  local batches, batch, bytes = {}, {}, 0
  for _, e in ipairs(rows) do
    local path = M.path(e, root)
    if path then
      if bytes + #path > 65536 and #batch > 0 then
        batches[#batches + 1], batch, bytes = batch, {}, 0
      end
      batch[#batch + 1], bytes = path, bytes + #path + 1
    end
  end
  if #batch > 0 then batches[#batches + 1] = batch end

  local make = require("telescope.make_entry").gen_from_vimgrep({ cwd = root, only_sort_text = true })
  local current, generation = nil, 0
  local function close()
    generation = generation + 1
    if current then current:close(); current = nil end
  end
  return setmetatable({ close = close }, {
    __call = function(_, query, emit, done)
      close()
      if query == "" then return done() end
      local token, i = generation, 0
      for _, paths in ipairs(batches) do
        local finder = require("telescope.finders").new_job(function()
          local cmd = vim.list_slice(base)
          vim.list_extend(cmd, { "--", query })
          return vim.list_extend(cmd, paths)
        end, make, nil, root)
        current = finder
        finder(query, function(entry)
          if token ~= generation then return true end
          i = i + 1
          if entry then entry.index = i end
          return emit(entry)
        end, function() end)
        if token ~= generation or emit(nil) then return end
      end
      current = nil
      done()
    end,
  })
end

return M
