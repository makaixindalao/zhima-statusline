# zhima-statusline

给 [Claude Code](https://code.claude.com) 用的两行状态栏，挂在 [ccstatusline](https://github.com/sirmalloc/ccstatusline) 上。显示风格参考 [claude-hud](https://github.com/jarrodwatts/claude-hud)。

```
[Opus 5] │ myproject git:(main*) │ $10.97
Context ███░░░░░░░  30% │ 5h ██░░░░░░░░  15% ↻3h53m │ 7d ███████░░░  71% ↻4d8h
```

第一行：模型、项目名、git 分支与脏标记、会话累计费用。
第二行：上下文窗口、5 小时额度窗口、7 天额度窗口，各带进度条、百分比和距重置的倒计时。

## 为什么不用 ccstatusline 自带的额度 widget

**因为它们可能主动调用 Anthropic 的额度查询接口。**

ccstatusline 的 `session-usage` / `weekly-usage` 两个 widget 走 `prefetchUsageDataIfNeeded()`：优先读 Claude Code 从 stdin 喂进来的 `rate_limits.five_hour` / `rate_limits.seven_day`，但这两个字段缺失时会**回落**去请求 `api.anthropic.com/api/oauth/usage`，OAuth token 从 macOS keychain 的 `Claude Code-credentials` 条目里 dump 出来，结果缓存 180 秒。

字段的缺失是常态而非异常——`rate_limits` 只在会话的**首次 API 响应之后**才出现，且某个窗口的 `resets_at` 过去后 Claude Code 会把该窗口整个删掉。所以每开一个新会话，就有一个会触发回落的空窗期。

本脚本只读 stdin，**零网络请求**。代价是空窗期内对应的格子留空，等第一次 API 响应之后自动出现。

如果你不介意那个回落，直接用 ccstatusline 的原生 widget 更省事，不需要这个仓库。

## 依赖

- [Claude Code](https://code.claude.com) **v2.1.251+**（`rate_limits.*.used_percentage` 从这版开始下发）
- [ccstatusline](https://github.com/sirmalloc/ccstatusline)
- `jq`、`git`、`bash`
- 额度两段需要 Claude **Pro / Max** 订阅；用 API key 计费时 Claude Code 不下发 `rate_limits`，那两格会一直空着

## 安装

```bash
mkdir -p ~/.config/ccstatusline
curl -fsSL https://raw.githubusercontent.com/makaixindalao/zhima-statusline/main/segments.sh \
  -o ~/.config/ccstatusline/segments.sh
chmod +x ~/.config/ccstatusline/segments.sh
```

然后把 `settings.example.json` 里的 `lines` 段落合并进 `~/.config/ccstatusline/settings.json`，把 `$HOME` 换成你的真实家目录（ccstatusline 不做变量展开）：

```json
"lines": [
  [{ "id": "head",  "type": "custom-command",
     "commandPath": "/Users/you/.config/ccstatusline/segments.sh head",
     "preserveColors": true, "timeout": 2000 }],
  [{ "id": "usage", "type": "custom-command",
     "commandPath": "/Users/you/.config/ccstatusline/segments.sh usage",
     "preserveColors": true, "timeout": 1000 }],
  []
]
```

确认 `~/.claude/settings.json` 里 statusLine 指向 ccstatusline：

```json
"statusLine": { "type": "command", "command": "ccstatusline", "padding": 0, "refreshInterval": 10 }
```

还要确认 ccstatusline 的 `flexMode` 是 `"full"`：

```json
"flexMode": "full"
```

**这一项不是可选的。** ccstatusline 默认的 `full-minus-40` 会把可用宽度算成"终端宽度 − 40"，超出的行直接带省略号截尾——120 列的终端只剩 80 列可用，第二行的尾巴（也就是 7d 那一段的百分比和倒计时）会被吃掉。`"full"` 只扣 6 列。

重开终端生效。

## 可调项

全部走环境变量，不用改代码：

| 变量 | 默认 | 作用 |
|---|---|---|
| `CCSL_BAR_WIDTH` | `10` | 进度条格数（最宽一档，放不下会自动缩） |
| `CCSL_BRANCH_MAX` | `24` | 分支名显示上限，超出截断 |
| `CCSL_WIDTH_MARGIN` | `8` | 第二行排版预算 = 终端宽度 − 此值，见下节 |
| `CCSL_FALLBACK_COLS` | `80` | `terminal_width` 字段缺失时按多宽估算 |
| `CCSL_LABEL_COLOR` | `252` | `Context` / `5h` / `7d` 字样 |
| `CCSL_META_COLOR` | `245` | `↻` 倒计时 |
| `CCSL_CHROME_COLOR` | `244` | `│` 分隔符、`[ ]`、`git:( )` |
| `CCSL_TRACK_COLOR` | `238` | 进度条未填充的 `░` 底槽 |

颜色是 256 色序号，越大越亮。**底槽刻意留在最暗一档**——它一亮，填充的 `█` 就不突出，进度条会糊成一片。

阈值配色照搬 claude-hud：上下文 绿 → 黄(≥60%) → 红(≥85%)，额度窗口 蓝 → 品红(≥60%) → 红(≥85%)。

## 窄终端下的排版降级

第二行完整形态约 78 列。放不下时**不截尾**，而是按下面的顺序自己瘦身，先砍装饰、后砍信息——**百分比在任何一档都保留**，它是整行唯一不能丢的东西：

| 预算 | 形态 | 示例 |
|---|---|---|
| ≥ 78 | 完整 | `Context ████░░░░░░  37% │ 5h ████░░░░░░  42% ↻1h48m │ 7d ████████░░  83% ↻4d4h` |
| ≥ 72 | 进度条缩到 8 格 | `Context ███░░░░░  37% │ 5h ███░░░░░  42% ↻1h48m │ 7d ███████░  83% ↻4d4h` |
| ≥ 62 | `Context` → `Ctx`，条缩到 6 格 | `Ctx ██░░░░  37% │ 5h ███░░░  42% ↻1h48m │ 7d █████░  83% ↻4d4h` |
| ≥ 49 | 丢掉倒计时 | `Ctx ██░░░░  37% │ 5h ███░░░  42% │ 7d █████░  83%` |
| ≥ 28 | 只剩数字 | `Ctx  37% │ 5h  42% │ 7d  83%` |

预算 = `terminal_width`（ccstatusline 从 Claude Code 的 statusline JSON 里拿到后注入给自定义命令）− `CCSL_WIDTH_MARGIN`。默认的 `8` 比 `flexMode: "full"` 实扣的 6 列多留 2 列冗余；**改了 `flexMode` 就要同步改这个值**，否则脚本以为塞得下、ccstatusline 照样截。

另外，任何一段到 **90%** 以上，它的百分比会加粗——快满的窗口得能一眼扫到。

## 降级行为

数据缺失时逐段消失，不显示占位符也不报错：

| 场景 | 表现 |
|---|---|
| 会话首次 API 响应之前 | 无 `rate_limits`，只剩 Context 一段 |
| 更早期（`used_percentage` 也是 null） | 第二行整行不输出 |
| 某个窗口 `resets_at` 已过被删 | 只掉那一段 |
| 不在 git 仓库 | `git:(...)` 整段消失 |
| 摘头 HEAD | 显示短 sha |
| 用 API key 而非订阅 | 5h / 7d 两段一直空着 |

## 会话费用那一格

取 `cost.total_cost_usd`，是 Claude Code 客户端按列表价累计的估算值，`/clear` 时归零，**已经包含缓存写入和缓存读取**。

实测核对过一次：某会话自报 $9.42，拿 transcript 去重后逐项复算 input 164 / output 83,743 / cache write(1h) 207,071 / cache read 10,114,629，按 Opus 5 列表价得 $9.22（差额来自捕获后又发生的调用）；**只算 input+output 只有 $2.09**。所以缓存两项确实在里面，不需要自己重算。

没有做缓存读写的逐项拆分展示——拆分只能解析 transcript，而 transcript 能大到 16MB，`jq` 全量解析要 300ms 左右，每次刷新都跑不划算。

## 已知问题

如果 Claude Code 发出 `cost.total_cost_usd: null`，ccstatusline 自己的 schema 校验会拒掉整个 payload 并报 `Invalid status JSON format`，**两行一起消失**。这个校验发生在 widget 渲染之前，脚本里挡不住。`cost` 整个键缺失则没问题。

## 实现备注

几个反直觉的地方，改动前值得先看一眼：

- **源码里绝不写裸 `0x1b` 字节。** ESC 一律用 `printf '\033'`（bash 侧）和 `[27] | implode`（jq 侧）现场构造。裸控制字节经过编辑器、剪贴板、文件同步会被静默吃掉，症状是状态栏上直接显示出 `[90m` 这种字面量而不是变色。
- **`label` 是 jq 的保留字**（`label $out | break` 语法），`def label:` 会编译失败。
- **jq 里 `"x" * 0` 求值为 `null` 而不是空串**，重复字符必须显式守卫，否则 0% 的进度条会整段变 `null`。
- **git 段自己调 git**，没用 ccstatusline 的 `git-branch` / `git-status` widget——widget 之间必然被 `defaultSeparator` 隔开，拼不出 `git:(main*)` 这种紧凑形态。一个 4500 文件的仓库实测 `git status --porcelain` 只要 10~30ms。
- **百分比右对齐到 3 字符宽**，否则 9% → 10% 时整行会左右抖。
- **ccstatusline 的 `flexMode` 决定的不只是 flex 分隔符**，还是整行的截断阈值：`renderSingleLine()` 末尾拿 `resolveEffectiveTerminalWidth()` 的结果跟行宽比，超了就 `truncateStyledText(..., { ellipsis: true })`。默认值 `full-minus-40` 在这里等于白扣 40 列。
- **排版预算来自 `terminal_width` 字段**，这个键是 ccstatusline 转发时现加的（`{ ...context.data, terminal_width }`），Claude Code 原始 payload 里也有同名字段。手工 `echo '{...}' | segments.sh usage` 调试时没有它，会退回 `CCSL_FALLBACK_COLS`。
- **项目名取 `workspace.project_dir` 的 basename**，没用 ccstatusline 的 `current-working-dir` widget——它在 `segments=1` 时会硬编码拼出 `.../myproject` 的省略号前缀，没有开关可关。

## 致谢

- [claude-hud](https://github.com/jarrodwatts/claude-hud) —— 显示风格来源
- [ccstatusline](https://github.com/sirmalloc/ccstatusline) —— 承载框架

## License

[MITNC-1.1](LICENSE) (MIT + No Capture License)
