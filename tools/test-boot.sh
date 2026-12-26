#!/bin/bash
# Canonical one-shot boot & log capture script for Route A.
# Usage:
#   ./tools/test-boot.sh [boot.img]
#   KEEP_ALIVE=1 ./tools/test-boot.sh [boot.img]   # stay in 6.12 USB NCM shell
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ADB="<HOME>/Android/Sdk/platform-tools/adb -s <DEVICE_SERIAL>"
FB="<HOME>/Android/Sdk/platform-tools/fastboot -s <DEVICE_SERIAL>"
IMG="${1:-$ROOT/tmpdev/boot-routeA.img}"
DMESG_OUT="$ROOT/tmpdev/last-dmesg.txt"
KEEP_ALIVE="${KEEP_ALIVE:-0}"

if [ ! -f "$IMG" ]; then
	echo "ERROR: boot image not found: $IMG" >&2
	exit 1
fi

if $FB devices | grep -qw fastboot; then
	echo "==> Device already in fastboot"
elif $ADB devices | grep -qw device; then
	echo "==> Rebooting from Android to bootloader..."
	$ADB reboot bootloader
	for i in $(seq 1 30); do
		$FB devices | grep -qw fastboot && break
		sleep 1
	done
else
	echo "ERROR: No adb or fastboot device found" >&2
	exit 1
fi

$FB devices | grep -qw fastboot || { echo "ERROR: fastboot did not appear" >&2; exit 1; }

T0=$(date +%s)
echo "==> fastboot boot $IMG"
if ! out=$($FB boot "$IMG" 2>&1); then
	echo "$out" >&2
	if echo "$out" | grep -qi "Load Error"; then
		echo "FATAL: ABL Load Error — STOP and ask user to hold power button 10s to force reboot." >&2
	fi
	exit 1
fi
echo "$out"

echo "==> Waiting for Route-A USB NCM gadget (1d6b:1040 / 192.168.7.2:2323)..."
usb_ready=0
for i in $(seq 1 40); do
	sleep 2
	dt=$(($(date +%s) - T0))
	if lsusb 2>/dev/null | grep -qi '1d6b:1040'; then
		echo "==> [+${dt}s] USB NCM gadget detected (1d6b:1040)"
		usb_ready=1
		break
	fi
	if $ADB devices 2>/dev/null | grep -qw device; then
		echo "==> [+${dt}s] Device returned early to stock Android ADB (check panic timing / earlycon screen)"
		exit 2
	fi
done

if [ "$usb_ready" != "1" ]; then
	echo "ERROR: Timed out waiting for USB NCM gadget or ADB return" >&2
	exit 3
fi

# Wait briefly for host DHCP / link up on 192.168.7.x
for i in $(seq 1 15); do
	if ip -br addr | grep -q '192\.168\.7\.'; then
		break
	fi
	sleep 1
done
# The gadget reuses the same MAC every boot, so the host keeps a stale ARP
# entry for 192.168.7.2 from the previous boot -> drop it before connecting.
for d in $(ip -o link show | awk -F': ' '{print $2}' | grep '^enx'); do
	ip neigh flush dev "$d" 2>/dev/null || true
done
ip -br addr | grep -E 'enx|usb|192\.168\.7\.' || true

python3 -u - "$DMESG_OUT" "$KEEP_ALIVE" <<'PY'
import socket, sys, time

dmesg_out, keep_alive = sys.argv[1], sys.argv[2] == "1"

# The host netdev (same MAC every boot) can keep a stale DHCP lease for a few
# seconds, so connect attempts fail fast with EHOSTUNREACH/ENETUNREACH while the
# new lease is still being negotiated -- retry long enough to cover that.
print("=== waiting for telnetd on 192.168.7.2:2323 ===")
last_err = None
for attempt in range(30):
    try:
        s = socket.create_connection(("192.168.7.2", 2323), timeout=5)
        break
    except OSError as e:
        last_err = e
        print(f"    attempt {attempt + 1}/30: {e!r}")
        time.sleep(1)
else:
    sys.stderr.write(f"ERROR: could not connect to 192.168.7.2:2323 (last: {last_err!r})\n")
    sys.exit(4)

s.settimeout(2.0)

def drain(wait=0.5):
    time.sleep(wait)
    out = b""
    while True:
        try:
            chunk = s.recv(65536)
            if not chunk:
                break
            out += chunk
        except socket.timeout:
            break
    return out.decode("utf-8", "replace")

drain(0.4)
def run(cmd, wait=0.8):
    s.sendall((cmd + "\n").encode())
    return drain(wait)

run("touch /tmp/stay", 0.3)
print("=== UNAME / UPTIME ===")
print(run("uname -a; cat /proc/uptime", 0.4).strip())
print("=== UDC / BLK ===")
print(run("echo UDC=$(ls /sys/class/udc | tr '\\n' ' '); echo BLK=$(ls /sys/block | tr '\\n' ' '); echo PARTS=$(wc -l < /proc/partitions)", 0.5).strip())
print("=== DEFERRED ===")
print(run("cat /sys/kernel/debug/devices_deferred 2>/dev/null", 0.5).strip())

dmesg = run("dmesg", 2.0)
with open(dmesg_out, "w") as f:
    f.write(dmesg)
print(f"=== Saved dmesg ({len(dmesg.splitlines())} lines) -> {dmesg_out} ===")

if keep_alive:
    print("=== KEEP_ALIVE=1: device left running at 192.168.7.2:2323 (/tmp/stay set) ===")
else:
    print("=== Rebooting cleanly back to stock Android ===")
    s.sendall(b"rm -f /tmp/stay\n")
    time.sleep(0.2)
    s.sendall(b"sync\n")
    time.sleep(0.2)
    s.sendall(b"reboot -f\n")
    time.sleep(0.5)
s.close()
PY

if [ "$KEEP_ALIVE" != "1" ]; then
	for i in $(seq 1 35); do
		if $ADB devices 2>/dev/null | grep -qw device; then
			echo "==> Stock Android ADB back online at ${i}s"
			break
		fi
		sleep 1
	done
fi
