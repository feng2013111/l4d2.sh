# l4d2sever

在同一台 Linux 主机上部署和管理多个《求生之路 2》专用服务器，支持 Docker 和本机 systemd 两种方式。

## AI 使用说明

本脚本在编写、调试和整理使用文档时使用了 ChatGPT 辅助。

## 借鉴与致谢

本项目的 Linux 开服流程、换源和 SteamCMD 快速下载方案借鉴了 [cj-mimang/l4d2 的 Linux 服务端安装说明](https://gitee.com/cj-mimang/l4d2/blob/master/server_install/linux/README.md)。感谢原项目作者的分享。

## 在 Linux 服务器上下载

适用于使用 systemd 的 x86_64 Debian 或 Ubuntu。用 SSH 登录服务器后，在终端执行以下命令，将 [init.sh](https://raw.githubusercontent.com/feng2013111/l4d2sever/main/init.sh) 下载到当前目录。

```bash
curl -fL --retry 3 https://raw.githubusercontent.com/feng2013111/l4d2sever/main/init.sh -o init.sh
```

如果提示找不到 `curl`，先执行 `sudo apt-get update && sudo apt-get install -y curl ca-certificates`，再重新执行下载命令。

## 启动管理菜单

首次运行前请查看脚本内容。以后在脚本所在目录执行下面的命令即可打开菜单，无需重新下载。已使用 root 登录时可以省略 `sudo`。

```bash
sudo bash init.sh
```

1. 输入 **0**，选择 Docker 或本机，再输入宿主机上的安装目录。Docker 模式会在缺少 Docker 时自动安装。
2. 按提示决定是否启用第三方 SteamCMD 加速包。下载完成后输入 **3**，选择要启动的服。
3. 输入 **10** 查看状态和端口，输入 **11** 查看日志。请按需放行对应的 UDP 和 TCP 端口。

本机安装会默认将识别到的系统 APT 源永久切换到腾讯云公网镜像，备份保存在 `/var/lib/l4d2-manager/apt-original`。Docker 模式修改游戏镜像内的源。菜单 **12** 可换源或恢复原源。

## 多服管理

每次新建实例会在主脚本旁生成独立配置，如 `1 sever.sh`、`2 sever.sh`。保留第二行的实例编号，编辑双引号内的名称、端口、地图、模式和启动参数。保存后重新运行 `init.sh`，菜单和文件名会自动更新。运行中的服需重启才能应用新启动参数。游戏大厅名称由 `server.cfg` 的 `hostname` 控制。

| 菜单 | 功能 |
| --- | --- |
| 0 / 1 / 2 | 一键安装、仅安装依赖、新建实例并下载 |
| 3 / 4 / 5 / 6 | 启动、停止、重启、更新或续传 |
| 7 / 8 / 9 | 安装或卸载插件、安装插件平台 |
| 10 / 11 / 12 | 查看状态、查看日志、管理软件源 |

菜单 **0** 和 **2** 每次都会询问安装位置。填写尚不存在的新目录，例如 `/srv/l4d2-1`，游戏会安装到其下的 `game` 目录。请使用普通用户能进入的父目录，路径仅支持英文、数字、点、横线和下划线。Docker 会将该目录挂载到容器的 `/data`。旧实例路径不变。直接回车时，实例数据保存在 `/var/lib/l4d2-manager/<编号>/data/game`。请在升级前备份。当前版本需要管理员权限，已做 Bash 语法检查和模拟测试，尚未完成真实 Linux 开服验证。
