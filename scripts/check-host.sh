#!/bin/bash
# Checks each host-side step of the guide. Read-only: it changes nothing.
# Usage (as root on the Proxmox host): bash scripts/check-host.sh [VMID]

PF=0000:00:02.0
D=/sys/bus/pci/devices/$PF
bad=0

ok()   { echo "  [ OK ] $*"; }
fail() { echo "  [FAIL] $*"; bad=1; }
info() { echo "  [INFO] $*"; }

[ "$(id -u)" = 0 ] || { echo "Run this script as root."; exit 1; }

echo "Step 1 - Machine and BIOS"
id=$(cat $D/vendor 2>/dev/null)
if [ "$id" != 0x8086 ]; then
    fail "No Intel graphics at $PF. This guide does not apply to this machine."
    exit 1
fi
dev=$(cat $D/device)
if [ "$dev" = 0x46a6 ]; then ok "Iris Xe 8086:46a6 found"; else info "Intel graphics 8086:${dev#0x} found: not the tested model (46a6)"; fi
if grep -qw vmx /proc/cpuinfo; then ok "CPU virtualization (VT-x) is on"; else fail "VT-x is off: enable it in the BIOS"; fi
if [ -n "$(ls -A /sys/kernel/iommu_groups 2>/dev/null)" ]; then ok "IOMMU (VT-d) is on"; else fail "IOMMU is off: enable VT-d in the BIOS, then check intel_iommu=on"; fi
if mokutil --sb-state 2>/dev/null | grep -q 'SecureBoot enabled'; then fail "Secure Boot is on for the host: it blocks the unsigned module"; else ok "Secure Boot is off for the host"; fi

echo "Step 3 - Module"
for v in /lib/modules/*-pve; do
    k=${v##*/}
    [ -e "/boot/vmlinuz-$k" ] || continue
    if dkms status -k "$k" 2>/dev/null | grep -q '^i915-sriov-dkms.*installed'; then ok "module built for kernel $k"
    elif [ "$k" = "$(uname -r)" ]; then fail "module not built for the running kernel $k"
    else info "module not built for kernel $k: do not boot it, or build the module first"; fi
done

echo "Step 4 - Boot options"
for o in intel_iommu=on i915.enable_guc=3 i915.max_vfs=7 i915.xelp_enable_ccs=1 module_blacklist=xe; do
    if grep -qwF -- "$o" /proc/cmdline; then ok "$o is active"; else fail "$o is not active: redo step 4, then reboot"; fi
done

echo "Step 5 - Slices"
if systemctl is-enabled -q igpu-vf.service 2>/dev/null; then ok "igpu-vf.service is enabled"; else fail "igpu-vf.service is not enabled"; fi
drv=none; [ -e $D/driver ] && drv=$(basename "$(readlink -f $D/driver)")
if [ "$drv" = i915 ]; then ok "the host uses i915"; else fail "the host uses '$drv' instead of i915"; fi
n=$(cat $D/sriov_numvfs 2>/dev/null || echo 0)
if [ "$n" -gt 0 ]; then ok "$n slices exist"; else fail "no slice exists: journalctl -b -u igpu-vf"; fi

if [ -n "$1" ]; then
    echo "Step 7 - VM $1"
    if ! conf=$(qm config "$1" 2>/dev/null); then fail "VM $1 does not exist on this host"
    else
        if grep -qE '^cpu: host,.*-nested-virt' <<<"$conf"; then ok "CPU is host without nested virtualization"; else fail "CPU must be host,flags=-nested-virt"; fi
        if grep -qE '^hostpci[0-9]+:.*00:02\.[1-7]' <<<"$conf"; then ok "a slice is attached"; else fail "no slice (00:02.1 to 00:02.7) is attached"; fi
        if grep -qE '^hostpci[0-9]+:.*00:02(\.0)?(,|$)' <<<"$conf"; then fail "00:02.0 is attached: never give it to a VM"; fi
    fi
fi

echo
if [ "$bad" = 0 ]; then echo "No problem found."; else echo "Fix the [FAIL] lines before you continue."; fi
exit "$bad"
