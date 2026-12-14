# Release checklist

1. **Apple Developer Program.** App Store and TestFlight need a paid membership. A free personal team can only run the app on your own devices.
2. **iCloud and App Group.** On by default with the paid team (672CH36BRP). The first device run or archive registers the container `iCloud.com.danclayton.FitnessMaster` and the group `group.com.danclayton.FitnessMaster` on the team.
3. **App Store Connect.** Create the app with bundle ID `com.danclayton.FitnessMaster`. Fill in the fields from [listing.md](listing.md) and run `python3 docs/app-store/check-lengths.py` after editing the copy.
4. **Privacy.** Publish [privacy-policy.md](privacy-policy.md) at a public URL. App Privacy answer: Data Not Collected. The privacy manifests (`PrivacyInfo.xcprivacy`) are in the app and the watch app.
5. **Version.** Bump `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `Config/Shared.xcconfig`, `Config/Widgets.xcconfig` and `Config/Watch.xcconfig` together; the three must match.
6. **Archive and upload.** Run `scripts/testflight.sh` (archives, signs with the paid team and uploads to App Store Connect using `docs/app-store/ExportOptions.plist`; the build number is bumped automatically). Or in Xcode: scheme FitnessMaster, destination "Any iOS Device", Product → Archive, then Distribute App → App Store Connect. The watch app, its complication and the Live Activity widget are embedded automatically.
7. **TestFlight.** In App Store Connect → TestFlight, export compliance is already answered (`ITSAppUsesNonExemptEncryption = NO` in both Info.plists); add yourself as an internal tester. Install from the TestFlight app on iPhone; the watch app installs from the Watch app on the phone. Then run through the dogfood list in the plan.
8. **Screenshots.** Capture the list in listing.md (iPhone 6.9", iPad 13", Apple Watch).
9. **Submit for review** with the review notes from listing.md.
