#!/bin/bash
# 卸载 MacFanCtrl Helper
set -euo pipefail

LABEL="com.zhujun.macfanctrl.helper"
PLIST="/Library/LaunchDaemons/${LABEL}.plist"

echo "卸载 MacFanCtrl Helper..."
echo ""

osascript -e "do shell script \"
  launchctl bootout system $PLIST 2>/dev/null;
  rm -f $PLIST &&
  echo UNINSTALLED_OK
\" with administrator privileges"

echo ""
echo "✅ Helper 已卸载。"
