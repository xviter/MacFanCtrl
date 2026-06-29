#!/bin/bash
# 安装 MacFanCtrl Helper（特权 daemon）
# 用法：双击 .command 或 在终端运行 ./install-helper.command

set -euo pipefail

# 自动定位同目录下的 MacFanCtrl.app
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

# 优先在脚本所在目录找；找不到再尝试 /Applications
if [ -d "$SCRIPT_DIR/MacFanCtrl.app" ]; then
    APP="$SCRIPT_DIR/MacFanCtrl.app"
elif [ -d "/Applications/MacFanCtrl.app" ]; then
    APP="/Applications/MacFanCtrl.app"
else
    echo "❌ 找不到 MacFanCtrl.app。"
    echo "   请先把 MacFanCtrl.app 拖到 /Applications/，再运行此脚本。"
    exit 1
fi

HELPER_BIN="$APP/Contents/MacOS/MacFanCtrlHelper"
LABEL="com.zhujun.macfanctrl.helper"
PLIST_DST="/Library/LaunchDaemons/${LABEL}.plist"
TMP_PLIST="/tmp/${LABEL}.plist"

echo "Helper 路径: $HELPER_BIN"
echo "正在准备安装到 $PLIST_DST ..."

cat > "$TMP_PLIST" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>${LABEL}</string>
    <key>Program</key><string>${HELPER_BIN}</string>
    <key>MachServices</key>
    <dict>
        <key>${LABEL}</key>
        <true/>
    </dict>
    <key>KeepAlive</key><false/>
    <key>RunAtLoad</key><false/>
    <key>StandardOutPath</key><string>/tmp/macfanctrl-helper.out.log</string>
    <key>StandardErrorPath</key><string>/tmp/macfanctrl-helper.err.log</string>
</dict>
</plist>
EOF

echo ""
echo "下面将使用 sudo 把 Helper 安装到系统（会提示输入登录密码）："
echo ""

osascript -e "do shell script \"
  launchctl bootout system $PLIST_DST 2>/dev/null;
  cp $TMP_PLIST $PLIST_DST &&
  chown root:wheel $PLIST_DST &&
  chmod 644 $PLIST_DST &&
  launchctl bootstrap system $PLIST_DST &&
  echo INSTALLED_OK
\" with administrator privileges"

echo ""
echo "✅ Helper 已安装到 $PLIST_DST"
echo "   现在打开 MacFanCtrl.app，主窗口顶部应显示绿色「Helper 已连接」。"
echo ""
echo "想卸载？运行 uninstall-helper.command"
