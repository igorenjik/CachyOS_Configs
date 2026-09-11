#!/usr/bin/env bash
#
# acp6x-dmic-fix — enable the internal digital microphone (DMIC) on AMD
# ACP6x ("Yellow Carp") laptops whose board is missing from the kernel's
# yc_acp_quirk_table. Auto-detects YOUR board from DMI, builds a patched
# snd-soc-acp6x-mach module via DKMS (survives kernel updates).
#
# Usage:
#   sudo ./install.sh                 # auto-detect this machine's board
#   sudo ./install.sh --vendor "MDC" --name "HerbagEX_MDU"   # manual override
#   curl -fsSL <raw-url>/install.sh | sudo bash
#
set -euo pipefail

PKG="acp6x-dmic-fix"
VER="1.0"
SRC="/usr/src/${PKG}-${VER}"
BASE_URL="https://raw.githubusercontent.com/torvalds/linux"
YC_DIR="sound/soc/amd/yc"

c_info()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
c_ok()    { printf '\033[1;32m  ok:\033[0m %s\n' "$*"; }
c_warn()  { printf '\033[1;33m  !:\033[0m %s\n' "$*"; }
c_err()   { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; }

[ "$(id -u)" -eq 0 ] || { c_err "запусти через sudo (нужны права root)."; exit 1; }

# ---- parse args ----
OVR_VENDOR=""; OVR_NAME=""
while [ $# -gt 0 ]; do
  case "$1" in
    --vendor) OVR_VENDOR="${2:-}"; shift 2;;
    --name)   OVR_NAME="${2:-}"; shift 2;;
    -h|--help) grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0;;
    *) c_err "неизвестный аргумент: $1"; exit 1;;
  esac
done

# ---- 1. sanity gate: is this an ACP6x machine that needs the fix? ----
c_info "Проверка железа (AMD ACP6x)…"
if ! lspci 2>/dev/null | grep -qiE "ACP/ACP3X/ACP6x|Audio Coprocessor"; then
  c_warn "ACP-сопроцессор не найден в lspci."
fi
if ! modinfo snd_soc_acp6x_mach >/dev/null 2>&1; then
  c_err "Модуль snd_soc_acp6x_mach не входит в это ядро — это не ACP6x-машина. Прерываю."
  exit 1
fi
if arecord -l 2>/dev/null | grep -qi "acp6x"; then
  c_warn "Карта acp6x DMIC уже присутствует — фикс, похоже, не нужен. Продолжаю по запросу."
fi
c_ok "ACP6x-драйвер в ядре есть."

# ---- 2. detect board DMI ----
read_dmi() { cat "/sys/class/dmi/id/$1" 2>/dev/null | tr -d '\n'; }
if [ -n "$OVR_VENDOR" ] && [ -n "$OVR_NAME" ]; then
  BV="$OVR_VENDOR"; BN="$OVR_NAME"; MATCH_KEY="DMI_BOARD_NAME"
else
  BV="$(read_dmi board_vendor)"; BN="$(read_dmi board_name)"; MATCH_KEY="DMI_BOARD_NAME"
  if [ -z "$BV" ] || [ -z "$BN" ]; then
    BV="$(read_dmi sys_vendor)"; BN="$(read_dmi product_name)"; MATCH_KEY="DMI_PRODUCT_NAME"
  fi
fi
[ -n "$BV" ] && [ -n "$BN" ] || { c_err "не удалось прочитать DMI платы."; exit 1; }
c_info "Плата: vendor='${BV}'  name='${BN}'  (match по ${MATCH_KEY})"

# ---- 3. dependencies ----
c_info "Установка зависимостей…"
KREL="$(uname -r)"
if [ ! -d "/lib/modules/${KREL}/build" ]; then
  # Fedora kernels need dnf even when pacman exists (distrobox/arch-chroot hybrids).
  if [[ "$KREL" == *".fc"* ]] || grep -qiE '^ID=(fedora|rhel|centos|rocky|alma)' /etc/os-release 2>/dev/null; then
    dnf install -y dkms kernel-devel kernel-headers gcc make
  elif command -v pacman >/dev/null 2>&1; then
    flavor="${KREL#*-}"; flavor="${flavor#*-}"   # best-effort flavor strip
    hdr="linux-headers"
    case "$KREL" in
      *cachyos-rc) hdr="linux-cachyos-rc-headers";;
      *cachyos)    hdr="linux-cachyos-headers";;
      *-lts)       hdr="linux-lts-headers";;
      *-zen)       hdr="linux-zen-headers";;
    esac
    pacman -Sy --needed --noconfirm dkms base-devel "$hdr"
  elif command -v apt >/dev/null 2>&1; then
    apt update && apt install -y dkms build-essential "linux-headers-${KREL}"
  elif command -v dnf >/dev/null 2>&1; then
    dnf install -y dkms kernel-devel kernel-headers gcc make
  else
    c_err "не распознан пакетный менеджер — поставь вручную: dkms, build tools, kernel headers."; exit 1
  fi
  [ -d "/lib/modules/${KREL}/build" ] || { c_err "headers для ${KREL} нет после установки (обычно: загрузись в новейшее установленное ядро и повтори)."; exit 1; }
else
  command -v dkms >/dev/null 2>&1 || { c_err "нет dkms — поставь пакет dkms."; exit 1; }
fi
c_ok "Зависимости на месте."

# ---- 4. fetch matching kernel source ----
# derive vX.Y tag from running kernel (e.g. 7.1.0-rc7-... -> v7.1)
kv="$(echo "$KREL" | grep -oE '^[0-9]+\.[0-9]+')"
TAG="v${kv}"
c_info "Качаю исходник драйвера под ядро ${kv} (тег ${TAG})…"
mkdir -p "$SRC"
fetch_ok=1
for f in acp6x-mach.c acp6x.h acp6x_chip_offset_byte.h; do
  if ! curl -fsSL "${BASE_URL}/${TAG}/${YC_DIR}/${f}" -o "${SRC}/${f}"; then
    fetch_ok=0; break
  fi
done
if [ "$fetch_ok" -ne 1 ]; then
  c_warn "тег ${TAG} недоступен, пробую master…"
  for f in acp6x-mach.c acp6x.h acp6x_chip_offset_byte.h; do
    curl -fsSL "${BASE_URL}/master/${YC_DIR}/${f}" -o "${SRC}/${f}"
  done
fi
c_ok "Исходник получен."

# ---- 5. inject this board into the quirk table ----
c_info "Вставляю плату в таблицу квирков…"
python3 - "$SRC/acp6x-mach.c" "$BV" "$BN" "$MATCH_KEY" <<'PY'
import sys
path, bv, bn, key = sys.argv[1:5]
src = open(path, encoding="utf-8").read()
needle = "static const struct dmi_system_id yc_acp_quirk_table[] = {"
entry = ('\n\t{\n\t\t.driver_data = &acp6x_card,\n\t\t.matches = {\n'
         f'\t\t\tDMI_MATCH(DMI_BOARD_VENDOR, "{bv}"),\n'
         f'\t\t\tDMI_MATCH({key}, "{bn}"),\n'
         '\t\t}\n\t},')
if f'"{bn}"' in src:
    print("  (уже присутствует, пропускаю)")
else:
    src = src.replace(needle, needle + entry, 1)
    open(path, "w", encoding="utf-8").write(src)
PY
c_ok "Квирк добавлен."

# ---- 6. write Makefile + dkms.conf ----
cat > "${SRC}/Makefile" <<'MK'
obj-m += snd-soc-acp6x-mach.o
snd-soc-acp6x-mach-objs := acp6x-mach.o
KDIR ?= /lib/modules/$(shell uname -r)/build
PWD  := $(shell pwd)
all:
	$(MAKE) -C $(KDIR) M=$(PWD) modules
clean:
	$(MAKE) -C $(KDIR) M=$(PWD) clean
MK

cat > "${SRC}/dkms.conf" <<DK
PACKAGE_NAME="${PKG}"
PACKAGE_VERSION="${VER}"
MAKE[0]="make -C \${kernel_source_dir} M=\${dkms_tree}/\${PACKAGE_NAME}/\${PACKAGE_VERSION}/build modules"
CLEAN="make -C \${kernel_source_dir} M=\${dkms_tree}/\${PACKAGE_NAME}/\${PACKAGE_VERSION}/build clean"
BUILT_MODULE_NAME[0]="snd-soc-acp6x-mach"
DEST_MODULE_LOCATION[0]="/updates"
AUTOINSTALL="yes"
DK

# ---- 7. DKMS ----
c_info "Сборка и установка через DKMS…"
dkms remove "${PKG}/${VER}" --all >/dev/null 2>&1 || true
dkms add    "${PKG}/${VER}"
dkms build  "${PKG}/${VER}"
dkms install "${PKG}/${VER}"
depmod -a
c_ok "Модуль собран и установлен."

echo
dkms status | grep "$PKG" || true
echo
c_ok "Готово! Чтобы завершить — перезагрузись (надёжнее всего):"
echo "    reboot"
echo
echo "После загрузки проверь:"
echo "    arecord -l | grep -i acp6x      # должна быть карта 'acp6x ... DMIC capture'"
echo "    dmesg | grep -i 'ACP DMIC'      # 'Enabling ACP DMIC support via DMI'"
echo
echo "Помоги другим: отправь свою плату в апстрим-ядро —"
echo "    ./contrib/print-upstream-patch.sh"
