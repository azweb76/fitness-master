# Implementation context for Sol

[Roadmap index](../arizona-fit-improvement-roadmap.md)

## Starting point and interrupted work

At the planning snapshot, the branch was `main` at `b6fe0a4`, with Phases 1–8 implemented. The pre-change baseline passed **256 tests with zero failures** on an iPhone 18 Pro simulator running iOS 27.2 under Xcode 27.2. The test used a temporary source copy and separate Derived Data. The interrupted source changes have yet to be built or tested.

Preserve the pre-existing edits to `ArizonaFit.xcodeproj/project.pbxproj` and `ArizonaFit/Localizable.xcstrings`, plus the untracked `ArizonaFit.xcodeproj/xcshareddata/xcodecloud/` and `FitnessMaster.xcodeproj/` directories. Their contents matched the pre-implementation inventory at planning time. Preserve the interrupted implementation as well. Review it before extending or correcting it. Use Xcode's synchronized source groups where applicable and avoid resetting, cleaning, stashing, or replacing the working tree.

| Interrupted edit | State and follow-through |
| --- | --- |
| [TrainingStore.swift](../../ArizonaFit/Training/TrainingStore.swift) | Added profile generation tokens, guarded loads, transactional publication, rotating backups, and a reference to checkpoint storage. Finish recovery, UI, and error handling. |
| [CloudSyncService.swift](../../ArizonaFit/Sync/CloudSyncService.swift) | Added generation checks around async CloudKit calls. Finish cancellation, status handling, and retries. |
| [JSONFileStore.swift](../../Core/Training/JSONFileStore.swift) | Distinguishes missing files from other read failures. Test missing, damaged, and inaccessible files. |
| [HouseholdStore.swift](../../ArizonaFit/Household/HouseholdStore.swift) | Attempts to remove auxiliary training files when deleting a member. Verify targeted cleanup and surface failures. |
| [LogExerciseIntent.swift](../../ArizonaFit/Siri/LogExerciseIntent.swift) | Reports failed saves. Verify Siri responses and distinguish duplicate delivery from a storage failure. |

**Immediate build blocker.** The interrupted edit references `WorkoutCheckpoint` without a definition. Resolve that dependency in the first assignment. This finding comes from source inspection.

## Implementation workflow for Sol

1. Use a token-efficient model such as Sol. Open a fresh, focused context for each bounded assignment. Carry forward the relevant plan section, dependencies, verified results, and unresolved issues.
2. Inspect current branch, status, diffs, local instructions, and relevant source and tests at the start of each assignment. Treat the snapshot above as historical evidence and reconcile any changes before editing.
3. Make a small, coherent change through normal entry points. Preserve unrelated edits, reuse existing logic, and handle existing saved data. Complete the assignment before introducing dependent features.
4. Verify each assignment with focused tests for the changed behavior and failure paths, a build of affected targets, and regression tests. Add simulator or device checks as appropriate. Record commands, environment, results, and evidence such as test logs or result bundles.
5. Report the files changed, decisions, test outcomes, uncertainties, limitations, and any outstanding device or account checks. Use that report as the handoff to the next assignment.

## Priority and effort

Estimates are rough engineering days including automated verification. Media production and extended device testing can add time.

| Order | Scope | Priority | Estimate |
| ---: | --- | --- | --- |
| 1 | Storage and household isolation | Critical | 3–5 days |
| 2 | Workout recovery and accurate completion | Critical | 4–6 days |
| 3 | Today and workout discovery | High | 3–5 days |
| 4 | Adaptive coaching | High | 4–7 days |
| 5 | Flexible duration | High | 3–5 days |
| 6 | Post-workout feedback | High | 2–3 days |
| 7 | Training calendar | High | 5–8 days |
| 8 | Equipment locations | Medium | 3–5 days |
| 9 | Progress and history | Medium | 3–5 days |
| 10 | Exercise demonstrations | Medium | 5–10 days plus assets |
| 11 | Goal-specific programs | Medium | 5–8 days |
| 12 | Milestones and long-term analytics | Medium | 3–5 days |
| 13 | Outdoor routes | Medium | 3–5 days |
| 14 | Audio and workout experience | Lower | 2–4 days |
| 15 | Sync scalability and release hardening | Medium | 4–7 days |

## Architecture and verification

Keep deterministic rules and Codable data in shared Core. Keep HealthKit, CloudKit, device sensors, and SwiftUI integration in platform targets. Reuse native components and design tokens. Pass clocks and calendars into time-dependent rules, use stable identities and explicit profile ownership, and support offline use and older saved data. Keep feature services focused rather than adding all logic to `AppModel`.

- **Automated coverage.** Add focused regressions for persistence, backup restore, migrations, household and async sync isolation, checkpoints and completion, discovery, coaching, duration, feedback, scheduling, equipment, goal generation, milestones, and large histories. Run the full suite against the 256-test baseline and explain any baseline differences.
- **Simulator coverage.** Exercise iPhone onboarding, navigation, workout execution and recovery, and iPad sidebar and adaptive layouts. Review English and Spanish, Dynamic Type, VoiceOver, and relevant control visibility. Build affected Watch and widget targets when shared models change.
- **Physical devices and accounts.** Check GPS, background behavior, Bluetooth, audio interruptions, and Watch workouts, heart rate, rep counting, and haptics on paired hardware. Verify cloud conflicts and migrations on two iCloud-enabled devices. Report which of these checks were executed and which remain pending.
- **Build setup.** Use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` for Xcode commands because the system default pointed to Command Line Tools at the baseline. Use a temporary source copy and separate Derived Data to keep generated changes out of the original project and localization files.
- **Assignment completion.** Confirm normal entry points, failure handling, backward compatibility, profile behavior, localization and accessibility where relevant, affected-target builds, test results, and preservation of unrelated working-tree changes.

## Sol handoff

| Assignment | Deliverable |
| --- | --- |
| 01 | 9.1–9.2, storage and household isolation, including the interrupted build dependency |
| 02 | 9.3, checkpointing, resume, and durable completion |
| 03 | 9.4, accurate partial and full session credit |
| 04 | 9.5, clearer Today screen |
| 05 | 9.6, favorites, recents, and workout discovery |
| 06 | 10.1, explainable daily recommendations |
| 07 | 10.2, flexible duration |
| 08 | 10.3, editable workout feedback |
| 09 | 10.4, flexible weekly scheduling |
| 10 | 10.5, equipment locations |
| 11 | 11.1–11.2, actionable progress and complete history |
| 12 | 11.3, exercise media and guidance |
| 13 | 11.4, goal-specific program generator |
| 14 | 11.5, milestones and long-term analytics |
| 15 | 12.1–12.2, outdoor and audio improvements |
| 16 | 12.3, scalability, migration, and release hardening |

### First assignment prompt

> Work in the local Arizona Fit repository. Inspect the current state and begin with 9.1 and 9.2. Preserve the existing Xcode project and localization changes, the Xcode Cloud directory, and the untracked FitnessMaster project directory. Review and continue the five interrupted Swift edits. Resolve the incomplete WorkoutCheckpoint dependency and verify a clean build of the resulting source.
>
> Deliver storage recovery, transactional saving, backup rotation, and household isolation across iCloud, Health-derived features, Watch, and training data. Add targeted tests for corruption, failed saves, backup restoration, profile switches during sync, and owner-only access. Run the complete tests using the Xcode developer directory and an isolated build copy. Compare with the 256-test baseline.
>
> Report files changed, decisions, tests and evidence, limitations, uncertainties, and any pending physical-device verification. Keep unrelated files out of the implementation.
