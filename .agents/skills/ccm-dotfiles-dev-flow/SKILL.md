---
name: ccm-dotfiles-dev-flow
description: 本仓库（dotfiles）的开发与发布流程：私仓细粒度提交、公仓独立快照同步、隐私门禁与失败处理。当任务涉及提交/推送本仓库、同步公仓、或询问"开发流程/发布流程/仓库角色"时使用。
---

# dotfiles 开发与发布流程

## 1. 仓库角色（先分清，再动手）

| 仓库 | 角色 | 历史 |
|---|---|---|
| 本地 `main` | 唯一真相源 | 日常提交 |
| `ali`（`ali:~/git-repos/dotfiles.git`） | 私有仓库 | 细粒度，逐 commit 保留 |
| `origin`（GitHub 公开仓） | 公开仓库 | **独立历史**，每次同步一个快照提交 |

两边 SHA 永不相等；判断"有没有改动"用 `git diff` 比树，不比较 SHA。

## 2. 日常开发循环

1. 在本地 `main`（或分支合并回 `main`）提交，提交信息保持细粒度。
2. 推私仓：`git push ali main`。这是日常动作。
3. 不要手工推 `origin`；公仓只由同步脚本追加。

## 3. 同步到公仓

```bash
./scripts/sync-to-public.sh            # 推私仓 → 扫描 → 推公仓
./scripts/sync-to-public.sh --dry-run  # 只看会推什么
./scripts/sync-to-public.sh --self-test# 校验扫描规则
```

- **只同步文件内容**（文档与代码），**不携带私仓提交信息**；快照提交信息固定为 `sync: <日期> (<N> files)`。
- 公仓自维护的路径写在 `.public-sync-exclude`（默认 `CHANGELOG.md`）：快照里保留公仓版本，私仓改动不会覆盖它。
- 快照提交的父提交是公仓当前 head，树 = 私仓树叠加排除项后的结果。
- 状态记录在 `.tmp/sync-public/state.json`；公仓 head 与记录不一致就停（`DIVERGED_PUBLIC`），避免覆盖外部改动。
- 只处理 `main`；不推 tag、不碰 `dev`。

## 4. 隐私门禁（默认拒绝）

- 扫描对象：公仓树与快照树的净差异——新增行、变更文件路径。
- 规则：私钥头、GitHub/AWS/OpenAI 等 token、通用 `secret/token/password` 赋值、内网 IP、`/home/<user>` 路径、`.env`/`id_*`/`*.pem|key` 等敏感路径。
- 主机相关模式放在被忽略的 `.tmp/sync-public/extra-patterns.txt`，避免脚本自身命中。
- 命中：只写 `.tmp/sync-public/<日期>.md`，退出码 2，**不推任何东西**。
- 自测夹具必须运行时拼装，不得以字面量入库（仓库 pre-commit 门禁也会拦）。

## 5. 定时任务

每日 22:00 运行同一脚本，无改动静默；`FINDINGS` 只报告，`DIVERGED_*` 停下等人处理。

## 6. 红线

- 不对公仓 force push，不改写公仓历史。
- 不手工 `git push origin`，不让公仓绕过扫描。
- 不把私仓提交信息、内部路径、凭据带进公仓。
- 公仓自维护文档（如 CHANGELOG）不得被私仓版本覆盖；需要改就改 `.public-sync-exclude`，不是绕过脚本。

## 7. 退出码与排查

| 码 | 含义 | 处理 |
|---|---|---|
| 0 | 已同步 / 无需同步 | — |
| 2 | 扫描命中 | 看报告，清理后重跑 |
| 3 | 分叉或状态异常（`DIVERGED_*`、`WRONG_BRANCH`） | 人工确认公仓/私仓 head，禁止 force |
| 4 | 拉取/推送失败（含 SSH 限流） | 等 1–2 分钟重试 |

SSH 偶发 `Connection closed` 是服务端限流，脚本已对 fetch 重试；不要连续重连。
