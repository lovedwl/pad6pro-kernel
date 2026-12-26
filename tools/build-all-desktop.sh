#!/bin/bash
# One-command full Route A desktop build for Xiaomi Pad 6 Pro (liuqin / SM8475).
#
# Builds Image + ABL-safe DTB + all required in-tree .ko + techpack/audio +
# techpack/wlan/qcacld-3.0 + techpack/camera + static hsh + boot-desktop.img
# using the REAL current git HEAD KERNELRELEASE (never overrides KERNELRELEASE).
#
# Usage:
#   ./tools/build-all-desktop.sh [out.img]
#
# Optional skip flags (only safe when kernel.release / vermagic did NOT change):
#   SKIP_KERNEL=1   skip Image rebuild (still rebuilds DTB via build-boot.sh)
#   SKIP_INTREE=1   skip in-tree .ko targets
#   SKIP_AUDIO=1    skip techpack/audio
#   SKIP_WLAN=1     skip techpack/wlan/qcacld-3.0
#   SKIP_CAMERA=1   skip techpack/camera
#   SKIP_VIDEO=1    skip techpack/video
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC=$ROOT/src/ack-6.12
OUT=$ROOT/out/ack-6.12
RD=$ROOT/tmpdev/desktop-ramdisk
OUT_IMG="${1:-$ROOT/tmpdev/boot-desktop.img}"
JOBS="${JOBS:-$(nproc)}"

# Strip AppImage environment variables before invoking GNU make.
unset APPIMAGE APPDIR ARGV0 OWD LD_LIBRARY_PATH MAKEFLAGS || true

KMAKE=(
	env ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
	/usr/bin/make MAKE=/usr/bin/make
	-C "$SRC" O="$OUT" CC=aarch64-linux-gnu-gcc "-j$JOBS"
)

echo "==> [1/6] Building kernel Image + ABL-safe DTB (real HEAD vermagic)"
CFG_SHA_FILE="$OUT/.last-full-build-config.sha256"
CUR_CFG_SHA=$(sha256sum "$OUT/.config" | awk '{print $1}')
ANY_SKIP=0
for v in "${SKIP_KERNEL:-0}" "${SKIP_INTREE:-0}" "${SKIP_AUDIO:-0}" "${SKIP_WLAN:-0}" "${SKIP_CAMERA:-0}" "${SKIP_VIDEO:-0}" "${SKIP_EVA:-0}"; do
	[ "$v" = "1" ] && ANY_SKIP=1
done
if [ "$ANY_SKIP" = "1" ]; then
	if [ ! -f "$CFG_SHA_FILE" ] || [ "$(cat "$CFG_SHA_FILE")" != "$CUR_CFG_SHA" ]; then
		echo "ERROR: .config changed since last full build (or no full-build stamp)." >&2
		echo "       Refusing SKIP_*=1; run a full build without SKIP_*." >&2
		exit 1
	fi
fi
SKIP_KERNEL="${SKIP_KERNEL:-0}" "$ROOT/tools/build-boot.sh"

REL=$(cat "$OUT/include/config/kernel.release")
echo "==> Active kernel release: $REL"

if [ "${SKIP_INTREE:-0}" != "1" ]; then
	echo "==> [2/6] Building in-tree kernel modules + refreshing Module.symvers"
	"${KMAKE[@]}" modules
fi

if [ "${SKIP_AUDIO:-0}" != "1" ]; then
	echo "==> [3/6] Building techpack/audio (AudioReach + 4x CS35L41)"
	"${KMAKE[@]}" \
		M="$SRC/techpack/audio" \
		AUDIO_ROOT="$SRC/techpack/audio" \
		KERNEL_SRC="$SRC" \
		MODNAME=audio_dlkm \
		CONFIG_SND_SOC_WAIPIO=m \
		modules
fi

if [ "${SKIP_WLAN:-0}" != "1" ]; then
	echo "==> [4/6] Building techpack/wlan/qcacld-3.0 (QCA6490)"
	"${KMAKE[@]}" \
		M="$SRC/techpack/wlan/qcacld-3.0" \
		WLAN_ROOT="$SRC/techpack/wlan/qcacld-3.0" \
		MODNAME=qca_cld3_qca6490 \
		DYNAMIC_SINGLE_CHIP=qca6490 \
		WLAN_CTRL_NAME=wlan \
		CONFIG_QCA_CLD_WLAN_PROFILE=qca6490 \
		CONFIG_QCA_CLD_WLAN=m \
		modules
fi

if [ "${SKIP_CAMERA:-0}" != "1" ]; then
	echo "==> [5/6] Building techpack/camera (Spectra Titan 680)"
	"${KMAKE[@]}" \
		M="$SRC/techpack/camera" \
		CAMERA_KERNEL_ROOT="$SRC/techpack/camera" \
		KERNEL_ROOT="$SRC" \
		MODNAME=camera \
		modules
fi

if [ "${SKIP_VIDEO:-0}" != "1" ]; then
	echo "==> [5b/6] Building techpack/video (msm_video IRIS2)"
	"${KMAKE[@]}" \
		M="$SRC/techpack/video" \
		VIDEO_ROOT="$SRC/techpack/video" \
		KERNEL_SRC="$SRC" \
		modules
fi

if [ "${SKIP_EVA:-0}" != "1" ]; then
	echo "==> [5c/6] Building techpack/eva (msm-eva CVP/EVA)"
	"${KMAKE[@]}" \
		M="$SRC/techpack/eva" \
		EVA_ROOT="$SRC/techpack/eva" \
		CONFIG_ARCH_WAIPIO=y \
		modules
fi

echo "==> [6/6] Rebuilding static hsh (if needed) + packing desktop boot image"
if [ ! -x "$RD/hsh" ] || [ "$RD/host/hsh.c" -nt "$RD/hsh" ]; then
	echo "    Compiling $RD/host/hsh.c -> $RD/hsh"
	aarch64-linux-gnu-gcc -static -O2 -o "$RD/hsh" "$RD/host/hsh.c"
fi

"$ROOT/tools/build-desktop-boot.sh" "$OUT_IMG"
if [ "$ANY_SKIP" = "0" ]; then
	echo "$CUR_CFG_SHA" > "$CFG_SHA_FILE"
fi
echo "==> DONE: $OUT_IMG (kernel release $REL)"
