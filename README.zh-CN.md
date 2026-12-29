# bbrplus-debian13 中文说明

[English README](README.md) | 中文说明（本文件单独存放，默认不显示在英文主页）

在 **Debian 13 (trixie) amd64** 上一键启用 **BBRplus / BBRv3 / BBRv1**：装一个同时内置三种拥塞控制算法的内核，并把 GRUB 默认项、模块自动加载、sysctl 冲突全部处理好。

## 背景

- 老的 [`Linux-NetSpeed/tcp.sh`](https://github.com/chiakge/Linux-NetSpeed) 装的是 4.11/4.14 内核，早已停更，也没有 BBRv3，不能用在 Debian 13 的 6.12 内核上。
- Debian 13 官方 6.12 内核只有 BBRv1，没有 BBRplus。
- BBRplus 是源码级补丁（新增约 1200 行的 `tcp_bbrplus.c`），不是改 sysctl 参数能变出来的；必须在编译内核时带上，或者用别人已经编好的内核。
- 本项目用 [`CloudPassenger/Cloud-Kernel-BBRv3`](https://github.com/CloudPassenger/Cloud-Kernel-BBRv3) 的 **cloudy** 内核（默认 6.12 系列），一个内核里同时有：
  - `bbr`：Google **BBRv3**（内置，默认）
  - `bbr1`：**BBRv1**（模块 `tcp_bbr1`）
  - `bbrplus`：**BBRplus**（模块 `tcp_bbrplus`，4.14 版 BBRplus 移植）
- `bbr1`、`bbrplus` 是模块，`tcp_available_congestion_control` 不会主动展示未加载的模块，需要 `modprobe` 或设 sysctl 自动加载。

## 环境要求

- Debian 13 (trixie)，x86_64，root / sudo
- 能访问 GitHub（下载内核安装脚本与内核包）
- GRUB2 引导（Debian 默认）
- `/boot` 至少 500MB 空闲，磁盘至少 1GB 空闲

## 快速开始

```bash
git clone https://github.com/panpasixiongying/bbrplus-debian13.git
cd bbrplus-debian13
chmod +x bbr-onekey.sh bbr-menu.sh

sudo ./bbr-onekey.sh          # 没有 cloudy 内核会先装 6.12 系列内核；固定 GRUB；模块自动加载；写 sysctl；默认切 bbrplus
sudo reboot

./bbr-onekey.sh status        # 验收
```

正常输出关键行：

```text
kernel         : 6.12.107-cloudy   # 或更新的 cloudy 版本
default_qdisc  : fq
cc             : bbrplus
available cc   : reno bbr cubic ... bbr1 bbrplus
RESULT: PASS - cloudy kernel with bbrplus active (qdisc fq)
```

## 交互菜单

```bash
sudo ./bbr-menu.sh
```

```text
  1) 安装 / 修复环境（cloudy 内核 + GRUB 固定 + 模块 + sysctl）
  2) 切换到 BBRplus (bbrplus)  抗丢包、单连接大文件下载
  3) 切换到 BBRv3   (bbr)     多连接、均衡、低排队
  4) 切换到 BBRv1   (bbr1)    官方旧版 BBR
  5) 查看状态与验收
  6) 重启系统
  0) 退出
```

`bbr-menu.sh` 会调用同目录下的 `bbr-onekey.sh`，两个文件要放在一起。

非交互：

```bash
sudo ./bbr-menu.sh bbrplus
sudo ./bbr-menu.sh bbr
sudo ./bbr-menu.sh bbr1
sudo ./bbr-menu.sh install bbrplus
./bbr-menu.sh status
```

## 切换算法（立即生效 + 重启保持）

```bash
sudo ./bbr-onekey.sh switch bbrplus   # BBRplus
sudo ./bbr-onekey.sh switch bbr       # BBRv3
sudo ./bbr-onekey.sh switch bbr1      # BBRv1
```

切换会更新 `/etc/sysctl.d/99-bbrv3.conf`（`fq` + 所选算法）和 `/etc/modules-load.d/99-bbr.conf`（开机加载的模块），并立即应用到运行中的内核。只影响**新连接**，老连接保持原算法。

## 安装选项

| 选项 | 含义 |
| --- | --- |
| `--series 6.12` | cloudy 内核系列：`6.12`（默认）、`6.18`、`7.1` |
| `--cc bbrplus` | 默认算法：`bbrplus`（默认）、`bbr`、`bbr1` |
| `--installer <路径>` | 使用本地已下载的 CloudPassenger `install-kernel.sh` |
| `--reinstall` | 已有 cloudy 内核时也强制重跑内核安装 |
| `--reboot` | 安装成功后自动重启 |
| `-h`, `--help` | 帮助 |

环境变量 `CLOUD_KERNEL_INSTALLER_URL` 可替换安装脚本下载地址（镜像）。

## 脚本改动了什么

| 路径 | 作用 |
| --- | --- |
| `/boot/vmlinuz-*-cloudy`、`initrd.img-*-cloudy`、`/lib/modules/*-cloudy/` | CloudPassenger cloudy 内核包（通过其官方安装脚本安装） |
| `/etc/default/grub` | `GRUB_DEFAULT=saved`、`GRUB_SAVEDEFAULT=false`，备份为 `grub.bak.<时间戳>` |
| `/boot/grub/grub.cfg` + GRUB env | `saved_entry` 指向 cloudy 菜单项路径 |
| `/etc/kernel/postinst.d/zzzz-cloudy-default` | 内核包 postinst 后自动重新锁定最新 cloudy 条目，防止 Debian 官方内核升级抢默认项，同时跟随 cloudy 版本升级 |
| `/etc/modules-load.d/99-bbr.conf` | 开机加载 `tcp_bbrplus` 或 `tcp_bbr1`（用内置 `bbr` 时删除） |
| `/etc/sysctl.d/99-bbrv3.conf` | `net.core.default_qdisc=fq` + `net.ipv4.tcp_congestion_control=<cc>` |
| `/etc/sysctl.conf` | 自动注释其中生效的旧 `default_qdisc` / `tcp_congestion_control` 行（先备份） |

原来的 Debian 官方内核（如 `6.12.122+deb13-amd64`、`6.12.48+deb13-amd64`）保留在 GRUB 回退项。

## 手动验收

```bash
uname -r
# 6.12.107-cloudy 或更新

cat /proc/cmdline | grep -o 'vmlinuz-[^ ]*'
# vmlinuz-6.12.107-cloudy

sysctl net.core.default_qdisc net.ipv4.tcp_congestion_control
# fq / bbrplus

sysctl net.ipv4.tcp_available_congestion_control
# 应包含 bbrplus（模块加载后）

lsmod | grep tcp_bbr
ss -tin | grep -m3 'bbr'
```

## 选哪个算法

| 场景 | 建议 |
| --- | --- |
| 跨境单条大文件下载、高丢包长肥管道 | 实测 `bbrplus` 和 `bbr`，BBRplus 单流峰值可能更高 |
| 多连接、网站/代理、公平性和低排队 | 倾向 `bbr`（BBRv3） |
| 兼容旧行为 | `bbr1` |

压测：`iperf3 -c <对端> -t 30 -P 1`、`-P 4`，配合 `mtr -rwzbc 100 <对端>`。BBRplus 只用 `fq`，不要配 `cake` / `fq_codel` / `fq_pie`。

## 常见问题

- **重启后 `uname -r` 还是原厂内核**：GRUB 没选中 cloudy，或云厂商锁了启动项。看 `grub-editenv list`、`grep 'menuentry .*cloudy' /boot/grub/grub.cfg`、`cat /proc/cmdline`；开机在 GRUB `Advanced options` 里选 cloudy；重新跑 `sudo ./bbr-onekey.sh`。
- **`bbrplus` 不在可用列表**：不在 cloudy 内核，或模块没加载：`sudo modprobe tcp_bbrplus` 再看。
- **sysctl 又变回 `bbr` / `fq_codel`**：`grep -rn -E 'tcp_congestion_control|default_qdisc' /etc/sysctl.conf /etc/sysctl.d/ /run/sysctl.d/ /usr/lib/sysctl.d/ 2>/dev/null`；`/etc/sysctl.conf` 删除冲突键，执行 `sudo sysctl --system`。`/usr/lib/sysctl.d/50-default.conf` 里的 `-net.core.default_qdisc = fq_codel` 是 Debian 默认项，前面的 `-` 是忽略写入错误，`99-bbrv3.conf` 排序在后会覆盖它。
- **下载安装脚本失败**：手动下载 CloudPassenger 的 `install-kernel.sh` 后 `sudo ./bbr-onekey.sh --installer /path/install-kernel.sh`，或设置 `CLOUD_KERNEL_INSTALLER_URL`。
- **Secure Boot / 非 GRUB 引导**：cloudy 是第三方内核，Secure Boot 不认就关闭或注册密钥；systemd-boot 或厂商锁定启动时手动注册 `vmlinuz-*-cloudy`。

## 回退

- 临时：GRUB `Advanced options for Debian GNU/Linux` 选官方内核。
- 彻底：
  ```bash
  sudo rm -f /etc/kernel/postinst.d/zzzz-cloudy-default
  sudo rm -f /etc/modules-load.d/99-bbr.conf
  sudo rm -f /etc/sysctl.d/99-bbrv3.conf
  sudo cp -a /etc/default/grub.bak.<时间戳> /etc/default/grub
  sudo apt-get purge -y 'linux-*cloudy*'
  sudo update-grub && sudo reboot
  ```

## 说明与局限

- cloudy 是 CloudPassenger 项目构建的第三方内核，不是 Debian 官方内核；BBRv3 来自 XanMod 补丁，BBRplus 是 dog250 & cx9208 的 4.14 实现移植到 6.x（经 `UJX6N/bbrplus-6.x_stable`）。要完全信任请审阅补丁并从源码构建。
- 脚本通过 tree-sitter-bash 语法检查；其自动化的手动步骤在 Debian 13 + `6.12.107-cloudy` 上验证过，一键包装脚本未在全新 Debian 上端到端跑过，生产使用前先虚拟机/快照测试。
- 默认 6.12 系列，与 Debian 13 原内核同代；也支持 `--series 6.18`、`--series 7.1`。

## 致谢 / 参考

- [CloudPassenger/Cloud-Kernel-BBRv3](https://github.com/CloudPassenger/Cloud-Kernel-BBRv3)
- [UJX6N/bbrplus-6.x_stable](https://github.com/UJX6N/bbrplus-6.x_stable)
- [cx9208/bbrplus](https://github.com/cx9208/bbrplus)
- [chiakge/Linux-NetSpeed](https://github.com/chiakge/Linux-NetSpeed)
- [XanMod](https://xanmod.org/)

## 许可

MIT，见 [LICENSE](LICENSE)。
