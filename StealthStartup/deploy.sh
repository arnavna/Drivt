#!/bin/bash

# Exit immediately if any command fails
set -e

echo "🚀 Bumping build number..."
agvtool next-version -all

echo "📦 Archiving the app..."
# We changed -workspace to -project, and replaced YourScheme with StealthStartup
xcodebuild archive -project StealthStartup.xcodeproj -scheme StealthStartup -archivePath ./build/StealthStartup.xcarchive

echo "📤 Uploading to TestFlight..."
# We updated the archive path here to match
xcodebuild -exportArchive -archivePath ./build/StealthStartup.xcarchive -exportPath ./build -exportOptionsPlist exportOptions.plist

echo "✅ Done!"