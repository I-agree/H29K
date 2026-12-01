#!/bin/bash
# https://github.com/P3TERX/Actions-OpenWrt
# File name: diy-part2.sh
# Description: OpenWrt DIY script part 2 (After Update feeds)

set -euo pipefail  # 严格报错模式：任一非条件命令失败立即终止

# =================================================================================
# 1. 🎯 工业级自愈补丁：将 rk3528-hinlink-h29k 安全注册进内核 Makefile
# =================================================================================
# 使用原生 Shell 循环替代 ls/find 管道，100% 免疫 set -e 报错自杀机制
PATCH_DIR=""
for d in target/linux/rockchip/patches-6.18 target/linux/rockchip/patches-*; do
    if [ -d "$d" ]; then
        PATCH_DIR="$d"
        break
    fi
done

if [ -n "$PATCH_DIR" ]; then
    echo "📥 侦测到目标内核补丁阵列: $PATCH_DIR，正在注入 H29K 标准差分补丁..."
    
    # 写入数学计数严密对齐的 Unified Diff 补丁，严防 Quilt 报 Hunk Header 错误
    cat << 'EOF' > "$PATCH_DIR/999-add-rk3528-hinlink-h29k-makefile.patch"
--- a/arch/arm64/boot/dts/rockchip/Makefile
+++ b/arch/arm64/boot/dts/rockchip/Makefile
@@ -93,1 +93,2 @@
 dtb-$(CONFIG_ARCH_ROCKCHIP) += rk3528-hinlink-h28k.dtb
+dtb-$(CONFIG_ARCH_ROCKCHIP) += rk3528-hinlink-h29k.dtb
EOF

    echo "✅ 严格数学对齐内核补丁已成功封印至 Quilt 队列！"
else
    echo "⚠️ 提示：未探测到 rockchip 补丁目录，跳过内核补丁修改。"
fi

# =================================================================================

# =================================================================================
# 2. 🎯 给 gst1-plugins-bad 启用 kmssink（HDMI 直出必需）
# =================================================================================
GST_BAD="feeds/packages/multimedia/gst1-plugins-bad"
GST_BAD_COMPILED="package/feeds/packages/gst1-plugins-bad"
KMS_PATCH="$(pwd)/package/multimedia/gmediarender/extras/0001-gst1-plugins-bad-enable-kmssink.patch"

if [ ! -f "$GST_BAD/Makefile" ]; then
    echo "❌ 未找到 $GST_BAD/Makefile，feeds 还没装好"
    exit 1
fi
if [ ! -f "$KMS_PATCH" ]; then
    echo "❌ 未找到补丁 $KMS_PATCH（diy-part1 的 download_and_check 可能失败了）"
    exit 1
fi

echo "🔧 正在为 gst1-plugins-bad 启用 kmssink..."
patch -p1 -d feeds/packages --forward < "$KMS_PATCH"

# package/feeds/*/gst1-plugins-bad 通常是软链（此时上面那一步已经生效）；
# 若它是实体目录，必须单独再打一遍，否则编译用的那份还是 disabled。
if [ -f "$GST_BAD_COMPILED/Makefile" ] && [ ! -L "$GST_BAD_COMPILED" ]; then
    grep -q "GstBuildPlugin,kms" "$GST_BAD_COMPILED/Makefile" \
        || patch -p3 -d "$GST_BAD_COMPILED" --forward < "$KMS_PATCH"
fi

grep -q "GstBuildPlugin,kms" "$GST_BAD/Makefile" || {
    echo "❌ kmssink 补丁未生效（$GST_BAD/Makefile）"
    exit 1
}
if [ -f "$GST_BAD_COMPILED/Makefile" ]; then
    grep -q "GstBuildPlugin,kms" "$GST_BAD_COMPILED/Makefile" || {
        echo "❌ kmssink 补丁未落到实际编译的 Makefile（$GST_BAD_COMPILED/Makefile）"
        exit 1
    }
fi

echo "✅ kmssink 已启用"
echo "   源文件:     $(grep -n 'GstBuildPlugin,kms' "$GST_BAD/Makefile")"
echo "   编译用:     $(grep -n 'GstBuildPlugin,kms' "${GST_BAD_COMPILED}/Makefile" 2>/dev/null || echo '（软链，同上）')"
echo "   插件开关:   $(grep -n '\-Dkms=' "$GST_BAD/Makefile")"

# =================================================================================

# =================================================================================
# 3. 🎯 MPD curl 输入插件：http/https 流一律按可 seek 处理
#    （修手机端拖进度条报 "Not seekable"、播放位置与进度条不符）
# =================================================================================
MPD_FEED="feeds/packages/sound/mpd"
MPD_FEED_COMPILED="package/feeds/packages/mpd"
MPD_PATCH="$(pwd)/package/mpd/extras/001-curl-http-seekable.patch"

if [ ! -f "$MPD_FEED/Makefile" ]; then
	echo "❌ 未找到 $MPD_FEED/Makefile，feeds 还没装好"
	exit 1
fi
if [ ! -f "$MPD_PATCH" ]; then
	echo "❌ 未找到补丁 $MPD_PATCH（diy-part1 的 download_and_check 可能失败了）"
	exit 1
fi

mkdir -p "$MPD_FEED/patches"
cp "$MPD_PATCH" "$MPD_FEED/patches/"

# package/feeds/* 若是实体目录（非软链），补丁目录要再放一份，否则编译用的那份没补丁
if [ -d "$MPD_FEED_COMPILED" ] && [ ! -L "$MPD_FEED_COMPILED" ]; then
	mkdir -p "$MPD_FEED_COMPILED/patches"
	cp "$MPD_PATCH" "$MPD_FEED_COMPILED/patches/"
fi

echo "✅ MPD curl seek 补丁已注入: $MPD_FEED/patches/"

# =================================================================================

# =================================================================================
# 4. 🎯 upmpdcli
# =================================================================================
UPMPD_FEED="feeds/packages/sound/upmpdcli"
UPMPD_FEED_COMPILED="package/feeds/packages/upmpdcli"
UPMPD_EXTRAS="$(pwd)/package/upmpdcli/extras"

if [ ! -f "$UPMPD_FEED/Makefile" ]; then
	echo "⚠️ 未找到 $UPMPD_FEED/Makefile，跳过 upmpdcli 补丁"
elif [ ! -d "$UPMPD_EXTRAS" ]; then
	echo "❌ 未找到目录 $UPMPD_EXTRAS（diy-part1 的 download_and_check 可能失败了）"
else
	mkdir -p "$UPMPD_FEED/patches"
	cp "$UPMPD_EXTRAS"/*.patch "$UPMPD_FEED/patches/"

	# package/feeds/* 若是实体目录（非软链），补丁目录要再放一份
	if [ -d "$UPMPD_FEED_COMPILED" ] && [ ! -L "$UPMPD_FEED_COMPILED" ]; then
		mkdir -p "$UPMPD_FEED_COMPILED/patches"
		cp "$UPMPD_EXTRAS"/*.patch "$UPMPD_FEED_COMPILED/patches/"
	fi

	echo "✅ upmpdcli 补丁已注入: $UPMPD_FEED/patches/ ($(ls "$UPMPD_EXTRAS"/*.patch 2>/dev/null | wc -l) 个)"
fi
# =================================================================================

# =================================================================================
# 5. 🎯 系统防火墙增强版（openwrt-sonic-fullcone）
# =================================================================================
# 一键应用所有补丁（适用于6.6、6.12、6.18）
# 全锥形 NAT（Full Cone NAT），无需额外勾选，fullcone 编译进现有 nft_masq.ko / xt_MASQUERADE.ko 模块
curl -sSL https://raw.githubusercontent.com/mufeng05/openwrt-sonic-fullcone/master/add_sonic_fullcone.sh | bash

# =================================================================================

# ===================== 赋权与开机自启 =====================
# echo "🔧 给可执行脚本添加运行权限"
chmod +x files/etc/init.d/99-bootanim
chmod +x files/usr/sbin/drm_play_arm64
chmod +x files/etc/uci-defaults/once-enable-bootanim
chmod 0755 files/usr/share/qmodem/led_scripts/misectel_led.sh
chmod +x files/usr/share/qmodem/led_scripts/misectel_led.sh
chmod 0755 package/luci-app-btmanager/root/usr/sbin/btmanager
chmod 0755 package/luci-app-btmanager/root/etc/init.d/btmanager
chmod 0755 package/luci-app-btmanager/root/etc/uci-defaults/99-btmanager
chmod 0755 package/bluez-alsa/files/bluealsa.init
chmod 0755 files/etc/init.d/mpd
chmod 0755 files/etc/init.d/upmpdcli
chmod 0755 files/etc/uci-defaults/99-h29k-dualrenderer
chmod 0755 files/lib/preinit/31_h29k_failsafe_guard
# ==============================================================

# ==============================================================================
# QModem FM350-GL 修复：权限 + 落地校验，等上游QModem修复以后，必须删除！
# ==============================================================================

for f in files/usr/share/qmodem/modem_dial.sh \
         files/usr/share/qmodem/cmds/modem_dial.sh \
         files/usr/share/qmodem/cmds/generic.sh \
         files/usr/share/qmodem/vendor/fibocom.sh; do
    if [ ! -s "$f" ]; then
        echo "❌ 缺少 $f（diy-part1 的下载可能失败了）"
        exit 1
    fi
done

chmod 755 files/usr/share/qmodem/modem_dial.sh \
          files/usr/share/qmodem/cmds/modem_dial.sh \
          files/usr/share/qmodem/cmds/generic.sh \
          files/usr/share/qmodem/vendor/fibocom.sh
chmod 644 files/www/luci-static/resources/qmodem/sms.js \
          files/www/luci-static/resources/view/qmodem/sms.js \
          files/www/luci-static/resources/view/qmodem/config_advanced.js

# --- 确认落地的是修复版（少一条就说明文件被上游覆盖/下载错了）---
check_marker() {
    if ! grep -q "$2" "$1"; then
        echo "❌ $1 里找不到标记 '$2'，不是修复版"
        exit 1
    fi
}
check_marker files/usr/share/qmodem/modem_dial.sh                                        'resolve_auto_apn'
check_marker files/usr/share/qmodem/cmds/generic.sh                                      'cmd_cfun_off'
check_marker files/usr/share/qmodem/vendor/fibocom.sh                                    'radio_restarted'
check_marker files/www/luci-static/resources/qmodem/sms.js                               'ready_degraded'
check_marker files/www/luci-static/resources/view/qmodem/sms.js                          'pending_use_ubus'
check_marker files/www/luci-static/resources/view/qmodem/config_advanced.js              'radioRestarted'
echo "✅ QModem FM350 修复文件已落地并校验通过"

echo "🚀 H29K专用代码已经准备就绪，即将开始正式编译！"
