# Xiaomi AX3000T ImmortalWrt builder

Builds an official ImmortalWrt release image for one Xiaomi Mi Router AX3000T (the travel
router) with the [ImageBuilder](https://openwrt.org/docs/guide-user/additional-software/imagebuilder),
with the router's own package set baked in, so a fresh flash comes up with
[sonikki](https://github.com/seiry/OpenWrt-sonikki) (Nikki with the Concord core) and
travelmate already installed.

Run it from the Actions tab (`Build image` → `Run workflow`, optionally with another
release version). It also runs on every push that changes the build inputs, and weekly
so the image picks up package updates within the release. Each image whose packages or
`files/` differ from every earlier one becomes a GitHub release tagged
`<version>-<fingerprint>` (the fingerprint hashes the manifest and the `files/` tree), so a
weekly run with nothing new publishes nothing. Manual runs can turn `release` off for tests;
every run also keeps a workflow artifact for 30 days.

Every run rewrites the line below and commits it. That commit is what keeps GitHub from
disabling the weekly schedule after 60 days without activity.

<!-- last-run -->
Last run: success, ImmortalWrt 25.12.2, [run #6](https://github.com/seiry/ax3000t-immortalwrt-builder/actions/runs/50698646483) (schedule) at 2026-12-21 00:08 UTC
<!-- /last-run -->

## The router

| | |
| --- | --- |
| Address | `192.168.10.1` on its LAN ports, `ssh root@192.168.10.1` (key login) |
| Board | `xiaomi,mi-router-ax3000t-ubootmod`, OpenWrt U-Boot layout, `ubi` is 112 MiB at mtd8 |
| Firmware (2026-12-16) | ImmortalWrt 25.12.1 r37978, kernel 6.12.94, mainline `mt76` Wi-Fi |
| Role | travelmate joins a hotel or phone uplink on `radio1`, sonikki proxies everything behind it |

This is the mainline ImmortalWrt tree, not hanwckf's `immortalwrt-mt798x` that the Redmi
AX6000 runs, so it shares no toolchain with that builder and needs none: the ImageBuilder
ships prebuilt packages. The `-ubootmod` profile matches the installed U-Boot; the stock
`xiaomi_mi-router-ax3000t` profile has a different flash layout and is not built here.

## What the build checks

`scripts/verify-image.sh` fails the run when:

| Check | Why |
| --- | --- |
| The image's `supported_devices` lacks `xiaomi,mi-router-ax3000t-ubootmod` | `sysupgrade -T` would refuse it without `-F` |
| A package in `config/packages.txt` is missing from the manifest, or a `-` package is present | the router would come up without sonikki, travelmate or the zh-cn UI |
| `sonikki`, `travelmate` or `kmod-tun` is missing | they arrive only as dependencies |
| `nikki`, `luci-app-nikki` or a `mihomo-*` package is present | sonikki replaces them, and mihomo alone is 57 MB |
| The sysupgrade image is over 80 MiB | the remaining 32 MiB of `ubi` is the overlay |

## Layout

| Path | What it is |
| --- | --- |
| `config/packages.txt` | Top-level packages on top of the profile defaults. |
| `config/repositories.extra`, `keys/` | The sonikki apk feed and its key, for the build. |
| `files/` | Copied into the image: the sonikki feed and key for `apk` on the router, and `sysupgrade.conf` entries that keep the run directory (`/etc/nikki/run`) and the feed keys across upgrades. |
| `scripts/patch-imagebuilder.py` | Fixes a shell syntax error in the 25.12 ImageBuilder's `rootfs.mk`. |
| `scripts/verify-image.sh` | The checks above. |

To see what the router runs on top of the profile, list the packages nothing else depends on:

```sh
ssh root@192.168.10.1 'for p in $(sed "s/[=~].*//" /etc/apk/world); do
  [ -z "$(apk info -r "$p" | grep -v -e "required by:" -e "^$")" ] && echo "$p"; done'
```

and drop the ones in the release's `profiles.json` (`default_packages` plus the profile's
`device_packages`).

## Flashing

Download the latest release, check the image against `sha256sums`, and copy it over:

```sh
scp -O immortalwrt-*-xiaomi_mi-router-ax3000t-ubootmod-squashfs-sysupgrade.itb root@192.168.10.1:/tmp/
```

On the router:

```sh
sysupgrade --create-backup /tmp/backup-$(date +%F).tar.gz   # copy this off the box
sysupgrade -T /tmp/immortalwrt-*-sysupgrade.itb
sysupgrade /tmp/immortalwrt-*-sysupgrade.itb
```

The dry run must pass without `-F`. Settings in `/etc/config` are kept, so Wi-Fi,
travelmate uplinks and the proxy profile (`/etc/nikki`) survive. Files outside the keep lists do not:
on 2026-12-16 the router carried a self-built `mihomo` (`perf-test2`) and a
`MIHOMO_PPROF=1` line in `/etc/init.d/nikki`; both were replaced with the official
packages before this builder existed, and an upgrade would have dropped them anyway.

## Verifying a download

Releases are immutable: once published, a release's tag and files can no longer be changed or
deleted ([immutable releases](https://docs.github.com/en/code-security/supply-chain-security/understanding-your-software-supply-chain/immutable-releases),
on for releases published from 2026-12-17). Every file a run publishes is also signed with this
workflow's identity through
[artifact attestations](https://docs.github.com/en/actions/concepts/security/artifact-attestations)
(Sigstore, public transparency log), so a download can be traced to the run that built it:

```sh
gh attestation verify <file> -R seiry/ax3000t-immortalwrt-builder          # built by this repo's workflow
gh release verify <tag> -R seiry/ax3000t-immortalwrt-builder               # the release is immutable and attested
gh release verify-asset <tag> <file> -R seiry/ax3000t-immortalwrt-builder  # the file belongs to that release
```
