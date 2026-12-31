# search.nvim

用快捷键在 Neovim 里查文件和内容，沿着同一组结果继续搜索。Telescope 展示结果，`search.nvim` 管理搜索范围、转换和历史。插件不注册全局按键或 `:Search` 命令。

**Scope → Target** 决定从哪里找、得到什么。**Query** 决定保留哪些结果。下一轮可以使用选中项，未选时使用全部命中。详见[心智模型与转换规则](DESIGN.md)和[快捷键速查](doc/search.nvim.txt)。

## 从一次搜索开始

以下按键来自本机配置，`<leader>` 是空格。

1. `Space fw` 搜 `RDMA`，按 `Esc` 进入 Normal。
2. 按 `/` 输入 `CNP`，只筛选刚才命中的行。按 `Esc Ctrl+o` 回到原结果。
3. 按 `c` 得到含 RDMA 的文件，再按 `Esc c` 输入 `CNP`，这次可以命中文件里的其他行。
4. 按 `Enter` 阅读。`Space fr` 恢复最近的 Telescope 搜索，`gh` 显示当前窗口的英文速查。

## 操作

`ff` 查当前目录的文件，`fg` 查正文，`fw` 查 Wiki 正文，`f*` 查光标词或选区，`fl` 查当前 Buffer 的行。这五个入口支持完整流程。新搜索进入 Insert，`Esc` 切换至 Normal，`i` 继续输入。其他入口沿用各后端交互。

| 分组 | 按键 | 行为 |
|---|---|---|
| Actions | `s` / `S` | 切换当前项并下移 / 全选或清空。修改 Query 清空选择 |
| | `/` / Insert 下 `Ctrl+Space` | 在选中项或全部命中中继续 Fuzzy 筛选 |
| | `c` | 文件 → Grep 正文，行 → 去重后的文件 |
| | `y` / `a` | 复制结果 / 准备 AI 上下文 |
| | `Ctrl+q` | 发送到 Quickfix 并打开列表 |
| Open & Preview | `Enter` / `p` | 打开或预览光标项。`x`、`v`、`t` 分别使用水平分屏、垂直分屏、新标签 |
| Navigation | `Ctrl+o` / `Ctrl+i` | 后退 / 前进。后退后用 `/` 或 `c` 建立新步骤，替换前进分支 |
| | `Space fr` | 恢复最近一次 Telescope 搜索并进入 Normal |
| Context | `gh` | 查看范围、模式、根目录和完整历史。按 `q`、`Esc` 或 `gh` 关闭帮助 |

`y`、`a`、`Ctrl+q` 与 `/`、`c` 共用选择范围。打开和预览只看光标。`y` 按结果顺序复制相对路径、`路径:行号:内容` 或当前 Buffer 的 `行号:内容`，换行以 `↵` 表示。空结果保留剪贴板。部分终端中 `Tab` 与 `Ctrl+i` 等效。

文件排序依次比较完整相对路径精确匹配、文件名精确匹配、Fuzzy 分数和路径长度。精确匹配区分大小写，同分时路径字节数少的优先。输入 `index.org` 时，根目录的 `index.org` 排在 `a/index.org` 前面。文件集上的 `/` 和从内容转回文件的 `c` 也使用这一规则。空查询保留候选顺序。

## 当前版本的改动

- **入口**　原有 LeaderF 搜索迁到 Telescope。`fw` 固定为 Wiki，当前目录内容用 `fg`。字面搜索 `f*` 支持多行选区，`*` 和 `#` 保留文件内搜索。
- **搜索窗口**　Query 在上，最佳匹配排在结果首行。标题显示 Scope、Target、匹配模式和历史，方括号标记当前步骤。`gh` 按可用操作分组，窄屏使用单列。
- **连续搜索**　在同一窗口完成 Refine、Convert、Selection 和线性历史导航。Read 后可 Resume，Copy、Quickfix 和 AI 可直接使用结果。
- **职责边界**　Quickfix 的展示与导航由 Quickfix 管理。文件属性、临时忽略规则、复杂逻辑查询和 Shell 操作交给 [search-cli](https://github.com/cx1995tju/workflow-search)。两端共享心智模型，各自独立运行。

## AI 上下文

在搜索结果中按 `Esc`，用 `s` 选择几项，再按 `a`。没有选择时使用全部命中。默认打开 `GpChatNew vsplit`，光标停在上下文末尾，补充问题后用 gp.nvim 的发送键提交。插件不会自动提交。**gp.nvim 会将对话自动保存到本地，未发送的内容也可能写入磁盘。**

上下文包含搜索根目录、可获取的 Git 仓库和版本、从起点到当前步骤的 Scope、Target、Query、匹配模式、命中数和选中数。回退后不包含前进分支。结果顺序和格式与 `y` 一致，只提供路径或命中行，不展开文件。`fl` 另标注源缓冲区和搜索时的修改状态。Git Reader 的只读 File 使用该文件的历史版本，Worktree 按实际目录读取版本。

默认最多 100 条，包含元数据在内最多 32 KiB。超过任一限制就保留搜索现场，不截断、不打开聊天、不复制。用 `/` 收敛或用 `s` 选择少量结果后重试。

可在现有 lazy.nvim 配置的 `opts` 返回表内增加以下字段。

~~~lua
ai = { agent = "gp", max_results = 100, max_bytes = 32768 },
~~~

| agent | 行为和可选依赖 |
|---|---|
| `"gp"` | 使用 gp.nvim 的 `GpChatNew`，不改剪贴板 |
| `"codex"` | 将上下文复制到系统剪贴板，在搜索根目录的侧栏终端启动 Codex CLI，手动粘贴 |
| `"clipboard"` | 只复制完整上下文，保留搜索窗口 |
| `function(ctx) ... end` | 关闭搜索窗口后调用。`ctx.text` 是完整文本，`ctx.root` 是搜索根目录，`ctx.history` 和 `ctx.results` 是步骤和结果数组 |

## 职责和依赖

| 位置 | 职责 |
|---|---|
| `lua/search/init.lua` | 登记 14 个通用入口，按名称调用后端，恢复最近一次 Telescope 搜索 |
| `lua/search/pickers.lua` | Git 文件枚举、Grep、字面选区、Ctags、修改记录和 Telescope 内置入口 |
| `lua/search/telescope.lua` | 可选的 Telescope 全局配置、匹配、状态和选择 |
| `lua/search/help.lua` | 按当前窗口的可用操作生成英文速查，窄屏使用单列 |
| `lua/search/session.lua` | Telescope 窗口、局部操作、标题和 Resume |
| `lua/search/history.lua` | 历史节点和选择、光标的保存与恢复 |
| `lua/search/scope.lua` | 收集范围、按路径去重和分批搜索 |
| `lua/search/context.lua`、`lua/search/agent.lua` | 构建和限制 AI 上下文，调用配置的 Agent |
| 本机 `lua/plugins/search.lua` | lazy.nvim 注册插件和 Telescope，配置 Wiki 路径、扩展名和大小写规则 |
| 本机 `lua/plugins/orgmode.lua` | Orgmode 加载时注册 backlinks，复用 `orgmode.vim` 的 ID 反查 |
| 本机 `lua/keymaps.lua` | 全局和 Buffer 快捷键、Telescope 窗口内按键 |

默认的 14 个入口加上个人配置的 2 个入口，共 16 个。Resume 是 Action，单独调用。每个入口的 `scope`、`target`、`query` 描述语义，`run` 执行实际查询。初始 Scope 在按键时解析。

| 依赖 | 使用条件 |
|---|---|
| Telescope、plenary.nvim | 通用搜索和 Resume。核心模块按需调用 Telescope |
| Git | files 在 Git 工作区异步读取跟踪及未忽略的未跟踪文件。其他情况回退 Telescope find_files |
| rg、rga | 默认 Live Grep 由 Telescope 调用 rg。本机优先 rga，找不到时回退默认配置。Wiki 反链另用 rg |
| Universal Ctags | 仅 functions 需要，支持未保存的 Buffer |
| telescope-fzf-native.nvim | 本机 ASCII 查询加速。扩展不可用时回退 Lua fzy。非 ASCII 查询走 matchfuzzypos |
| Orgmode、telescope-orgmode | headings、tags。backlinks 使用本机 Vimscript |
| LSP | references、calls、symbols 按当前 Buffer 的服务能力使用 |

本机的 `Space for` 查光标下的 UUID 或 id 链接。单个结果直接跳转，多个结果打开 Quickfix。`Space olb` 是 Orgmode 自带的反链侧栏，跟随标题或整篇文档。`Space fw` 在任何 Buffer 中都可用，无需先加载 Orgmode。

本机由 lazy.nvim 统一管理 Plenary，已移除 Vundle 的重复声明及 Flash 配置。传统 Vim 继续使用 LeaderF。Neovim 保留 `:LeaderfFile` 作为 Git Reader 的兼容入口，实际调用文件搜索。`vim-visual-star-search` 注册 Visual 模式的 `*`、`#` 及本机 `f*`。Quickfix 插件及其 fzf 依赖单独管理。

## 安装

用 lazy.nvim 从 GitHub 安装。Lua 模块名为 `search`，需要显式指定 `main`。

~~~lua
return {
  "cx1995tju/nvim-search",
  dependencies = { "nvim-telescope/telescope.nvim", "nvim-lua/plenary.nvim" },
  main = "search",
  lazy = false,
  opts = {},
}
~~~

以上配置加载通用入口。全局快捷键、Wiki 路径和 Telescope 的共享映射由个人配置提供。只安装插件不会自动绑定本文所有按键。

## 接入现有配置

启动时用 sources 新增或覆盖入口。按文件类型加载的插件可以在加载时调用 `require("search").register(name, source)`，无需重新执行 setup。自定义范围可以把目录传给已有的 grep 后端，复用同一套按键和预览。

~~~lua
opts = {
  sources = {
    notes = {
      scope = "~/Notes", target = "Content", query = "Grep",
      run = function()
        require("search").open("grep", { cwd = vim.fn.expand("~/Notes") })
      end,
    },
  },
}
~~~

把快捷键保留在自己的 keymaps.lua 中。

~~~lua
vim.keymap.set("n", "<leader>ff", function() require("search").open("files") end)
vim.keymap.set("n", "<leader>fr", function() require("search").resume() end)
~~~

可选配置 `grep_program` 指定兼容 rg 的可执行文件，`mappings` 返回局部按键表。`picker(name, args, config)` 可以覆盖通用 picker 调用。Org 和 LSP 直接调用各自的接口。

本机在 Telescope 加载时调用 `require("search.telescope").setup(mappings)`。它会设置全局 Telescope 默认值，已有其他配置的机器可以跳过这一步。同一窗口内切换依赖 Telescope 的 finder、sorter、_multi 和输入回调。升级 Telescope 后应复测范围转换、多选、历史和 Resume。

## 会话实现

- 查询未完成时，收敛、转换、历史导航、复制和 AI 等待当前 Query 完成。继续输入会取消等待中的操作。
- 各步骤复用 Scope。五个通用搜索窗口取消 Telescope 的缓存条数截断，避免 Resume 后缩小范围。大结果集和多轮 Scope 会增加内存占用。
- 在文件集合上执行 Grep 时，按路径字节数分批传参。重新进入 Grep 步骤会读取磁盘。历史规则见 [DESIGN.md](DESIGN.md)。

## 测试

在插件根目录运行 `nvim --headless -u NONE -i NONE -n -l tests/smoke.lua`。测试用替身验证入口和后端分发，无需安装外部插件。

集成测试使用默认 lazy.nvim 安装路径下的 Telescope、plenary.nvim 和 PATH 中的 rg。运行 `nvim --headless -u NONE -i NONE -n -l tests/session.lua` 可在临时目录验证转换、收敛、选择、光标、线性历史和 AI 上下文的选择与限额。测试使用剪贴板替身，不会调用 AI 服务。
