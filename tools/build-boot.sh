#!/bin/bash
# Canonical Route-A build & pack script for Xiaomi Pad 6 Pro (liuqin / SM8475) on ACK 6.12.
# Uses mainline sm8475-xiaomi-liuqin.dts + ABL IDs + sink-phandle to neutralize stock dtbo entry.15.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC=$ROOT/src/ack-6.12
OUT=$ROOT/out/ack-6.12
CFG=$OUT/.config
TMP=$ROOT/tmpdev
OUT_IMG="$(realpath -m "${1:-$TMP/boot-routeA.img}")"
SKIP_KERNEL="${SKIP_KERNEL:-0}"

# Strip AppImage environment variables so GNU make sub-makes run cleanly.
unset APPIMAGE APPDIR ARGV0 OWD LD_LIBRARY_PATH || true

cd "$ROOT"

check_cfg_y() {
	if ! grep -qx "CONFIG_${1}=y" "$CFG"; then
		echo "ERROR: .config invariant violated: CONFIG_${1} must be =y (restore from notes/routeA-verified.config)" >&2
		exit 1
	fi
}

check_cfg_n() {
	if grep -qx "CONFIG_${1}=[ym]" "$CFG"; then
		echo "ERROR: .config invariant violated: CONFIG_${1} must NOT be enabled (restore from notes/routeA-verified.config)" >&2
		exit 1
	fi
}

echo "==> Checking Route-A .config invariants"
if ! grep -qx "CONFIG_ARM64_VA_BITS=39" "$CFG"; then
	echo "ERROR: .config invariant violated: CONFIG_ARM64_VA_BITS must be 39 (HyperOS libutils RefBase rejects >2^39 addrs)" >&2
	exit 1
fi
for sym in \
	ARM_SMMU ARM_SMMU_QCOM \
	QCOM_RPMH QCOM_RPMHPD QCOM_CLK_RPMH REGULATOR_QCOM_RPMH \
	SM_GCC_8450 PINCTRL_SM8450 PINCTRL_SM8475 \
	SPMI_MSM_PMIC_ARB MFD_SPMI_PMIC PINCTRL_QCOM_SPMI_PMIC \
	QCOM_GENI_SE I2C_QCOM_GENI QCOM_GPI_DMA \
	INTERCONNECT_QCOM_SM8450 \
	PHY_QCOM_QMP_UFS PHY_QCOM_SNPS_EUSB2 PHY_QCOM_I2C_EUSB2_REPEATER \
	SCSI_UFS_QCOM USB_DWC3_QCOM USB_CONFIGFS_NCM \
	PSTORE_RAM PSTORE_CONSOLE SERIAL_EARLYCON_SIMPLEFB \
	ANDROID_BINDER_IPC ANDROID_BINDERFS EROFS_FS_ZIP_ZSTD \
	CPUSETS_V1 MEMCG_V1 COMPAT NVMEM_SPMI_SDAM NVMEM_REBOOT_MODE \
	QCOM_TZMEM_MODE_SHMBRIDGE QSEECOM QCOM_MEM_BUF_STUB \
	HWSPINLOCK_QCOM MSM_QMP MSM_TMECOM_QMP QTI_HW_KEY_MANAGER QTI_CRYPTO_COMMON \
	INPUT_PM8941_PWRKEY POWER_RESET_QCOM_PON \
	MSM_BT_POWER; do
	check_cfg_y "$sym"
done
for sym in \
	KASAN UBSAN_TRAP \
	REGULATOR_QCOM_RPMH_VENDOR REGULATOR_PROXY_CONSUMER \
	I2C_EUSB2_REPEATER USB_DUMMY_HCD QCOM_GH_WDT \
	QCOM_TZMEM_MODE_GENERIC DMABUF_HEAPS_DEFERRED_FREE; do
	check_cfg_n "$sym"
done
if [ "${ALLOW_LOCKUP_DETECTOR:-0}" != "1" ]; then
	for sym in \
		LOCKUP_DETECTOR SOFTLOCKUP_DETECTOR \
		HARDLOCKUP_DETECTOR HARDLOCKUP_DETECTOR_BUDDY; do
		if grep -qx "CONFIG_${sym}=[ym]" "$CFG"; then
			echo "ERROR: CONFIG_${sym} is enabled! Lockup detectors caused the 2026-12-25 unattended hard-hang (no HW WDT)." >&2
			echo "       Disable it (restore notes/routeA-verified.config), or pass ALLOW_LOCKUP_DETECTOR=1 ONLY when user is physically present." >&2
			exit 1
		fi
	done
fi

if [ "$SKIP_KERNEL" != "1" ]; then
	echo "==> Building Image + sm8475-xiaomi-liuqin.dtb"
	ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- /usr/bin/make MAKE=/usr/bin/make \
		-C "$SRC" O="$OUT" CC=aarch64-linux-gnu-gcc -j"$(nproc)" \
		Image qcom/sm8475-xiaomi-liuqin.dtb
else
	echo "==> SKIP_KERNEL=1: rebuilding sm8475-xiaomi-liuqin.dtb only"
	ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- /usr/bin/make MAKE=/usr/bin/make \
		-C "$SRC" O="$OUT" CC=aarch64-linux-gnu-gcc -j"$(nproc)" \
		qcom/sm8475-xiaomi-liuqin.dtb
fi

DTC="$OUT/scripts/dtc/dtc"
FD="$OUT/scripts/dtc/fdtoverlay"

echo "==> Building ABL-safe mainline DTB (boot-routeA.sym.dtb)"
cd "$TMP"
"$DTC" -@ -I dts -O dtb -o abl-ids.dtbo "$ROOT/src/device/device/liuqin-abl-boot-overlay.dts" 2>&1 | grep -v Warning || true
"$DTC" -@ -I dts -O dtb -o routeA-bootargs.dtbo "$TMP/routeA-bootargs-overlay.dts" 2>&1 | grep -v Warning || true
"$FD" -i "$OUT/arch/arm64/boot/dts/qcom/sm8475-xiaomi-liuqin.dtb" -o boot-routeA.dtb abl-ids.dtbo routeA-bootargs.dtbo
python3 "$ROOT/src/device/tools/lib/abl-dtb-ids.py" \
	--boot-dtb boot-routeA.dtb \
	--stock-dtb stock/dtbs/dtb-02.dtb \
	--output boot-routeA.ids.dtb \
	--dtc "$DTC" >/dev/null

sym_args=()
for b in stock/dtbs/*.dtb; do
	sym_args+=(--symbols-from-dtb "$b")
done
python3 "$ROOT/src/device/tools/lib/abl-symbols.py" \
	--boot-dtb boot-routeA.ids.dtb \
	--overlay-dir stock/dtbo \
	"${sym_args[@]}" \
	--output boot-routeA.sym.dtb \
	--dtc "$DTC" \
	--sink-phandle | tail -n 3

echo "==> Packing debug initrd"
chmod +x "$TMP/dbgrd/init"
(cd "$TMP/dbgrd" && find . | cpio -o -H newc 2>/dev/null | gzip -9) > "$TMP/debug-initrd.cpio.gz"

echo "==> Packing boot image (empty header cmdline): $OUT_IMG"
python3 "$TMP/mkimg.py" "$TMP/boot-routeA.sym.dtb" "$OUT_IMG" "" "$TMP/debug-initrd.cpio.gz"
ls -lh "$OUT_IMG"
