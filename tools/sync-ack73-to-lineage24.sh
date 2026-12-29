#!/bin/bash
# Sync our verified ACK 7.3.6 kernel Image, ABL-safe DTB, and all 55 .ko modules
# into $LINEAGE24_ROOT/device/xiaomi/liuqin-kernel (replacing stock 5.10).
set -euo pipefail

ROOT=$PAD6PRO_ROOT
SRC=$ROOT/src/ack-7.3
OUT=$ROOT/out/ack-7.3
DTB=$ROOT/tmpdev/ack7.3/boot-ack73-routeA.sym.dtb
DEST="${1:-$LINEAGE24_ROOT/device/xiaomi/liuqin-kernel}"

unset APPIMAGE APPDIR ARGV0 OWD LD_LIBRARY_PATH || true

[ -f "$OUT/arch/arm64/boot/Image" ] || { echo "ERROR: $OUT/arch/arm64/boot/Image missing" >&2; exit 1; }
[ -f "$DTB" ] || { echo "ERROR: $DTB missing" >&2; exit 1; }
[ -d "$DEST" ] || { echo "ERROR: $DEST missing" >&2; exit 1; }

REL=$(cat "$OUT/include/config/kernel.release")
WANT_VM="$REL SMP preempt mod_unload modversions aarch64"
echo "==> Syncing ACK 7.3 kernel ($REL) -> $DEST"

# 1. Core kernel Image & build metadata
cp -f "$OUT/arch/arm64/boot/Image" "$DEST/Image"
cp -f "$OUT/.config" "$DEST/.config"
cp -f "$OUT/System.map" "$DEST/System.map"
cp -f "$OUT/Module.symvers" "$DEST/Module.symvers"

# 2. ABL-safe DTB (keep dtbo.img intact for BOARD_PREBUILT_DTBOIMAGE)
mkdir -p "$DEST/dtbs"
find "$DEST/dtbs" -maxdepth 1 -name '*.dtb' -delete
cp -f "$DTB" "$DEST/dtbs/00_sm8475-xiaomi-liuqin-ack73.dtb"

# 3. Module lists (in exact verified dependency order)
AUD=$SRC/techpack/audio

RAMDISK_MODS=(
	"qcom_dma_heaps.ko=$OUT/drivers/dma-buf/heaps/qcom_dma_heaps.ko"
	"ucsi_glink.ko=$OUT/drivers/usb/typec/ucsi/ucsi_glink.ko"
	"fsa4480.ko=$OUT/drivers/usb/typec/mux/fsa4480.ko"
	"msm_drm.ko=$OUT/techpack/display/msm/msm_drm.ko"
	"spi-geni-qcom.ko=$OUT/drivers/spi/spi-geni-qcom.ko"
)

DLKM_MODS=(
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
	"fpc1552.ko=$OUT/drivers/input/fingerprint/fpc_ta/fpc1552.ko"
	"xiaomifp.ko=$OUT/drivers/input/fingerprint/xiaomi_fp/xiaomifp.ko"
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
)

stage_set() {
	local dir="$1"
	shift
	mkdir -p "$dir"
	rm -f "$dir"/*.ko "$dir"/modules.load "$dir"/modules.load.recovery "$dir"/modules.blocklist
	: > "$dir/modules.load"
	: > "$dir/modules.blocklist"
	local fail=0
	for ent in "$@"; do
		local name="${ent%%=*}"
		local src="${ent#*=}"
		if [ ! -f "$src" ]; then
			echo "ERROR: missing $src" >&2
			fail=1
			continue
		fi
		aarch64-linux-gnu-strip --strip-unneeded -o "$dir/$name" "$src"
		local vm
		vm=$(modinfo -F vermagic "$dir/$name" | head -1)
		if [ "$vm" != "$WANT_VM" ]; then
			echo "ERROR: vermagic mismatch on $name: got '$vm' want '$WANT_VM'" >&2
			fail=1
		fi
		echo "$name" >> "$dir/modules.load"
	done
	[ "$fail" = 0 ] || exit 1
}

stage_set "$DEST/vendor_ramdisk" "${RAMDISK_MODS[@]}"
cp -f "$DEST/vendor_ramdisk/modules.load" "$DEST/vendor_ramdisk/modules.load.recovery"
stage_set "$DEST/vendor_dlkm" "${DLKM_MODS[@]}"

echo "==> Done: Image ($(stat -c %s "$DEST/Image") B), DTB ($(stat -c %s "$DEST/dtbs/00_sm8475-xiaomi-liuqin-ack73.dtb") B), ramdisk=$(wc -l < "$DEST/vendor_ramdisk/modules.load") ko, dlkm=$(wc -l < "$DEST/vendor_dlkm/modules.load") ko"
