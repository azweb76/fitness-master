# Arizona Fit preferences

Locked decisions only. Proposals and open questions live in [fitness-master-design.md](fitness-master-design.md).

- Visual design matches PianoMaster: native SwiftUI, SF Pro, system materials, HIG restraint, same accent. (2026-12-14)
- Repository mirrors PianoMaster's layout: `Config/*.xcconfig`, feature folders under `ArizonaFit/`, `docs/`, `plans/`. (2026-12-14)
- MVP focus is general fitness: bodyweight/dumbbell strength plus walk/run cardio; the benchmark tests both. (2026-12-14)
- Workouts recorded in the iPhone Workout app (or Watch / other apps) are read from Apple Health, shown in the app, and count toward the daily goal and streak; Arizona Fit's own saved workouts are excluded to avoid double counting. (2026-12-14)
- Streak counts any workout day from any source (Arizona Fit or Apple Health / Workout app), any length, with one rest day allowed between; the daily goal is tracked separately as goal days. (2026-12-14)
- The app's name is "Arizona Fit" everywhere people see it: home screen, Siri, permission prompts, in-app text and docs (renamed from "Fitness Master" on 2026-12-14 because that name was taken on the App Store; the App Store Connect record is "Arizona Fit"). Code, Xcode project, targets, schemes and folders are named `ArizonaFit` too (Dan, 2026-12-14; the GitHub repo stays fitness-master). Identifiers switched to Arizona Fit (Dan, 2026-12-14): bundle ID `com.danclayton.ArizonaFit` (+ `.watchkitapp`, `.Widgets`, `.watchkitapp.Widgets`), iCloud container `iCloud.com.danclayton.ArizonaFit`, App Group `group.com.danclayton.ArizonaFit`. (2026-12-14)

## Provisional defaults (2026-12-14, change any of these)

- Equipment for MVP programs: bodyweight plus home dumbbells (both supported; dumbbell exercises hidden when you have none). (provisional)
- HealthKit in MVP: read workouts / heart rate / steps and write completed workouts. (provisional)
- Apple Watch companion: Phase 3. (provisional)
- Daily goal default: 30 minutes. (provisional)
- Accent color: PianoMaster blue. (provisional)
- Persistence: JSON files on device, like PianoMaster; engine types are Codable. (provisional)
