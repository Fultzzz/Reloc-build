#!/usr/bin/env bash
# Reloc 一键构建 + 打包未签名 IPA
# 用法: ./build_ipa.sh [输出目录，默认 build]
set -euo pipefail

cd "$(dirname "$0")"
OUT="${1:-build}"

info() { printf '\033[1;34m[Reloc]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[错误]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------- 1. 环境检查 ----------
xcode-select -p >/dev/null 2>&1 || die "未安装 Xcode Command Line Tools"
if ! xcode-select -p | grep -q "Xcode.app"; then
  die "当前生效的是 Command Line Tools，不是完整 Xcode。
      请从 App Store 安装 Xcode 后执行:
        sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
        sudo xcodebuild -license accept
        xcodebuild -runFirstLaunch"
fi
command -v xcodebuild >/dev/null || die "找不到 xcodebuild"
command -v xcodegen  >/dev/null || die "找不到 xcodegen，请先执行: brew install xcodegen"

# ---------- 2. MFi-v3 凭据检查 ----------
MFI_DIR="Reloc/Resources/MFi"
MISSING=0
[ -s "$MFI_DIR/certificate.p7b" ] || { info "缺少 $MFI_DIR/certificate.p7b"; MISSING=1; }
[ -s "$MFI_DIR/identity.pk8" ]    || { info "缺少 $MFI_DIR/identity.pk8";    MISSING=1; }
if [ "$MISSING" -eq 1 ]; then
  info "警告: 没有 MFi-v3 凭据。App 仍可编译安装，但启动后 MFi 鉴权不可用，
      虚拟外设定位注入会失败（界面会停在 MFi 未就绪状态）。"
  info "继续编译（仅用于验证工程可构建 / 练习自签）..."
fi

# ---------- 3. 生成工程 ----------
info "xcodegen generate"
xcodegen generate

# ---------- 4. 编译（不签名） ----------
info "xcodebuild (Release, iphoneos, CODE_SIGNING_ALLOWED=NO)"
xcodebuild build \
  -project Reloc.xcodeproj \
  -scheme Reloc \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath "$OUT/DerivedData" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  | grep -E "error:|warning: .*(deprecated|unused)|BUILD (SUCCEEDED|FAILED)" || true

APP="$OUT/DerivedData/Build/Products/Release-iphoneos/Reloc.app"
[ -d "$APP" ] || die "编译产物不存在: $APP"

# ---------- 5. 打包 Payload/Reloc.app -> Reloc.ipa ----------
info "打包 IPA"
rm -rf "$OUT/Payload"
mkdir -p "$OUT/Payload"
ditto "$APP" "$OUT/Payload/Reloc.app"
(cd "$OUT" && rm -f Reloc.ipa && zip -qry Reloc.ipa Payload)

info "完成: $(pwd)/$OUT/Reloc.ipa ($(du -h "$OUT/Reloc.ipa" | cut -f1))"
info "校验结构:"
unzip -l "$OUT/Reloc.ipa" | sed -n '1,6p'
info "下一步: 用 Sideloadly / AltStore / ESign 对这个 IPA 自签安装。"
