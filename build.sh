#!/bin/bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

CACHE_DIR="${DIR}/.cache"
mkdir -p "$CACHE_DIR"

# A macOS 27.3 SDK can be newer than the installed clang (tapi rejects its arm64e.x1
# architecture). If the default SDK cannot link a trivial program, fall back to the
# newest installed SDK that does, so local builds keep working without a full Xcode update.
CLANG_SDK_FLAG=""
SWIFT_SDK_FLAG=""
# Without an explicit deployment target recent Swift toolchains stamp the binary
# with a future minos (28.0 on this machine), which LaunchServices refuses to
# launch on the current OS (kLSUnsupportedLaunchArchErr). Match Info.plist.
ARCH="$(uname -m)"
MACOS_MIN="13.0"
SDK_PROBE="$CACHE_DIR/sdk-probe.c"
printf 'int main(void) { return 0; }\n' > "$SDK_PROBE"
if ! clang "$SDK_PROBE" -o "$CACHE_DIR/sdk-probe" >/dev/null 2>&1; then
  for sdk in $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX2*.sdk 2>/dev/null | sort -rV); do
    if clang -isysroot "$sdk" "$SDK_PROBE" -o "$CACHE_DIR/sdk-probe" >/dev/null 2>&1; then
      CLANG_SDK_FLAG="-isysroot $sdk"
      SWIFT_SDK_FLAG="-sdk $sdk"
      echo "==> 默认 SDK 与当前编译器不兼容，改用 SDK: $sdk"
      break
    fi
  done
fi

echo "==> 正在编译限充 SMC 助手..."
clang $CLANG_SDK_FLAG -O2 -Wall -Wextra -mmacosx-version-min=$MACOS_MIN \
  -framework IOKit -framework CoreFoundation \
  Native/batteryflow-smc.c -o batteryflow-smc

echo "==> 正在编译 BatteryFlow (Swift原生极轻量菜单栏应用)..."

swiftc $SWIFT_SDK_FLAG -O -swift-version 6 -target "$ARCH-apple-macosx$MACOS_MIN" \
  -module-cache-path "$CACHE_DIR" \
  -parse-as-library \
  Sources/BatteryFlow/L10n.swift \
  Sources/BatteryFlow/Models/PowerModels.swift \
  Sources/BatteryFlow/Services/SMCController.swift \
  Sources/BatteryFlow/Services/ChargeLimiter.swift \
  Sources/BatteryFlow/Services/NativeChargeLimiter.swift \
  Sources/BatteryFlow/Services/SMCReader.swift \
  Sources/BatteryFlow/Services/PowerManager.swift \
  Sources/BatteryFlow/Services/LaunchAtLogin.swift \
  Sources/BatteryFlow/Views/RollingNumberText.swift \
  Sources/BatteryFlow/Views/DualBranchSankeyView.swift \
  Sources/BatteryFlow/Views/MenuBarView.swift \
  Sources/BatteryFlow/BatteryFlowApp.swift \
  -o BatteryFlow

echo "==> 组装 BatteryFlow.app Bundle..."
mkdir -p BatteryFlow.app/Contents/MacOS
mkdir -p BatteryFlow.app/Contents/Resources
cp BatteryFlow BatteryFlow.app/Contents/MacOS/
cp Resources/Info.plist BatteryFlow.app/Contents/Info.plist
rm -rf BatteryFlow.app/Contents/Resources/*.lproj
rm -f BatteryFlow.app/Contents/Resources/install-helper.sh
cp -R Resources/*.lproj BatteryFlow.app/Contents/Resources/
if [ -f AppIcon.icns ]; then
  cp AppIcon.icns BatteryFlow.app/Contents/Resources/AppIcon.icns
fi
cp batteryflow-smc BatteryFlow.app/Contents/Resources/batteryflow-smc

# Ad-hoc sign the App Bundle to prevent macOS SIGKILL caused by signature mismatch with resources
codesign --force --deep --sign - BatteryFlow.app >/dev/null 2>&1 || true

echo "==> 编译完成！"
echo "二进制大小: $(ls -lh BatteryFlow | awk '{print $5}')"
echo "App 路径: ${DIR}/BatteryFlow.app"
