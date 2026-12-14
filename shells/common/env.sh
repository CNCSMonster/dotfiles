if [ -n "$ZSH_VERSION" ]; then
    SH='zsh'
elif [ -n "$BASH_VERSION" ]; then
    SH='bash'
fi

# XDG
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_CACHE_HOME="$HOME/.cache"
export XDG_STATE_HOME="$HOME/.local/state"
export XDG_DATA_HOME="$HOME/.local/share"

# 如果下载了brew，则添加其需要的环境变量
if [[ -x "/opt/homebrew/bin/brew" ]]; then
    eval $(/opt/homebrew/bin/brew shellenv)
    export PATH=/opt/homebrew/opt/llvm/bin:$PATH
fi

# 常用系统路径（应对系统默认路径缺失的情况）
# 使用追加方式而非直接赋值，保留 WSL 原有的 Windows PATH（/mnt/c/Windows/...）
# 确保 WSL 互操作性不受影响
if [[ "$(uname -s)" == Linux && ":$PATH:" != *:/usr/local/sbin:* ]]; then
    export PATH="/usr/local/sbin:\
/usr/local/bin:\
/usr/sbin:\
/usr/bin:\
/sbin:\
/bin${PATH:+:$PATH}"
fi


# rust 工具链镜像源 (rsproxy.cn - 字节跳动维护)
# 注意：env.sh 会被 setup.sh source 进安装进程，若无条件导出会覆盖
# install-rustup.sh 的 CI 判断，导致海外 runner 也走国内镜像（曾 504 挂 CI）。
# 因此：CI 环境跳过；用户已显式设置的值不覆盖。
if [ -z "${CI:-}" ] && [ -z "${GITHUB_ACTIONS:-}" ]; then
    export RUSTUP_DIST_SERVER="${RUSTUP_DIST_SERVER:-https://rsproxy.cn}"
    export RUSTUP_UPDATE_ROOT="${RUSTUP_UPDATE_ROOT:-https://rsproxy.cn/rustup}"
fi


# tool-installer 严格模式
# TOOL_INSTALLER_STRICT=1 时，allow_fail 工具失败不再静默放过：
# 安装跑完后以完整失败清单汇总并非零退出（默认关闭，CI 显式开启）
# export TOOL_INSTALLER_STRICT=1
# go路径
export GOBIN="$HOME/go/bin"
export PATH="$GOBIN:$PATH"

# ort crate使用的onnxruntime库路径
export ORT_LIB_LOCATION=/usr/local/lib/libonnxruntime.a

# moonbit 路径
export PATH="$HOME/.moon/bin:$PATH"

# llvm 路径
if [[ "$(uname -s)" == "Darwin" ]]; then
    # macOS: 使用 Homebrew 安装的 LLVM（单一版本）
    if [ -d "/opt/homebrew/opt/llvm" ]; then
        export LLVM_PATH="/opt/homebrew/opt/llvm"
    elif [ -d "/usr/local/opt/llvm" ]; then
        export LLVM_PATH="/usr/local/opt/llvm"
    fi
else
    # Linux: llvmup 管理，通过 /usr/lib/llvm symlink 切换版本
    export LLVM_PATH='/usr/lib/llvm'
fi

if [ -n "$LLVM_PATH" ] && [ -d "$LLVM_PATH" ]; then
    export LLVM_BIN_PATH="$LLVM_PATH/bin"
    export PATH="$LLVM_BIN_PATH:$PATH"
fi

# snap 路径（仅 Linux）
if [[ "$(uname -s)" != "Darwin" ]]; then
    export PATH="/snap/bin:$PATH"
fi

# 用户可执行程序目录
# 将本地目录放在 PATH 前面，优先于系统/WSL Windows PATH
export PATH="$HOME/.local/bin:\
$HOME/.cargo/bin:\
$HOME/.config/shells/scripts:\
$PATH:\
$HOME/.local/scripts:\
$XDG_DATA_HOME/JetBrains/Toolbox/scripts:\
/usr/lib/jvm/default/bin"

# PATH 去重（保留不存在的目录，因为它们可能稍后被创建）
# 使用 awk 实现，兼容所有 POSIX shell
cleanup_path() {
    echo "$1" | tr ':' '\n' | awk '
    {
        dir = $0
        # 跳过空目录
        if (dir == "") next
        # 去重
        if (seen[dir]++) next
        # 输出
        if (first++) printf ":"
        printf "%s", dir
    }
    '
}
export PATH="$(cleanup_path "$PATH")"

####################
# dir alias config #
####################
hash -d cache=$XDG_CACHE_HOME

# fcitx5
# export XMODIFIERS='@im=fcitx'
# export GTK_IM_MODULE='fcitx'
# export QT_IM_MODULE='fcitx'
# export SDL_IM_MODULE='fcitx'
# export QT_QPA_PLATFORMTHEME='qt5ct'

# vimtex 工作缓存目录
# export VIMTEX_OUTPUT_DIRECTORY='./target/tex'

# 默认编辑器
export EDITOR='hx'

# =============================================================================
# mise 版本管理工具
# =============================================================================
# 职责：非交互式 shell 中立即注入 PATH/shims
# 与 inter.sh 的分工：
#   - env.sh: 非交互式/所有场景的基础环境变量（PATH 等）
#   - inter.sh: 交互式 shell 中加载 [env] 并安装 prompt hook
# 为什么拆分：
#   - activate 依赖 prompt 触发，非交互式 shell 没有 prompt，不会立即生效
#   - hook-env 能立即将 mise shims 注入 PATH，适合 CI、脚本等场景
# 仅在非交互式 shell 中执行 hook-env（交互式 shell 由 inter.sh 的 mise activate 统一接管，避免双重执行）
if [[ $- != *i* ]] && command -v mise &>/dev/null; then
    eval "$(mise hook-env -s $SH)" 2>/dev/null || true
fi
