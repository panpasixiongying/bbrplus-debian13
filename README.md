# bbrplus-debian13

**One script** (`bbr.sh`) to install and switch **BBRplus / BBRv3 / BBRv1** on **Debian 13 (trixie) amd64** — with the kernel packages mirrored inside this repository's own GitHub Release, so nothing breaks if third-party repositories go away.

> Chinese documentation (separate file, not displayed on this page): [README.zh-CN.md](README.zh-CN.md)

---

## Why this project exists

The classic [`Linux-NetSpeed/tcp.sh`](https://github.com/chiakge/Linux-NetSpeed) installs ancient 4.11/4.14 kernels and is no longer maintained. On Debian 13:

- The stock `6.12.x+deb13-amd64` kernel does **not** contain BBRplus, and `bbr` is at most BBRv1.
- BBRplus is a **source-level patch** (an extra ~1,200-line `tcp_bbrplus.c`), not a set of sysctl knobs. You cannot turn BBRv1/BBRv3 into BBRplus by changing sysctl values.
- You can run a kernel that bundles all three algorithms. This project installs that kernel and fixes the three things that usually go wrong afterwards: **GRUB default drift**, **missing module autoload**, and **conflicting legacy sysctl keys**.

The kernel used is the CloudPassenger **cloudy** series, pinned here to `6.12.107-cloudy`, which includes:

| Algorithm name | What it is | Build type |
| --- | --- | --- |
| `bbr` | Google **BBRv3** (via XanMod patches) | built-in, default |
| `bbr1` | original **BBRv1** | module `tcp_bbr1` |
| `bbrplus` | **BBRplus**, ported from the 4.14 implementation by dog250 & cx9208 | module `tcp_bbrplus` |

`fq` is built in and is the recommended qdisc for all three, especially BBRplus.

---

## Independence from other repositories

| What the script needs | Where it comes from | If that source is down |
| --- | --- | --- |
| Kernel packages (`linux-image`, `linux-headers`, `linux-libc-dev`) | **This repository's own Release** `kernel-6.12.107` | Use `--local-dir DIR` with the pre-downloaded `.deb` files, or point `BBR_MIRROR_URL` at any mirror. |
| Integrity check | SHA-256 hashes **hard-coded in `bbr.sh`** | Mismatch aborts installation before anything is installed. |
| GRUB pin, postinst hook, module autoload, sysctl files | Generated locally by `bbr.sh` | No network needed. |
| `initramfs-tools` (only if missing) and `curl` (only if missing) | Debian official APT repository | Already installed on a typical Debian 13 system; kernel packages themselves are never fetched from a third-party repo. |

Runtime does **not** call the CloudPassenger installer, does **not** clone or download from `CloudPassenger/Cloud-Kernel-BBRv3`, and has no dependency on any other GitHub repository. Upstream CloudPassenger is credited as the kernel source, but its availability is not required at install time.

Mirrored assets in [Release `kernel-6.12.107`](https://github.com/panpasixiongying/bbrplus-debian13/releases/tag/kernel-6.12.107):

| Asset | SHA-256 |
| --- | --- |
| `linux-image-6.12.107-cloudy_6.12.107-1_amd64.deb` | `8323b90b9fd9c7f93ce67ccb912ed0067996681b05b1753c5ce93741e7737b6a` |
| `linux-headers-6.12.107-cloudy_6.12.107-1_amd64.deb` | `e94d389ff89db6f59da9e6aa0d86b2ba67fa695d65c27f33aedec8c8d4490625` |
| `linux-libc-dev_6.12.107-1_amd64.deb` | `302c9f2c94d6343f9cdc0bd01321091788ad95f098c4f3414a3f550c27c5091e` |

`SHA256SUMS` and the kernel config are also attached to the Release.

---

## Requirements

- Debian 13 (`trixie`), `x86_64`, run as root (`sudo`).
- GRUB2 bootloader (the Debian default). See [Notes](#notes--limitations) for other bootloaders.
- Network access to this repository's GitHub Release (or a local mirror / `--local-dir`).
- At least ~500 MB free in `/boot` and ~1 GB free disk space.

---

## Quick start

### Download once, then run locally

First time only — download the script to `/usr/local/bin/bbr`, make it executable, and run `install` (default algorithm `bbrplus`):

```bash
sudo curl -fsSL https://raw.githubusercontent.com/panpasixiongying/bbrplus-debian13/v1.0.0/bbr.sh -o /usr/local/bin/bbr && sudo chmod +x /usr/local/bin/bbr && sudo bbr install
```

or with `wget`:

```bash
sudo wget -qO /usr/local/bin/bbr https://raw.githubusercontent.com/panpasixiongying/bbrplus-debian13/v1.0.0/bbr.sh && sudo chmod +x /usr/local/bin/bbr && sudo bbr install
```

Reboot and verify:

```bash
sudo reboot
# after reconnecting:
bbr status
```

From then on use the local `bbr` script — no more downloads:

```bash
sudo bbr                 # interactive menu
sudo bbr switch bbr      # BBRv3    (bbrplus | bbr | bbr1)
sudo bbr switch bbrplus  # BBRplus
sudo bbr switch bbr1     # BBRv1
bbr status               # status / verification
```

If `/usr/local/bin` is not in your `PATH`, call `/usr/local/bin/bbr` instead. The download URL is pinned to tag `v1.0.0`; replace `v1.0.0` with `main` to fetch the latest script. `install` skips the kernel download when `linux-image-6.12.107-cloudy` is already installed, so re-running it later is safe.

### Manual clone

```bash
git clone https://github.com/panpasixiongying/bbrplus-debian13.git
cd bbrplus-debian13
chmod +x bbr.sh

sudo ./bbr.sh install        # one-key: kernel packages, GRUB pin, module autoload, sysctl, default bbrplus
sudo reboot

./bbr.sh status              # verify
```

- If `linux-image-6.12.107-cloudy` is already installed, `install` skips the download and only (re)pins GRUB and writes the persistence files.
- On a clean Debian 13 system, it downloads the three mirrored `.deb` files from this repository's Release, verifies each against the pinned SHA-256, installs them with `apt-get`, then updates GRUB and the persistence files.
- The default algorithm is **`bbrplus`**.

A successful `status`:

```text
== status ==
  kernel         : 6.12.107-cloudy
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

> `bbr1` and `bbrplus` are **modules**, so they do not appear in `tcp_available_congestion_control` until loaded. `bbr.sh` loads the selected module automatically, and `/etc/modules-load.d/99-bbr.conf` does it at boot.

---

## Interactive menu

```bash
sudo ./bbr.sh
```

The terminal menu is printed in Chinese; choose by number. English translation of the layout:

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
| `1` | Install/repair environment (kernel if missing, GRUB pin + hook, module autoload, sysctl cleanup), default `bbrplus`. |
| `2` | Switch to **BBRplus** (`bbrplus`), live + persistent. |
| `3` | Switch to **BBRv3** (`bbr`), live + persistent. |
| `4` | Switch to **BBRv1** (`bbr1`), live + persistent. |
| `5` | Show status / acceptance result. |
| `6` | Reboot (asks `y/N`). |
| `0` | Exit. |

---

## Switching algorithms

```bash
sudo ./bbr.sh switch bbrplus   # BBRplus  (module tcp_bbrplus)
sudo ./bbr.sh switch bbr       # BBRv3    (built-in bbr)
sudo ./bbr.sh switch bbr1      # BBRv1    (module tcp_bbr1)

sudo ./bbr.sh bbrplus          # shorthand for: switch bbrplus
sudo ./bbr.sh bbr
sudo ./bbr.sh bbr1
```

Each switch:

1. writes `/etc/sysctl.d/99-bbrv3.conf` (`fq` + the chosen algorithm),
2. writes `/etc/modules-load.d/99-bbr.conf` (module to load at boot; removed for built-in `bbr`),
3. loads the module if needed and applies the setting live.

Only **new TCP connections** pick up the new algorithm; existing connections keep the old one. For a clean benchmark, open fresh connections (or close existing ones) after switching.

---

## Command reference

| Command | Meaning |
| --- | --- |
| `sudo ./bbr.sh` | Interactive menu (when stdin is a TTY). |
| `sudo ./bbr.sh install [opts]` | One-key install/repair. |
| `sudo ./bbr.sh switch <cc>` | Switch live + persistent. |
| `sudo ./bbr.sh <cc>` | Shorthand for `switch <cc>`. |
| `./bbr.sh status` | Show status and verification (no root needed). |
| `./bbr.sh help` | Usage. |

### `install` options

| Option | Meaning |
| --- | --- |
| `--cc <bbrplus\|bbr\|bbr1>` | Algorithm to persist (default `bbrplus`). |
| `--local-dir <dir>` | Install from pre-downloaded `.deb` files in `<dir>` instead of downloading (files are still SHA-256 verified). |
| `--force-kernel` | Reinstall the mirrored kernel packages even if they are already installed. |
| `--reboot` | Reboot automatically after a successful install. |

Environment variable `BBR_MIRROR_URL` overrides the kernel mirror base URL (default: `https://github.com/panpasixiongying/bbrplus-debian13/releases/download/kernel-6.12.107`).

### Fully offline / mirror install

Download the three `.deb` files from the Release page to a directory on the server (for example `/root/kernel-debs`), then:

```bash
sudo ./bbr.sh install --local-dir /root/kernel-debs
```

or host the files yourself and set `BBR_MIRROR_URL` to your base URL. Either way every file must match the SHA-256 pinned in `bbr.sh`.

---

## What the script changes on the system

| Path | Purpose |
| --- | --- |
| `/boot/vmlinuz-6.12.107-cloudy`, `/boot/initrd.img-6.12.107-cloudy`, `/lib/modules/6.12.107-cloudy/` | CloudPassenger cloudy kernel from the self-hosted mirror (via `apt-get` local packages). |
| `/etc/default/grub` | `GRUB_DEFAULT=saved`, `GRUB_SAVEDEFAULT=false`. Backup: `/etc/default/grub.bak.<timestamp>`. |
| `/boot/grub/grub.cfg` + GRUB env | `saved_entry` points to the `gnulinux-advanced-<uuid>>gnulinux-6.12.107-cloudy-advanced-<uuid>` menu path. |
| `/etc/kernel/postinst.d/zzzz-cloudy-default` | Hook: after any kernel package postinst, re-pins the newest cloudy menu entry as saved default. Keeps Debian stock-kernel updates from stealing the default. |
| `/etc/modules-load.d/99-bbr.conf` | Module to load at boot (`tcp_bbrplus` or `tcp_bbr1`; removed when using built-in `bbr`). |
| `/etc/sysctl.d/99-bbrv3.conf` | `net.core.default_qdisc=fq` + `net.ipv4.tcp_congestion_control=<cc>`. |
| `/etc/sysctl.conf` | Active legacy `net.core.default_qdisc` / `net.ipv4.tcp_congestion_control` lines are commented out (backup `.bak.<timestamp>`) so they cannot override the drop-in. |

Stock Debian kernels (`6.12.122+deb13-amd64`, `6.12.48+deb13-amd64`, …) stay installed as GRUB fallbacks. A newer Debian `linux-libc-dev` already installed is kept; the mirrored one is only installed when yours is missing or older.

---

## Verify manually

```bash
uname -r
# 6.12.107-cloudy

cat /proc/cmdline | grep -o 'vmlinuz-[^ ]*'
# vmlinuz-6.12.107-cloudy

sysctl net.core.default_qdisc net.ipv4.tcp_congestion_control
# net.core.default_qdisc = fq
# net.ipv4.tcp_congestion_control = bbrplus

sysctl net.ipv4.tcp_available_congestion_control
# reno bbr cubic ... bbr1 bbrplus

lsmod | grep -E 'tcp_bbr'
ss -tin | grep -m3 'bbr'
```

`/sys/module/tcp_bbr/version` is `3` (BBRv3); BBRplus is exposed as the separate `bbrplus` algorithm.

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

Re-run `sudo ./bbr.sh install` and reboot; at boot choose the cloudy entry under *Advanced options for Debian GNU/Linux*.

**`bbrplus` is missing from `tcp_available_congestion_control`**

Not on a cloudy kernel, or the module is not loaded:

```bash
uname -r
sudo modprobe tcp_bbrplus
sysctl net.ipv4.tcp_available_congestion_control
```

**sysctl shows `bbr` or `fq_codel` instead of `bbrplus` / `fq`**

```bash
grep -rn -E 'tcp_congestion_control|default_qdisc' /etc/sysctl.conf /etc/sysctl.d/ /run/sysctl.d/ /usr/lib/sysctl.d/ 2>/dev/null
sudo sysctl --system
```

`/etc/sysctl.conf` is read last by `sysctl --system`, and Debian's `/usr/lib/sysctl.d/50-default.conf` ships `-net.core.default_qdisc = fq_codel` (the leading `-` only means ignore write errors). `/etc/sysctl.d/99-bbrv3.conf` sorts later and wins; make sure no file has active conflicting keys.

**GRUB opens with the stock kernel after a Debian kernel update**

The postinst hook should prevent this. Check:

```bash
ls -l /etc/kernel/postinst.d/zzzz-cloudy-default
grep -E '^GRUB_DEFAULT|^GRUB_SAVEDEFAULT' /etc/default/grub
grub-editenv list
```

Re-run `sudo ./bbr.sh install` to reinstall the hook and re-pin the default.

**Kernel download fails (GitHub unreachable)**

Copy the three `.deb` files from the [Release page](https://github.com/panpasixiongying/bbrplus-debian13/releases/tag/kernel-6.12.107) to the server and run:

```bash
sudo ./bbr.sh install --local-dir /path/to/debs
```

or point `BBR_MIRROR_URL` at a mirror you control.

**Secure Boot / custom bootloader**

`cloudy` is a third-party-built kernel. If Secure Boot is enforced and the image is not accepted, disable Secure Boot or enroll the key. With systemd-boot or vendor boot pinning, register `vmlinuz-6.12.107-cloudy` in that bootloader manually.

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

- **Third-party kernel, self-hosted mirror.** The `cloudy` kernel is built by the CloudPassenger project, not Debian: BBRv3 from XanMod patches, BBRplus from dog250 & cx9208's 4.14 implementation ported to 6.x (via `UJX6N/bbrplus-6.x_stable`). This repository mirrors the prebuilt Debian packages so installs no longer depend on that repository being reachable.
- **Kernel version is pinned** to `6.12.107-cloudy`. There is no automatic kernel upgrade; to move to a newer cloudy build, publish its packages as a new Release, update the filenames/SHA-256 constants and release tag in `bbr.sh`, or install it manually.
- **BBRplus is not BBRv3.** They are separate congestion-control algorithms sharing one kernel; `bbr` = BBRv3, `bbr1` = BBRv1, `bbrplus` = BBRplus.
- **Verification status.** `bbr.sh` passes a `tree-sitter-bash` syntax check. The mirrored `.deb` SHA-256 values match the upstream `SHA256SUMS`, and the manual steps it automates were validated on Debian 13 (`6.12.107-cloudy` with `bbrplus` active). The single-script wrapper has not been exercised end-to-end on a clean Debian install — test on a VM/snapshot before production.
- `initramfs-tools` and `curl` are installed from Debian's official repository only if missing; the mirrored kernel `.deb` files themselves are installed with `apt-get install` using local paths.

---

## Credits

- [`CloudPassenger/Cloud-Kernel-BBRv3`](https://github.com/CloudPassenger/Cloud-Kernel-BBRv3) — cloudy kernels bundling BBRv3, BBRv1 and BBRplus (source of the mirrored packages).
- [`UJX6N/bbrplus-6.x_stable`](https://github.com/UJX6N/bbrplus-6.x_stable) — BBRplus port to 6.x kernels.
- [`cx9208/bbrplus`](https://github.com/cx9208/bbrplus) — original BBRplus.
- [`chiakge/Linux-NetSpeed`](https://github.com/chiakge/Linux-NetSpeed) — the classic one-key script this project replaces.
- [XanMod](https://xanmod.org/) — BBRv3 patches used by the cloudy kernel.

## License

MIT — see [LICENSE](LICENSE). The mirrored kernel packages remain under their own licenses (Linux kernel, GPL-2.0).
