# Fitness Master

Personal fitness coach for iPhone. The body is the instrument; the phone is the coach, plan, and progress log. Native SwiftUI iOS app (iPhone + iPad), sibling to [PianoMaster](https://github.com/azweb76/piano-master) with the same Apple-HIG design system.

**Status:** Phase 1 (MVP) built: onboarding, fitness benchmark, 4-week Foundations plan, guided workouts with set logging, streak + daily goal, Progress charts, Apple Health, local storage. Next: dogfood on device, then Phase 2.

## Open in Xcode

1. Open `FitnessMaster.xcodeproj` on macOS with Xcode 16+ (the project uses synchronized folders, so new files under `FitnessMaster/` are picked up automatically)
2. Select an iPhone / iPad simulator or device (iOS 17+)
3. Run. On first launch: onboarding → benchmark (or "Later") → Today

Apple Health needs the HealthKit capability, which is in `FitnessMaster/FitnessMaster.entitlements`; automatic signing picks it up for team `672CH36BRP`.

## Tests

`FitnessMasterTests` covers the engine, benchmark, program generator, training log and persistence (⌘U). The pure-Swift parts also run on Linux in a Swift 6 container.

## Phase map

| Phase | Scope |
| --- | --- |
| 0 | Scaffold (done), design decisions, HealthKit spike |
| 1 | MVP — built; dogfood pending. See [design](docs/fitness-master-design.md) §6 |
| 2+ | Backlog until Phase 1 passes dogfood |

## Docs

- [Product & technical design](docs/fitness-master-design.md) — vision, journeys, features, architecture, phases (**draft, open questions marked**)
- [Project preferences](docs/project-preferences.md) — locked product decisions
- [Implementation plan](plans/fitness-master.plan.md) — phased todos
- [Design system tokens](docs/design-system/hig-tokens.md)
