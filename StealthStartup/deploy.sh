#!/bin/bash

# Exit immediately if any command fails
set -e

echo "🚀 Bumping build number..."
# 1. Automatically increments the build number (e.g., 1 -> 2)
agvtool next-version -all

echo "📦 Archiving the app..."
# 2. Archive the app
xcodebuild archive -workspace StealthStartup.xcworkspace -scheme YourScheme -archivePath ./build/YourApp.xcarchive

echo "📤 Uploading to TestFlight..."
# 3. Export and Upload directly to TestFlight
xcodebuild -exportArchive -archivePath ./build/StealthStartup.xcarchive -exportPath ./build -exportOptionsPlist exportOptions.plist

echo "✅ Done!"