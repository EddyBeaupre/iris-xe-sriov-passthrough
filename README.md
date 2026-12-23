# Windows 11 with a slice of the Intel Iris Xe graphics (i5-1250P), on Proxmox

This guide gives a **Windows 11 virtual machine** real graphics acceleration from the **Intel Iris Xe** built into a 12th Gen Core processor, on Proxmox VE. It starts from an empty system disk.

The graphics chip is split into 7 slices (**SR-IOV**). The VM gets one slice, and Proxmox keeps the chip itself.

Follow the steps in order and do not skip the **Checkpoint** at the end of each one.

**Already have Proxmox and a Windows VM?** Check the BIOS in [step 1](#step-1--set-up-the-bios), then go to [step 3](#step-3--install-the-graphics-module).

## Is this guide for you?

| | |
|---|---|
| ✅ Mini PC with an **i5-1250P** and Iris Xe `8086:46a6` (board `CW-RPLPT-4LC-V01`) | Tested on two identical machines |
| ❓ Other 12th Gen processors with Iris Xe | Probably similar, not tested |
| ❌ You want the Windows picture on the machine's own HDMI port | A slice has no video output. Use the Proxmox console or a remote desktop |

Good to know before you start:

- **The graphics module is experimental** and comes from a [community project](https://github.com/strongtz/i915-sriov-dkms), not from Proxmox or Intel. It must be rebuilt for each new kernel.
- **Hyper-V, WSL2 and Core isolation will not work in this VM.** The Intel driver fails when they are active.
- **The VM can no longer be live-migrated**, and only starts on a host prepared with this guide.

## The steps

| Step | What you do | Where |
|---|---|---|
| [1](#step-1--set-up-the-bios) | Set up the BIOS | The machine |
| [2](#step-2--install-proxmox) | Install Proxmox | The machine, then browser |
| [3](#step-3--install-the-graphics-module) | Install the graphics module | Proxmox shell |
| [4](#step-4--add-the-boot-options) | Add the boot options | Proxmox shell |
| [5](#step-5--split-the-graphics-at-each-start) | Split the graphics at each start | Proxmox shell |
| [6](#step-6--create-the-vm-and-install-windows-11) | Create the VM and install Windows 11 | Browser |
| [7](#step-7--give-a-slice-to-windows) | Give a slice to Windows | Proxmox shell |
| [8](#step-8--install-the-intel-driver) | Install the Intel driver | Windows |
| [9](#step-9--final-test) | Final test | Windows, then browser |

Then: [Jellyfin](#optional--hardware-transcoding-in-jellyfin) · [Everyday rules](#everyday-rules) · [If something goes wrong](#if-something-goes-wrong) · [Undo everything](#undo-everything)

### Words you will see

| Word | Meaning |
|---|---|
| **Host** | The machine itself, running Proxmox |
| **VM** | A virtual machine: here, your Windows 11 |
| **Slice** (or VF) | A share of the graphics chip that a VM can use |
| **Code 43** | The Windows error meaning "this device failed to start" |

---

## Step 1 · Set up the BIOS

Enter the BIOS when the machine starts (usually with **Del**) and check these settings. Names and menus vary.

| Setting | Value |
|---|---|
| **Intel Virtualization Technology** (VT-x) | Enabled |
| **VT-d** | Enabled |
| **Secure Boot** | Disabled: it would block the module, which is not signed |

## Step 2 · Install Proxmox

> ⚠️ **The disk you choose in the installer is completely erased.**

1. Download the [Proxmox VE ISO](https://www.proxmox.com/en/downloads) and write it to a USB stick with [balenaEtcher](https://etcher.balena.io).
2. Start the machine from the stick and choose **Install Proxmox VE (Graphical)**.
3. Keep the default file system, **ext4**. This guide assumes that choice.
4. Choose a strong password and an IP address that nothing else uses. **Write it down.**
5. From another computer, open `https://YOUR-IP:8006` and log in as `root`. The certificate warning is expected.
6. Click your server's name, then **Updates > Repositories**. Disable each line that contains `enterprise`, then **Add** the **No-Subscription** repository.
7. Go to **Updates**, click **Refresh**, then **Upgrade**. When it is finished, click **Reboot**.

**✔ Checkpoint:** after the restart, you can log in from your other computer.

## Step 3 · Install the graphics module

The driver included in Proxmox can create slices, but Windows then shows Code 43. This module does not have that problem.

**How to type commands:** click your server's name in the left column, then **Shell**. Paste each block and press Enter.

### 3.1 Check the graphics chip

```bash
lspci -nn -s 00:02.0
uname -r
```

The first line should contain `[8086:46a6]`. The second is your kernel version; this guide was tested with `7.0.14-36-pve`.

### 3.2 Get this repository

At the top of this GitHub page, click **Code** and copy the HTTPS address. Then, using that address:

```bash
apt update && apt install -y git
git clone PASTE-THE-ADDRESS-HERE /root/iris-xe
cd /root/iris-xe
```

> All the following commands run from this folder. If you open a new shell, type `cd /root/iris-xe` first.

### 3.3 Install the build tools

```bash
apt install -y --no-install-recommends dkms build-essential \
  proxmox-headers-$(uname -r) proxmox-default-headers
```

`proxmox-default-headers` matters: it lets the module rebuild itself when Proxmox installs a new kernel.

### 3.4 Install the module

```bash
V=2026.11.26
wget https://github.com/strongtz/i915-sriov-dkms/releases/download/$V/i915-sriov-dkms_${V}_amd64.deb
echo "42ede90b40f9c1526f69ef09d067af727a7cf748f98c02642dfcbb237139d58b  i915-sriov-dkms_${V}_amd64.deb" | sha256sum -c
```

The answer must end with `OK`. Then:

```bash
apt install -y --no-install-recommends ./i915-sriov-dkms_${V}_amd64.deb
dkms status
```

The build takes a few minutes. Nothing changes until the next restart.

**✔ Checkpoint:** `dkms status` shows `i915-sriov-dkms/2026.11.26`, **your kernel version**, and `installed`. If not, do not go further.

## Step 4 · Add the boot options

```bash
cp -n /etc/default/grub /root/grub.bak
nano /etc/default/grub
```

With the arrow keys, go to the line that starts with `GRUB_CMDLINE_LINUX_DEFAULT` and make it read, on a single line:

```
GRUB_CMDLINE_LINUX_DEFAULT="quiet intel_iommu=on i915.enable_guc=3 i915.max_vfs=7 i915.xelp_enable_ccs=1 module_blacklist=xe"
```

If your line already contained other options, keep them. Save with **Ctrl+O** then **Enter**, quit with **Ctrl+X**, then apply:

```bash
update-grub
```

> **Installed Proxmox on ZFS?** Your machine may not use GRUB. See [Boot loader](docs/details.md#boot-loader).

## Step 5 · Split the graphics at each start

This small service creates the 7 slices before Proxmox starts the VMs.

```bash
install -m 755 scripts/igpu-vf /usr/local/sbin/igpu-vf
install -m 644 systemd/igpu-vf.service /etc/systemd/system/igpu-vf.service
systemctl daemon-reload
systemctl enable igpu-vf.service
reboot
```

**✔ Checkpoint:** wait for the restart, open the **Shell** again, then:

```bash
cd /root/iris-xe
bash scripts/check-host.sh
```

It must end with `No problem found.` An `[INFO]` line about another kernel is normal: the module is only built for the kernels whose headers are installed.

## Step 6 · Create the VM and install Windows 11

Windows is installed **without** the graphics slice first.

### 6.1 Send two ISO files to Proxmox

Download the [Windows 11 ISO](https://www.microsoft.com/software-download/windows11) and [virtio-win.iso](https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso). In Proxmox, open **local > ISO Images > Upload** and send both.

### 6.2 Create the VM

Click **Create VM**. Leave everything not listed here at its default value.

| Tab | Setting |
|---|---|
| **General** | VM ID: `100`. Name: `windows11` |
| **OS** | Your Windows ISO. Type: **Microsoft Windows**. Version: **11/2022/2025**. Tick **Add additional drive for VirtIO drivers** and choose `virtio-win.iso` |
| **System** | Machine: **q35**. BIOS: **OVMF (UEFI)**. EFI Storage and TPM Storage: **local-lvm**. TPM version: **v2.0**. SCSI Controller: **VirtIO SCSI single**. Tick **Qemu Agent** |
| **Disks** | Bus: **SCSI**. Size: `64` or more. Tick **Discard** |
| **CPU** | Cores: `4` or more. Type: **host** |
| **Memory** | `8192`. **This memory is fully reserved while the VM runs**: leave at least 4 GB for Proxmox |
| **Network** | Model: **VirtIO (paravirtualized)** |

If your VM ID is not `100`, replace `100` in all the commands that follow.

### 6.3 Install Windows

1. Select the VM, open **Console**, and click **Start**. Press a key when asked to boot from the CD.
2. When the installer shows an empty list of disks, click **Load driver** and choose `vioscsi\w11\amd64` on the VirtIO CD.
3. Load the network driver the same way: `NetKVM\w11\amd64`.
4. Select the disk and finish the installation.
5. In Windows, open the VirtIO CD and run **`virtio-win-guest-tools.exe`**, then restart Windows.

**✔ Checkpoint:** in Proxmox, the VM's **Summary** page shows an IP address.

## Step 7 · Give a slice to Windows

### 7.1 Prepare Windows

- **BitLocker:** these changes could make Windows ask for a recovery key. In **Terminal (Admin)**, type `manage-bde -status C:`. If it says **Protection On**, note your key with `manage-bde -protectors -get C:`, then run `manage-bde -protectors -disable C: -RebootCount 0`.
- **Backup:** shut down Windows, then in Proxmox select the VM and choose **Backup > Backup now**.

### 7.2 Attach the slice

With the VM **shut down**, in the Proxmox **Shell**:

```bash
qm set 100 --cpu host,flags=-nested-virt
qm set 100 --hostpci0 0000:00:02.1,pcie=1
bash scripts/check-host.sh 100
```

- `-nested-virt` is **required**. With plain `host`, Windows turned on its own virtualization, and the result was Code 43.
- No ROM file is needed, and Secure Boot can stay on in the VM.

> ⚠️ **Never attach `00:02.0`.** That is the chip itself, not a slice. The slices are `00:02.1` to `00:02.7`.

**✔ Checkpoint:** the script ends with `No problem found.` Start the VM: Windows opens in the browser **Console**.

## Step 8 · Install the Intel driver

Until this step, Device Manager may show a *Microsoft Basic Display Adapter* with a warning sign. This is normal.

**The easy way:** open **Settings > Windows Update** and check for updates. The Intel driver may be under **Advanced options > Optional updates**.

**Or from Intel:** download the Intel Arc & Iris Xe Graphics driver from [Intel's site](https://www.intel.com/content/www/us/en/download-center/home.html) and run it.

Then restart Windows.

| Driver version | Source | Result |
|---|---|---|
| 32.0.101.6737 | Intel | Works |
| 32.0.101.7088 | Windows Update | Works |
| 32.0.101.7095 | Intel | Works |

**✔ Checkpoint:** **Device Manager > Display adapters** shows **Intel(R) Iris(R) Xe Graphics** without a warning sign. A second adapter is also listed: it is the browser console. Keep it, it is your safety net.

## Step 9 · Final test

1. In Windows, open this GitHub page, click **Code > Download ZIP**, and extract it.
2. Open the `windows` folder, right-click an empty area, choose **Open in Terminal**, and type:

   ```powershell
   powershell -ExecutionPolicy Bypass -File test-igpu.ps1
   ```

   You should see these results. The time per image will vary:

   ```
   Intel(R) Iris(R) Xe Graphics  driver 32.0.101.7095  code 0
   Virtualization-based security: 0 (must be 0)
   1080p rendering: 500/500 exact images, 2.8 ms/image, device state 0
   ```

   If the security line shows an access error, run the test in **Terminal (Admin)**.

3. Restart Windows and check that the Iris Xe comes back without an error.
4. **Reboot the host** and check again. This proves that the slices are created before the VM starts.

**🎉 All good? You are done.** If you paused BitLocker, run `manage-bde -protectors -enable C:`. To start the VM with the host, set **Options > Start at boot** to *Yes*.

---

## Optional · Hardware transcoding in Jellyfin

If Jellyfin runs in this VM, open **Dashboard > Playback > Transcoding** and set:

| Setting | Value |
|---|---|
| Hardware acceleration | **Intel QuickSync (QSV)** |
| Hardware decoding | H264, HEVC, HEVC 10-bit, VC1, VP9, AV1 |
| Hardware encoding | Enabled |
| Intel Low-Power encoders | Disabled (not tested) |
| AV1 encoding | Disabled: this chip cannot do it |

The graphics chip only works when Jellyfin has to convert a video. To see it, lower the quality during playback and watch **Task Manager > Performance**. [What was tested](docs/details.md#what-was-tested).

## Everyday rules

- **After a Proxmox update that brings a new kernel, before you reboot:** run `dkms status`. The new kernel must be listed as `installed`. If it is not, do not reboot into it. See [Kernel updates](docs/details.md#kernel-updates).
- **Do not change the CPU type** of the VM, and do not turn on Hyper-V, WSL2 or Core isolation.
- **Do not start the VM on a host that is not prepared.** In a cluster, moving it means repeating steps 1 to 5 there first.
- **One slice per VM.** For a second VM, use `00:02.2`, and so on. Running several at once was not tested.

## If something goes wrong

Start with `bash scripts/check-host.sh 100` in the Proxmox shell. It points to the step to redo.

| What you see | What to do |
|---|---|
| **Code 43** | Run `test-igpu.ps1`. If the security value is not 0, redo step 7.2, then fully shut down and start the VM. If it is 0, run `check-host.sh`: all five boot options must be active |
| **No slice exists** | Run `journalctl -b -u igpu-vf`. Usually the module is missing for the running kernel: check `dkms status` |
| **The VM does not start, "no such device"** | The slices do not exist or are not free. Run `check-host.sh` |
| **It broke after an update** | The host probably started a new kernel without the module. See [Kernel updates](docs/details.md#kernel-updates) |
| **A program uses the wrong adapter** | In Windows, **Settings > System > Display > Graphics**: add the program and choose the Intel adapter |
| **The host does not start correctly** | In the boot menu, press `e`, remove the `i915` options from the line that starts with `linux`, add `module_blacklist=i915`, and press **Ctrl+X**. This applies to that start only (not tested) |

## Undo everything

These steps were not tested.

1. **VM**, shut down: `qm set 100 --delete hostpci0`
2. **Host:**

   ```bash
   systemctl disable igpu-vf.service
   rm /etc/systemd/system/igpu-vf.service /usr/local/sbin/igpu-vf
   apt purge i915-sriov-dkms
   cp /root/grub.bak /etc/default/grub
   update-grub
   reboot
   ```

## Going further

[docs/details.md](docs/details.md) explains why each setting exists, what was tried without success, and what was tested.

| File | Purpose |
|---|---|
| `scripts/check-host.sh` | Checks your progress, changes nothing |
| `scripts/igpu-vf` | Step 5, creates the slices |
| `systemd/igpu-vf.service` | Step 5, runs `igpu-vf` at each start |
| `windows/test-igpu.ps1` | Step 9, tests the graphics in Windows |
| `examples/` | Boot options and a reference VM configuration |

## Credits and license

This guide relies on [strongtz/i915-sriov-dkms](https://github.com/strongtz/i915-sriov-dkms) and its contributors. The module is downloaded from there and is not included here.

[MIT License](LICENSE) for the files in this repository. Provided without warranty.
