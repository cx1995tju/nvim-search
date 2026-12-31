# 搜索心智模型

一次搜索只需回答两个问题。

1. **Scope → Target** 从哪里找，要得到文件还是内容？
2. **Query** 用什么条件保留结果？

下一轮可以直接使用这一轮的结果。选中部分结果时，下一轮只用选中的部分。

~~~text
                 Query
                   ↓
Scope ──────────→ Target
  ↑                 │
  └── / 或 c ───────┘
~~~

## Scope → Target

**File Set** 是一组文件路径。Directory 是按根目录定义的 File Set，可以直接作为起点。**Line Set** 是一组带位置的命中行。两个不同位置即使文本相同，也保留为两条结果。File 结果可用作 File Set，Content 结果可用作 Line Set。

| Scope → Target | 候选如何产生 | Neovim 中的 Query |
|---|---|---|
| File Set → File | 枚举目录或保留已有文件 | Fuzzy 匹配相对路径 |
| File Set → Content | 在范围内读取文件内容 | Grep 正则，或用 `f*` 按字面匹配 |
| Line Set → Content | 只保留候选行，沿用原位置 | Fuzzy 匹配行文本 |
| Line Set → File | 按路径去重，保留首次出现的顺序 | Fuzzy 匹配文件路径 |

文件和行之间只通过显式操作转换。`/`（Refine）沿用结果类型，建立新的 Fuzzy 搜索。`c`（Convert）切换结果类型。两者都会清空下一步的输入框并进入 Insert。文件转内容时，输入 Grep 查询后才读文件。

## 同一行，还是同一个文件？

假设 Wiki 里有两篇笔记。

~~~text
a.org                b.org
1  RDMA              1  RDMA CNP
2  CNP               2  TCP
~~~

`Space fw` 输入 `RDMA`，命中两篇笔记的第 1 行。按 `Esc` 进入 Normal，从这个位置出发有两种常见问题。

| 想找什么 | 操作 | 结果 |
|---|---|---|
| 哪些 RDMA 行也提到 CNP？ | 按 `/`，输入 `CNP` | 仅 `b.org:1` |
| 哪些提到 RDMA 的文件还包含 CNP？ | 按 `c` 得到两个文件，再按 `Esc c`，输入 `CNP` | `a.org:2` 和 `b.org:1` |

从行转成文件再转回内容，会重新搜索文件全文。第一次转换已经丢掉行号，无法借第二次转换还原原来的行集。要回到 RDMA 的两条命中，第一条路径按一次 `Esc Ctrl+o`，第二条路径按 `Esc` 后连续两次 `Ctrl+o`。

`Space fl` 的初始行集来自当前 Buffer，含未保存修改。继续用 `/` 保留这些行，转为文件再用 `c` 搜索时读取磁盘版本。

## Query 与 Selection

入口确定第一轮的匹配方式。`ff` 和 `fl` 是 Fuzzy，`fg` 和 `fw` 是 Grep，`f*` 使用光标下的词或选区做字面匹配。`fw` 只查 `~/MyWiki` 下的 `.org` 和 `.md`，忽略大小写。搜索窗口内的 `/` 始终开始一次 Fuzzy 筛选，即使上一步是正则或字面搜索。

- **Selection** 决定当前结果中哪些条目参与操作。`s` 切换当前项并下移，`S` 全选或清空。选中项为空时使用全部命中。只想读取当前项时直接按 `Enter`。
- **修改 Query** 会清空本步的 Selection。手选、清空选择和编辑 Query 都不增加历史节点，也不清空前进历史。
- **建立新 Scope** 时才固定操作范围。先选中两篇笔记，再用 `c` 搜索，新的 Scope 就只包含这两篇笔记。

## History 与 Resume

| 操作 | 恢复什么 |
|---|---|
| `Ctrl+o` / `Ctrl+i` | 在同一个搜索窗口内沿历史后退或前进，恢复对应步骤的 Scope、Query、光标和选择 |
| `Enter` → 阅读 → `Space fr` | 重新打开最近的 Telescope 搜索，回到 Normal，继续查看同一组结果 |

每次成功执行 `/` 或 `c` 新增一步。后退后再执行其中任一操作会替换前进分支。历史复用每步的 Scope，重新进入 Grep 时再次查询，文件变化可能改变命中。Resume 依赖 Telescope 的最近一次搜索，打开其他 picker 后，`Space fr` 可能恢复新的窗口。

## 使用结果

| 操作 | 输入 | 去向 |
|---|---|---|
| `Enter`、`p` | 光标项 | 打开阅读、开关预览 |
| `/`、`c` | 选中项或全部命中 | 同一窗口的下一轮搜索 |
| `y` | 选中项或全部命中 | 复制路径或带行号的文本 |
| `Ctrl+q` | 选中项或全部命中 | 发送到 Quickfix 并打开列表 |
| `a` | 选中项或全部命中 | 连同当前搜索路径、版本和查询历史准备 AI 上下文，手动补充问题 |

阅读使用 Resume。其他操作无需额外返回流程。Quickfix 接收结果后，展示、阅读和导航由 Quickfix 自己管理。AI 的范围、限额和可选 Agent 见 [README](README.md#ai-上下文)。

## 职责边界

- **Neovim** 负责日常搜索、逐步收敛、阅读和导航。以上操作针对 `ff`、`fg`、`fw`、`f*`、`fl`。Org、LSP 和其他专用入口保留后端语义。当前文件内的 `/`、`?`、`*`、`#` 沿用编辑器配置。
- **[search-cli](https://github.com/cx1995tju/workflow-search)** 独立实现相同的集合模型。临时调整隐藏文件、忽略规则、大小写或文件属性，组合 AND、OR、NOT，或将结果交给 Shell 时使用 CLI。两端的按键、默认匹配模式和界面可以不同。
