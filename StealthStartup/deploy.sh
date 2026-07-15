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

# Extract the new build number (or pass it from your bump step)
NEW_BUILD=$(xcrun agvtool what-version -terse)

echo "🔨 Starting Github Build Number Commit..."

# Commit ONLY the project file changes automatically
git add StealthStartup.xcodeproj/project.pbxproj
git commit -m "chore(release): bump build number to $NEW_BUILD"
git push origin main # Or whatever branch you are on

echo "✅ Done!"
