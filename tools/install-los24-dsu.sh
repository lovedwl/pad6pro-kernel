#!/bin/bash
# Safe one-shot DSU installer & launcher for LineageOS 24 on Xiaomi Pad 6 Pro (liuqin).
#
# Why this script exists:
#   Passing KEY_ENABLE_WHEN_COMPLETED=true causes HyperOS 3 to persistently enable
#   the DSU and auto-reboot into stock 5.10 kernel against Android 17 DSU (stuck boot).
#   Instead, we always install with KEY_ENABLE_WHEN_COMPLETED=false, then enable with
#   `gsi_tool enable -s` (single-boot / one-shot) and immediately `fastboot boot`
#   ACK 7.3 `boot-los24-native.img`. Any subsequent reboot automatically falls back
#   cleanly to HyperOS 3.
set -euo pipefail

SERIAL="${SERIAL:-<DEVICE_SERIAL>}"
DSU_ZIP="${1:-$LINEAGE24_ROOT/out/dsu-v15/lineage24-liuqin-dsu.zip}"
BOOT_IMG="${2:-$PAD6PRO_ROOT/tmpdev/ack7.3/boot-los24-native.img}"
USERDATA_BYTES="${USERDATA_BYTES:-8589934592}"
ON_DEV="/storage/emulated/0/Download/lineage24-liuqin-dsu.zip"

[ -f "$DSU_ZIP" ] || { echo "ERROR: DSU zip missing: $DSU_ZIP" >&2; exit 1; }
[ -f "$BOOT_IMG" ] || { echo "ERROR: boot img missing: $BOOT_IMG" >&2; exit 1; }

echo "==> 1. Push $(basename "$DSU_ZIP") -> $ON_DEV"
adb -s "$SERIAL" shell "rm -f $ON_DEV"
adb -s "$SERIAL" push "$DSU_ZIP" "$ON_DEV"

echo "==> 2. Wipe old DSU & install with KEY_ENABLE_WHEN_COMPLETED=false (no auto-reboot!)"
adb -s "$SERIAL" shell "gsi_tool wipe || true"
adb -s "$SERIAL" shell "am start-activity \
  -n com.android.dynsystem/com.android.dynsystem.VerificationActivity \
  -a android.os.image.action.START_INSTALL \
  -d file://$ON_DEV \
  --el KEY_USERDATA_SIZE $USERDATA_BYTES \
  --ez KEY_ENABLE_WHEN_COMPLETED false"

echo "==> 3. Wait for DSU installation to complete..."
for i in $(seq 1 120); do
  if adb -s "$SERIAL" shell "gsi_tool status" | grep -q "installed"; then
    echo "DSU installed at t=${i}s"
    break
  fi
  sleep 1
done

echo "==> 4. Enable DSU in ONE-SHOT mode (gsi_tool enable -s) & fastboot boot ACK 7.3"
adb -s "$SERIAL" shell "gsi_tool enable -s && gsi_tool status"
adb -s "$SERIAL" reboot bootloader
for i in $(seq 1 30); do
  if fastboot devices | grep -q "$SERIAL"; then break; fi
  sleep 1
done
fastboot -s "$SERIAL" boot "$BOOT_IMG"
echo "==> Done! One-shot DSU booting ACK 7.3; any future normal reboot returns cleanly to HyperOS 3."
