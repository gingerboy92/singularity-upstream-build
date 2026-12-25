#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/upstream"
OUT="$SRC/out"
DIST="$ROOT/dist"
STAGE="$ROOT/staging"

mkdir -p "$DIST"

export ARCH=arm64
export LLVM=1
export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-cloud-build}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-github-actions}"
export KBUILD_BUILD_VERSION="${KBUILD_BUILD_VERSION:-1}"
export GIT_TERMINAL_PROMPT=0

MAKE_ARGS=(O="$OUT" ARCH=arm64 LLVM=1)

echo "=== Environment ==="
nproc
free -h
df -h "$ROOT" /tmp
clang --version | head -n 4
ld.lld --version | head -n 1

cd "$SRC"
COMMIT="$(git rev-parse HEAD)"
SHORT="${COMMIT:0:9}"
echo "Upstream commit: $COMMIT"

echo "=== Configure (KSU defconfig + OPlus fragment) ==="
rm -rf "$OUT"
mkdir -p "$OUT"
scripts/kconfig/merge_config.sh -m -O "$OUT" \
  arch/arm64/configs/vendor/kona-perf_defconfig \
  arch/arm64/configs/vendor/oplus.config
make "${MAKE_ARGS[@]}" olddefconfig
cp "$OUT/.config" "$DIST/config-KSU.txt"
grep -q '^CONFIG_OPLUS_SM8250_CHARGER=y$' "$DIST/config-KSU.txt" || {
  echo "ERROR: OPlus config fragment was not merged" >&2
  exit 1
}

echo "=== Build KSU Image ==="
make "${MAKE_ARGS[@]}" -j"$(nproc)" Image
cp "$OUT/arch/arm64/boot/Image" "$DIST/Image-KSU"
cp "$OUT/System.map" "$DIST/System.map-KSU"
VERSION="$(make "${MAKE_ARGS[@]}" -s kernelrelease 2>/dev/null | tail -n 1)"
echo "Kernel release: $VERSION"

echo "=== Build DTBs and DTBO overlays ==="
make "${MAKE_ARGS[@]}" -j"$(nproc)" dtbs
DTS_DIR="$OUT/arch/arm64/boot/dts/vendor/oplus"

# Unified DTB bundle order matches the Singularity 1.5.8 AnyKernel payload.
cat \
  "$DTS_DIR/kona-v2.1.dtb" \
  "$DTS_DIR/kona-v2.dtb" \
  "$DTS_DIR/kona.dtb" \
  > "$DIST/dtb.img"

python3 "$ROOT/scripts/make_dtbo.py" \
  --out "$DIST/dtbo.img" \
  "$DTS_DIR/kona-instantnoodle-overlay.dtbo" \
  "$DTS_DIR/kona-instantnoodlep-overlay.dtbo" \
  "$DTS_DIR/kona-kebab-overlay.dtbo" \
  "$DTS_DIR/kona-lemonades-overlay.dtbo"

python3 "$ROOT/scripts/avbtool.py" add_hash_footer \
  --image "$DIST/dtbo.img" \
  --partition_size 25165824 \
  --partition_name dtbo \
  --algorithm NONE \
  --prop "com.android.build.dtbo.fingerprint:Singularity-UPSTREAM/${SHORT}/github-actions"

echo "=== Build NoKSU Image ==="
"$SRC/scripts/config" --file "$OUT/.config" --disable KSU
make "${MAKE_ARGS[@]}" olddefconfig
cp "$OUT/.config" "$DIST/config-NoKSU.txt"
make "${MAKE_ARGS[@]}" -j"$(nproc)" Image
cp "$OUT/arch/arm64/boot/Image" "$DIST/Image-NoKSU"
cp "$OUT/System.map" "$DIST/System.map-NoKSU"

echo "=== Validate payloads ==="
if ! grep -q '^CONFIG_KSU=y$' "$DIST/config-KSU.txt"; then
  echo "ERROR: KSU config is missing CONFIG_KSU=y" >&2
  exit 1
fi
if grep -q '^CONFIG_KSU=y$' "$DIST/config-NoKSU.txt"; then
  echo "ERROR: NoKSU config still has CONFIG_KSU=y" >&2
  exit 1
fi

KSU_VERSION_STRING="$(strings "$DIST/Image-KSU" | grep -m1 '^Linux version 4\.' || true)"
NOKSU_VERSION_STRING="$(strings "$DIST/Image-NoKSU" | grep -m1 '^Linux version 4\.' || true)"
echo "Image-KSU:   $KSU_VERSION_STRING"
echo "Image-NoKSU: $NOKSU_VERSION_STRING"
[[ -n "$KSU_VERSION_STRING" ]] || { echo "ERROR: KSU Image has no Linux version string" >&2; exit 1; }
[[ -n "$NOKSU_VERSION_STRING" ]] || { echo "ERROR: NoKSU Image has no Linux version string" >&2; exit 1; }

python3 - "$DIST/dtb.img" "$DIST/dtbo.img" <<'PY'
import struct
import sys

dtb_path, dtbo_path = sys.argv[1], sys.argv[2]
raw = open(dtb_path, "rb").read()
offset = 0
count = 0
while offset < len(raw):
    magic, total = struct.unpack(">2I", raw[offset : offset + 8])
    if magic != 0xD00DFEED:
        raise SystemExit(f"bad FDT magic at offset {offset}: {magic:#x}")
    if total <= 0 or offset + total > len(raw):
        raise SystemExit(f"bad FDT size {total} at offset {offset}")
    offset += total
    count += 1
if count != 3 or offset != len(raw):
    raise SystemExit(f"unexpected DTB bundle layout: count={count} size={len(raw)}")
print(f"dtb.img: {count} FDTs, {len(raw)} bytes")

dtbo = open(dtbo_path, "rb").read()
magic, total, header_size, entry_size, entries, entries_offset, page_size, version = struct.unpack(
    ">8I", dtbo[:32]
)
if magic != 0xD7B7AB1E:
    raise SystemExit("bad dtbo magic")
if len(dtbo) != 25165824:
    raise SystemExit(f"unexpected dtbo partition image size: {len(dtbo)}")
if entries != 4 or header_size != 32 or entry_size != 32 or page_size != 4096:
    raise SystemExit("unexpected dtbo header layout")
print(
    f"dtbo.img: {len(dtbo)} bytes, {entries} overlays, "
    f"table total_size={total}, header={header_size}/{entry_size}, page_size={page_size}"
)
PY
file "$DIST/Image-KSU" "$DIST/Image-NoKSU" "$DIST/dtb.img"

echo "=== Package AnyKernel3 flashable zip ==="
rm -rf "$STAGE"
cp -a "$ROOT/anykernel-template" "$STAGE"
mkdir -p "$STAGE/ramdisk"
cp "$DIST/Image-KSU" "$STAGE/Image-KSU"
cp "$DIST/Image-NoKSU" "$STAGE/Image-NoKSU"
cp "$DIST/dtb.img" "$STAGE/dtb.img"
cp "$DIST/dtbo.img" "$STAGE/dtbo.img"
chmod 755 "$STAGE/Image-KSU" "$STAGE/Image-NoKSU"
chmod 644 "$STAGE/dtb.img" "$STAGE/dtbo.img"
ZIP_NAME="Singularity-Unified-${VERSION}.zip"
rm -f "$DIST/$ZIP_NAME"
(
  cd "$STAGE"
  zip -r -q -9 "$DIST/$ZIP_NAME" .
)
unzip -l "$DIST/$ZIP_NAME" > "$DIST/${ZIP_NAME}.contents.txt"

{
  echo "upstream_repo=https://github.com/The-Anomalist/Singularity-UPSTREAM"
  echo "upstream_branch=plasma"
  echo "upstream_commit=$COMMIT"
  echo "kernel_release=$VERSION"
  echo "image_ksu=$KSU_VERSION_STRING"
  echo "image_noksu=$NOKSU_VERSION_STRING"
  echo "toolchain=AOSP clang-r596125 (Android Clang 22.0.2)"
  clang --version | head -n 3
  echo "built_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "zip_name=$ZIP_NAME"
} > "$DIST/build-info.txt"

echo "=== Checksums ==="
(
  cd "$DIST"
  find . -maxdepth 1 -type f ! -name SHA256SUMS -printf '%f\n' | sort | xargs sha256sum > SHA256SUMS
)
ls -lh "$DIST"
cat "$DIST/build-info.txt"
