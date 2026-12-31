local M = {}
local api = vim.api

local function binding(key, mode)
  local map = vim.fn.maparg(key, mode or "n", false, true)
  return map.buffer == 1 and (map.desc or "") or ""
end

local function contents(picker, width)
  local lines, marks = {}, {}
  local function mark(group, col, text)
    marks[#marks + 1] = { group, #lines - 1, col, col + #text }
  end
  local function section(title, hint)
    if #lines > 0 then lines[#lines + 1] = "" end
    lines[#lines + 1] = " " .. title
    mark("Title", 1, title)
    if hint then
      local prefix = lines[#lines] .. "  "
      if #prefix + #hint > width then
        lines[#lines + 1] = ""
        prefix = "  "
      end
      lines[#lines] = prefix .. hint
      mark("Comment", #prefix, hint)
    end
  end
  local function row(key, label, key2, label2)
    local left = ("  %-12s%s"):format(key, label)
    lines[#lines + 1] = left
    mark("Special", 2, key)
    if not key2 then return end
    local pad = 37 - vim.fn.strdisplaywidth(left)
    if width < 68 or pad < 2 then return row(key2, label2) end
    local prefix = left .. string.rep(" ", pad)
    lines[#lines] = prefix .. ("%-12s%s"):format(key2, label2)
    mark("Special", #prefix, key2)
  end

  local s = picker.search_session
  local space = binding("<C-Space>", "i")
  local org = space:find("headline/orgfile")
  local tags = org and binding("<C-s>"):find("Toggle sort")
  local split = not tags and binding("x"):find("分屏")
  section("Actions", not tags and "Selected items or all matches")
  row("s", "Toggle selection", "S", "Select / clear all")
  if s then
    row("/", "Refine (fuzzy)", "Ctrl+Space", "Refine in Insert")
    row("c", "Convert files ↔ lines", "y", "Copy results")
    row("Ctrl+q", "Send to Quickfix", "a", "Prepare AI context")
  elseif not tags then
    row("Ctrl+q", "Send to Quickfix")
    if space:find("fuzzy_refine") then row("Ctrl+Space", "Refine in Insert") end
  end
  if org then
    section("Org")
    row("Ctrl+Space", "Headings ↔ files", "Ctrl+f", "Current file only")
    if tags then
      row("Ctrl+s", "Toggle sort", "Ctrl+t", "Back to headings")
    else
      row("Ctrl+t", "Filter by tag")
    end
  end

  local preview = picker.previewer or picker.hidden_previewer
  section(preview and "Open & Preview" or "Open", "Current item")
  if split then
    row("Enter", "Open", "t", "New tab")
    row("x", "Horizontal split", "v", "Vertical split")
  else
    row("Enter", tags and "Choose tag" or "Confirm")
  end
  if preview then
    row("p", "Toggle preview", "Ctrl+n/p", "Scroll down / up")
  end

  section("Navigation")
  if s then row("Ctrl+o", "Back", "Ctrl+i", "Forward") end
  row("Space fr", "Resume search", "q", "Close search")
  row("?", "All mappings")
  if s then
    local node = s.nodes[s.at]
    section("Context")
    row("Scope", node.scope .. " → " .. node.target .. " · " .. node.mode)
    row("Root", s.root)
    row("History", ("%d/%d  %s"):format(s.at, #s.nodes, require("search.session").trail(s)))
  end
  return lines, marks
end

-- Keep the prompt, cursor and multi-selection in the original window.
function M.open(buf)
  local picker = require("telescope.actions.state").get_current_picker(buf)
  local width = math.min(70, math.max(1, vim.o.columns - 4))
  local lines, marks = contents(picker, width)
  local rows = 0
  for _, line in ipairs(lines) do
    rows = rows + math.max(1, math.ceil(vim.fn.strdisplaywidth(line) / width))
  end
  local height = math.min(rows, math.max(1, vim.o.lines - 4))
  local help = api.nvim_create_buf(false, true)
  vim.bo[help].bufhidden = "wipe"
  api.nvim_buf_set_lines(help, 0, -1, false, lines)
  vim.bo[help].modifiable = false
  for _, mark in ipairs(marks) do api.nvim_buf_add_highlight(help, -1, unpack(mark)) end
  local win = api.nvim_open_win(help, true, {
    relative = "editor", style = "minimal", border = "rounded", zindex = 110,
    width = width, height = height, noautocmd = true,
    row = math.max(0, math.floor((vim.o.lines - height - 3) / 2)),
    col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)),
    title = " Search Help ", footer = " Esc / q / gh  Back ", footer_pos = "right",
  })
  vim.wo[win].wrap = true
  vim.wo[win].winhl = "Normal:TelescopeNormal,FloatBorder:TelescopeBorder"
  for _, key in ipairs({ "q", "<Esc>", "gh" }) do
    vim.keymap.set("n", key, function() api.nvim_win_close(win, true) end, { buffer = help })
  end
end

return M
