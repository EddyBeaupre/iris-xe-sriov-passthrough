# Technical details

You do not need this page to follow the [guide](../README.md). It explains the choices and covers special cases.

- [Why it works](#why-it-works)
- [What was tried](#what-was-tried)
- [What was tested](#what-was-tested)
- [The boot options](#the-boot-options)
- [How the slices are created](#how-the-slices-are-created)
- [Kernel updates](#kernel-updates)
- [Boot loader](#boot-loader)

## Why it works

Three things were in place when the Intel driver started in Windows:

1. The **i915-sriov-dkms module** on the host, with `i915.xelp_enable_ccs=1`. This option exposes the compute engine (CCS) of the chip to the slices.
2. The **real CPU model** in the VM (`host`).
3. **No nested virtualization** (`-nested-virt`), so Windows cannot turn on virtualization-based security (VBS).

Removing any one of them brought Code 43 back, as the next table shows. The module was not tried without the CCS option, so its exact role is deduced from the failure of the built-in driver, which does not provide CCS on this chip.

## What was tried

| Host driver | VM CPU | Intel driver | Result |
|---|---|---|---|
| Built-in `xe` | All modes below, with and without a ROM file | 6737, 7088 | Code 43 |
| i915-sriov-dkms | `host` (VBS active) | 32.0.101.x | Code 43 |
| i915-sriov-dkms | `x86-64-v3` | 32.0.101.x | Code 43 |
| i915-sriov-dkms | `host,flags=-nested-virt` | 6737, 7088, 7095 | **Works** |

## What was tested

Two identical machines, one Windows VM on each.

| Item | Version |
|---|---|
| Board / BIOS | `CW-RPLPT-4LC-V01` / 5.27 (2025-03-11) |
| Processor / graphics | Core i5-1250P / Iris Xe `8086:46a6` rev 0c |
| Proxmox VE | 9.3.1, kernel 7.0.14-36-pve, GRUB, root on ext4 |
| Module | i915-sriov-dkms 2026.11.26 |
| Firmware | GuC 70.49.5, HuC 7.9.3 |
| VM 1 | Windows 11 Enterprise 26H2 (26300), Secure Boot off, 4 cores, 8 GB |
| VM 2 | Windows 11 Enterprise 22H2 (22621), Secure Boot on, 12 cores, 8 GB |

**Verified:**

- On both machines: 3D rendering with exact images, 45 seconds of continuous load, two VM restarts, and automatic return after a host reboot. No error in the host logs.
- On VM 2, with the ffmpeg supplied with Jellyfin, on short 1080p test clips: H.264 and 10-bit HEVC encoding, H.264 to H.264, and 10-bit HEVC to H.264 conversion.

**Not tested:**

- Several VMs using slices at the same time
- A kernel update with the module installed
- Use of the graphics inside an RDP session
- Days of continuous use
- 4K, HDR tone mapping, and VP9, VC1 or AV1 decoding
- Other processors, ZFS root, systemd-boot, and Windows 11 Home

**Not replayed from a blank machine:** the Proxmox and Windows installations (steps 2 and 6) follow the standard procedure.

## The boot options

| Option | Purpose |
|---|---|
| `intel_iommu=on` | Isolates devices so they can be given to a VM |
| `i915.enable_guc=3` | Loads the GuC and HuC firmware, which SR-IOV needs |
| `i915.max_vfs=7` | Allows up to 7 slices, the maximum of this chip |
| `i915.xelp_enable_ccs=1` | Exposes the compute engine. Specific to the dkms module |
| `module_blacklist=xe` | Prevents the built-in `xe` driver from taking the chip |

## How the slices are created

`igpu-vf` waits for the host driver, loads `vfio-pci`, then writes the number of slices to `sriov_numvfs`.

It sets `sriov_drivers_autoprobe` to 0 during the creation, so that the host does not start using the slices, and **back to 1 afterwards**. If it stays at 0, Proxmox cannot attach a slice and the VM fails with "No such device".

The service runs before `pve-guests.service`, which starts the VMs. To create fewer slices, change the number on the `ExecStart` line and reboot.

Each slice gets its own IOMMU group, so no ACS option is needed.

## Kernel updates

The module only works with kernels it was built for. `proxmox-default-headers` brings the headers of each new default kernel, and dkms then builds the module automatically.

A build can still fail if the new kernel is too recent for the module. After each update, **before rebooting**:

```bash
dkms status
ls /boot/vmlinuz-*
```

If the new kernel is missing from `dkms status`:

1. Try the build: `dkms autoinstall -k NEW-KERNEL-VERSION`
2. If it fails, look for a newer [module release](https://github.com/strongtz/i915-sriov-dkms/releases).
3. In the meantime, keep the kernel that works: `proxmox-boot-tool kernel pin 7.0.14-36-pve`. Undo it later with `proxmox-boot-tool kernel unpin`.

Without the module, the host itself should start, but the slices do not exist and the VM that uses one cannot start.

## Boot loader

The guide assumes GRUB. To find out what your machine uses:

```bash
efibootmgr -v | grep -i -E 'proxmox|boot manager'
```

| Result contains | Boot loader | File to edit |
|---|---|---|
| `shimx64.efi` or `grubx64.efi` | GRUB (tested) | `/etc/default/grub` |
| `systemd-bootx64.efi` | systemd-boot, common with ZFS (not tested) | `/etc/kernel/cmdline` |

With systemd-boot, add the options at the end of the single line in `/etc/kernel/cmdline`, then run `proxmox-boot-tool refresh` instead of `update-grub`.
