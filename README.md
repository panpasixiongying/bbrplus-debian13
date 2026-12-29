# bbrplus-debian13

One-key **BBRplus / BBRv3 / BBRv1** setup for **Debian 13 (trixie) amd64**, using one kernel that carries all three TCP congestion-control algorithms.

> Chinese documentation (kept in a separate file, not displayed on this page): [README.zh-CN.md](README.zh-CN.md)

---

## Why this project exists

The classic [`Linux-NetSpeed/tcp.sh`](https://github.com/chiakge/Linux-NetSpeed) installs ancient 4.11/4.14 kernels and is no longer maintained. On Debian 13:

- The stock `6.12.x+deb13-amd64` kernel does **not** contain BBRplus, and `bbr` is at most BBRv1.
- BBRplus is a **source-level patch** (an extra ~1,200-line `tcp_bbrplus.c`), not a set of sysctl knobs. You cannot turn BBRv1/BBRv3 into BBRplus by changing sysctl values.
- You can, however, run a maintained kernel that bundles all three algorithms. This project automates that, plus the three things that usually go wrong afterwards: **GRUB default drift**, **missing module autoload**, and **conflicting legacy sysctl keys**.

Under the hood it uses the [`CloudPassenger/Cloud-Kernel-BBRv3`](https://github.com/CloudPassenger/Cloud-Kernel-BBRv3) **cloudy** kernel series (6.12 LTS by default), which includes:

| Algorithm name | What it is | Build type |
| --- | --- | --- |
| `bbr` | Google **BBRv3** (via XanMod patches) | built-in, default |
| `bbr1` | original **BBRv1** | module `tcp_bbr1` |
| `bbrplus` | **BBRplus** ported from the 4.14 implementation by dog250 & cx9208 | module `tcp_bbrplus` |

`fq` is built in and is the recommended qdisc for all three, especially BBRplus.

---

## Requirements

- Debian 13 (`trixie`), `x86_64`, run as root (`sudo`).
- Internet access to GitHub (to download the kernel installer and packages).
- GRUB2 bootloader (the Debian default). See [Notes](#notes--limitations) for other bootloaders.
- At least ~500 MB free in `/boot` and ~1 GB free disk space.

---

## Quick start

```bash
git clone https://github.com/panpasixiongying/bbrplus-debian13.git
cd bbrplus-debian13
chmod +x bbr-onekey.sh bbr-menu.sh

sudo ./bbr-onekey.sh          # install kernel if missing, pin GRUB, autoload module, write sysctl
sudo reboot

./bbr-onekey.sh status        # verify
```

On first run, if no `*-cloudy` kernel is installed, `bbr-onekey.sh` runs the upstream CloudPassenger installer for the **6.12** series. If a cloudy kernel is already installed, it skips the download and only (re)pins GRUB and writes the persistence files. The default algorithm is **`bbrplus`**.

A successful `status` looks like:

```text
== status ==
  kernel         : 6.12.107-cloudy        # or a newer cloudy build
  boot image     : /boot/vmlinuz-6.12.107-cloudy
  default_qdisc  : fq
  cc             : bbrplus
  available cc   : reno bbr cubic ... bbr1 bbrplus
  sysctl file    : net.core.default_qdisc=fq net.ipv4.tcp_congestion_control=bbrplus
  modules-load   : tcp_bbrplus
  cloudy kernel  : /boot/vmlinuz-6.12.107-cloudy
  grub saved     : saved_entry=gnulinux-advanced-<uuid>>gnulinux-6.12.107-cloudy-advanced-<uuid>

RESULT: PASS - cloudy kernel with bbrplus active (qdisc fq)
```

> `bbr1` and `bbrplus` are **modules**, so they do not appear in `tcp_available_congestion_control` until loaded. `bbr-onekey.sh` loads the selected module automatically (and `/etc/modules-load.d/99-bbr.conf` does it at boot).

---

## Interactive menu

```bash
sudo ./bbr-menu.sh
```

The menu is printed in Chinese in the terminal; pick an option by its number. Layout (English translation):

```text
======================================================
 BBR Manager - Debian 13 (trixie) x86_64
======================================================
 Kernel       : 6.12.107-cloudy
 Kernel state : cloudy kernel (bbr / bbr1 / bbrplus included)
 Active CC    : bbrplus    Qdisc : fq
 Available CC : reno bbr cubic bbr1 bbrplus
------------------------------------------------------
  1) Install / repair environment (cloudy kernel + GRUB pin + modules + sysctl)
  2) Switch to BBRplus (bbrplus)  loss tolerance, single-stream downloads
  3) Switch to BBRv3   (bbr)      multi-connection, balanced, low queueing
  4) Switch to BBRv1   (bbr1)     legacy BBR
  5) Show status / verification
  6) Reboot
  0) Exit
------------------------------------------------------
Enter a number [0-6]:
```

| Choice | Action |
| --- | --- |
| `1` | Install/repair the environment (cloudy kernel if missing, GRUB default + hook, module autoload, sysctl conflict cleanup), default `bbrplus`. |
| `2` | Switch to **BBRplus** (`bbrplus`), live + persistent. |
| `3` | Switch to **BBRv3** (`bbr`), live + persistent. |
| `4` | Switch to **BBRv1** (`bbr1`), live + persistent. |
| `5` | Show status / acceptance result. |
| `6` | Reboot (asks `y/N`). |
| `0` | Exit. |

`bbr-menu.sh` calls `bbr-onekey.sh`, so keep both files in the same directory.

Non-interactive use:

```bash
sudo ./bbr-menu.sh bbrplus          # switch directly
sudo ./bbr-menu.sh bbr              # BBRv3
sudo ./bbr-menu.sh bbr1             # BBRv1
sudo ./bbr-menu.sh install bbrplus  # install/repair, default bbrplus
./bbr-menu.sh status                # status only
```

---

## Switching algorithms

```bash
sudo ./bbr-onekey.sh switch bbrplus   # BBRplus  (module tcp_bbrplus)
sudo ./bbr-onekey.sh switch bbr       # BBRv3    (built-in bbr)
sudo ./bbr-onekey.sh switch bbr1      # BBRv1    (module tcp_bbr1)
```

Each switch:

1. writes `/etc/sysctl.d/99-bbrv3.conf` (`fq` + the chosen algorithm),
2. writes `/etc/modules-load.d/99-bbr.conf` (module to load at boot, removed for built-in `bbr`),
3. loads the module if needed and applies the setting live.

Only **new TCP connections** pick up the new algorithm; existing connections keep the old one. For a clean benchmark, open fresh connections (or close existing ones) after switching.

### `bbr-onekey.sh install` options

| Option | Meaning |
| --- | --- |
| `--series 6.12` | cloudy kernel series to install: `6.12` (default), `6.18`, `7.1` |
| `--cc bbrplus` | algorithm to persist: `bbrplus` (default), `bbr`, `bbr1` |
| `--installer <path>` | use a locally downloaded copy of CloudPassenger's `install-kernel.sh` |
| `--reinstall` | run the kernel installer even if a cloudy kernel is already present |
| `--reboot` | reboot automatically after a successful install |
| `-h`, `--help` | show usage |

Environment variable `CLOUD_KERNEL_INSTALLER_URL` can override the installer download URL (useful with a mirror when raw.githubusercontent.com is slow).

---

## What the scripts change on the system

| Path | Purpose |
| --- | --- |
| `/boot/vmlinuz-*-cloudy`, `/boot/initrd.img-*-cloudy`, `/lib/modules/*-cloudy/` | CloudPassenger cloudy kernel packages (installed through its upstream installer). |
| `/etc/default/grub` | `GRUB_DEFAULT=saved`, `GRUB_SAVEDEFAULT=false`. Backup: `/etc/default/grub.bak.<timestamp>`. |
| `/boot/grub/grub.cfg` + GRUB env | `saved_entry` points to the `gnulinux-advanced-<uuid>>gnulinux-<version>-cloudy-advanced-<uuid>` menu path. |
| `/etc/kernel/postinst.d/zzzz-cloudy-default` | Hook: after any kernel package postinst, re-pins the newest cloudy menu entry as saved default. Keeps Debian stock-kernel updates from stealing the default and follows cloudy kernel upgrades. |
| `/etc/modules-load.d/99-bbr.conf` | Module to load at boot (`tcp_bbrplus` or `tcp_bbr1`; removed when using built-in `bbr`). |
| `/etc/sysctl.d/99-bbrv3.conf` | `net.core.default_qdisc=fq` + `net.ipv4.tcp_congestion_control=<cc>`. |
| `/etc/sysctl.conf` | Active legacy `net.core.default_qdisc` / `net.ipv4.tcp_congestion_control` lines are commented out (backup `.bak.<timestamp>`) so they cannot override the drop-in. |

The stock Debian kernels (`6.12.122+deb13-amd64`, `6.12.48+deb13-amd64`, …) stay installed as GRUB fallbacks.

---

## Verify manually

```bash
uname -r
# 6.12.107-cloudy  (or newer)

cat /proc/cmdline | grep -o 'vmlinuz-[^ ]*'
# vmlinuz-6.12.107-cloudy

sysctl net.core.default_qdisc net.ipv4.tcp_congestion_control
# net.core.default_qdisc = fq
# net.ipv4.tcp_congestion_control = bbrplus

sysctl net.ipv4.tcp_available_congestion_control
# reno bbr cubic ... bbr1 bbrplus

lsmod | grep -E 'tcp_bbr'
# tcp_bbrplus  ... (loaded when bbrplus is selected)

ss -tin | grep -m3 'bbr'
# active connections show bbr state (bw, mr, sw, sr, lr, ...)
```

The module version marker in this kernel: `/sys/module/tcp_bbr/version` is `3` (BBRv3); BBRplus is exposed as the separate `bbrplus` algorithm.

---

## Which algorithm should I use?

| Situation | Suggested |
| --- | --- |
| Single large TCP flow over a long, lossy path (e.g. cross-Pacific file download) | test **`bbrplus`** vs `bbr`; BBRplus can win on single-stream peak throughput |
| Many connections, websites/proxies, fairness and low queueing delay | **`bbr`** (BBRv3) is usually the safer long-term default |
| Compatibility with a peer or reproducing old behavior | **`bbr1`** |

Always measure on your own path during the same time window: `iperf3 -c <peer> -t 30 -P 1` (single flow) and `-P 4` (multi-flow), plus `mtr -rwzbc 100 <peer>` and `ss -tin`. BBRplus upstream explicitly recommends **`fq` only** — do not pair it with `cake`, `fq_codel`, or `fq_pie`.

---

## Troubleshooting

**`uname -r` is still `6.12.122+deb13-amd64` after reboot**

GRUB did not pick the cloudy entry, or the VM ignores GRUB (vendor-pinned boot). Check:

```bash
ls -1 /boot/vmlinuz-*
grub-editenv list
grep 'menuentry .*cloudy' /boot/grub/grub.cfg
cat /proc/cmdline
```

Run `sudo ./bbr-onekey.sh` again and reboot; at boot choose the cloudy entry under *Advanced options for Debian GNU/Linux*.

**`bbrplus` is missing from `tcp_available_congestion_control`**

You are either not on a cloudy kernel, or the module is not loaded:

```bash
uname -r
sudo modprobe tcp_bbrplus
sysctl net.ipv4.tcp_available_congestion_control
```

If `modprobe` says the module is missing, check `/lib/modules/$(uname -r)/kernel/net/ipv4/` for `tcp_bbrplus.ko*`.

**sysctl shows `bbr` or `fq_codel` instead of `bbrplus` / `fq`**

```bash
grep -rn -E 'tcp_congestion_control|default_qdisc' /etc/sysctl.conf /etc/sysctl.d/ /run/sysctl.d/ /usr/lib/sysctl.d/ 2>/dev/null
sudo sysctl --system
```

`/etc/sysctl.conf` is read last by `sysctl --system`, and Debian's `/usr/lib/sysctl.d/50-default.conf` ships `-net.core.default_qdisc = fq_codel` (the leading `-` only means ignore write errors). `/etc/sysctl.d/99-bbrv3.conf` sorts later and wins; just make sure no file has active conflicting keys.

**GRUB opens with the stock kernel after a Debian kernel update**

The postinst hook should prevent this. Check its presence and GRUB's saved entry:

```bash
ls -l /etc/kernel/postinst.d/zzzz-cloudy-default
grep -E '^GRUB_DEFAULT|^GRUB_SAVEDEFAULT' /etc/default/grub
grub-editenv list
```

Re-run `sudo ./bbr-onekey.sh` to reinstall the hook and re-pin the default.

**Installer download fails (GitHub unreachable)**

Download `install-kernel.sh` from the CloudPassenger repo by hand, copy it to the server, then:

```bash
sudo ./bbr-onekey.sh --installer /path/to/install-kernel.sh
```

or set `CLOUD_KERNEL_INSTALLER_URL` to a reachable mirror.

**Secure Boot / custom bootloader**

`cloudy` is a third-party kernel. If Secure Boot is enforced and the image is not accepted, disable Secure Boot or enroll the key. With systemd-boot or vendor boot pinning, register `vmlinuz-*-cloudy` in that bootloader manually.

---

## Rollback

Temporary: at boot select the official kernel under *Advanced options for Debian GNU/Linux*.

Full removal:

```bash
sudo rm -f /etc/kernel/postinst.d/zzzz-cloudy-default
sudo rm -f /etc/modules-load.d/99-bbr.conf
sudo rm -f /etc/sysctl.d/99-bbrv3.conf
sudo cp -a /etc/default/grub.bak.<timestamp> /etc/default/grub   # or set GRUB_DEFAULT=0
sudo apt-get purge -y 'linux-*cloudy*'
sudo update-grub
sudo reboot
```

---

## Notes & limitations

- **Third-party kernel.** `cloudy` is built by the CloudPassenger project, not Debian. BBRv3 comes from XanMod patches; BBRplus is dog250 & cx9208's 4.14 implementation ported to 6.x (via `UJX6N/bbrplus-6.x_stable`). If you need full trust, review the patches and build the kernel from source.
- **BBRplus is not BBRv3.** They are separate congestion-control algorithms sharing one kernel; `bbr` = BBRv3, `bbr1` = BBRv1, `bbrplus` = BBRplus.
- **Verification status.** The scripts pass a `tree-sitter-bash` syntax check. The manual steps they automate (cloudy kernel + BBRplus) were validated on Debian 13 with `6.12.107-cloudy`; the one-key wrapper itself has not been exercised end-to-end on a clean Debian install — test on a VM/snapshot before using it on production.
- **Default series is 6.12**, the same generation as Debian 13's stock kernel. `--series 6.18` and `--series 7.1` are available from the upstream project.
- Kernel package names change with each upstream release; the scripts resolve them dynamically.

---

## Credits

- [`CloudPassenger/Cloud-Kernel-BBRv3`](https://github.com/CloudPassenger/Cloud-Kernel-BBRv3) — cloudy kernels bundling BBRv3, BBRv1 and BBRplus.
- [`UJX6N/bbrplus-6.x_stable`](https://github.com/UJX6N/bbrplus-6.x_stable) — BBRplus port to 6.x kernels.
- [`cx9208/bbrplus`](https://github.com/cx9208/bbrplus) — original BBRplus.
- [`chiakge/Linux-NetSpeed`](https://github.com/chiakge/Linux-NetSpeed) — the classic one-key script this project replaces.
- [XanMod](https://xanmod.org/) — BBRv3 patches used by the cloudy kernel.

## License

MIT — see [LICENSE](LICENSE).
