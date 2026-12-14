# FitnessMaster

Personal fitness coach for iPhone. The body is the instrument; the phone is the coach, plan, and progress log. Native SwiftUI iOS app (iPhone + iPad), sibling to [PianoMaster](https://github.com/azweb76/piano-master) with the same Apple-HIG design system.

**Status:** design phase. The app target is a tab-bar shell (Today / Train / Progress / Settings) with placeholder cards; features land phase by phase once the design is locked.

## Open in Xcode

1. Open `FitnessMaster.xcodeproj` on macOS with Xcode 16+ (the project uses synchronized folders, so new files under `FitnessMaster/` are picked up automatically)
2. Select an iPhone / iPad simulator or device (iOS 17+)
3. Run

## Phase map

| Phase | Scope |
| --- | --- |
| 0 | Design + scaffold (this repo), HealthKit spike if chosen |
| 1 | MVP — see [design](docs/fitness-master-design.md) §6 (draft) |
| 2+ | Backlog until Phase 1 passes dogfood |

## Docs

- [Product & technical design](docs/fitness-master-design.md) — vision, journeys, features, architecture, phases (**draft, open questions marked**)
- [Project preferences](docs/project-preferences.md) — locked product decisions
- [Implementation plan](plans/fitness-master.plan.md) — phased todos
- [Design system tokens](docs/design-system/hig-tokens.md)
