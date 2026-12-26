#!/usr/bin/env bash
# Headless IDA Pro 9.1 + symbol/string diff toolkit for auditing ported .ko modules
# against Xiaomi's shipping /vendor/lib/modules/*.ko (cached in tmpdev/stock-ko/).
#
# Parallel-safe: uses flock per .i64 database so multiple subagents can audit
# different or identical modules concurrently without corrupting .i64 caches.
#
# Usage:
#   tools/ida-ko-audit.sh diff <mod.ko|name> [ours.ko]
#   tools/ida-ko-audit.sh funcs <mod.ko|name> [regex]
#   tools/ida-ko-audit.sh decompile <mod.ko|name> <f1,f2,...|--regex PAT|--all> [out.c]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IDA=${IDAT:-idat}
SCRIPT="$ROOT/tools/ida_dump_funcs.py"
STOCK_DIR="$ROOT/tmpdev/stock-ko"
I64_DIR="$STOCK_DIR/i64"
OUT_DIR="$STOCK_DIR/decompiled"

mkdir -p "$I64_DIR" "$OUT_DIR"

usage() {
	sed -n '2,12p' "$0" >&2
	exit 1
}

resolve_stock() {
	local arg="$1"
	if [ -f "$arg" ]; then
		echo "$arg"
		return
	fi
	local name="${arg%.ko}.ko"
	if [ -f "$STOCK_DIR/$name" ]; then
		echo "$STOCK_DIR/$name"
		return
	fi
	echo "ERROR: stock module not found: $arg (checked $STOCK_DIR/$name)" >&2
	exit 1
}

resolve_ours() {
	local stock_ko="$1"
	local explicit="${2:-}"
	if [ -n "$explicit" ]; then
		[ -f "$explicit" ] || { echo "ERROR: ours.ko not found: $explicit" >&2; exit 1; }
		echo "$explicit"
		return
	fi
	local base
	base=$(basename "$stock_ko")
	for cand in \
		"$ROOT/tmpdev/desktop-ramdisk/$base" \
		"$ROOT/src/ack-6.12/techpack/camera/$base" \
		"$ROOT/src/ack-6.12/techpack/video/$base" \
		"$ROOT/src/ack-6.12/techpack/eva/msm/$base" \
		"$ROOT/src/ack-6.12/techpack/display/msm/$base" \
		"$ROOT/src/ack-6.12/techpack/wlan/qcacld-3.0/$base"; do
		if [ -f "$cand" ]; then
			echo "$cand"
			return
		fi
	done
	local found
	found=$(find "$ROOT/out/ack-6.12" "$ROOT/src/ack-6.12/techpack" -name "$base" -print -quit 2>/dev/null || true)
	if [ -n "$found" ]; then
		echo "$found"
		return
	fi
	echo "ERROR: could not auto-locate our built $base; pass explicit path as arg 3" >&2
	exit 1
}

extract_syms() {
	aarch64-linux-gnu-nm --defined-only "$1" \
		| awk '$2 ~ /[tT]/ {print $3}' \
		| sed -E 's/\.cfi(_jt)?$//; s/\$[0-9a-f]{32}$//; s/\.llvm\.[0-9]+$//; s/\.(constprop|isra|part|cold)\.[0-9]+$//' \
		| grep -vE '^(__cfi|__typeid|__kstrtab|__ksymtab|__crc_|__profd_|__profc_|_cfi|__UNIQUE_ID_)' \
		| LC_ALL=C sort -u
}

extract_strings() {
	strings "$1" \
		| grep -E '^[a-zA-Z0-9_%:/., <>\[\]()-]{12,160}$' \
		| grep -vE '^(vermagic=|retpoline=|__cfi|__typeid|srcversion=|alias=|depends=|parm=|license=|softdep=|name=|\.\./|\.(rela|text|rodata|data|llvm))' \
		| LC_ALL=C sort -u
}

cmd_diff() {
	[ $# -ge 1 ] || usage
	local stock ours
	stock=$(resolve_stock "$1")
	ours=$(resolve_ours "$stock" "${2:-}")
	echo "STOCK: $stock ($(stat -c%s "$stock") bytes)"
	echo "OURS : $ours ($(stat -c%s "$ours") bytes)"
	echo
	echo "=== FUNCTIONS IN STOCK ONLY (not in ours, CFI/LTO stripped) ==="
	comm -23 <(extract_syms "$stock") <(extract_syms "$ours") || true
	echo
	echo "=== FUNCTIONS IN OURS ONLY (not in stock) ==="
	comm -13 <(extract_syms "$stock") <(extract_syms "$ours") | head -n 60 || true
	echo
	echo "=== LOG/KEY STRINGS IN STOCK ONLY (top 80) ==="
	comm -23 <(extract_strings "$stock") <(extract_strings "$ours") \
		| grep -vE '(__key|cfi_jt|trace_event|__bpf_trace|__traceiter|perf_trace)' \
		| head -n 80 || true
}

run_ida() {
	local stock="$1"
	local out_file="$2"
	shift 2
	local base i64 lock
	base=$(basename "$stock" .ko)
	i64="$I64_DIR/$base.i64"
	lock="$I64_DIR/$base.lock"
	[ -x "$IDA" ] || { echo "ERROR: IDA not found at $IDA" >&2; exit 1; }

	(
		flock -x 9
		if [ -f "$i64" ]; then
			env OUT_FILE="$out_file" "$@" \
				"$IDA" -A -S"$SCRIPT" "$i64" </dev/null >/dev/null 2>&1 || true
		else
			env OUT_FILE="$out_file" "$@" \
				"$IDA" -A -B -S"$SCRIPT" -o"$i64" "$stock" </dev/null >/dev/null 2>&1 || true
		fi
	) 9>"$lock"

	if [ ! -s "$out_file" ]; then
		echo "ERROR: IDA produced empty output at $out_file" >&2
		exit 1
	fi
}

cmd_funcs() {
	[ $# -ge 1 ] || usage
	local stock regex out
	stock=$(resolve_stock "$1")
	regex="${2:-}"
	out=$(mktemp)
	trap 'rm -f "$out"' RETURN
	run_ida "$stock" "$out" LIST_ONLY=1 TARGET_REGEX="$regex"
	cat "$out"
}

cmd_decompile() {
	[ $# -ge 2 ] || usage
	local stock mode pat out base
	stock=$(resolve_stock "$1")
	base=$(basename "$stock" .ko)
	shift
	local env_args=()
	case "$1" in
		--all)
			env_args=(DUMP_ALL=1)
			out="${2:-$OUT_DIR/${base}-all.c}"
			;;
		--regex)
			[ $# -ge 2 ] || usage
			env_args=(TARGET_REGEX="$2")
			out="${3:-$OUT_DIR/${base}-regex.c}"
			;;
		*)
			env_args=(TARGET_FUNCS="$1")
			out="${2:-$OUT_DIR/${base}-decomp.c}"
			;;
	esac
	run_ida "$stock" "$out" "${env_args[@]}"
	echo "Wrote $out ($(wc -l < "$out") lines, $(stat -c%s "$out") bytes)"
	grep "^// ===" "$out" | head -n 40 || true
}

[ $# -ge 1 ] || usage
sub="$1"
shift
case "$sub" in
	diff)      cmd_diff "$@" ;;
	funcs)     cmd_funcs "$@" ;;
	decompile) cmd_decompile "$@" ;;
	*)         usage ;;
esac
