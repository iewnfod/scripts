# Scripts

一些在 Linux（Arch）桌面环境下使用的个人小脚本，通常配合快捷键或启动器使用。

## 脚本说明

### 桌面 / 窗口

| 脚本 | 作用 |
| --- | --- |
| [`1p-quick-access.sh`](./1p-quick-access.sh) | 打开 1Password Quick Access 面板 |
| [`flameshot.sh`](./flameshot.sh) | 启动 Flameshot 区域截图 |
| [`snipaste-snip.sh`](./snipaste-snip.sh) | 通过 DBus 托盘项触发 Snipaste 截图（Snipaste 无 CLI） |
| [`ecopaste.sh`](./ecopaste.sh) | 打开 EcoPaste 剪贴板历史面板 |
| [`toggle-wechat.sh`](./toggle-wechat.sh) | 切换微信窗口：前台时关闭、后台时置顶、未运行时启动 |
| [`toggle-qq.sh`](./toggle-qq.sh) | 切换 QQ 窗口（Wayland/GNOME），未运行时启动 |
| [`toggle-vicinae.sh`](./toggle-vicinae.sh) | 切换 Vicinae 启动器：已打开则关闭，未打开则打开 |
| [`wechat-rime-restart.sh`](./wechat-rime-restart.sh) | Rime 重新部署后自动重启微信（微信连不上 ibus-rime，需重启才能恢复输入法）；由 systemd --user path 单元监测 `~/.config/ibus/rime/build` 目录变化触发，无需手动运行 |

### 备份 / 同步

| 脚本 | 作用 |
| --- | --- |
| [`gh-sync.sh`](./gh-sync.sh) | 将 GitHub 仓库镜像同步到自部署 Forgejo：已有 mirror 触发拉取更新，缺失的自动创建镜像仓库（私有仓库通过独立的 `auth_token` 字段传入 GitHub Token 用于克隆） |

`gh-sync.sh` 在脚本同目录读取 `.env`（参考 `.gitignore`，勿提交）；Forgejo API 与 Gogs 同源兼容，变量名沿用 `GOGS_*` 前缀：

| 变量 | 必填 | 说明 |
| --- | --- | --- |
| `GOGS_HOST` | ✓ | Forgejo 主机地址（带不带 `https://` 前缀均可，脚本会自动归一化） |
| `GOGS_USER` | ✓ | Forgejo 用户名（镜像创建在该用户名下） |
| `GOGS_TOKEN` | ✓ | Forgejo 访问令牌 |
| `GITHUB_TOKEN` | ✓ | GitHub token，克隆私有仓库用 |
| `GOGS_UA` | | 请求 User-Agent，默认 `cf-pass-forgejo/1.0` |
| `SKIP_FORKS` | | `true` 时跳过 fork 仓库 |
| `SKIP_ARCHIVED` | | `true` 时跳过已归档仓库 |
| `SKIP_MIRRORED` | | `true` 时不触发已有仓库的拉取（Forgejo 本会定期自动拉取 mirror），只创建缺失的仓库 |
| `EXCLUDE_REPOS` | | 不同步的仓库，逗号 / 空格 / 分号分隔，可写 `owner/repo` 或只写 `repo`（精确匹配、区分大小写），例：`EXCLUDE_REPOS="owner/big-data, legacy-repo"` |

可选变量也可以不写进 `.env`，运行时直接传入：`EXCLUDE_REPOS="dot.repo" ./gh-sync.sh`（`.env` 中已定义的以 `.env` 为准）。

**服务器备份脚本**（仓库副本在 [`server/`](./server/)）：

| 脚本 | 作用 |
| --- | --- |
| [`server/backup.sh`](./server/backup.sh) | 目录备份：`backup.sh <目录>` 将目录打包为 `backup-日期-目录名.zip`，经 rclone 上传到 Cloudflare R2，并清理云端/本地超过保留期的旧备份；由 cron 每日凌晨调用，备份 sealdice、memos、vaultwarden、uptime-kuma |
| [`server/backup_hermes.sh`](./server/backup_hermes.sh) | 同 backup.sh 的固定目录版本，备份 `~/.hermes` 配置 |
| [`server/backup_config.sh`](./server/backup_config.sh) | 上述脚本的共享配置：本地备份目录 `/opt/backups`、rclone 远程名 `cf-r2`、R2 桶 `ycy-backup`、保留 7 天、日志 `/opt/backup-log.txt` |

### 杂项

| 脚本 | 作用 |
| --- | --- |
| [`load-env.sh`](./load-env.sh) / [`load-env.fish`](./load-env.fish) | 把当前目录（或指定目录）下 `.env` / `.env.local` 中的变量导入当前终端（`.env.local` 优先级更高）；支持 `export` 前缀、单/双引号、`$var` 展开与行内注释，非法行跳过并提示。**须 `source` 运行**：`source ./load-env.sh [目录]`，`.fish` 为 fish 版 |
| [`svg-logo.py`](./svg-logo.py) | SVG → ANSI truecolor 字符画（给 nvim alpha dashboard 当 logo） |

## 依赖

按脚本各自需要：`1Password`、`Flameshot`、`Snipaste`、`EcoPaste`、微信/QQ、Vicinae、`wmctrl`、`xprop`、`busctl` 等；`gh-sync.sh` 需要 `gh`（已登录）、`jq`、`curl`；`wechat-rime-restart.sh` 需要 `systemd`、`notify-send`（libnotify）；ycy 服务器上的备份脚本需要 `zip`、`rclone`（已配置 Cloudflare R2）。

## 使用

赋予执行权限后运行，或绑定到系统快捷键：

```sh
chmod +x *.sh
./flameshot.sh
```

## 许可证

MIT
