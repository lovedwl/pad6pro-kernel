#!/bin/bash
# 本地复现 xiaomipad-6pro-mainline 的内核构建流程（去掉 source.json 的哈希/提交校验）
# 用法：build-kernel.sh [configure|build]   （默认 build）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC=${SRC:-$ROOT/src/kernel-6.17}
DEVP=${DEVP:-$ROOT/src/device}
OUT=${OUT:-$ROOT/out/kernel}
JOBS=${JOBS:-20}
CC=${CC:-aarch64-linux-gnu-gcc}
MODE=${1:-build}

mkdir -p "$OUT"
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
export KBUILD_BUILD_USER=yzddmr6 KBUILD_BUILD_HOST=xiaomipad-6pro-mainline
export KBUILD_BUILD_VERSION=1-yzddmr6
export KBUILD_BUILD_TIMESTAMP="$(git -C "$SRC" show -s --format=%cI HEAD)"
unset KCONFIG_CONFIG KCONFIG_ALLCONFIG KBUILD_OUTPUT KBUILD_EXTMOD KBUILD_KCONFIG LOCALVERSION KCFLAGS KAFLAGS KCPPFLAGS LDFLAGS_vmlinux || true

make_() { make -C "$SRC" O="$OUT" RUSTC=false CC="$CC" "$@"; }

if [ ! -f "$OUT/.config" ] || [ "$MODE" = configure ]; then
  make_ defconfig
  # 按 kernel/source.json 的顺序合并 config fragment
  mapfile -t FRAGS < <(python3 - "$DEVP" <<'PY'
import json, sys
from pathlib import Path
p = Path(sys.argv[1])
lock = json.loads((p / 'kernel/source.json').read_text())
for f in lock['config_fragments']:
    print(p / f)
PY
)
  sh "$SRC/scripts/kconfig/merge_config.sh" -m -O "$OUT" "$OUT/.config" "${FRAGS[@]}"
  make_ olddefconfig
fi

if [ "$MODE" = configure ]; then
  echo "configured: $OUT/.config"
  exit 0
fi

make_ -j"$JOBS" Image qcom/sm8475-xiaomi-liuqin.dtb modules
make_ modules_install INSTALL_MOD_PATH="$OUT/modules"
echo "built: $OUT"
