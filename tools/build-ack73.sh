#!/bin/bash
# Offline build script for the ACK 7.3 rebase workspace.
#
# Builds:
#   - out/ack-7.3/arch/arm64/boot/Image
#   - out/ack-7.3/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dtb
#   - all in-tree modules
#   - external techpack modules: camera, video, WLAN (qca6490), audio
#   - ABL-safe DTB under tmpdev/ack7.3/
#
# This script NEVER runs fastboot, flashes, or boots anything.
#
# Optional skip flags:
#   SKIP_KERNEL=1  skip Image + DTB build (still exports ABL-safe DTB)
#   SKIP_MODULES=1 skip in-tree modules
#   SKIP_AUDIO=1   skip techpack/audio
#   SKIP_WLAN=1    skip techpack/wlan/qcacld-3.0
#   SKIP_CAMERA=1  skip techpack/camera
#   SKIP_VIDEO=1   skip techpack/video
set -euo pipefail

ROOT="${ROOT:-$(cd "$(dirname "$0")/.." ROOT=$WORKSPACEROOT=$WORKSPACE pwd)}"
SRC=$ROOT/src/ack-7.3
OUT=$ROOT/out/ack-7.3
CFG=$OUT/.config
TMP=$ROOT/tmpdev
PACKDIR="$TMP/ack7.3"
JOBS="${JOBS:-$(nproc)}"

unset APPIMAGE APPDIR ARGV0 OWD LD_LIBRARY_PATH MAKEFLAGS || true

[ -f "$CFG" ] || {
	echo "ERROR: $CFG missing; restore from notes/routeA-ack7.3.config" >&2
	exit 1
}

check_y() {
	if ! grep -qx "CONFIG_${1}=y" "$CFG"; then
		echo "ERROR: ACK 7.3 .config invariant violated: CONFIG_${1} must be =y" >&2
		exit 1
	fi
}

check_n() {
	if grep -qx "CONFIG_${1}=[ym]" "$CFG"; then
		echo "ERROR: ACK 7.3 .config invariant violated: CONFIG_${1} must be disabled" >&2
		exit 1
	fi
}

echo "==> Checking ACK 7.3 Route-A .config invariants"
WANT_VA="${ALLOW_VA39:+39}"
WANT_VA="${WANT_VA:-48}"
if ! grep -qx "CONFIG_ARM64_VA_BITS=${WANT_VA}" "$CFG"; then
	echo "ERROR: CONFIG_ARM64_VA_BITS must be ${WANT_VA} (set ALLOW_VA39=1 for hyperos3-last-39bit)" >&2
	exit 1
fi
for sym in \
	ARM_SMMU ARM_SMMU_QCOM \
	QCOM_RPMH QCOM_RPMHPD QCOM_CLK_RPMH REGULATOR_QCOM_RPMH \
	SM_GCC_8450 PINCTRL_SM8450 PINCTRL_SM8475 \
	SPMI_MSM_PMIC_ARB MFD_SPMI_PMIC PINCTRL_QCOM_SPMI_PMIC \
	QCOM_GENI_SE I2C_QCOM_GENI QCOM_GPI_DMA \
	INTERCONNECT_QCOM_SM8450 \
	PHY_QCOM_QMP_UFS PHY_SNPS_EUSB2 PHY_QCOM_I2C_EUSB2_REPEATER \
	SCSI_UFS_QCOM USB_DWC3_QCOM USB_CONFIGFS_NCM \
	PSTORE_RAM PSTORE_CONSOLE SERIAL_EARLYCON_SIMPLEFB \
	ANDROID_BINDER_IPC ANDROID_BINDERFS EROFS_FS_ZIP_ZSTD \
	CPUSETS_V1 MEMCG_V1 COMPAT NVMEM_SPMI_SDAM NVMEM_REBOOT_MODE \
	QCOM_TZMEM_MODE_SHMBRIDGE QSEECOM QCOM_MEM_BUF_STUB \
	HWSPINLOCK_QCOM MSM_QMP MSM_TMECOM_QMP QTI_HW_KEY_MANAGER QTI_CRYPTO_COMMON \
	INPUT_PM8941_PWRKEY POWER_RESET_QCOM_PON MSM_BT_POWER \
	QCOM_KGSL_IOCOHERENCY_DEFAULT LRU_GEN LRU_GEN_ENABLED QCOM_STATS \
	ASHMEM ASHMEM_C SYSCTL \
	NETFILTER_XTABLES_LEGACY IP_NF_IPTABLES_LEGACY \
	IP_NF_FILTER IP_NF_NAT IP_NF_MANGLE IP_NF_RAW \
	IP6_NF_IPTABLES_LEGACY IP6_NF_FILTER; do
	check_y "$sym"
done
for sym in \
	KASAN UBSAN_TRAP \
	REGULATOR_QCOM_RPMH_VENDOR REGULATOR_PROXY_CONSUMER \
	I2C_EUSB2_REPEATER USB_MSM_EUSB2_PHY USB_DUMMY_HCD QCOM_GH_WDT \
	QCOM_TZMEM_MODE_GENERIC DMABUF_HEAPS_DEFERRED_FREE GPIO_SHARED \
	LOCKUP_DETECTOR SOFTLOCKUP_DETECTOR \
	HARDLOCKUP_DETECTOR HARDLOCKUP_DETECTOR_BUDDY; do
	check_n "$sym"
done

KMAKE=(
	env ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
	/usr/bin/make MAKE=/usr/bin/make
	-C "$SRC" O="$OUT" CC=aarch64-linux-gnu-gcc "-j$JOBS"
)

if [ "${SKIP_KERNEL:-0}" != "1" ]; then
	echo "==> Building Image + sm8475-xiaomi-liuqin.dtb"
	"${KMAKE[@]}" Image qcom/sm8475-xiaomi-liuqin.dtb
else
	echo "==> SKIP_KERNEL=1: not rebuilding Image/DTB"
fi

if [ "${SKIP_MODULES:-0}" != "1" ]; then
	echo "==> Building in-tree modules"
	"${KMAKE[@]}" modules
fi

if [ "${SKIP_CAMERA:-0}" != "1" ]; then
	echo "==> Building techpack/camera"
	"${KMAKE[@]}" \
		M="$SRC/techpack/camera" \
		CAMERA_KERNEL_ROOT="$SRC/techpack/camera" \
		KERNEL_ROOT="$SRC" \
		MODNAME=camera \
		modules
fi

if [ "${SKIP_VIDEO:-0}" != "1" ]; then
	echo "==> Building techpack/video"
	"${KMAKE[@]}" \
		M="$SRC/techpack/video" \
		VIDEO_ROOT="$SRC/techpack/video" \
		KERNEL_SRC="$SRC" \
		modules
fi

if [ "${SKIP_EVA:-0}" != "1" ]; then
	echo "==> Building techpack/eva (msm-eva CVP/EVA)"
	"${KMAKE[@]}" \
		M="$SRC/techpack/eva" \
		EVA_ROOT="$SRC/techpack/eva" \
		CONFIG_ARCH_WAIPIO=y \
		modules
fi

if [ "${SKIP_WLAN:-0}" != "1" ]; then
	echo "==> Building techpack/wlan/qcacld-3.0 (qca6490)"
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

if [ "${SKIP_AUDIO:-0}" != "1" ]; then
	echo "==> Building techpack/audio"
	"${KMAKE[@]}" \
		M="$SRC/techpack/audio" \
		AUDIO_ROOT="$SRC/techpack/audio" \
		KERNEL_SRC="$SRC" \
		MODNAME=audio_dlkm \
		CONFIG_SND_SOC_WAIPIO=m \
		modules
fi

echo "==> Building ABL-safe ACK 7.3 DTB -> $PACKDIR"
mkdir -p "$PACKDIR"
# DTC 1.7.2 (ACK 7.3) re-emits existing __symbols__ properties as labels when
# compiling with -@, which breaks abl-symbols.py's sink-node check.  The ABL
# packaging is version-independent, so use the verified 6.12 DTC/fdtoverlay.
DTC="$ROOT/out/ack-6.12/scripts/dtc/dtc"
FD="$ROOT/out/ack-6.12/scripts/dtc/fdtoverlay"
BASE_DTB="$OUT/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dtb"

(
	cd "$TMP"
	"$DTC" -@ -I dts -O dtb -o "$PACKDIR/abl-ids.dtbo" \
		"$ROOT/src/device/device/liuqin-abl-boot-overlay.dts" 2>&1 | grep -v Warning || true
	# ACK 7.3: dwc3@a600000 exposes native a600000.dwc3 for init.target.rc,
	# PSCI cpuidle is verified clean (drop cpuidle.off=1), and keep
	# selinux_permissive_kernel=1 ready for Enforcing transition.
	sed -e 's/ cpuidle\.off=1//' \
	    -e 's/ pd_ignore_unused//' \
	    -e 's/ clk_ignore_unused//' \
	    -e 's/panic=10/panic=10 mem_sleep_default=s2idle/' \
	    -e 's/selinux_force_permissive=1/selinux_force_permissive=1 selinux_permissive_kernel=1/' \
		"$TMP/routeA-bootargs-overlay.dts" > "$PACKDIR/routeA-bootargs-ack73.dts"
	"$DTC" -@ -I dts -O dtb -o "$PACKDIR/routeA-bootargs.dtbo" \
		"$PACKDIR/routeA-bootargs-ack73.dts" 2>&1 | grep -v Warning || true
	"$FD" -i "$BASE_DTB" -o "$PACKDIR/boot-ack73-routeA.dtb" \
		"$PACKDIR/abl-ids.dtbo" "$PACKDIR/routeA-bootargs.dtbo"
	python3 "$ROOT/src/device/tools/lib/abl-dtb-ids.py" \
		--boot-dtb "$PACKDIR/boot-ack73-routeA.dtb" \
		--stock-dtb stock/dtbs/dtb-02.dtb \
		--output "$PACKDIR/boot-ack73-routeA.ids.dtb" \
		--dtc "$DTC" >/dev/null

	sym_args=()
	for b in stock/dtbs/*.dtb; do
		sym_args+=(--symbols-from-dtb "$b")
	done
	python3 "$ROOT/src/device/tools/lib/abl-symbols.py" \
		--boot-dtb "$PACKDIR/boot-ack73-routeA.ids.dtb" \
		--overlay-dir stock/dtbo \
		"${sym_args[@]}" \
		--output "$PACKDIR/boot-ack73-routeA.sym.dtb" \
		--dtc "$DTC" \
		--sink-phandle | tail -n 3
)

echo "==> ACK 7.3 offline build complete:"
ls -lh "$OUT/arch/arm64/boot/Image" "$BASE_DTB" \
	"$PACKDIR/boot-ack73-routeA.sym.dtb"
