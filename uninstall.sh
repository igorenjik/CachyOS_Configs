#!/usr/bin/env bash
# Remove the DKMS quirk and restore the stock kernel module.
set -euo pipefail
PKG="acp6x-dmic-fix"; VER="1.0"
[ "$(id -u)" -eq 0 ] || { echo "запусти через sudo"; exit 1; }
echo "==> Удаляю DKMS-модуль ${PKG}/${VER}"
dkms remove "${PKG}/${VER}" --all 2>/dev/null || true
rm -rf "/usr/src/${PKG}-${VER}"
depmod -a
echo "==> Готово. Сток-модуль восстановлен. Перезагрузись для чистоты."
