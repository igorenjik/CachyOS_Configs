#!/usr/bin/env bash
# Prints a ready-to-send kernel patch adding THIS machine's board to
# yc_acp_quirk_table. Fill in your name/email, then send to the ALSA /
# linux-sound mailing list so the fix lands upstream for everyone.
set -euo pipefail
rd() { cat "/sys/class/dmi/id/$1" 2>/dev/null | tr -d '\n'; }
BV="$(rd board_vendor)"; BN="$(rd board_name)"
SV="$(rd sys_vendor)";   PN="$(rd product_name)"
cat <<PATCH
Subject: [PATCH] ASoC: amd: yc: Enable internal DMIC on ${SV} ${PN}

The internal digital microphone on the ${SV} ${PN} is connected to the
ACP6x and is not enabled by default because the board is missing from
the DMI quirk table. Add it so the DMIC card is created.

board_vendor : ${BV}
board_name   : ${BN}
sys_vendor   : ${SV}
product_name : ${PN}

Signed-off-by: YOUR NAME <your@email>
---
 sound/soc/amd/yc/acp6x-mach.c | 7 +++++++
 1 file changed, 7 insertions(+)

--- a/sound/soc/amd/yc/acp6x-mach.c
+++ b/sound/soc/amd/yc/acp6x-mach.c
@@ -47,6 +47,13 @@ static const struct dmi_system_id yc_acp_quirk_table[] = {
 static const struct dmi_system_id yc_acp_quirk_table[] = {
+	{
+		.driver_data = &acp6x_card,
+		.matches = {
+			DMI_MATCH(DMI_BOARD_VENDOR, "${BV}"),
+			DMI_MATCH(DMI_BOARD_NAME, "${BN}"),
+		}
+	},
 	{
 		.driver_data = &acp6x_card,
 		.matches = {
PATCH
