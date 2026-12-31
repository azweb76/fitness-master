# Arizona Fit

Personal fitness coach for iPhone. The body is the instrument; the phone is the coach, plan, and progress log. Native SwiftUI iOS app (iPhone + iPad), sibling to [PianoMaster](https://github.com/azweb76/piano-master) with the same Apple-HIG design system.

**Status:** Phases 1–8 built. Phase 1: onboarding, fitness benchmark, 4-week plan, guided workouts with set logging, streak + daily goal, Progress, Apple Health (including Workout-app workouts), local storage. Phase 2: Build/Peak blocks and gym variant, weak-area focus sessions, re-test reminders, 30-day challenges, daily reminder, Live Activity, richer Progress (balance, pace, heart-rate zones). Phase 3: Apple Watch app (run sessions with heart rate and rest haptics, synced with the phone), opt-in iCloud sync between iPhone and iPad (needs a paid developer team), iPad sidebar layout. Phase 4: custom workouts, household profiles, form notes for every exercise, App Store packaging ([docs/app-store](docs/app-store/)). Phase 5: richer Apple Watch workouts (pause, haptics, pace, quick log, goal ring), desk-reset and flexibility routines with desk-break reminders, exercises grouped by equipment, supersets. Phases 6 and 7: insights, widgets, smart progression, Spanish (see the [plan](plans/fitness-master.plan.md)). Phase 8: heat-smart cardio (Apple Weather heat check, cooler hours, indoor swap, water reminders), spoken coach, historical GPS route maps and splits (record new routes in Apple Workout), EMOM / AMRAP / Tabata interval timers, sore-spot swaps, class-style HIIT at home, Zone 2 cardio with live zone nudges. Phase 10: games played with watts from the Echo Bike, Echo Rower and Echo Ski. Next: dogfood on device.

## Open in Xcode

1. Open `ArizonaFit.xcodeproj` on macOS with Xcode 16+ (the project uses synchronized folders, so new files under `ArizonaFit/` are picked up automatically)
2. Select an iPhone / iPad simulator or device (iOS 17+)
3. Run. On first launch: onboarding → benchmark (or "Later") → Today

The heat check uses WeatherKit: turn on WeatherKit for the App ID `com.danclayton.ArizonaFit` under both Capabilities and App Services in the Apple Developer portal (it can take about 30 minutes to start working). Without it, the heat card says the weather isn't available and everything else works.

Apple Health is in `ArizonaFit/ArizonaFit.entitlements`; automatic signing picks it up for team `672CH36BRP`, including a free personal team.

iCloud sync and the watch App Group (which feeds the complication's goal ring) are on by default: team 672CH36BRP is a paid Apple Developer Program team. The app signs with the CloudKit container `iCloud.com.danclayton.ArizonaFit` and the App Group `group.com.danclayton.ArizonaFit`, and shows the iCloud toggle in Settings. To sign on a free personal team instead, create `Config/Local.xcconfig` (git-ignored) with:

```
DEVELOPMENT_TEAM = <free team ID>
FM_ENTITLEMENTS = ArizonaFit/ArizonaFit.entitlements
FM_EXTRA_CONDITIONS =
FM_WATCH_ENTITLEMENTS = ArizonaFitWatch/ArizonaFitWatch.entitlements
FM_WATCH_WIDGET_ENTITLEMENTS = ArizonaFitWatchWidgets/ArizonaFitWatchWidgets.entitlements
FM_WIDGET_ENTITLEMENTS = ArizonaFitWidgets/ArizonaFitWidgets.entitlements
```

TestFlight: run `scripts/testflight.sh` (see [docs/app-store/release-checklist.md](docs/app-store/release-checklist.md)).

The Apple Watch app is the `ArizonaFitWatch` target (watchOS 10+). It is embedded in the iPhone app and shares the `Core/` folder (pure logic: engine, programs, training log). Run the `ArizonaFitWatch` scheme on a paired watch simulator; open the iPhone app once so it sends the plan to the watch. The `ArizonaFitWatchWidgets` extension (embedded in the watch app) adds watch-face complications and a Smart Stack widget: goal ring, streak and next workout.

## Siri AI Developer Preview

Build with Xcode 27.3 or later. Test the custom tools in a development build or internal TestFlight on a supported iPhone running iOS 27.3 or later. Include “in Arizona Fit” in test requests. [Apple’s preview requirements](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview?changes=_5)

1. **Daily tools and plan drafting.** Today briefing, fasting status, water logging, workout search, and equipment-aware drafts that open for review.
2. **Training and nutrition actions.** Today's workout preview, exercise logging, fasting start and end, hydration pace, a scheduled-day query, weekly training totals, and exercise form.
3. **Next phases.** Live workout controls, plan and calendar changes, custom workout and superset edits, training-history details, benchmarks and insights, challenges and reminders, and Watch or sync actions. Test the day-to-day tools on internal TestFlight before relying on multi-action requests.

## Tests

`ArizonaFitTests` covers the engine, benchmark, program generator, training log and persistence (⌘U). The pure-Swift parts also run on Linux in a Swift 6 container.

## Phase map

| Phase | Scope |
| --- | --- |
| 0 | Scaffold (done), design decisions, HealthKit spike |
| 1 | MVP — built; dogfood pending. See [design](docs/fitness-master-design.md) §6 |
| 2 | Depth — built: programs, focus, challenges, reminder, Live Activity, richer Progress |
| 3 | Apple Watch app, iCloud sync, iPad layout — built; dogfood pending |
| 4 | Custom workouts, household profiles, form notes, App Store packaging — built |
| 5 | Watch improvements, desk reset & flexibility, equipment grouping, supersets, heart rate (Watch / Bluetooth strap) — built |
| 6 | Data and insights: strength trends, muscle map, readiness, heart-rate zones and recovery, rep quality, cardio fitness, body composition, patterns, export, weekly report — built |
| 7 | First-run tour, feedback, widgets, Live Activity controls, smart progression, bar speed, share cards, accessibility and Spanish — built |
| 8 | Heat-smart cardio, spoken coach, historical walk and run routes, interval timers, sore-spot swaps, class-style HIIT, Zone 2 cardio — built; needs a first Xcode build and dogfood |
| 10 | Echo machine games — rules tested; screens need a first Xcode build and dogfood |

## Bike rides

Train > Bike rides turns a smart trainer (such as a Tacx NEO) into a ride seen from behind the bike: interval climbs by watts, Zone 2 by heart rate, or a free ride, on a road or a mountain bike trail of any length, with a pacer at a set power if you like. The trail and scenery are generated, so every ride is new. The trainer acts out the hills, and the Zwift Ride handlebar shifts gears, steers around rocks and through forks, sprints, marks laps and pauses. See [docs/bike-rides.md](docs/bike-rides.md) and [docs/bike-test.md](docs/bike-test.md).

## Games

Train > Games has seven games driven by the Echo machine's Bluetooth monitor. Expedition uses all three machines: a map of 36 levels through twelve lands, from 500 m to 12 km, where each level is a longer course on the bike, the rower or the ski trainer, with sprints, lanterns and chases to win. Its four difficulties make every level one, two, three or four times as long, and each has its own progress (courses in `Core/Games/ExpeditionLevels.swift`, art in `ArizonaFit/Games/Expedition`). The other six are gap jumper, hill climb, rocket launch and zombie chase (bike), a longship race (rower) and a downhill slalom (ski). The rules are pure Swift in `Core/Games` and take watts from any source; the art is drawn with `Canvas` in `ArizonaFit/Games/Scenes`, a function of the game's state alone. Results, saved hill courses and ghosts stay on the device in `games.json`. Every game you ride, row or ski is saved as a cardio workout, whatever its length. A game cut short by the app closing is saved the next time it opens. Development builds have a "Practice without a machine" button with a watts slider, which also works in the simulator.

## Docs

- [Product & technical design](docs/fitness-master-design.md) — vision, journeys, features, architecture, phases (**draft, open questions marked**)
- [Project preferences](docs/project-preferences.md) — locked product decisions
- [Implementation plan](plans/fitness-master.plan.md) — phased todos
- [Design system tokens](docs/design-system/hig-tokens.md)
