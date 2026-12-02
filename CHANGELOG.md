# Changelog

All notable changes to this project will be documented in this file.

> **历史说明：** 早于 tool-installer 迁移的条目会提到
> `shells/common/install-functions.sh`、`install-common-tools`、`download_xdotter`、
> `ensure_python3`、`.github/workflows/macos-setup.yml` 等**已不存在**的文件或函数。
> 这些是当时的事实记录，不再逐一改写（迁移后 install-functions.sh 被删除，
> macos-setup.yml 的职责由 `runner-verify.yml` 的 macOS 矩阵承担）。
> 当前架构见 `docs/tool-installer-migration-plan.md`；确认某个文件是否存在请用
> `git ls-files`，不要依据本文件的历史条目。

## [Unreleased]

### Added

- **AI Shell 跨会话持久模式：`ai-shell persist on|off`**：会话内开关仍是 `ai-shell on/off`
  （默认不跨会话，保持原设计）；新增独立命令把"每个新终端都自动开启"写成持久状态，
  标记落在 `$XDG_CONFIG_HOME/ai-shell/persist`
  - 交互式 shell 启动时由 `fn.sh` 静默恢复（不打印帮助文本，避免污染启动输出）；
    `ai-shell status` 变成两行：当前会话状态 + 跨会话状态
  - `persist off` 只取消"下次启动自动开启"，当前会话状态不变（要关当前会话仍用 `ai-shell off`），
    避免"关持久顺手把当前会话也关掉"的歧义
- **npm / pnpm 镜像配置与安装逻辑解耦**：新增仓内声明式 `npm/npmrc`（npmmirror + 超时/重试），
  由 xdotter 部署到 `~/.npmrc`；`setup.sh` / `scripts/mise-install.sh` 只在**没有** `~/.npmrc`
  且未显式设置 `NPM_CONFIG_USERCONFIG` 时注入该文件（严格不覆盖用户已有配置）；
  `ci-disable-mirrors.sh` 注释 `registry=` 即回退官方源，`setup.sh` 的「仅镜像预处理」白名单
  同步放行 `npm/npmrc`（在干净环境复现过 `npm:cf` 拉 `miniflare` 时 `registry.npmjs.org` 超时中断 `setup.sh`）
- **apt 策略下沉到 tool-installer（Step 1）**：新增 `tool_installer/managers/apt_policy.py`，
  与 `scripts/lib/apt.sh` 同一套「有界 / 可见 / 可归因」策略，服务稳定期（自举期必须留 shell：
  python3 引导与 Layer 1 门禁跑在工具可用之前，无法依赖工具自己）
  - `AptManager` 覆写 `install()`：装包前源预检 → 带 30s / 1 次 / 60s 有界参数执行 → 回显 apt
    输出 → 失败归因到可复制的修复命令。该 manager 此前零使用、零测试，`subprocess.run` 无
    timeout，与 shell 改造前一样能在坏源上挂死
  - `SubprocessRunner` 为**所有** manager 加 3600s 兜底 timeout，并把 `TimeoutExpired` 转成
    `InstallationError`（裸超时会绕过 executor 的 `allow_fail` 汇总直接 traceback）
  - 回归测试 `tool-installer/tests/test_apt_policy.py`（21 例，离线），已重建 `vendor/tool-installer`
  - Step 2（未做）：系统包迁到声明式 `manager = "apt"`；先裁决 `DEBIAN_FRONTEND` 与清单语义
- **Step 2 批次 1：非预期问题的授权与三档判定**（用户拍板 2026-10-03：预期不问、非预期要问、
  `--yes` 全同意、没人可问时既不擅自决定也不中断）
  - `tool-installer install --yes` → `TOOL_INSTALLER_ASSUME_YES=1`（与 `TOOL_INSTALLER_STRICT`
    同一传播约定）；新增 `tool_installer/interaction.py` 的 `Decision` 三态，交互默认答案 **N**
  - `AptManager` 补 `command -v` 视角的检测：命令已存在但 dpkg 没记录时会**静默装出第二份实现**
    （PATH 上两个 git，用哪个取决于顺序），现在这种状态必须授权；manifest 为 `apt` 新增可选
    `bin` 字段（包名与命令名不同时声明）
  - 新增 `AuthorizationRequired` + executor 专门分支：**缺授权只跳过该工具并结束时汇总，
    绝不中断整轮安装**（汇总两种模式都打印；**退出码任何模式都不受影响**——"没人可问"
    不是失败，strict 只管真失败；2026-10-03 CI 实测后修正，详见下方 CI 根因清理）
  - 探测 fail-open、执行 fail-closed：`dpkg-query` 探测失败当作"未装"继续，真正的失败交给
    `apt install` 去归因
  - 已核实边界（L1 实测 + L2 手册）：`--yes` **不绕过 sudo 认证**——sudo 上游（本机 sudo-rs
    0.2.13 / 传统 1.9.17p2）不存在"用调用方参数完成授权"的机制；Ubuntu 26.04 的 sudo 已是
    sudo-rs，凭证缓存默认 15 分钟
  - 回归测试 `tool-installer/tests/test_authorization.py`（20 例，离线），已重建 `vendor/tool-installer`
- **Step 2 批次 2：系统包清单声明式化**（2026-10-03；调研修正了两处原计划预设）
  - `manifest.toml [system-packages.linux]` → `manager = "apt"` + 26 包清单（与迁移前
    `for pkg in` 原文逐字 diff 核对一致）；macOS 保留 script（Homebrew 引导 + 4 包，
    行为不变；22 个 Linux 专属包在 brew 侧无对应名，按包拆条目会让 macOS 段无从写起）
  - `tools.toml`：`system-packages@1` → `@latest`（`@1` 会被 check 当成 pin 与 dpkg 版本
    比对，永远不等 → 每轮判未满足重装）
  - `AptManager` 多包支持：check 任一缺失即整组重装（与旧 `missing` 批量同语义）、
    `install_command` 一个事务展开、冲突检测逐包收集一次问询、pin 限单包显式报错
  - **latest 语义裁决**：apt 的 latest = 装了即满足，**不比 apt candidate**——否则
    ./setup.sh 每轮把基线包升级到 candidate，而旧清单只判定存在性；对齐版本用
    `name@版本`，强制重装用 `force = true`。`AptManager.check` 此前零测试，补 9 例锁契约
  - **shell 侧经调研确认无需三档**：apt.sh 调用方全是预期的依赖安装；唯一带"已有则
    跳过"判定的 Linux 分支随迁移消失（授权三档是 check/install 分离组件的特性）
  - **修复旧 SOP 提取缺陷**：`grep '\b[a-z][a-z0-9-]{2,}\b'` 漏 `g++`、`-w pkg` 误删
    `pkg-config`——声明清单与被核查清单本就不同源；改用 tool-installer 的 parser 读
    manifest，26 包全量提取（`config-consistency-check-sop.md` 1.1 已同步）
  - 验证：`check-manifest-platforms.sh` 4/4 平台、121 测试、dry-run
    `version=latest manager=apt`、清单逐字 diff、`bash -n`、vendor 重建 + 同步守卫
- **修复：CI 四类失败的根因清理**（2026-10-03，含一个 Step 1 自身的回归）
  - **回退失效（我方回归）**：`SubprocessRunner` 在 Step 1 把 `TimeoutExpired` 包装成
    `InstallationError` 后，cargo-binstall 的回退 `except subprocess.TimeoutExpired`
    再也接不住 → 30 秒超时（binstall 没下完就回退的正常节奏）冒泡成整工具失败，
    Step 1 那次 push 起 CI 全红。改为两者都捕获 + `BinstallFallback` 回归测试 2 例
  - **"外部失败"查实为我方路径问题**：taplo-cli / tree-sitter-cli / tree-sitter-grep 的
    quickinstall 资产**全部 404**，binstall 进 compile 策略，而它**不带 --locked**：
    自由解析出 elm 5.7.0 → tree-sitter 0.20/0.22/0.26 三版本共存 → E0308。crate 发布的
    Cargo.lock 是好的（单一 0.20.10 + elm 5.6.4），本地实测 `cargo install --locked`
    25 秒编译通过 → 禁用 `binstall_fallback_compile`（tree-sitter-cli/grep × 两平台），
    binstall 只负责下载预编译，编译统一回退 --locked 路径
  - **`DEBIAN_FRONTEND` 两侧统一 `noninteractive`**（拍板：无人加 yes，对 dpkg 就用
    不问的方式；dpkg 提问是机器对机器的协商，不归授权三档管），以 `env` 子命令形式
    跟在 sudo 之后绕过 env_reset
  - **单测隔离 CI 泄漏的 `TOOL_INSTALLER_STRICT=1`**（本地绿 CI 红的根因，`STRICT=1`
    下 stash 对照复现确认）
  - **`_run_with_sudo` 补免密 sudo 探测**（`sudo -n true` → 交互 TTY → 归因报错，与
    shell 侧 preflight_runtime_deps 同序；此前无 TTY 直接判死，即使免密 sudo 可用）+
    `SudoPrivilegeTest` 5 例（该函数原先零覆盖）
  - **check 必须带归因**：`CHECK_ERROR` 两处静默返回点 + executor 的
    `Check failed for X with manager apt` 都不带包名/路径/异常，CI 只有结论没有现场
    ——改抛带归因的 `InstallationError`；`dpkg-query` rc=0 但输出空 =
    **包在数据库但未安装**（`-W` 对 not-installed 状态也返回 0），判 `NOT_SATISFIED`
    而非异常（我曾把错误语义写进测试，本地绿锁住了 bug）
  - **幂等检查 `check 未识别出 system-packages` + 授权反复触发**：批次 2 的 check
    写成了纯 dpkg 视角，比它替换的清单（`command -v || dpkg -s || missing`）严——CI
    runner 的 `/usr/bin/clang` 由 `clang-18` 提供、元包 `clang` 无 dpkg 记录 → 每轮
    重装、每轮撞非预期授权（无 TTY 跳过 → 包永远装不上 → 第二次 install 不 Skip →
    幂等检查报错）。check 补回能力视角（命令可用即满足，dpkg 接住 build-essential
    这类无命令的包），冲突检测退为纵深防御；**授权跳过不受 strict 影响**（"没人可问"
    不是失败，tolerated 才是）+ `AptManagerCheckTest` 能力视角用例与 which 隔离
  - 已推 `1b6bac3`（sudo 探测 + 测试隔离）；本条为后续提交
- **修复：apt 清单改为缺口粒度安装（三容器矩阵实测的裁决）**（2026-10-03）
  - 幂等失败链的最终解：check 已是能力视角（`command -v` 命中即满足），install 却仍把
    组内“命令在、dpkg 无记录”的包（runner 的 clang）当非预期状态问询 → 无 TTY 整组
    跳过 → 真缺的包装不上 → 幂等检查每轮报错。容器矩阵（Ubuntu 22.04/24.04/26.04 ×
    裸/模拟 runner/元包齐三态，真实两轮安装）：修前 runner_like 在 22.04/24.04 复现
    FAIL，修后九组全 PASS；**行为差异是镜像预装状态差异，不是发行版差异**（dpkg/which
    语义三版本一致，22.04 另验证了 vendored tomli 的 py3.10 路径）
  - `install` 只装缺口（能力 OR dpkg 任一满足即不重装、不进 apt 参数、全程不问询）；
    授权问询（`unexpected_binary_state`）从 apt 退役——“不覆盖已有实现”由 check 更早
    完成，结果与拍板默认 N 一致（`--yes` 的强装能力随之退役，显式覆盖走 `force = true`）；
    授权框架（`AuthorizationRequired`/executor pending）保留，当前无 apt 触发源
  - 顺手修 `failure_message` 归因参数：原为 for 循环泄漏变量（只报最后一个包），现报缺口列表
  - 测试：`AptGapInstallTest` 4 例替换旧问询 5 例 + 直测 4 例（129 例全绿，含 STRICT=1）
- **修复：apt 索引刷新与源预检的执行时机（tool-installer）**
  - 新增 `Manager.preflight(items)` 钩子（每轮一次，executor 在逐项执行前按 manager
    分组调用）；`AptManager` 在其中 `apt-get update` **一轮一次**，对齐 shell 侧 apt_run
    语义——原先从不 update，索引陈旧时 `Unable to locate package` 且归因不到这一类
  - 源健康预检从 install **逐项**上移到 preflight **一轮一次**（原先每项最多 源数×5 秒
    探测，19 个包就是 19 轮）；输出不 capture，保持实时可见（与 shell tee 同语义）
  - update 失败只警告继续：索引陈旧 ≠ 装不上（apt 仍用缓存索引），失败交给 install 归因
  - 防漂移测试 `test_bounded_numbers_match_scripts_lib_apt_sh`：直接读 `scripts/lib/apt.sh`
    断言 `Timeout=30 / Retries=1 / Lock=60` 与 `apt_policy.APT_*` 相等，改一侧不改另一侧会点名
  - 回归测试 112 例全绿，已重建 `vendor/tool-installer`

### Fixed
- **`setup.sh --deploy` 在链接全部已正确时误报失败**：`_backup_deploy_targets` 只把 `+`/`!` 开头的
  dry-run 计划行视为可解析，全 `=`（already correct，无需覆盖）的合法计划被判为"无法解析"而返回 1，
  导致跳过部署并 `exit 1`（生产 ali 现场：xd status 32/32 正常，setup.sh --deploy 却报错）。
  计划行标记判定改为 `^[+=!] `，纯 `=` 计划直接放行（无可备份对象）；无任何标记行（如报错输出）
  仍 fail-closed。新增离线回归用例 3：fake xd 只输出 `=` 行，断言退出 0、无"无法解析"、
  未弹覆盖确认、既有链接未被改动
- **gh / uv 钉版前移以清掉本轮新披露的公告**：gh v2.102.0 → v2.106.0（cli/cli 7 条 low：
  终端转义注入、C1 控制字符过滤遗漏、skill 同名仓库安装、Codespace Jupyter 暴露本地 cookie 等）；
  四个平台 asset / bin 与 sha256 按上游 release 的 checksums.txt 逐个核对。
  uv 0.13.9 → 0.13.10（GHSA-vjvj-3m3f-fgmm，ZIP data descriptor 与 central directory
  压缩长度不一致可隐藏可执行内容）；公告结构化字段 `>0.13.10` 与正文/0.13.10 release notes 冲突，
  已以上游 release「This release addresses GHSA-vjvj-3m3f-fgmm」为准。`scripts/install-uv.sh`
  默认版本同步；python 锁已用 uv 0.13.10 按同参数重生成
  （generator 头更新，tomlq 的 tomlkit 0.15.2 → 0.15.3）
- **apt 清单改用真实包 `7zip`**：Ubuntu 26.04 起 `p7zip-full` 变成虚拟包，`dpkg-query` 查不到记录，`system-packages` 第二次安装被误判未装（幂等性 CI 失败）；`7zip` 在 24.04/26.04 均提供 `7z` / `7za` / `7zr`
- **mise / uv 钉版前移以覆盖仓库级安全公告**：mise 2026.7.14 → 2026.11.12（jdx/mise 6 条公告，3 条 high；OSV 未收录，只能扫仓库公告）、uv 0.11.18 → 0.13.9（内置 CA bundle 含被攻陷的 emSign 根证书，全生态问题）。`scripts/install-uv.sh` 的默认版本同步；python 锁已用 uv 0.13.9 按同参数重生成（yq 的 argcomplete / pyyaml 随之更新）
- **4 条 sha256 钉版与上游发布物不符**：neovim 的 macos.x86_64，以及 starship / yq / zellij 的
  linux.aarch64。在这些平台安装必然 Checksum mismatch 失败——不是安全事件（校验是 fail-closed），
  但 linux/aarch64 与 macos/x86_64 实际长期不可装。四个发布物已重新下载、逐个核对上游 release asset 的 sha256
- **三个工具钉版落后于已公开的安全公告**：mise 2026.4.5 → 2026.7.14（5 条公告，其中 3 条 high：
  本地配置绕过信任检查、任务文件任意命令执行、默认 shell 参数可被覆盖）、
  cargo-nextest 0.9.146 → 0.9.150（回放测试录像可执行任意代码）、
  cargo-binstall v1.19.1 → v1.25.3（解压路径穿越 / 符号链接写出——安装器自身正是被投毒包利用的入口）。
  cargo-binstall 走 github-release，四个平台摘要同步更新并逐个下载核对
- **中低危公告一并清掉**：gh v2.97.0 → v2.102.0（8 条：attestation 校验语义与退出码、文件写入越界、
  Codespace 命令执行、终端转义注入等）、starship v1.25.1 → v1.27.0（2 条 medium：exec_git 跳过仓库
  归属检查、metadata 软链内存放大）、yq v4.53.3 → v4.54.3（--inplace 跟随软链，另含 4.54.1 的 -o=shell 注入）
  - gh 的 asset / bin 名内嵌版本号，四个平台条目同步改写；12 个发布物全部下载核对 sha256
- **仓库里"顺带有个 Dockerfile"就被当成 Docker 项目**：`detect_safe_context()` 把 `Dockerfile` / compose /
  `Makefile` 和语言标记混在同一张表里，返回的第一个命中项又被写进 prompt 的「项目特征」和候选框标题，
  于是在 dotfiles 仓库里问一句"能查看当前 ai shell 状态是否启动了吗？"，得到的是
  `docker ps` / `docker compose ps`（2026-10-30 现场复现：标题为「推荐命令 (Docker)」）
  - 标记表拆成两类：**生态标记**（Cargo.toml / go.mod / package.json / pyproject.toml 等，可影响推导）
    与**基建标记**（Dockerfile / compose / Makefile / Justfile，只作参考且明确禁止据此判断项目生态）
  - 候选框标题里的 `(Docker)` 标签随之消失
- **提问被强行套成"生成命令"，模型还不认识 ai-shell 自己的命令**：generic prompt 的示例是
  `cargo build` 三连，会让无关提问也往"构建"上带；模型把 `ai-shell status` 猜成 `aish status`
  - 示例改成纯格式占位并注明"禁止照搬"；新增一条：用户在提问（能否/是否/怎么/为什么）时，
    优先给一条能直接回答或验证该问题的命令，宁可只给 1 条也不要用无关工具凑数
  - 把本机 `ai-shell status/on/off/persist` 作为事实注入环境说明，避免模型臆造命令名
- **单候选框里命令和说明粘连**：`space_padding` 只在候选数 > 1 时计算，单候选时 desc 直接贴在命令尾部
  （`ai-shell status# 查看会话状态`）；现在只要有 desc 就保证至少留三空格
- **ai-shell 的 command not found 处理器收敛为一份，修复持久开启后仍失效**：`~/.zshrc` 里曾单独
  定义一份 WSL `.exe` 兜底处理器，它在 `init.zsh` 之后执行，会静默覆盖 AI 模式
  （`source ~/.zshrc` 后模式失效即由此而来）；同时 `mise activate` 会把启动时已存在的处理器
  重命名为 `_command_not_found_handler` 再链式调用，处理器装得比 mise 晚就会丢掉这条链
  - 按架构规范将兜底处理器的安装移至 `inter.sh`（`mise activate` 之前），`fn.sh` 恢复为纯函数库；
    `_ai_shell_install_handler` 增加 `_mise_cmd_not_found` 防护；
    `ai-shell on/off` 严格只切开关变量与别名，彻底避免重载时覆盖 mise 链式钩子
  - 修复 `_ai_shell_exec` 在用户取消/执行失败时退出码归零的问题，恢复为标准的 127 退出码
  - bash 侧顺带对齐：`fix?` 原先被 alias 截胡，把字面量 `fix` 当需求发给模型；
    现在与 zsh 一致，走"诊断上一条失败命令"，别名参数与取消均已加引号保护安全展开
- **`~/.config/ai-shell/config.json` 会吃掉环境变量**：`load_config()` 先取环境变量再
  `cfg.update(配置文件)`，于是只要配置文件存在，`DEEPSEEK_API_BASE/KEY` 等环境变量就完全失效
  （把 base 指向本地 mock 服务时被静默改回线上，2026-10-30 现场复现）
  - 优先级改为"环境变量 > 配置文件 > 内置默认"，空字符串环境变量视为未设置；
    新增 `DEEPSEEK_MODEL` / `DEEPSEEK_TIMEOUT` 覆盖，`timeout` 统一转 int、非法值回落 20
  - 配置目录改走 `$XDG_CONFIG_HOME/ai-shell`（该路径不存在时回落到 `~/.config`，老配置照旧可用）
- **ai-shell 把两字中文需求当成打错的命令丢弃**：`ai-shell on` 后输入 `你好` 只得到
  `zsh: command not found: 你好`，看不出 AI 模式在起作用（2026-10-30 现场复现；`帮我看看磁盘占用`
  等三字以上的输入则正常出候选框）。根因是 `command_not_found_handler` 里的"防劫持"门槛
  `${#query} -lt 3`——`${#}` 统计的是**字符数**而非显示宽度，"你好" 只有 2 个字符，直接走原生
  报错分支
  - 抽出 `_ai_shell_is_natural_language()`：含非 ASCII 字符（中文等）一律视为自然语言，
    不再受长度限制；纯 ASCII 输入才保留 `>= 3` 的判定，`lg` 这类两字符 ASCII 仍回原生报错
  - zsh / bash 两个分支共用同一判定，避免只修一侧
- **Helix 全语言零高亮：Layer 2 只装了 runtime 的一半**：`install_helix_runtime` 原先下载源码归档
  （`archive/refs/tags/<ver>`）并只 `cp` `runtime/{themes,queries,tutor}`——源码树里没有
  `grammars/`（需 `hx --grammar fetch && hx --grammar build` 才生成），而 Layer 1 的
  github-release 又只取 `bin`，于是 `~/.config/helix/runtime` 永远缺 `grammars/*.so`。
  Helix 只在 `-vvv` 日志里打一行 `Skipping syntax config for '<lang>' because the parser's
  shared library does not exist` 就静默降级；`hx --health <lang>` 仍报 ✓（只校验配置声明），
  原自检又只看 `queries/` 非空就判 ✅，于是"装完没高亮"长期隐形（2026-10-28 现场复现）
  - 改为复用 `manifest.toml` 里已 pin 的 release 资产（与 Layer 1 同一个 `tar.xz`，含 245 个
    预编译语法库），候选链走 `github-mirror-urls.sh`（镜像在前、直连兜底），pin 了 sha256 时逐字节校验
  - 整包落盘 `runtime/`；成败改按 `grammars/*.so|*.dylib` 计数 + `queries/` 非空判定，不达标 `return 1`
  - 写 `.runtime-version` 实现幂等：同版本且语法库已就位时不再重复下载 16MB
- **apt 安装不再静默挂死，失败可归因**：`setup.sh` 的 Layer 1 运行时依赖预检与 Layer 0 系统包
  安装原先用 `apt-get update -qq` 静默执行且无超时上限；宿主指向腾讯云内网源
  （`mirrors.tencentyun.com` → `169.254.0.3`）时在 TCP 黑洞上重试 4 分钟以上才失败，只留下
  `❌ 运行时依赖安装失败`，没有可执行的修复指引。新增 `scripts/lib/apt.sh`（单一事实来源）并
  在两处接入：有界超时/重试/锁等待、装包前逐源 5s 可达性预检、失败归因为可直接复制的修复命令
  - `DEBIAN_FRONTEND=noninteractive` 原先写在 `sudo` 之前，被 `env_reset` 丢弃；改为 `sudo env VAR=... apt-get`
  - `./setup.sh --install` 单跑无 sudo 缓存时原先直接判死，现在交互终端现场 `sudo -v` 提升
  - 只诊断不改源：`/etc/apt` 下的用户配置永不被脚本改写
  - 政策与调用点清单见 `docs/tool-installer-migration-plan.md` §4.3
- **其余 apt 调用点也接入有界/归因策略**：`setup.sh` 的 python3 引导、
  `scripts/install-wezterm.sh`、`scripts/install-fonts.sh`、`scripts/setup-rootless-docker.sh`、
  `scripts/llvmup`（含 PATH 上的 `shells/scripts/llvmup` 副本）原先仍是裸 `apt-get`（部分带
  `-qq` 或 `2>/dev/null`），同样能在坏源上无界挂起。全部改走 `scripts/lib/apt.sh`
  - `llvmup` 用 `readlink -f` 定位库以兼容两种调用形态，库缺失时显式警告后再降级
  - 只在会执行 `update` 的路径跑源可达性预检；纯 install 路径靠失败归因
  - 各脚本原有的失败语义（致命 / 跳过 / 警告）保持不变
- **llvmup 合并为单一文件**：`shells/scripts/llvmup`（PATH 入口）原是 `scripts/llvmup` 的
  复制件，幂等 skip 修复（`513573d`）只落在后者，两份已漂移。改为指向 `scripts/llvmup` 的
  相对符号链接，这是仓库里唯一一对同名重复脚本，现在内容只有一份
- **github-release 镜像回退以 SHA256 为准**：`_verify_checksum` 原先在下载循环之外执行，
  镜像返回 HTTP 200 但内容不符时第一个响应的源即被选中、随后校验失败直接抛错，
  官方直连永不被尝试。现在校验参与**源选择**：候选源必须同时传输成功且校验通过，
  校验失败会打印告警并继续下一个源
  - 传输层重试预算（每源 `retry + 1` 次）与未声明 `sha256` 条目的行为保持不变
  - 回归测试：`tool-installer/tests/test_github_release_download.py`
- **allow_fail 失败在非严格模式也可见**：`execute_plan` 原先只在
  `TOOL_INSTALLER_STRICT=1` 时汇总，而 `setup.sh`（真实用户入口）从不设置该变量，
  于是被容忍的失败完全静默。现在两种模式都打印失败清单，仅退出码不同
  - 回归测试：`tool-installer/tests/test_executor_tolerated_failures.py`
- **Layer 2 不再输出假成功**：`scripts/layer2-post.sh` 的 Helix runtime 步骤在三个下载
  路径全部失败、什么都没复制时仍无条件打印 ✅。现在每步返回明确状态，`main` 汇总失败项，
  有失败则脚本返回非零，`setup.sh` 不再在结尾宣称"全部安装完成"
  - `chsh` 失败等"需用户手动收尾"的情况仍为非致命（打印 ⚠️ 而非 ✅）
  - **决策：Layer 2 的真实失败保持致命**，不因"属于网络型可选产物"降级为警告。
    要 CI 变绿就修因，不要静音；`AGENTS.md` 的 Do-not 已固化这条
- **补齐 manifest 的 8 处 `sha256 = "TODO"`，并修掉途中发现的两个连带缺陷**：
  `TODO` 不只是"缺校验"——`strategy.py::_validate_github_release` 会拒绝非 64 位十六进制摘要，
  而 `build_install_plan` 在非 `--skip-errors` 时会中止**整个模块**。后果是
  `linux/aarch64` 在 `gh` 上、`macos/x86_64` 在 `cargo-binstall` 上规划期直接失败，
  **Intel Mac 完全装不上**（CI 只跑 `macos-latest` = arm64，所以从未暴露）
  - 8 个摘要均从钉版 release 下载后本地计算，并在上游提供校验文件时做了交叉验证
    （gh `checksums.txt`、xdotter `SHA256SUMS`、starship `.sha256`、yq `checksums`）
  - `gh` 的两条 arch 条目把 `asset`/`bin` 写成 `gh_{version}_…`，而 pin 带 `v`、asset 名不带，
    渲染出上游不存在的 `gh_v2.97.0_…`；改为与同级条目一致的硬编码写法
  - `xdotter.linux.aarch64` 复用了 x86_64 的摘要，在 aarch64 上校验永远不可能通过
  - `zellij` 官方 `.sha256sum` 给的是**解包后二进制**的哈希，与本项目"校验归档本身"的约定
    不同；此处填的是归档摘要，并用"内部二进制哈希 == 官方值"反证其真实性
  - 现在四个平台（linux/macos × x86_64/aarch64）的安装计划都能正常生成
- **再修 5 处平台覆盖缺陷，并加上能持续拦住它们的守卫**：为验证上一条而写的四平台
  离线扫描又找出同类问题（都已修复并逐项核对上游产物）：
  - `ripgrep`：**整个缺失** `[ripgrep.linux.aarch64]` 与 `[ripgrep.macos.x86_64]` 段落，
    于是在 aarch64 上会下载 x86_64 二进制、在 Intel Mac 上会下载 arm64 二进制，
    且因没有 sha256 而静默跳过校验（已补齐 asset/bin/sha256，官方 `.sha256` 交叉验证通过）
  - `helix.macos.x86_64`：asset 正确但缺 sha256，校验被静默跳过（已补）
  - `zls.macos.x86_64`：asset 被误写成 aarch64 的包名，sha256 也对不上当前钉版的任何产物
    （既非归档哈希、也非解包后二进制哈希，是残留值）
  - `xdotter.macos.x86_64`：`bin` 继承成 aarch64 的名字，与单文件 asset 不匹配，
    会被 `_locate_executable` 判为 "single-file asset mismatch"
  - 新增 `scripts/check-manifest-platforms.sh`：离线秒级，断言四平台计划可生成、
    github-release 条目必带 64 位 sha256、asset/bin 可渲染且与目标架构一致；
    接入 `.github/workflows/tool-installer-verify.yml` 的 `Manifest platform matrix` 作业，
    并写入 `AGENTS.md` / `CONTRIBUTING.md` 的验证指引
- **修复 yazi 插件在镜像列表为空时从未被安装**：`install_yazi_plugins` 把
  `ya pkg install` 只写在镜像 `for` 循环里，而 CI 的 `ci-disable-mirrors.sh` 会清空镜像
  列表，于是循环体一次都不执行——命令从未被调用，重试 3 次后必然失败；任何未配置镜像的
  用户同样受影响。现在镜像之后必经直连兜底（桩测试：镜像为空时旧代码调用 `ya` **0 次**，
  新代码 1 次且成功）
  - 该 bug 长期潜伏，正是因为 Layer 2 旧代码无条件打印 ✅；暴露它的那次改动让 CI 三个平台
    同时变红，才被发现

### Vendor 政策执行
- **移除 `vendor/xdotter`，并让 vendor 政策成为可执行规则**：该二进制不满足准入条件——
  §3.1 的"自举依赖"要求"**无法**通过上层工具自身获取"，而 tool-installer 能装 xdotter；
  其真实的入库理由是"慢网络兜底"，正是 §3.2 明令禁止的 vendor 绕过
  - 删除 `vendor/xdotter`（744KB）及 `setup.sh::ensure_xdotter()` 的第三级回退；
    Linux x86_64 仍保留"tool-installer → 直连下载"两级，且 github-release 回退已改为以 SHA256 为准
  - `docs/tool-installer-migration-plan.md` §3 成为 vendor 政策与清单的**唯一来源**；
    `scripts/vendor/README.md` 降级为 `rustup-init.sh` 的更新 SOP（它此前把 xdotter
    写进"已移除"表，而文件当时仍在库并被 `setup.sh` 使用）
  - 清单补齐**三个** vendor 域，含此前两份文档都未登记的
    `tool-installer/tool_installer/vendor/tomli/`；新增四态状态语义
    （保留 / 已移除 / 待处置 / 例外）
  - 删除孤儿脚本 `scripts/vendor/cargo-binstall-install.sh`：其唯一调用方
    `shells/common/install-functions.sh` 已在迁移中删除（`ff54dd5`），此后全仓库零引用

### Docs
- **修正文档与实现的偏离**（`AGENTS.md` 第一优先级：文档与实现一致）：
  - `docs/multi-env-design.md`：`origin/macos` 实测落后 main 177 个提交、领先 2 个，
    且缺少 tool-installer 迁移，并非文档所称"main + 一个 workflow"；补充实测对照表，
    并记录 `.github/workflows/macos-setup.yml` 已不存在（职责由 `runner-verify.yml` 承担）
  - `docs/tool-installer-migration-plan.md`：Layer 2 职责按 `scripts/layer2-post.sh`
    实际内容重写（原文误把字体安装、LSP 服务器列为 Layer 2，二者实为 Layer 1 模块）；
    vendor 清单中 `vendor/rustup-init.sh` 更正为实际路径 `scripts/vendor/rustup-init.sh`
  - `docs/config-consistency-check-sop.md`：标注 `scripts/check-completions.sh`
    为尚未实现的建议形态，避免读者按图索骥找不到该文件

### Changed
- **按安全审查结果升级 6 个钉版工具**（2026-12-02，依据
  `.tmp/supply-chain-watch/candidate-update-review-2026-12-02.md`）：
  - `cargo-binstall` 1.25.3 → 1.29.0：公告 GHSA-jxjx-4v2j-96qg 修复范围 ≤1.25.2，
    但 1.25.3 发布于修复合入（2026-10-13）之前，实际仍暴露；新版另清除帮助输出与安装记录中的凭据
  - `bat` 0.26.1 → 0.27.0：新增 `--sanitize` 清洗不可信输入，修复 `$LESSOPEN` 模板注入与文件名转义注入
  - `uv` 0.13.10 → 0.13.12：0.13.10 即 GHSA-vjvj-3m3f-fgmm 的修复版；0.13.11 修复凭据按 URL 前缀选择
  - `mise` 2026.11.12 → 2026.12.0：跨过 2026.11.15 的安全加固（信任边界、下载校验 fail-closed、
    移除 `ubi:` 后端）；本仓 `mise/config.toml` 未使用被移除的配置写法
  - `neovim` v0.12.2 → v0.12.7：区间含路径补全注入、spellfile 内存安全、Netrw/rmd 语法注入等 `[security]` 补丁
  - `zls` 0.15.1 → 0.16.1：0.17.0 绑定 Zig 0.17 且带未修复回归，本仓 Zig 固定 0.16.0，故取同系列修复版
  - 同步 `manifest.toml` 中 12 个平台 SHA256（cargo-binstall / neovim / zls 各 4 平台）与
    `scripts/install-uv.sh` 的默认版本
  - 验证：12 个制品逐一下载比对 SHA256 与上游 digest 一致；新二进制实测 `cargo-binstall -V`=1.29.0、
    `nvim --version`=v0.12.7、`zls --version`=0.16.1 均匹配 manifest 版本探测正则；
    `check-manifest-platforms.sh` 三平台通过，离线回归 12/12 通过；
    Docker 干净环境构建成功并按 CI 语义部署 32/32，镜像内验证 57 通过 / 0 失败 / 0 警告，
    六个工具版本与钉版一致
  - `ripgrep` 保持 15.2.0：16.0.0 的 `-g` 回归（上游 issue #3642）尚未修复

- **npm / Python 正式依赖全部迁入哈希锁模式（全平台锁）**：7 个 npm 工具
  （`typescript-lsp`、`yaml-lsp`、`bash-lsp`、`codex`、`pi-coding-agent`、`dsh`、`qwen-code`）
  与 2 个 Python 工具（`pyright`、`tomlq`）改由 `npm-locked` / `python-locked` 安装；
  锁位于 `locks/npm/`、`locks/python/`，每份锁记录
  `platforms = [linux/x86_64, linux/aarch64, macos/aarch64]` 与 `resolution = "universal"`
  - 生成器对三个目标平台各解析一次并要求结果完全一致，平台守卫逐平台校验锁覆盖与
    npm `os/cpu` 工件；不再按平台复制锁，也不再允许把宿主锁冒充跨平台锁
  - `tomlq` 的发行根改为 `yq`（`tomlq` 0.1.0 只是转发壳且与 yq 双属主），selector 同步为
    `tomlq@4.4.5`；pyright 用 `bins` 发布四个入口，与 `uv-tool` 的入口集合一致
  - `dsh`/`qwen-code` 的 install/postinstall 依赖（node-pty、`@qwen-code/audio-capture`）
    制成品随 tarball 交付：node-pty 预编译按平台在运行时加载，`spawn-helper` 解包后保留
    执行位；audio-capture 的 install.js 只做定位/校验，失败回退 SoX/arecord。两者在
    `--ignore-scripts` 下均可安装并运行
  - 验证：7 个 npm 锁 × 3 平台共 21 次 `npm ci --ignore-scripts` 全部 exit 0（codex/dsh/qwen
    三平台各自选中对应预编译子包）；Python 两锁在 3.12/3.14 安装并运行 `tomlq`/`pyright`，
    三平台 wheel 哈希覆盖核对通过；隔离 HOME 中 9 个 locked 工具全部 check SATISFIED
  - 裸容器首跑问题：`check()` 只读 receipt、不执行运行时，执行器原有的 `CHECK_ERROR`
    PATH 刷新钩子不会触发，npm 工具在 mise 装好 node 前就因 `npm: No such file` 失败；
    `install()` 现在先 `refresh_path()` 再解析 `npm`/`uv`
  - 解释器版本问题：锁内 wheel 只覆盖生成时的 CPython 及更早版本，macOS runner 默认
    Python 3.15 上 `pyyaml==6.0.3` 没有 wheel，`--only-binary` 直接失败；python-locked
    现在在当前解释器失败后回退到 `uv python list --only-installed` 枚举的其它已装
    CPython（当前优先、其余降序，不下载解释器/不构建源码），全部失败时列出尝试过的版本

### Added
- **macOS Support**: Add cross-platform installation support

### Changed
- **Rust as First Citizen**: Move Rust toolchain installation to the top of `do_install()`
  - Rust is now installed immediately after `install-common-tools`, before all other dev tools
  - `do_deploy()`: Add minimum Rust installation fallback if cargo is not available
  - `download_xdotter()`: Add cargo availability check before fallback to `cargo install`
  - Rationale: xdotter (core tool) is built with Rust; many tools depend on cargo/binstall

### Fixed
- **macOS arm64 Support**: Add Homebrew installation for multiple tools on macOS
  - `install-helix`: Use Homebrew on macOS (was: GitHub Release download)
  - `install-marksman`: Use Homebrew on macOS (fixes CI: "不支持的架构：arm64")
  - `install-yq`: Use Homebrew on macOS
  - `install-zls`: Use Homebrew on macOS
  - `install-lua-lsp`: Use Homebrew on macOS
  - `install-zellij`: Use Homebrew on macOS
  - `setup.sh`: `download_xdotter()` detects macOS and uses `apple-darwin` binary
  - `setup.sh`: `ensure_python3()` uses Homebrew on macOS, apt on Linux
  - `install-functions.sh`: `install-common-tools()` uses Homebrew for macOS, apt for Linux
  - `install-functions.sh`: `ensure_cargo_binstall()` supports macOS architectures (x86_64/aarch64)
  - All changes use `uname -s` branching — single codebase, cross-platform compatible
  - See **Branch Architecture** section below for details

- **GitHub Actions CI**: Add macOS verification workflow
  - `.github/workflows/macos-setup.yml` — runs on `macos-latest` runner
  - Triggered by `[macos-ci]` commit message tag or manual dispatch
  - Verifies full setup.sh installation on macOS

- **CI Actions Update**: Upgrade all GitHub Actions to Node.js 24 compatible versions
  - `actions/checkout` v4 → v6
  - `docker/setup-buildx-action` v3 → v4
  - `docker/build-push-action` v6 → v7

- **Documentation**: Add config consistency check SOP
  - `docs/config-consistency-check-sop.md` — audit installed tools vs active shell completions
  - `docs/zsh-plugins-update-sop.md` — extended with completion coverage verification

### Changed
- **Branch Architecture**: Simplified from multi-branch to single-codebase with platform detection
  - Merged and removed: `exp-main`, `exp-wsl-ubuntu-24`, `wsl2-ubuntu-24`, `feat/issue-3-fontconfig`, `fix/docker-ci-env-detection`, `ci-runner-direct`
  - `macos` branch now equals `main` + macOS CI workflow only (no code divergence)
  - Rationale: No WSL-specific code exists in the codebase; all platform differences are limited to installation layer, handled by `uname -s` branching in main
  - Going forward: All new features land in `main`; `macos` branch is for CI verification only; create environment branches only when truly platform-specific config is needed

### Fixed
- **CI Build**: Fixed Dockerfile build check failures
  - Fixed xdotter deployment command (v0.3.4 removed `--config` parameter)
  - Fixed LSP installation functions missing `return 0` on success
  - Fixed bash arithmetic logic in LSP install counters (post-increment `((installed++))` returns 0 when counter is 0, triggering false failure detection)

## 2026-04-05

### Fixed
- **xdotter**: Pin version to v0.3.4 to avoid breaking changes from automatic updates
  - xdotter v0.3.4 removed `-c`/`--config` parameter
  - Changed deployment command from `xd --config <path>` to `cd <dir> && xd deploy`
  - Added `XDOTTER_VERSION` build argument in Dockerfile for version control

- **LSP Installation Functions**: Add explicit `return 0` after successful installation
  - `install-typescript-lsp`
  - `install-pyright`
  - `install-yaml-lsp`
  - `install-taplo`
  - `install-lua-lsp`
  - `install-bash-lsp`
  - `install-zls`

- **Bash Counter Logic**: Use pre-increment to avoid false failure detection
  - Changed `((installed++))` to `((++installed))` in LSP install counters
  - Post-increment returns old value (0) as exit code, triggering `||` branch incorrectly
  - Pre-increment returns new value (1) as exit code, correctly indicating success

---

## Branch Architecture

### Current Structure (2026-04-19)

```
main  ──────────────────────────→  通用配置（单代码库，跨平台）
  ├─ macos       ── +macos-setup.yml (CI 验证)
  └─ wsl2-ubuntu-24 ── 与 main 完全一致 (CI 验证)
```

### 设计理念

- **单代码库**: 所有平台差异控制在"安装层"（包管理器、二进制下载），通过 `uname -s` 分支处理
- **环境分支**: 仅用于 CI 验证，不包含任何代码差异（wsl2-ubuntu-24）或仅包含 CI workflow（macos）
- **不复用旧分支**: 已删除 `exp-main`、`exp-wsl-ubuntu-24`、`ci-runner-direct` 等，避免历史包袱

### 为什么不分多套代码

| 问题 | 多分支方案 | 单代码库方案 |
|------|-----------|-------------|
| 通用重构（如 cargo_install_from_source） | 每个分支各做一遍 | 一次完成 |
| 分支同步 | 20-36 commit 落后，合并冲突 | 始终一致 |
| 维护成本 | 分支数 × 改动量 | 线性增长 |
| 新人上手 | 不知道该看哪个分支 | 看 main 就行 |

### 何时应该拆分分支

只有当某个平台的**配置层**（非安装层）需要完全不同的内容时，才应该拆分独立分支。例如：
- macOS 需要完全不同的 Neovim 插件集合
- WSL 需要完全不同的 systemd 集成方案或 `.wslconfig`
- 某个平台的 shell 配置与主流差异超过 30%

当前项目**不满足**上述条件，所以单代码库是正确选择。
