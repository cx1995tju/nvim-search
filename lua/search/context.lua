local M = {}

-- Capture the origin before Telescope takes focus. A virtual Git Reader file
-- can show a revision different from the working tree.
function M.source()
  local reader = package.loaded["git-reader.session"]
  if vim.b.git_reader == "File" and reader then
    local ok, repo = pcall(reader.get)
    local page = ok and reader.current(repo)
    if page and page.kind == "File" then
      return { name = page.path, repo = repo.root, commit = page.id }
    end
  end
  local name = vim.api.nvim_buf_get_name(0)
  return { name = name ~= "" and name or "[No Name]", modified = vim.bo.modified }
end

local function git(root)
  if vim.fn.executable("git") ~= 1 then return end
  local result = vim.system({
    "git", "-C", root, "rev-parse", "--show-toplevel", "HEAD", "--abbrev-ref", "HEAD",
  }, { text = true }):wait(500)
  if result.code ~= 0 then return end
  local repo, commit, branch = result.stdout:match("^([^\n]+)\n(%x+)\n([^\n]+)")
  return repo, commit, branch ~= "HEAD" and branch or nil
end

local function render(ctx)
  local out = { "# Search Context", "", "- Root: " .. vim.json.encode(ctx.root) }
  local function add(line) out[#out + 1] = line end
  if ctx.repo then add("- Repository: " .. vim.json.encode(ctx.repo)) end
  if ctx.branch then add("- Branch: " .. ctx.branch) end
  if ctx.commit then add("- Commit: " .. ctx.commit) end
  if ctx.source then
    add("- Buffer: " .. vim.json.encode(ctx.source.name) .. (ctx.source.modified and " (modified)" or ""))
  end
  add("")
  add("## History")
  for i, h in ipairs(ctx.history) do
    add(("%d. %s → %s · %s · Query: %s · %d hits · %d selected"):format(
      i, h.scope, h.target, h.mode, vim.json.encode(h.query), h.matches, h.selected))
  end
  add("")
  add(("## Results (%d, %s)"):format(#ctx.results, ctx.selected > 0 and "selected" or "all"))
  add("")
  for _, line in ipairs(ctx.results) do add("    " .. line) end
  return table.concat(out, "\n")
end

function M.build(p, s)
  local matches, selected = p.manager:num_results(), #p:get_multi_selection()
  local count = selected > 0 and selected or matches
  local limit, bytes = s.ai.max_results or 100, s.ai.max_bytes or 32768
  local hint = "请用 / 进一步筛选，或用 s 手动选择。"
  if count == 0 then return nil, "没有可提供给 AI 的结果" end
  if count > limit then
    return nil, ("搜索结果过多（%d 条，上限 %d 条）。%s"):format(count, limit, hint)
  end
  local rows, err = require("search.scope").lines(p, s)
  if not rows then return nil, err end
  if #rows ~= count then return nil, "结果已变化，请重新选择" end
  local node = s.nodes[s.at]
  local ctx = {
    root = s.root, source = s.source, results = rows, history = {},
    scope = node.scope, target = node.target, query = node.query, mode = node.mode,
    matches = matches, selected = selected,
  }
  for i = 1, s.at do
    local h = s.nodes[i]
    ctx.history[i] = {
      scope = h.scope, target = h.target, mode = h.mode, query = h.query,
      matches = i == s.at and matches or h.matches, selected = i == s.at and selected or h.selected,
    }
  end
  local source = node.buffer and s.source
  if source and source.commit then
    ctx.repo, ctx.commit = source.repo, source.commit
  else
    local file = source and source.name:sub(1, 1) == "/" and source.name
    ctx.repo, ctx.commit, ctx.branch = git(file and vim.fs.dirname(file) or s.root)
  end
  ctx.text = render(ctx)
  if #ctx.text > bytes then
    return nil, ("AI 上下文过大（%d 字节，上限 %d 字节）。%s"):format(#ctx.text, bytes, hint)
  end
  return ctx
end

return M
