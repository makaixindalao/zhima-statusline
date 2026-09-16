#!/bin/bash
# ccstatusline 自定义段，显示风格参考 claude-hud（jarrodwatts/claude-hud）：
#
#   [Opus 5] │ myproject git:(main*) │ $10.97
#   Context ██░░░░░░░░  12% │ 5h ███░░░░░░░  34% ↻2h13m │ 7d ███████░░░  71% ↻4d5h
#
# 用法：segments.sh {head|usage}   分别渲染第一行 / 第二行
#
# 额度数据只来自 Claude Code 通过 stdin 喂进来的 statusline JSON，零网络请求。
# 刻意不用 ccstatusline 自带的 session-usage / weekly-usage widget：
# 那两个在 rate_limits 字段缺失时会回落去调 api.anthropic.com/api/oauth/usage
# （token 从 macOS keychain 的 "Claude Code-credentials" 里 dump），本脚本不会。
#
# rate_limits 仅 Pro/Max 订阅、且会话首次 API 响应之后才出现；
# 窗口 resets_at 过后 Claude Code 会删掉该窗口。缺数据时对应段直接不显示。
#
# ESC 一律用 printf '\033' / jq 的 ([27]|implode) 现场构造，绝不在源码里写裸
# 0x1b 字节：裸控制字节经过编辑器/剪贴板/文件同步会被静默吃掉，症状是状态栏
# 上直接显示出 "[90m" 这种字面量而不是变色。
#
# 第一行的 git 段自己调 git 而不是用 ccstatusline 的 git-branch/git-status
# widget，是因为 widget 之间必然被 defaultSeparator 隔开，拼不出 git:(main*)
# 这种紧凑形态；一个 4500 文件的仓库实测 git status --porcelain 只要 10~30ms。

BAR_WIDTH="${CCSL_BAR_WIDTH:-10}"
BRANCH_MAX="${CCSL_BRANCH_MAX:-24}"

# 第二行排版预算 = terminal_width - WIDTH_MARGIN，要和 settings.json 的 flexMode
# 保持一致：ccstatusline 按 flexMode 算出有效宽度后，超宽的行直接带省略号截尾
# （full = 终端宽 -6，full-minus-40 = -40）。这里比它再留 2 列冗余。
WIDTH_MARGIN="${CCSL_WIDTH_MARGIN:-8}"
FALLBACK_COLS="${CCSL_FALLBACK_COLS:-80}"   # terminal_width 字段缺失时的兜底

# 四档灰阶（256 色）。数字越大越亮，可用环境变量覆盖。
# 底槽刻意留在最暗一档：它一亮，进度条的填充部分就不突出了。
LABEL_COLOR="${CCSL_LABEL_COLOR:-252}"    # Context / 5h / 7d 等字样
META_COLOR="${CCSL_META_COLOR:-245}"      # ↻ 刷新倒计时
CHROME_COLOR="${CCSL_CHROME_COLOR:-244}"  # │ 分隔符、[ ]、git:( )
TRACK_COLOR="${CCSL_TRACK_COLOR:-238}"    # 进度条未填充的 ░ 底槽

ESC=$(printf '\033')
LABEL="${ESC}[38;5;${LABEL_COLOR}m"
CHROME="${ESC}[38;5;${CHROME_COLOR}m"
RST="${ESC}[0m"

case "${1:-usage}" in
head)
    json=$(cat)
    IFS=$'\t' read -r model proj cwd cost <<EOF
$(printf '%s' "$json" | jq -r '
  [ ((.model.display_name // .model.id // "") | sub("\\s*\\(.*\\)$"; ""))
  , ((.workspace.project_dir // .cwd // "") | split("/") | map(select(. != "")) | last // "")
  , (.workspace.current_dir // .cwd // "")
  , (.cost.total_cost_usd // "" | tostring)
  ] | @tsv')
EOF

    git_part=""
    if [ -n "$cwd" ] && branch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null); then
        # 摘头状态下 --abbrev-ref 返回字面量 HEAD，退回短 sha
        [ "$branch" = "HEAD" ] && branch=$(git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
        if [ "${#branch}" -gt "$BRANCH_MAX" ]; then
            branch="${branch:0:$((BRANCH_MAX - 3))}..."
        fi
        dirty=""
        if [ -n "$(git -C "$cwd" status --porcelain --untracked-files=no --ignore-submodules=dirty 2>/dev/null | head -1)" ]; then
            dirty="${ESC}[33m*"
        fi
        git_part=" ${CHROME}git:(${ESC}[35m${branch}${dirty}${CHROME})${RST}"
    fi

    out=""
    [ -n "$model" ] && out="${CHROME}[${ESC}[36m${model}${CHROME}]${RST}"
    if [ -n "$proj" ]; then
        [ -n "$out" ] && out="${out} ${CHROME}│${RST} "
        out="${out}${ESC}[34m${proj}${RST}"
    fi

    # 会话费用。cost.total_cost_usd 由 Claude Code 客户端按列表价累计，
    # 已包含 cache write / cache read（一次实测会话：只算 input+output 是 $2.09，
    # 加上缓存两项后 $9.42）。
    cost_part=""
    if [ -n "$cost" ]; then
        cost_part=$(printf ' %s│%s %s$%s%s' "$CHROME" "$RST" "${ESC}[33m" "$(printf '%.2f' "$cost")" "$RST")
    fi

    printf '%s%s%s\n' "$out" "$git_part" "$cost_part"
    ;;

usage)
    exec jq -r \
      --argjson w "$BAR_WIDTH" \
      --argjson margin "$WIDTH_MARGIN" --argjson fbcols "$FALLBACK_COLS" \
      --arg label "$LABEL_COLOR" --arg meta "$META_COLOR" \
      --arg chrome "$CHROME_COLOR" --arg track "$TRACK_COLOR" '
      def esc:     ([27] | implode);
      def sgr($c): esc + "[" + $c + "m";
      def lbl:     sgr("38;5;" + $label);
      def meta:    sgr("38;5;" + $meta);
      def chrome:  sgr("38;5;" + $chrome);
      def track:   sgr("38;5;" + $track);
      def reset:   sgr("0");
      def bold:    sgr("1");

      # jq 里 "x" * 0 求值为 null 而非空串，必须显式守卫
      def rep($s; $n): if $n > 0 then ($s * $n) else "" end;

      # 百分比右对齐到 3 字符宽，避免 9%->10% 时整行左右抖动
      def pad3($s): rep(" "; 3 - ($s | length)) + $s;

      # 距 resets_at 还有多久，紧凑写法：4d5h / 2h13m / 47m / now。
      # 只出文本不带颜色，长度要参与下面的排版预算计算。
      def cdtext($at):
        if ($at == null) then ""
        else
          (($at - now) | floor) as $t
          | if   $t <= 0     then "↻now"
            elif $t >= 86400 then "↻\($t/86400|floor)d\((($t%86400)/3600)|floor)h"
            elif $t >= 3600  then "↻\($t/3600|floor)h\((($t%3600)/60)|floor)m"
            else                  "↻\($t/60|floor)m"
            end
        end;

      # claude-hud 配色：上下文 绿->黄->红；额度窗口 蓝->品红->红
      def ctx_color($p):   if $p >= 85 then sgr("31") elif $p >= 60 then sgr("33") else sgr("32") end;
      def usage_color($p): if $p >= 85 then sgr("31") elif $p >= 60 then sgr("35") else sgr("34") end;

      # 可用列数。terminal_width 由 ccstatusline 注入（它自己从 Claude Code 的
      # statusline JSON 拿），字段缺失时退回 $fbcols 保守估算。
      ((.terminal_width // $fbcols) - $margin) as $budget

      | [ { long: "Context", short: "Ctx", palette: "ctx",
            v: .context_window.used_percentage,        at: null }
        , { long: "5h",      short: "5h",  palette: "usage",
            v: .rate_limits.five_hour.used_percentage, at: .rate_limits.five_hour.resets_at }
        , { long: "7d",      short: "7d",  palette: "usage",
            v: .rate_limits.seven_day.used_percentage, at: .rate_limits.seven_day.resets_at }
        ]
        | map(select(.v != null)
              | .pct = (if .v < 0 then 0 elif .v > 100 then 100 else .v end)
              | .cd  = cdtext(.at))                                    as $segs

      | if ($segs | length) == 0 then "" else

        # 一段的可见宽度：名字 +[空格+进度条]+ 空格 + 右对齐3位 + "%" +[空格+倒计时]
        def seg_width($p): . as $s
          | ((if $p.short then $s.short else $s.long end) | length)
            + (if $p.bar > 0 then 1 + $p.bar else 0 end)
            + 5
            + (if ($p.cd and ($s.cd | length) > 0) then 1 + ($s.cd | length) else 0 end);

        # 整行宽度，含 n-1 个 " │ " 分隔符
        def line_width($p):
          ($segs | map(seg_width($p)) | add) + 3 * (($segs | length) - 1);

        def render($p):
          $segs | map(
            . as $s
            | ($s.pct | floor)                                                        as $n
            | (if $s.palette == "ctx" then ctx_color($n) else usage_color($n) end)     as $col
            | lbl + (if $p.short then $s.short else $s.long end) + reset
              + ( if $p.bar > 0
                  then ((($s.pct / 100 * $p.bar) | round) as $filled
                        | " " + $col + rep("█"; $filled) + track + rep("░"; $p.bar - $filled))
                  else "" end )
              # 快满的窗口把百分比加粗顶出来，这是最该被一眼看到的数字
              + $col + (if $n >= 90 then bold else "" end)
              + " " + pad3($n | tostring) + "%" + reset
              + ( if ($p.cd and ($s.cd | length) > 0)
                  then " " + meta + $s.cd + reset else "" end )
          ) | join(chrome + " │ " + reset);

        # 放不下就逐级瘦身，顺序是「先砍装饰、后砍信息」：进度条变短 ->
        # Context 缩成 Ctx -> 丢掉倒计时 -> 进度条彻底不要。
        # 百分比在任何一档里都保留，它是整行唯一不能丢的东西。
        # （ccstatusline 超宽是直接带省略号截尾的，砍掉的正好是排在最右的 7d。）
        [ { bar: $w, short: false, cd: true  }
        , { bar: 8,  short: false, cd: true  }
        , { bar: 8,  short: true,  cd: true  }
        , { bar: 6,  short: true,  cd: true  }
        , { bar: 6,  short: true,  cd: false }
        , { bar: 4,  short: true,  cd: false }
        , { bar: 0,  short: true,  cd: false }
        ] as $plans
        | ( [ $plans[] | select(line_width(.) <= $budget) ] | first ) as $fit
        | render($fit // ($plans | last))
        end
    '
    ;;
*)
    echo "usage: $(basename "$0") {head|usage}" >&2
    exit 2
    ;;
esac
