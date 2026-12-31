-- A source describes Scope → Target and delegates Query to an existing picker.
-- Keep key bindings, buffer-local availability and provider setup in user config.
local M = {}

local function builtin(name)
  return require("telescope.builtin")[name]()
end

function M.setup(opts)
  opts = opts or {}
  local function picker(name)
    return function(args)
      local open = opts.picker or require("search.pickers").open
      return open(name, args, opts)
    end
  end
  local function org(name)
    return function() return require("telescope-orgmode")[name]() end
  end
  M.sources = {
    files = { scope = "CWD", target = "File", query = "Fuzzy", run = picker("find_files") },
    grep = { scope = "CWD", target = "Content", query = "Grep", run = picker("live_grep") },
    literal = { scope = "CWD", target = "Content", query = "Grep (-F)", run = picker("literal") },
    functions = { scope = "Buffer · Ctags", target = "Function", query = "Fuzzy", run = picker("functions") },
    changes = { scope = "Changes", target = "Location", query = "Fuzzy", run = picker("changes") },
    lines = { scope = "Buffer", target = "Content", query = "Fuzzy", run = picker("current_buffer_fuzzy_find") },
    buffers = { scope = "Buffers", target = "Buffer", query = "Fuzzy", run = picker("buffers") },
    jumps = { scope = "Jumps", target = "Location", query = "Fuzzy", run = picker("jumplist") },
    marks = { scope = "Marks", target = "Location", query = "Fuzzy", run = picker("marks") },
    headings = { scope = "Org", target = "Heading", query = "Org", run = org("search_headings") },
    tags = { scope = "Org", target = "Tag", query = "Org", run = org("search_tags") },
    references = { scope = "LSP", target = "Reference", query = "LSP", run = function() return builtin("lsp_references") end },
    calls = { scope = "LSP", target = "Incoming call", query = "LSP", run = function() return builtin("lsp_incoming_calls") end },
    symbols = { scope = "LSP", target = "Document symbol", query = "LSP", run = function() return builtin("lsp_document_symbols") end },
  }
  for name, source in pairs(opts.sources or {}) do
    M.sources[name] = source
  end
end

-- Filetype plugins may add their sources after the initial setup.
function M.register(name, source)
  if not M.sources then M.setup() end
  M.sources[name] = source
end

function M.open(name, opts)
  if not M.sources then M.setup() end
  local source = assert(M.sources[name], "Unknown search source: " .. name)
  return source.run(opts or {})
end

-- Resume the provider's last picker, including the original query and selection.
function M.resume()
  return require("telescope.builtin").resume({ initial_mode = "normal" })
end

return M
