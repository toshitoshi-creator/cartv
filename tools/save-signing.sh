#!/bin/sh
# Saves the Bundle ID and Team you chose in Xcode into ios/Signing.local.xcconfig,
# so they are kept when the project is regenerated with xcodegen.
set -e
cd "$(dirname "$0")/../ios"
pbx=CarTV.xcodeproj/project.pbxproj
[ -f "$pbx" ] || { echo "CarTV.xcodeproj がありません"; exit 1; }

team=$(grep -Eo 'DEVELOPMENT_TEAM = "?[A-Z0-9]{10}"?;' "$pbx" | head -1 | grep -Eo '[A-Z0-9]{10}' || true)
bid=$(grep -Eo 'PRODUCT_BUNDLE_IDENTIFIER = "?[A-Za-z0-9.-]+"?;' "$pbx" | grep -v '\.Broadcast' \
      | sed -E 's/.*= "?([^";]+)"?;/\1/' | head -1)

if [ -z "$team" ] || [ -z "$bid" ]; then
  if [ -f Signing.local.xcconfig ]; then
    echo "Xcode プロジェクトに署名設定が見つかりません。既存の Signing.local.xcconfig を使います:"
    cat Signing.local.xcconfig
    exit 0
  fi
  echo "Team または Bundle Identifier が見つかりません。Xcode で設定してから再実行してください。"
  exit 1
fi

printf 'CARTV_BUNDLE_ID = %s\nDEVELOPMENT_TEAM = %s\n' "$bid" "$team" > Signing.local.xcconfig
echo "保存しました (ios/Signing.local.xcconfig):"
cat Signing.local.xcconfig
