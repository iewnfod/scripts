# Scripts

一些在 Linux（Arch）桌面环境下使用的个人小脚本，通常配合快捷键或启动器使用。

## 脚本说明

### 桌面 / 窗口

| 脚本 | 作用 |
| --- | --- |
| [`1p-quick-access.sh`](./1p-quick-access.sh) | 打开 1Password Quick Access 面板 |
| [`flameshot.sh`](./flameshot.sh) | 启动 Flameshot 区域截图 |
| [`snipaste-snip.sh`](./snipaste-snip.sh) | 通过 DBus 托盘项触发 Snipaste 截图（Snipaste 无 CLI） |
| [`toggle-wechat.sh`](./toggle-wechat.sh) | 切换微信窗口：前台时关闭、后台时置顶、未运行时启动 |
| [`toggle-qq.sh`](./toggle-qq.sh) | 切换 QQ 窗口（Wayland/GNOME），未运行时启动 |
| [`fix-github-desktop.sh`](./fix-github-desktop.sh) | 修复 GitHub Desktop 因 Local Storage 损坏导致的启动卡死 |
| [`desktop-pet.py`](./desktop-pet.py) | 桌面悬浮宠物（兼容 Hermes petdex 规范） |
| [`virtual-monitor.py`](./virtual-monitor.py) | 虚拟显示器管理（DBus） |
| [`svg-logo.py`](./svg-logo.py) | SVG → ANSI truecolor 字符画（给 nvim alpha dashboard 当 logo） |

### AI / RAG

| 脚本 | 作用 |
| --- | --- |
| [`rag-ask.sh`](./rag-ask.sh) | 向自部署 AnythingLLM 知识库提问（`rag-ask.sh "问题" [workspace] [mode]`） |
| [`rag-sync.sh`](./rag-sync.sh) | 同步 `~/Nextcloud/HKU` 讲义到 AnythingLLM HKU 工作区（增量幂等，hermes cron 每日调用，`-n` dry-run） |
| [`vision-api.sh`](./vision-api.sh) | Hermes vision_analyze 后端切到 DashScope Qwen API |
| [`vision-local.sh`](./vision-local.sh) | vision_analyze 后端切回本地 llama-server |
| [`start-vision-server.sh`](./start-vision-server.sh) | 启动本地视觉模型服务（llama-server + Qwen3.5-9B-VL） |
| [`zcode-peek.py`](./zcode-peek.py) | 查看 ZCode/GLM agent 实时在干什么（免截图） |
| [`hermes-firecrawl-ua.patch`](./hermes-firecrawl-ua.patch) | Hermes Firecrawl 插件的 UA 补丁 |
| [`sonic-run`](./sonic-run) | 让 Sonic Pi 执行代码（OSC 协议，无需 GUI） |

### 杂项

| 脚本 | 作用 |
| --- | --- |
| [`install-lumina-aur.sh`](./install-lumina-aur.sh) | AUR 推送被禁期间，从 GitHub Releases 手动安装 lumina-terminal |
| [`vk-probe-task.md`](./vk-probe-task.md) | Vulkan Layer 抓帧探针的任务说明 |

## 依赖

按脚本各自需要：`1Password`、`Flameshot`、`Snipaste`、`wmctrl`、`xprop`、`busctl`、微信/QQ、`curl` + AnythingLLM API key（`~/.hermes/.env`）、`llama-server` 等。

## 使用

赋予执行权限后运行，或绑定到系统快捷键：

```sh
chmod +x *.sh
./flameshot.sh
```

## 许可证

MIT
