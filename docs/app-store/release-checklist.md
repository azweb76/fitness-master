# Release checklist

1. **Apple Developer Program.** App Store and TestFlight need a paid membership. A free personal team can only run the app on your own devices.
2. **iCloud (optional).** With the paid team, create `Config/Local.xcconfig` (see README) to turn on iCloud sync, and register the container `iCloud.com.danclayton.FitnessMaster` when Xcode asks.
3. **App Store Connect.** Create the app with bundle ID `com.danclayton.FitnessMaster`. Fill in the fields from [listing.md](listing.md) and run `python3 docs/app-store/check-lengths.py` after editing the copy.
4. **Privacy.** Publish [privacy-policy.md](privacy-policy.md) at a public URL. App Privacy answer: Data Not Collected. The privacy manifests (`PrivacyInfo.xcprivacy`) are in the app and the watch app.
5. **Version.** Bump `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `Config/Shared.xcconfig`, `Config/Widgets.xcconfig` and `Config/Watch.xcconfig` together; the three must match.
6. **Archive.** Scheme FitnessMaster, destination "Any iOS Device", Product → Archive. The watch app and the Live Activity widget are embedded automatically. Distribute App → App Store Connect.
7. **TestFlight.** Install from TestFlight on iPhone and Watch, then run through the dogfood list in the plan.
8. **Screenshots.** Capture the list in listing.md (iPhone 6.9", iPad 13", Apple Watch).
9. **Submit for review** with the review notes from listing.md.
