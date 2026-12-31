vim.opt.runtimepath:prepend(vim.fn.getcwd())
local search = require("search")
local before = vim.fn.exists(":Search")
search.setup()
assert(vim.fn.exists(":Search") == before)
assert(vim.tbl_count(search.sources) == 14)
for name, source in pairs(search.sources) do
  assert(source.scope and source.target and source.query and type(source.run) == "function", name)
end
assert(not package.loaded["wiki_search"] and not package.loaded["keymaps"])
assert(not package.loaded["telescope.builtin"] and not package.loaded["telescope-orgmode"])
package.loaded["telescope.builtin"] = {
  current_buffer_fuzzy_find = function() return "lines" end,
  live_grep = function(opts) return opts end,
  resume = function(opts)
    assert(opts.initial_mode == "normal")
    return "resume"
  end,
  lsp_references = function() return "references" end,
}
package.loaded["telescope-orgmode"] = { search_headings = function() return "headings" end }
assert(search.open("lines") == "lines")
assert(search.open("grep", { cwd = "/tmp" }).cwd == "/tmp")
vim.api.nvim_buf_set_lines(0, 0, -1, false, { "word" })
local literal = search.open("literal")
assert(literal.default_text == "word" and literal.additional_args[1] == "--fixed-strings")
assert(not package.loaded["wiki_search"] and not package.loaded["keymaps"])
assert(search.open("headings") == "headings")
assert(search.open("references") == "references")
assert(search.resume() == "resume")
search.setup({
  picker = function(name) return name end,
  sources = {
    literal = { scope = "CWD", target = "Content", run = function(opts) return opts.visual end },
  },
})
assert(search.open("grep") == "live_grep")
assert(search.open("literal", { visual = true }))
search.register("backlinks", {
  scope = "Wiki", target = "Backlink", query = "Org ID",
  run = function() return "links" end,
})
assert(search.open("backlinks") == "links")
assert(search.open("grep") == "live_grep")
assert(not pcall(search.open, "missing"))
assert(search.sources.lines.target == "Content")
assert(search.resume() == "resume")
print("search.nvim smoke OK")
