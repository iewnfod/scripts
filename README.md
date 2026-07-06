# Scripts

一些在 Linux（Arch）桌面环境下使用的个人小脚本，通常配合快捷键或启动器使用。

## 脚本说明

| 脚本 | 作用 |
| --- | --- |
| [`1p-quick-access.sh`](./1p-quick-access.sh) | 打开 1Password Quick Access 面板 |
| [`flameshot.sh`](./flameshot.sh) | 启动 Flameshot 区域截图 |
| [`toggle-wechat.sh`](./toggle-wechat.sh) | 切换微信窗口显示：前台时关闭、后台时置顶、未运行时启动 |

## 依赖

- `1p-quick-access.sh` — [1Password](https://1password.com/) 桌面版
- `flameshot.sh` — [Flameshot](https://flameshot.org/)
- `toggle-wechat.sh` — `wmctrl`、`xprop`、`busctl`、微信（`wechat`）

## 使用

赋予执行权限后运行，或绑定到系统快捷键：

```sh
chmod +x *.sh
./flameshot.sh
```

## 许可证

MIT
