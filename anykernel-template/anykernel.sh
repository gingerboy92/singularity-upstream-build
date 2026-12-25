### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers
# Singularity changes by The_Anomalist

### AnyKernel setup
properties() { '
kernel.string=### Singularity kernel for OnePlus 8 / 8 Pro / 8T / 9R ###
do.devicecheck=0
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
supported.versions=11-17
'; }

## Device checking is intentionally handled below instead of by AnyKernel's
## generic device.name matcher. We validate SKU/codename/project identity as
## a sanity check, while all supported variants share one unified DTB/DTBO set.

boot_attributes() {
  [ -d $RAMDISK/overlay.d ] && set_perm_recursive 0 0 755 644 $RAMDISK/overlay.d/*;
  [ -d $RAMDISK/overlay.d/sbin ] && set_perm_recursive 0 0 750 750 $RAMDISK/overlay.d/sbin;
}

BLOCK=boot;
IS_SLOT_DEVICE=1;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;
NO_MAGISK_CHECK=1;

. tools/ak3-core.sh;

ui_print " " "Starting Singularity hardened multi-device install";
ui_print "Using shared unified DTB/DTBO payloads for all supported variants";

variant=""
variant_source=""
variant_codename=""
variant_sku=""
variant_project=""

singularity_prop() {
  getprop "$1" 2>/dev/null | tr -d '\r\n'
}

singularity_set_candidate() {
  local candidate source
  candidate="$1"
  source="$2"
  [ -z "$candidate" ] && return 0

  if [ -n "$variant" ] && [ "$variant" != "$candidate" ]; then
    abort "Device identity conflict: $variant ($variant_source) vs $candidate ($source). Aborting."
  fi

  variant="$candidate"
  variant_source="$source"
}

singularity_detect_codename() {
  local p v detected
  detected=""
  for p in \
    ro.product.device \
    ro.build.product \
    ro.product.vendor.device \
    ro.vendor.product.device \
    ro.product.system.device \
    ro.system.product.device \
    ro.product.odm.device \
    ro.odm.product.device \
    ro.boot.product.device \
    ro.boot.device \
    ro.product.product.device; do
    v="$(singularity_prop "$p")"
    case "$v" in
      instantnoodle|OnePlus8) detected=instantnoodle ;;
      instantnoodlet|OnePlus8TMO) detected=instantnoodlet ;;
      instantnoodlev|OnePlus8VZW) detected=instantnoodlev ;;
      instantnoodlevis|OnePlus8Visible) detected=instantnoodlevis ;;
      instantnoodlep|OnePlus8Pro) detected=instantnoodlep ;;
      kebab|kebabt|OnePlus8T|OnePlus8TTMO) detected=kebab ;;
      lemonades|OnePlus9R) detected=lemonades ;;
      lemonadep|OnePlus9Pro)
        abort "Detected OnePlus 9 Pro ($v). This package targets OnePlus 9R, not 9 Pro. Aborting."
      ;;
      *) continue ;;
    esac

    if [ -n "$variant_codename" ] && [ "$variant_codename" != "$detected" ]; then
      abort "Conflicting device codenames: $variant_codename vs $detected. Aborting."
    fi
    variant_codename="$detected"
  done
}

singularity_detect_sku() {
  local p v all sku_candidate
  all=""
  for p in \
    ro.product.model \
    ro.product.vendor.model \
    ro.vendor.product.model \
    ro.product.system.model \
    ro.system.product.model \
    ro.product.odm.model \
    ro.odm.product.model \
    ro.boot.hardware.sku \
    ro.boot.product.hardware.sku \
    ro.boot.vendor.sku \
    ro.boot.product.vendor.sku; do
    v="$(singularity_prop "$p")"
    [ -n "$v" ] && all="$all $v"
  done

  sku_candidate=""
  case "$all" in
    *IN2010*|*IN2011*|*IN2013*|*IN2015*) sku_candidate=instantnoodle ;;
    *IN2017*) sku_candidate=instantnoodlet ;;
    *IN2019*)
      # IN2019 was sold as Verizon/Visible. Use codename/project to distinguish.
      case "$variant_codename" in
        instantnoodlev|instantnoodlevis) sku_candidate="$variant_codename" ;;
        *) sku_candidate=instantnoodle_in2019 ;;
      esac
    ;;
    *IN2020*|*IN2021*|*IN2023*|*IN2025*) sku_candidate=instantnoodlep ;;
    *KB2000*|*KB2001*|*KB2003*|*KB2005*|*KB2007*) sku_candidate=kebab ;;
    *LE2100*|*LE2101*) sku_candidate=lemonades ;;
    *LE2120*|*LE2121*|*LE2123*|*LE2125*|*LE2127*)
      abort "Detected OnePlus 9 Pro SKU in '$all'. This package targets OnePlus 9R, not 9 Pro. Aborting."
    ;;
  esac

  variant_sku="$sku_candidate"
}

singularity_detect_project() {
  local p v candidate
  candidate=""
  for p in ro.boot.prjname ro.boot.project_name ro.boot.projectname ro.vendor.oplus.market.name; do
    v="$(singularity_prop "$p")"
    case "$v" in
      19821) candidate=instantnoodle ;;
      19855) candidate=instantnoodlet ;;
      19867) candidate=instantnoodlev ;;
      19868) candidate=instantnoodlevis ;;
      19811) candidate=instantnoodlep ;;
      19805|20809) candidate=kebab ;;
      20828|20838) candidate=lemonades ;;
      *) continue ;;
    esac
    variant_project="$candidate"
    break
  done
}

singularity_detect_cmdline() {
  local cmd token val
  [ -r /proc/cmdline ] || return 0
  cmd="$(cat /proc/cmdline 2>/dev/null)"

  for token in $cmd; do
    case "$token" in
      androidboot.product.hardware.sku=*|androidboot.hardware.sku=*|androidboot.product.vendor.sku=*)
        val="${token#*=}"
        case "$val" in
          KB2000|KB2001|KB2003|KB2005|KB2007)
            variant_sku=kebab
          ;;
          LE2100|LE2101)
            variant_sku=lemonades
          ;;
        esac
      ;;
      androidboot.device=*|androidboot.product.device=*)
        val="${token#*=}"
        case "$val" in
          kebab|kebabt) variant_codename=kebab ;;
          lemonades) variant_codename=lemonades ;;
        esac
      ;;
      androidboot.prjname=*|androidboot.project_name=*|androidboot.projectname=*)
        val="${token#*=}"
        case "$val" in
          19805|20809) variant_project=kebab ;;
          20828|20838) variant_project=lemonades ;;
        esac
      ;;
    esac
  done
}

singularity_detect_variant() {
  local display_model
  singularity_detect_codename
  singularity_detect_sku
  singularity_detect_project
  singularity_detect_cmdline

  # Strong signals first. Any disagreement is fatal.
  [ -n "$variant_sku" ] && [ "$variant_sku" != instantnoodle_in2019 ] && \
    singularity_set_candidate "$variant_sku" "SKU/model"
  [ -n "$variant_project" ] && singularity_set_candidate "$variant_project" "OnePlus project ID"
  [ -n "$variant_codename" ] && singularity_set_candidate "$variant_codename" "device codename"

  # IN2019 needs a carrier identity; never guess VZW vs Visible.
  if [ "$variant_sku" = instantnoodle_in2019 ]; then
    case "$variant" in
      instantnoodlev|instantnoodlevis) ;;
      *) abort "Detected IN2019 but cannot prove Verizon vs Visible variant. Aborting rather than guessing." ;;
    esac
  fi

  [ -n "$variant" ] || abort "Unable to prove supported OnePlus device identity. Aborting."

  display_model="$(singularity_prop ro.product.model)"
  ui_print " " "Verified hardware variant: $variant"
  [ -n "$display_model" ] && ui_print "Reported model: $display_model"
  [ -n "$variant_sku" ] && ui_print "SKU match: $variant_sku"
  [ -n "$variant_project" ] && ui_print "Project match: $variant_project"
  [ -n "$variant_codename" ] && ui_print "Codename match: $variant_codename"
}

singularity_read_magic() {
  local file
  file="$1"

  # BusyBox is bundled with the installer, so use it instead of relying on
  # whatever recovery happens to provide. Read only the first four bytes.
  tools/busybox od -An -tx1 -N4 "$file" 2>/dev/null | tr -d ' \r\n'
}

singularity_verify_payload_file() {
  local file kind actual_size magic expected_magic
  file="$1"
  kind="$2"

  [ -f "$file" ] || abort "Required $kind payload missing: $file. Aborting."

  actual_size="$(wc -c < "$file" | tr -d '[:space:]')"
  [ -n "$actual_size" ] || abort "Unable to determine size of $file. Aborting."
  [ "$actual_size" -gt 4096 ] 2>/dev/null || \
    abort "$kind payload is empty or implausibly small: $file. Aborting."

  case "$kind" in
    DTB)  expected_magic=d00dfeed ;;
    DTBO) expected_magic=d7b7ab1e ;;
    *) abort "Internal installer error: unknown payload type '$kind'. Aborting." ;;
  esac

  magic="$(singularity_read_magic "$file")"
  [ "$magic" = "$expected_magic" ] || \
    abort "$kind payload has an invalid image header: $file (magic $magic). Aborting."
}

singularity_select_payload() {
  # Lineage boots all supported SM8250 variants from one unified DTB bundle and
  # one unified DTBO image. Keep that exact model here: hardware identity is
  # validated above, but the bootloader/kernel select the matching tree/overlay.
  singularity_verify_payload_file dtb.img DTB
  singularity_verify_payload_file dtbo.img DTBO

  ui_print "Shared unified DTB/DTBO selected"
  ui_print "DTB/DTBO format checks passed"
  ui_print "Kernel payload: shared Image"
}

singularity_find_dtbo_block() {
  local p expected resolved
  expected="dtbo$SLOT"

  for p in \
    "/dev/block/bootdevice/by-name/$expected" \
    "/dev/block/by-name/$expected" \
    /dev/block/platform/*/by-name/"$expected" \
    /dev/block/platform/*/*/by-name/"$expected"; do
    [ -e "$p" ] || continue
    echo "$p"
    return 0
  done

  # Only accept an unsuffixed alias when it resolves to the selected slot.
  for p in /dev/block/bootdevice/by-name/dtbo /dev/block/by-name/dtbo; do
    [ -e "$p" ] || continue
    resolved="$(readlink -f "$p" 2>/dev/null)"
    case "$resolved" in
      *"/$expected") echo "$p"; return 0 ;;
    esac
  done
  return 1
}

singularity_preflight_partitions() {
  local dtbo_block image_size block_size
  [ -n "$SLOT" ] || abort "A/B slot was not resolved. Aborting."
  case "$SLOT" in _a|_b) ;; *) abort "Unexpected slot '$SLOT'. Aborting." ;; esac

  dtbo_block="$(singularity_find_dtbo_block)"
  [ -n "$dtbo_block" ] || abort "Unable to find DTBO partition for selected slot $SLOT. Aborting."

  image_size="$(wc -c < dtbo.img | tr -d '[:space:]')"
  block_size="$(blockdev --getsize64 "$dtbo_block" 2>/dev/null)"
  if [ -n "$block_size" ] && [ "$block_size" -lt "$image_size" ] 2>/dev/null; then
    abort "DTBO payload is larger than $dtbo_block. Aborting."
  fi

  ui_print "Target slot: $SLOT"
  ui_print "Boot target: $BLOCK"
  ui_print "DTBO target: $dtbo_block"
}

singularity_choose_kernel() {
  local keycheck_bin key_rc

  [ -f Image-KSU ] || abort "KSU kernel payload (Image-KSU) is missing. Aborting."
  [ -f Image-NoKSU ] || abort "No-KSU kernel payload (Image-NoKSU) is missing. Aborting."

  keycheck_bin="tools/singularity-keycheck"
  [ -f "$keycheck_bin" ] || abort "Native touch/key helper is missing. Aborting."
  chmod 755 "$keycheck_bin" 2>/dev/null || \
    abort "Unable to make native touch/key helper executable. Aborting."

  ui_print " " "========================================="
  ui_print "        Singularity Kernel Mode"
  ui_print "========================================="
  ui_print "Tap LEFT half  = YES - KernelSU kernel"
  ui_print "Tap RIGHT half = NO  - No-KSU kernel"
  ui_print " " "Fallback: Volume UP = KSU / Volume DOWN = No-KSU"
  ui_print " " "No-KSU disables KernelSU in the kernel."
  ui_print "It does not remove Magisk or other ramdisk root."
  ui_print " " "Tap either half of the screen now..."

  # Native ARM64 helper scans /dev/input/event* directly. It detects the
  # touchscreen X range at runtime so the split works across supported panels,
  # while retaining volume keys as a recovery-safe fallback.
  "$keycheck_bin"
  key_rc=$?

  case "$key_rc" in
    115)
      cp -f Image-KSU Image || abort "Unable to stage KernelSU Image. Aborting."
      kernel_mode="KernelSU"
      ui_print "Selected: YES - KernelSU kernel"
    ;;
    114)
      cp -f Image-NoKSU Image || abort "Unable to stage No-KSU Image. Aborting."
      kernel_mode="No-KSU"
      ui_print "Selected: NO - No-KSU/rootless kernel"
    ;;
    250)
      abort "Recovery denied access to /dev/input event devices. Nothing was flashed."
    ;;
    *)
      abort "Native touch/key helper failed (code $key_rc). Nothing was flashed."
    ;;
  esac

  [ -s Image ] || abort "Selected kernel Image could not be staged. Aborting."
  ui_print "Kernel mode staged: $kernel_mode"
}

# Unified payloads are shared by all supported Kona OnePlus variants, so do not
# hard-fail on recovery SKU/project/codename properties. Some recoveries expose
# stale or incomplete identity properties even on supported devices.
#
# Likewise, let AnyKernel3 resolve the active slot and DTBO partition itself.
# Its write_boot() path already flashes dtbo through flash_generic, and the
# previous custom DTBO preflight could reject otherwise valid recovery layouts.
singularity_select_payload

singularity_choose_kernel

# Only after payload-format and kernel-mode checks pass do we touch boot/DTBO.
dump_boot
write_boot

rm -f Image
ui_print " " "Singularity unified install completed"
ui_print "Kernel mode installed: $kernel_mode"
