#!/usr/bin/env python3
"""Headless IDAPython helper for auditing Xiaomi shipping .ko modules.

Invoked by tools/ida-ko-audit.sh via ${IDAT:-idat}.
Environment variables:
  OUT_FILE      output file path (required)
  TARGET_FUNCS  comma-separated base function names (strips $hash / .cfi_jt)
  TARGET_REGEX  Python regex matched against base function name
  DUMP_ALL      set to "1" to decompile all non-thunk functions
  LIST_ONLY     set to "1" to only list matching functions + sizes (no decompile)
"""

import os
import re
import ida_auto
import ida_funcs
import ida_hexrays
import ida_name
import ida_pro
import idautils


def base_name(name: str) -> str:
    if not name:
        return ""
    name = re.sub(r"\.cfi(_jt)?$", "", name)
    name = re.sub(r"\$[0-9a-f]{32}$", "", name)
    name = re.sub(r"\.llvm\.\d+$", "", name)
    return name


def main() -> int:
    ida_auto.auto_wait()
    out_path = os.environ["OUT_FILE"]
    list_only = os.environ.get("LIST_ONLY", "0") == "1"
    dump_all = os.environ.get("DUMP_ALL", "0") == "1"
    target_funcs_env = os.environ.get("TARGET_FUNCS", "").strip()
    target_regex_env = os.environ.get("TARGET_REGEX", "").strip()

    if not list_only and not ida_hexrays.init_hexrays_plugin():
        with open(out_path, "w", encoding="utf-8") as f:
            f.write("ERROR: Hex-Rays decompiler plugin failed to initialize\n")
        return 1

    funcs = []
    by_base = {}
    for ea in idautils.Functions():
        nm = ida_name.get_name(ea)
        if not nm or nm.endswith(".cfi_jt") or nm.startswith("__cfi_"):
            continue
        fobj = ida_funcs.get_func(ea)
        size = (fobj.end_ea - fobj.start_ea) if fobj else 0
        bn = base_name(nm)
        entry = (bn, nm, ea, size)
        funcs.append(entry)
        by_base.setdefault(bn, []).append(entry)

    selected = []
    missing = []
    if dump_all:
        selected = funcs
    elif target_regex_env:
        rx = re.compile(target_regex_env)
        selected = [e for e in funcs if rx.search(e[0]) or rx.search(e[1])]
    elif target_funcs_env:
        for t in [x.strip() for x in target_funcs_env.split(",") if x.strip()]:
            hits = by_base.get(t, [])
            if not hits:
                missing.append(t)
            else:
                selected.extend(hits)
    else:
        selected = funcs

    with open(out_path, "w", encoding="utf-8") as f:
        if list_only:
            for bn, nm, ea, size in sorted(selected, key=lambda x: x[0]):
                f.write(f"{ea:#010x}  {size:6d}  {bn}  ({nm})\n")
            return 0

        for m in missing:
            f.write(f"// === {m}: NOT FOUND ===\n\n")

        for bn, nm, ea, size in selected:
            f.write(f"// === {bn} ({nm}) @ {ea:#x} size={size} ===\n")
            try:
                cfunc = ida_hexrays.decompile(ea)
                f.write(str(cfunc) + "\n\n")
            except Exception as exc:
                f.write(f"// DECOMPILE ERROR: {exc}\n\n")

    return 0


if __name__ == "__main__":
    rc = 1
    try:
        rc = main()
    finally:
        ida_pro.qexit(rc)
