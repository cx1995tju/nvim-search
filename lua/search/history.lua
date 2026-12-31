local M = {}
local scope = require("search.scope")

local function key(e)
  return (e.filename or e.path or e.value or "") .. "\0" .. (e.lnum or "") .. ":" .. (e.col or "")
end

-- Match selections by location: rerunning rg can change the order of hits.
function M.save(p, node)
  node.finder, node.query = p.finder, p:_get_prompt()
  node.cursor = p:get_selection() and key(p:get_selection())
  node.index = p:get_index(p:get_selection_row())
  node.matches, node.selected = p.manager:num_results(), #p:get_multi_selection()
  node.selection = {}
  for _, e in ipairs(p:get_multi_selection()) do node.selection[key(e)] = true end
end

function M.restore(p, node)
  if not node.selection then return end
  local pos, i = node.index, 0
  for e in p.manager:iter() do
    i = i + 1
    local id = key(e)
    if node.cursor == id then pos = i end
    if node.selection[id] then
      local row = p:get_row(i)
      p._multi:add(e)
      if p:can_select_row(row) then
        p:update_prefix(e, row)
        p.highlighter:hi_multiselect(row, true)
      end
    end
  end
  node.selection = nil
  if i > 0 then p:set_selection(p:get_row(math.min(pos, i))) end
  p:get_status_updater(p.prompt_win, p.prompt_bufnr)({ completed = true })
end

function M.child(p, s, convert)
  local old = s.nodes[s.at]
  local files = old.target == "File"
  local rows = scope.collect(p, s.root, convert and not files)
  if #rows == 0 then
    return vim.notify("No results with a usable scope", vim.log.levels.INFO)
  end
  local expand = convert and files
  local target = convert and (files and "Content" or "File") or old.target
  local label = (expand or target == "File") and "File" or "Line"
  if #rows ~= 1 then label = label .. "s" end
  local finder
  if expand then
    finder = scope.grep(rows, s.root, s.program, s.ignore_case)
  else
    finder = require("telescope.finders").new_table({
      results = rows, entry_maker = function(e) return e end,
    })
  end
  return {
    query = "", target = target, mode = expand and "Grep" or "Fuzzy",
    scope = ("%d %s"):format(#rows, label), finder = finder,
    buffer = not convert and old.buffer,
  }
end

return M
