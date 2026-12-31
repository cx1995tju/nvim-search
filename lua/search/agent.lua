local M = {}

local function warn(message)
  vim.notify(message, vim.log.levels.WARN)
end

local function chat(ctx)
  local prev = vim.api.nvim_get_current_buf()
  vim.cmd("GpChatNew vsplit")
  local buf = vim.api.nvim_get_current_buf()
  if buf == prev then return warn("未能创建 gp.nvim 对话") end
  vim.api.nvim_buf_set_lines(buf, -1, -1, false, vim.split(ctx.text .. "\n\n", "\n", { plain = true }))
  vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(buf), 0 })
  vim.schedule(function()
    if vim.api.nvim_get_current_buf() == buf then vim.cmd("startinsert!") end
  end)
end

local function codex(ctx)
  vim.cmd("botright vnew")
  if vim.fn.jobstart({ "codex" }, { term = true, cwd = ctx.root }) <= 0 then
    vim.cmd("close")
    return warn("Codex 启动失败，上下文已复制")
  end
  vim.cmd("startinsert")
  vim.notify("上下文已复制，请在 Codex 中手动粘贴")
end

function M.open(p, s)
  local ctx, err = require("search.context").build(p, s)
  if not ctx then return warn(err) end
  local agent = s.ai.agent or "gp"
  if agent == "gp" then
    if vim.fn.exists(":GpChatNew") ~= 2 then pcall(require, "gp") end
    if vim.fn.exists(":GpChatNew") ~= 2 then return warn("未找到 GpChatNew，请检查 gp.nvim") end
    agent = chat
  elseif agent == "clipboard" or agent == "codex" then
    if agent == "codex" and vim.fn.executable("codex") ~= 1 then return warn("未找到 codex") end
    if not require("search.scope").clipboard(vim.split(ctx.text, "\n", { plain = true })) then
      return warn("无法写入系统剪贴板")
    end
    if agent == "clipboard" then return vim.notify("已复制 AI 上下文") end
    agent = codex
  elseif type(agent) ~= "function" then
    return warn("未知的 search.nvim AI Agent")
  end
  require("telescope.actions").close(p.prompt_bufnr)
  vim.schedule(function()
    local ok, reason = pcall(agent, ctx)
    if not ok then warn("打开 AI 失败，按 Space fr 恢复搜索。\n" .. tostring(reason)) end
  end)
end

return M
