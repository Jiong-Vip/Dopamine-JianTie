#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
fail=0
pass() { printf 'PASS: %s\n' "$1"; }
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

[ -f Makefile ] || fail '根 Makefile 缺失'
[ -f control ] || fail '根 control 缺失'
[ -f Tweak/JianTie.plist ] || fail 'Tweak plist 缺失'
[ -f CC/Info.plist ] || fail 'CC Info.plist 缺失'
[ -f layout/DEBIAN/postrm ] || fail 'postrm 不可执行'
pass '工程文件和 postrm 权限'

grep -Fq 'TARGET := iphone:clang:16.5:16.0' Makefile Tweak/Makefile CC/Makefile || fail 'TARGET 不符合 SPEC'
grep -Fq 'ARCHS = arm64 arm64e' Makefile Tweak/Makefile CC/Makefile || fail 'ARCHS 不符合 SPEC'
grep -Fq 'THEOS_PACKAGE_SCHEME = rootless' Makefile Tweak/Makefile CC/Makefile || fail 'rootless scheme 缺失'
grep -Fq 'tweak.mk' Tweak/Makefile || fail 'Tweak 未使用 tweak.mk'
grep -Fq 'bundle.mk' CC/Makefile || fail 'CC 未使用 bundle.mk'
grep -Fq 'ControlCenterUIKit' CC/Makefile || fail 'CC PRIVATE_FRAMEWORKS 缺失'
pass 'Theos 构建设置'

# Filter must name exactly SpringBoard and no other bundle identifier.
grep -Fq '<string>com.apple.springboard</string>' Tweak/JianTie.plist || fail 'Filter 不是 SpringBoard'
if grep -E '<string>com\.apple\.[^<]+</string>' Tweak/JianTie.plist | grep -vFq '<string>com.apple.springboard</string>'; then
    fail 'Filter 含有非 SpringBoard bundle'
fi
pass 'Filter 仅注入 SpringBoard'

# Network APIs are forbidden in implementation sources.
if grep -RInE 'NSURLSession|NSURLConnection|(^|[^A-Za-z_])socket[[:space:]]*\(' Tweak CC; then
    fail '发现网络 API'
fi
pass '源码未发现网络 API'

# Logger call sites must use fixed event formats and never interpolate an object.
if grep -RInE 'JTLog\([^;]*%[@p]' Tweak --include='*.m'; then
    fail '日志调用疑似插入对象或指针'
fi
if grep -RInE 'JTLog\([^;]*(clipboard|pasteboard|content|value|text)[[:space:]]*[,)]' Tweak --include='*.m'; then
    fail '日志调用疑似携带剪贴板内容变量'
fi
pass '日志调用只记录事件、长度和状态'

grep -Fq 'Package: com.jiong.jiantie' control || fail 'control Package 缺失'
grep -Fq 'Name: 简贴' control || fail 'control Name 缺失'
version=$(sed -n 's/^Version: //p' control)
[ -n "$version" ] || fail 'control Version 缺失'
grep -Fq "粘贴板 V $version By Jiong" Tweak/JianTiePanel.m || fail '面板标题版本与 control 不一致'
grep -Fq "<string>$version</string>" CC/Info.plist CC/Resources/Info.plist || fail 'CC Info.plist 版本与 control 不一致'
grep -Fq 'JianTiePasteHook.m' scripts/build.sh || fail 'build.sh 未包含 JianTiePasteHook.m'
grep -Fq 'JianTiePasteHook.m' Tweak/Makefile || fail 'Tweak Makefile 未包含 JianTiePasteHook.m'
grep -Fq 'Architecture: iphoneos-arm64' control || fail 'control Architecture 缺失'
grep -Fq 'Section: Tweaks' control || fail 'control Section 缺失'
grep -Fq 'Depends: firmware (>= 16.0), ellekit, com.opa334.ccsupport' control || fail 'control Depends 缺失'
pass 'control 字段齐全'

grep -Fq 'CFBundleIdentifier</key>' CC/Info.plist || fail 'CC bundle identifier 缺失'
grep -Fq 'com.jiong.jiantie.cc' CC/Info.plist || fail 'CC bundle identifier 错误'
grep -Fq 'doc.on.clipboard' CC/JianTieCC.m || fail 'CC iconGlyph 缺失'
grep -Fq 'com.jiong.jiantie.toggle' CC/JianTieCC.m Tweak/Tweak.m || fail 'Darwin 通知名称缺失'
grep -Fq 'rm -rf /var/mobile/Library/JianTie' layout/DEBIAN/postrm || fail 'postrm 未删除数据目录'
pass 'CC 模块和卸载逻辑'

printf '静态检查完成\n'
