#!/bin/bash
# Pack the ACK 7.3 "desktop" boot image (HyperOS 3 userspace + native adbd +
# all ACK 7.3 display/AudioReach/GPU/Camera/Video/EVA/WLAN/Sensor modules).
#
# Uses its own isolated staging ramdisk under tmpdev/ack7.3/desktop-ramdisk so
# the verified ACK 6.12 ramdisk & boot-desktop.img are never overwritten.
#
# Usage:
#   ./tools/build-desktop-ack73.sh [out.img]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC=$ROOT/src/ack-7.3
OUT=$ROOT/out/ack-7.3
TMP=$ROOT/tmpdev
PACKDIR=$TMP/ack7.3
SRC_RD=$TMP/desktop-ramdisk
RD=$PACKDIR/desktop-ramdisk
OUT_IMG="$(realpath -m "${1:-$PACKDIR/boot-desktop-ack73.img}")"

unset APPIMAGE APPDIR ARGV0 OWD LD_LIBRARY_PATH MAKEFLAGS || true

[ -f "$OUT/arch/arm64/boot/Image" ] || { echo "ERROR: $OUT/arch/arm64/boot/Image missing (run tools/build-ack73.sh)" >&2; exit 1; }
[ -f "$PACKDIR/boot-ack73-routeA.sym.dtb" ] || { echo "ERROR: $PACKDIR/boot-ack73-routeA.sym.dtb missing (run tools/build-ack73.sh)" >&2; exit 1; }
[ -x "$SRC_RD/init" ] || { echo "ERROR: base ramdisk incomplete: $SRC_RD" >&2; exit 1; }

REL=$(cat "$OUT/include/config/kernel.release")
WANT_VM="$REL SMP preempt mod_unload modversions aarch64"
echo "==> ACK 7.3 kernel release: $REL"

# Sync base ramdisk skeleton (excluding 6.12 .ko files) into isolated ACK 7.3 staging dir
mkdir -p "$RD"
rsync -a --delete --exclude='*.ko' "$SRC_RD/" "$RD/"

if [ ! -x "$RD/hsh" ] || [ "$SRC_RD/host/hsh.c" -nt "$RD/hsh" ]; then
	echo "    Compiling $SRC_RD/host/hsh.c -> $RD/hsh"
	aarch64-linux-gnu-gcc -static -O2 -o "$RD/hsh" "$SRC_RD/host/hsh.c"
fi

AUD=$SRC/techpack/audio
MODULES=(
	"msm_drm.ko=$OUT/techpack/display/msm/msm_drm.ko"
	"snd_event_dlkm.ko=$AUD/soc/snd_event_dlkm.ko"
	"q6_pdr_dlkm.ko=$AUD/dsp/q6_pdr_dlkm.ko"
	"q6_notifier_dlkm.ko=$AUD/dsp/q6_notifier_dlkm.ko"
	"audpkt_ion_dlkm.ko=$AUD/dsp/audpkt_ion_dlkm.ko"
	"gpr_dlkm.ko=$AUD/ipc/gpr_dlkm.ko"
	"spf_core_dlkm.ko=$AUD/dsp/spf_core_dlkm.ko"
	"audio_pkt_dlkm.ko=$AUD/ipc/audio_pkt_dlkm.ko"
	"q6_dlkm.ko=$AUD/dsp/q6_dlkm.ko"
	"audio_prm_dlkm.ko=$AUD/dsp/audio_prm_dlkm.ko"
	"swr_dlkm.ko=$AUD/soc/swr_dlkm.ko"
	"swr_ctrl_dlkm.ko=$AUD/soc/swr_ctrl_dlkm.ko"
	"wcd_core_dlkm.ko=$AUD/asoc/codecs/wcd_core_dlkm.ko"
	"mbhc_dlkm.ko=$AUD/asoc/codecs/mbhc_dlkm.ko"
	"wcd9xxx_dlkm.ko=$AUD/asoc/codecs/wcd9xxx_dlkm.ko"
	"stub_dlkm.ko=$AUD/asoc/codecs/stub_dlkm.ko"
	"wcd937x_dlkm.ko=$AUD/asoc/codecs/wcd937x/wcd937x_dlkm.ko"
	"wcd938x_dlkm.ko=$AUD/asoc/codecs/wcd938x/wcd938x_dlkm.ko"
	"wcd938x_slave_dlkm.ko=$AUD/asoc/codecs/wcd938x/wcd938x_slave_dlkm.ko"
	"wsa883x_dlkm.ko=$AUD/asoc/codecs/wsa883x/wsa883x_dlkm.ko"
	"lpass_cdc_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_dlkm.ko"
	"lpass_cdc_rx_macro_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_rx_macro_dlkm.ko"
	"lpass_cdc_tx_macro_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_tx_macro_dlkm.ko"
	"lpass_cdc_va_macro_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_va_macro_dlkm.ko"
	"lpass_cdc_wsa_macro_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_wsa_macro_dlkm.ko"
	"lpass_cdc_wsa2_macro_dlkm.ko=$AUD/asoc/codecs/lpass-cdc/lpass_cdc_wsa2_macro_dlkm.ko"
	"cs35l41_dlkm.ko=$AUD/asoc/codecs/cs35l41/cs35l41_dlkm.ko"
	"machine_dlkm.ko=$AUD/asoc/machine_dlkm.ko"
	"pinctrl_lpi_dlkm.ko=$AUD/soc/pinctrl_lpi_dlkm.ko"
	"ucsi_glink.ko=$OUT/drivers/usb/typec/ucsi/ucsi_glink.ko"
	"fsa4480.ko=$OUT/drivers/usb/typec/mux/fsa4480.ko"
	"crc8.ko=$OUT/lib/crc/crc8.ko"
	"pci-msm-drv.ko=$OUT/drivers/pci/controller/pci-msm-drv.ko"
	"mhi.ko=$OUT/drivers/bus/mhi/core/mhi.ko"
	"qrtr-mhi.ko=$OUT/net/qrtr/qrtr-mhi.ko"
	"qcom_ramdump.ko=$OUT/drivers/soc/qcom/qcom_ramdump.ko"
	"frpc-adsprpc.ko=$OUT/drivers/char/frpc-adsprpc.ko"
	"sensors_ssc.ko=$OUT/drivers/soc/qcom/sensors_ssc.ko"
	"qcom_ipc_lite.ko=$OUT/drivers/media/platform/msm/synx/qcom_ipc_lite.ko"
	"synx-driver.ko=$OUT/drivers/media/platform/msm/synx/synx-driver.ko"
	"qti_battery_charger_main_m81.ko=$OUT/drivers/power/supply/qti_battery_charger_main_m81.ko"
	"leds-qti-flash.ko=$OUT/drivers/leds/leds-qti-flash.ko"
	"camera.ko=$SRC/techpack/camera/camera.ko"
	"msm_video.ko=$SRC/techpack/video/msm_video.ko"
	"msm-eva.ko=$SRC/techpack/eva/msm/msm-eva.ko"
	"cnss_prealloc.ko=$OUT/drivers/net/wireless/cnss_prealloc/cnss_prealloc.ko"
	"cnss_utils.ko=$OUT/drivers/net/wireless/cnss_utils/cnss_utils.ko"
	"cnss_plat_ipc_qmi_svc.ko=$OUT/drivers/net/wireless/cnss_utils/cnss_plat_ipc_qmi_svc.ko"
	"wlan_firmware_service.ko=$OUT/drivers/net/wireless/cnss_utils/wlan_firmware_service.ko"
	"cnss_nl.ko=$OUT/drivers/net/wireless/cnss_genl/cnss_nl.ko"
	"mi_cnss_statistic.ko=$OUT/drivers/net/wireless/mi_cnss_statistic/mi_cnss_statistic.ko"
	"cnss2.ko=$OUT/drivers/net/wireless/cnss2/cnss2.ko"
	"cfg80211.ko=$OUT/net/wireless/cfg80211.ko"
	"qca_cld3_qca6490.ko=$SRC/techpack/wlan/qcacld-3.0/qca_cld3_qca6490.ko"
	"qcom_dma_heaps.ko=$OUT/drivers/dma-buf/heaps/qcom_dma_heaps.ko"
	"spi-geni-qcom.ko=$OUT/drivers/spi/spi-geni-qcom.ko"
)

fail=0
echo "==> Copying + stripping ACK 7.3 modules into $RD"
for ent in "${MODULES[@]}"; do
	name=${ent%%=*}
	src=${ent#*=}
	if [ ! -f "$src" ]; then
		echo "ERROR: module not built: $src" >&2
		fail=1
		continue
	fi
	aarch64-linux-gnu-strip --strip-unneeded -o "$RD/$name" "$src"
	vm=$(modinfo -F vermagic "$RD/$name" | head -1)
	if [ "$vm" = "$WANT_VM" ]; then
		printf "    %-28s %8d bytes  vermagic ok\n" "$name" "$(stat -c %s "$RD/$name")"
	else
		printf "    %-28s VERMAGIC MISMATCH\n        got : %s\n        want: %s\n" "$name" "$vm" "$WANT_VM" >&2
		fail=1
	fi
done
if [ "$fail" != 0 ]; then
	echo "ERROR: module vermagic mismatch or missing module" >&2
	exit 1
fi

echo "==> Packing ACK 7.3 ramdisk"
(cd "$RD" && find . | cpio -o -H newc 2>/dev/null | gzip -9) > "$PACKDIR/desktop-ramdisk-ack73.cpio.gz"

echo "==> Packing ACK 7.3 boot image (empty header cmdline): $OUT_IMG"
(cd "$TMP" && KERNEL_IMAGE="$OUT/arch/arm64/boot/Image" python3 mkimg.py \
	"$PACKDIR/boot-ack73-routeA.sym.dtb" \
	"$OUT_IMG" "" \
	"$PACKDIR/desktop-ramdisk-ack73.cpio.gz")
md5sum "$OUT_IMG"
