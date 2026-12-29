# bbrplus-debian13 中文说明

[English README](README.md) | 中文说明（单独文件，默认不显示在英文主页）

**一个脚本 `bbr.sh`**，在 **Debian 13 (trixie) amd64** 上安装并切换 **BBRplus / BBRv3 / BBRv1**。内核安装包已经镜像到本项目自己的 GitHub Release，不再依赖任何第三方仓库或第三方安装脚本。

## 背景

- 老的 `Linux-NetSpeed/tcp.sh` 装的是 4.11/4.14 内核，早已停更，也没有 BBRv3，不能用在 Debian 13 的 6.12 内核上。
- Debian 13 官方 6.12 内核只有 BBRv1，没有 BBRplus。
- BBRplus 是源码级补丁（新增约 1200 行的 `tcp_bbrplus.c`），不是改 sysctl 参数能变出来的；必须在编译内核时带上。
- 本项目固定使用 CloudPassenger 的 **cloudy** 内核 `6.12.107-cloudy`，一个内核里同时有：
  - `bbr`：Google **BBRv3**（内置，默认）
  - `bbr1`：**BBRv1**（模块 `tcp_bbr1`）
  - `bbrplus`：**BBRplus**（模块 `tcp_bbrplus`，4.14 版 BBRplus 移植）
- `bbr1`、`bbrplus` 是模块，`tcp_available_congestion_control` 不会主动展示未加载的模块，脚本会自动 `modprobe`。

## 不依赖别人仓库是怎么做到的

| 需要的资源 | 来源 | 如果挂了 |
| --- | --- | --- |
| 内核包（image / headers / linux-libc-dev） | **本仓库自己的 Release `kernel-6.12.107`** | 用 `--local-dir DIR` 从已下载的 `.deb` 离线安装，或把 `BBR_MIRROR_URL` 指向你自己的镜像 |
| 完整性校验 | `bbr.sh` 里写死的 SHA-256 | 哈希不匹配直接中止，不会继续安装 |
| GRUB 固定、postinst hook、模块自动加载、sysctl | 脚本本地生成 | 不需要网络 |
| `initramfs-tools`（缺失时）和 `curl`（缺失时） | Debian 官方 APT 源 | 常规 Debian 13 自带；内核包本身绝不再从第三方仓库下载 |

运行时不调用 CloudPassenger 的安装脚本，不访问 `CloudPassenger/Cloud-Kernel-BBRv3` 仓库，也不依赖任何其他 GitHub 仓库。CloudPassenger 仅作为内核源码来源在致谢中标注，其仓库是否可用不影响本脚本安装。

镜像 Release：<https://github.com/panpasixiongying/bbrplus-debian13/releases/tag/kernel-6.12.107>

| 文件 | SHA-256 |
| --- | --- |
| `linux-image-6.12.107-cloudy_6.12.107-1_amd64.deb` | `8323b90b9fd9c7f93ce67ccb912ed0067996681b05b1753c5ce93741e7737b6a` |
| `linux-headers-6.12.107-cloudy_6.12.107-1_amd64.deb` | `e94d389ff89db6f59da9e6aa0d86b2ba67fa695d65c27f33aedec8c8d4490625` |
| `linux-libc-dev_6.12.107-1_amd64.deb` | `302c9f2c94d6343f9cdc0bd01321091788ad95f098c4f3414a3f550c27c5091e` |

`SHA256SUMS` 与内核配置也一并附在 Release。

## 环境要求

- Debian 13 (trixie)，x86_64，root / sudo
- GRUB2 引导（Debian 默认）
- 能访问本项目 Release（或本地镜像 / `--local-dir`）
- `/boot` 至少 500MB 空闲，磁盘至少 1GB 空闲

## 快速开始（一个脚本）

### 只下载一次，之后都跑本地脚本

第一次（仅一次）把脚本下载到 `/usr/local/bin/bbr`，加执行权限并执行 `install`（默认算法 `bbrplus`）：

```bash
sudo curl -fsSL https://raw.githubusercontent.com/panpasixiongying/bbrplus-debian13/v1.0.0/bbr.sh -o /usr/local/bin/bbr && sudo chmod +x /usr/local/bin/bbr && sudo bbr install
```

没有 `curl` 用 `wget`：

```bash
sudo wget -qO /usr/local/bin/bbr https://raw.githubusercontent.com/panpasixiongying/bbrplus-debian13/v1.0.0/bbr.sh && sudo chmod +x /usr/local/bin/bbr && sudo bbr install
```

重启并验收：

```bash
sudo reboot
# 重新连接后：
bbr status
```

之后全部用本地 `bbr` 脚本，不再下载：

```bash
sudo bbr                 # 交互菜单
sudo bbr switch bbr      # 切 BBRv3   （可选 bbrplus / bbr / bbr1）
sudo bbr switch bbrplus  # 切 BBRplus
sudo bbr switch bbr1     # 切 BBRv1
bbr status               # 查看状态与验收
```

如果 `/usr/local/bin` 不在你的 `PATH` 里，就用 `/usr/local/bin/bbr`。下载 URL 固定在 tag `v1.0.0`；想拉最新脚本把 `v1.0.0` 换成 `main`。`install` 在已安装 `linux-image-6.12.107-cloudy` 时会跳过内核下载，之后重复执行也安全。

### 手动 clone

```bash
git clone https://github.com/panpasixiongying/bbrplus-debian13.git
cd bbrplus-debian13
chmod +x bbr.sh

sudo ./bbr.sh install       # 一键：内核包 + GRUB 固定 + 模块自动加载 + sysctl + 默认 bbrplus
sudo reboot

./bbr.sh status             # 验收
```

- 如果 `linux-image-6.12.107-cloudy` 已安装，`install` 会跳过下载，只重新固定 GRUB、写持久化配置。
- 在全新 Debian 13 上，会从本仓库 Release 下载三个 `.deb`，逐个校验写死的 SHA-256，再用 `apt-get` 本地安装，然后更新 GRUB 与持久化文件。
- 默认算法是 **`bbrplus`**。

正常 `status` 关键行：

```text
kernel         : 6.12.107-cloudy
default_qdisc  : fq
cc             : bbrplus
available cc   : reno bbr cubic ... bbr1 bbrplus
modules-load   : tcp_bbrplus
RESULT: PASS - cloudy kernel with bbrplus active (qdisc fq)
```

## 交互菜单

```bash
sudo ./bbr.sh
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

菜单里 2/3/4 立即切换并写入持久化配置，只影响新连接。

## 切换算法（立即生效 + 重启保持）

```bash
sudo ./bbr.sh switch bbrplus   # BBRplus
sudo ./bbr.sh switch bbr       # BBRv3
sudo ./bbr.sh switch bbr1      # BBRv1

sudo ./bbr.sh bbrplus          # 简写，等同 switch bbrplus
sudo ./bbr.sh bbr
sudo ./bbr.sh bbr1
```

每次切换会更新 `/etc/sysctl.d/99-bbrv3.conf`（`fq` + 所选算法）和 `/etc/modules-load.d/99-bbr.conf`（开机加载的模块），并加载模块立即生效。

## 命令与选项

| 命令 | 作用 |
| --- | --- |
| `sudo ./bbr.sh` | 交互菜单（TTY 下） |
| `sudo ./bbr.sh install [选项]` | 一键安装/修复 |
| `sudo ./bbr.sh switch <cc>` | 立即切换并持久化 |
| `sudo ./bbr.sh <cc>` | `switch <cc>` 的简写 |
| `./bbr.sh status` | 查看状态与验收（不需要 root） |
| `./bbr.sh help` | 帮助 |

`install` 选项：

| 选项 | 含义 |
| --- | --- |
| `--cc <bbrplus\|bbr\|bbr1>` | 默认算法（默认 `bbrplus`） |
| `--local-dir <dir>` | 从本地目录已下载的 3 个 `.deb` 安装（仍校验 SHA-256） |
| `--force-kernel` | 即使内核已安装也强制重装镜像内核包 |
| `--reboot` | 安装成功后自动重启 |

环境变量 `BBR_MIRROR_URL` 可替换内核镜像地址（默认 `https://github.com/panpasixiongying/bbrplus-debian13/releases/download/kernel-6.12.107`）。

离线/自建镜像：

```bash
# 从 Release 页面把三个 .deb 下载到服务器目录，如 /root/kernel-debs
sudo ./bbr.sh install --local-dir /root/kernel-debs
```

或把文件放到自己的服务器，设 `BBR_MIRROR_URL` 为对应地址。两种方式都会强制校验 `bbr.sh` 里写死的 SHA-256。

## 脚本改动了什么

| 路径 | 作用 |
| --- | --- |
| `/boot/vmlinuz-6.12.107-cloudy`、`initrd.img-6.12.107-cloudy`、`/lib/modules/6.12.107-cloudy/` | 从自托管镜像用 `apt-get` 安装的 cloudy 内核与模块 |
| `/etc/default/grub` | `GRUB_DEFAULT=saved`、`GRUB_SAVEDEFAULT=false`，备份为 `grub.bak.<时间戳>` |
| `/boot/grub/grub.cfg` + GRUB env | `saved_entry` 指向 cloudy 菜单项路径 |
| `/etc/kernel/postinst.d/zzzz-cloudy-default` | 内核包 postinst 后自动重新锁定最新 cloudy 条目，防止 Debian 官方内核升级抢默认项 |
| `/etc/modules-load.d/99-bbr.conf` | 开机加载 `tcp_bbrplus` 或 `tcp_bbr1`（用内置 `bbr` 时删除） |
| `/etc/sysctl.d/99-bbrv3.conf` | `net.core.default_qdisc=fq` + `net.ipv4.tcp_congestion_control=<cc>` |
| `/etc/sysctl.conf` | 自动注释其中生效的旧 `default_qdisc` / `tcp_congestion_control` 行（先备份） |

原 Debian 官方内核（如 `6.12.122+deb13-amd64`、`6.12.48+deb13-amd64`）保留在 GRUB 回退项。系统已安装更新版本的 `linux-libc-dev` 时会保留，不会降级；缺失或更旧时才安装镜像里的版本。

## 手动验收

```bash
uname -r
# 6.12.107-cloudy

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

- **重启后 `uname -r` 还是原厂内核**：GRUB 没选中 cloudy，或云厂商锁了启动项。看 `grub-editenv list`、`grep 'menuentry .*cloudy' /boot/grub/grub.cfg`、`cat /proc/cmdline`；重新跑 `sudo ./bbr.sh install` 并重启；开机在 GRUB `Advanced options` 里选 cloudy。
- **`bbrplus` 不在可用列表**：不在 cloudy 内核，或模块没加载：`sudo modprobe tcp_bbrplus` 再看。
- **sysctl 又变回 `bbr` / `fq_codel`**：`grep -rn -E 'tcp_congestion_control|default_qdisc' /etc/sysctl.conf /etc/sysctl.d/ /run/sysctl.d/ /usr/lib/sysctl.d/ 2>/dev/null`；`/etc/sysctl.conf` 删除冲突键，执行 `sudo sysctl --system`。`/usr/lib/sysctl.d/50-default.conf` 里的 `-net.core.default_qdisc = fq_codel` 是 Debian 默认项，`99-bbrv3.conf` 排序在后会覆盖它。
- **内核下载失败（GitHub 不可达）**：从 [Release 页面](https://github.com/panpasixiongying/bbrplus-debian13/releases/tag/kernel-6.12.107) 下载三个 `.deb` 到服务器，用 `sudo ./bbr.sh install --local-dir /root/kernel-debs`；或设置 `BBR_MIRROR_URL` 指向自己的镜像。
- **Secure Boot / 非 GRUB 引导**：cloudy 是第三方构建内核，Secure Boot 不认就关闭或注册密钥；systemd-boot 或厂商锁定启动时手动注册 `vmlinuz-6.12.107-cloudy`。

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

- cloudy 是 CloudPassenger 项目构建的第三方内核，不是 Debian 官方内核；BBRv3 来自 XanMod 补丁，BBRplus 是 dog250 & cx9208 的 4.14 实现移植到 6.x（经 `UJX6N/bbrplus-6.x_stable`）。本仓库镜像其 Debian 预编译包，以免安装过程依赖上游仓库可用性。
- 内核版本固定为 `6.12.107-cloudy`，不会自动升级。要用更新的 cloudy 构建，需要把新包发布为新的 Release、更新 `bbr.sh` 里的文件名/SHA-256/Release tag，或手动安装。
- 脚本通过 tree-sitter-bash 语法检查；镜像 `.deb` 的 SHA-256 已与上游 `SHA256SUMS` 核对一致；脚本自动化的手动步骤在 Debian 13 + `6.12.107-cloudy` 上验证过，单脚本包装未在全新 Debian 上端到端跑过，生产前先虚拟机/快照测试。
- `initramfs-tools` 与 `curl` 仅在缺失时从 Debian 官方源安装；内核 `.deb` 全部用 `apt-get install` 安装本地文件，不经过第三方源。

## 致谢 / 参考

- [CloudPassenger/Cloud-Kernel-BBRv3](https://github.com/CloudPassenger/Cloud-Kernel-BBRv3) — cloudy 内核（镜像包来源）
- [UJX6N/bbrplus-6.x_stable](https://github.com/UJX6N/bbrplus-6.x_stable)
- [cx9208/bbrplus](https://github.com/cx9208/bbrplus)
- [chiakge/Linux-NetSpeed](https://github.com/chiakge/Linux-NetSpeed)
- [XanMod](https://xanmod.org/)

## 许可

MIT，见 [LICENSE](LICENSE)。镜像的内核包遵循其自身许可（Linux kernel，GPL-2.0）。
