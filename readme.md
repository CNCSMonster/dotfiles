# dotfiles

> clone + run，一条命令部署完整开发环境。[English](README_EN.md)

## 快速开始

**前置条件：** `git`、`bash`、`sudo` 权限（macOS 需 Xcode Command Line Tools）

```bash
git clone https://github.com/cncsmonster/dotfiles.git && cd dotfiles && ./setup.sh
```

约 30-50 分钟（网络良好时），完成后重启终端或 `source ~/.zshrc`。

```bash
./setup.sh --deploy   # 只部署配置，不装工具
./setup.sh --install  # 只装工具，配置已部署时
./setup.sh --post     # 补齐后置配置和缺失的 Zsh 插件
./setup.sh --verify   # 检查开发工具入口，对关键命令执行版本探针
```

工具下载中断后，恢复网络并依次运行 `./setup.sh --install` 和 `./setup.sh --post`。GitHub Release 每个源最多尝试两次，校验失败则换源。工具安装结束会自动验收；必需命令缺失或版本探针失败会返回非零，可选项默认告警，`TOOL_INSTALLER_STRICT=1` 时也会失败。验收不检查账号登录或字体。

后置步骤按 `shells/zsh/config.zsh` 锁定的提交补齐 zcomet 和插件。已有目录校验失败时保留原状，按 [Zsh 插件维护说明](docs/zsh-plugins-update-sop.md) 检查后重跑 `./setup.sh --post`。日常启动不下载插件。

`btop` 由 `tools.toml` 的 `user-tools` 锁定版本。Linux 和 WSL 使用官方二进制，macOS 用 Command Line Tools 编译官方源码。升级时还需更新 `manifest.toml` 中两种 Linux 架构的 SHA256 和 `scripts/install-btop.py` 中的源码 SHA256。`./setup.sh --verify` 检查 PATH 中实际运行的版本。

按需模块默认不装，需要时单独安装（模块清单见 `tools.toml`）：

```bash
tool-installer install network-tools   # 目前是 rathole（NAT 穿透 / 隧道反向代理）
tool-installer install devbox-tools    # 目前是 rootless docker（免 sudo；macOS 只给 colima 指引）
```

## 包含什么

| 类别 | 内容 |
|------|------|
| **Shell** | zsh + zcomet + starship + zoxide + fzf + eza + bat + fd + ripgrep |
| **系统监控** | btop（Linux、WSL、macOS） |
| **编辑器** | Helix（现代模态编辑器，9 种语言 LSP 开箱即用） |
| **语言** | Rust + Go + Node.js + Zig，[mise](https://mise.jdx.dev/) 统一版本管理 |
| **终端** | WezTerm + Zellij + Yazi + macchina + navi + Nerd Fonts |
| **Rust 生态** | 20+ 工具：sccache, cargo-binstall, cargo-nextest, gitui, tokei, uv, nu 等 |
| **配置编辑** | yq（YAML/JSON）+ tomlq（TOML：CLI 编辑推荐，保留注释与布局） |
| **文档排版** | Typst（简历 / PDF 渲染）+ IBM Plex、Noto CJK 字体 |

## Termux（Android）最小远程开发环境

Termux 仅提供手机连接远程开发环境所需的工具，不安装完整的本地语言运行时、编辑器生态或 AI CLI。首次使用时先在 Termux 中安装 Git 并获取仓库：

```bash
pkg update
pkg install -y git

git clone https://github.com/CNCSMonster/dotfiles.git
cd dotfiles
./setup-termux.sh
```

安装 `openssh`、`git`、`tmux`、`fzf`、`ripgrep`、`zoxide`、`yazi`、`vim` 和 `tree`。脚本只安装缺失的包，不默认执行全量系统升级；Termux 包版本跟随 Termux 软件源。

支持预览待安装包：

```bash
./setup-termux.sh --dry-run
```

## 工作原理

[xdotter](https://github.com/CNCSMonster/xdotter) 通过符号链接部署配置 → `setup.sh` 按序安装工具链。两者解耦，改配置不重装工具，加工具不改配置。

## 支持平台

Ubuntu 24.04/26.04 · WSL2 · macOS (Apple Silicon / aarch64) · Termux（Android，最小远程开发工具集）

## 文档

<details>
<summary>展开查看</summary>

| 主题 | 文档 |
|------|------|
| Shell 配置架构 | [shell-config-architecture.md](./docs/shell-config-architecture.md) |
| 安全实践 | [security-practices.md](./docs/security-practices.md) |
| Rust 工具更新 | [rust-tools-update-sop.md](./docs/rust-tools-update-sop.md) |
| xdotter 用法 | [xdotter-usage.md](./docs/xdotter-usage.md) |
| 贡献指南 | [CONTRIBUTING.md](./CONTRIBUTING.md) |

</details>
