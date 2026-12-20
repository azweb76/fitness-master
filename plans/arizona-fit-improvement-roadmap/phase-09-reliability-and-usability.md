# Phase 9 — Reliability and daily usability

[Roadmap index](../arizona-fit-improvement-roadmap.md) · [Sol workflow and verification](implementation-context.md)

## 9.1 Training data protection

**Critical. Partially implemented.** Complete the storage work first and deliver it with 9.2.

- Model ready, new profile, read failure, save failure, recovering, and recovery unavailable states. Only a genuinely new profile enters onboarding. Guard ordinary mutations and sync when a file cannot be read.
- Apply changes to a copy, validate it, write it atomically, then publish and notify Watch, widgets, and iCloud. Provide actionable results to callers that confirm or retry writes.
- Keep two per-profile backups and preserve damaged originals. Review hard-link rotation on supported filesystems and choose a safe fallback where needed. Account for interrupted rotation, repeated restoration, disk exhaustion, and temporarily inaccessible files. Keep auxiliary workout checkpoints separate.
- Provide retry, recovery details, and an explicit restore action showing the backup date and the possibility of losing recent changes. Add schema versioning and backward-compatible defaults, using existing saves as migration fixtures.

**Verify** that missing and damaged saves take different paths, ordinary activity cannot overwrite a damaged file, either valid backup can restore data, and failed writes preserve the last good state without reporting success or triggering sync.

## 9.2 Household isolation and iCloud

**Critical. Partially implemented. Depends on 9.1.**

- Bind operations to the initiating profile and generation. Revalidate after account and fetch awaits, before local merges and uploads, after uploads, and before conflict retries. Cancel pending work on profile switches or opt-out. Queue a follow-up if edits occur during an active sync.
- Use a consistent owner-only policy for Apple Health history, readiness and sleep, iCloud, Watch activity, Health-derived heart-rate settings, and widget snapshots. Each member retains their own workouts, benchmarks, custom workouts, goals, and preferences.
- Audit Today, Progress, weekly reports, Health Age, Body Battery, readiness, cardio, zones, correlations, smart progression, Zone 2, Settings, Siri, Watch, and widgets. Ensure Watch writes always target the owner and fail safely if the owner file is damaged.
- Remove only the selected member's training data, backups, damaged copies, checkpoints, and preferences during profile deletion. Extend cleanup to calendar and favorites as they ship, and surface cleanup errors.

**Verify** with a controllable sync dependency. Test a profile switch during fetch, switching away and back, disabling sync mid-flight, edits during an upload, and conflict retries. Verify owner-only signals and Watch routing with a secondary profile active.

## 9.3 Workout interruption recovery

**Critical. Checkpoint reference started. Depends on 9.1 and 9.2.**

- Define a Codable checkpoint around the existing `WorkoutEngine`. Store a stable workout ID, profile ID, plan and phase, logged sets, program and challenge references, session kind, checkpoint time, available heart-rate and route data, applicable coaching settings, and recovery or completion state.
- Persist independently of training history when a workout starts, a set is logged or skipped, rest or pause state changes, a round is added, the app backgrounds, or the workout finishes. Use periodic saves for longer sessions and avoid timer-frequency writes.
- Offer **Resume workout**, **Save completed sets**, and **Discard workout** to the matching person. Resume paused with elapsed time frozen at the checkpoint. Start a separate route segment across a recording gap.
- Save the local record before showing a successful summary. Retain the checkpoint on failure and retry with the stable ID. Clear it after confirmed persistence. Handle a leftover checkpoint for a workout already saved. Track Health export separately so a retry cannot duplicate the local workout or blindly repeat a Health write.

**Verify** force-quit and relaunch during work, rest, pause, intervals, supersets, added rounds, and the summary. Cover corrupt and incompatible checkpoints, GPS gaps, storage errors, duplicate recovery, discard confirmation, and profile switches.

## 9.4 Partial workout completion

**High. Depends on 9.3.**

- Distinguish full completion, completion of an intentional adaptation, partial completion, explicit completion, and discard. Keep recorded activity and streak credit for partial workouts. Advance the program for a full or intentionally adapted prescription completed as agreed, or when the user explicitly marks it complete.
- Offer **Finish remaining exercises**, **Mark session complete**, and **Leave for later**. Retain the session reference and carry forward remaining work without recounting previously recorded sets, time, or volume.
- Update program selection, Train, Today, Watch, widgets, weekly reports, benchmark scheduling, challenges, and sync. Preserve historical program progress unless a reliable migration can establish otherwise. Keep challenge eligibility explicit.

**Verify** that ending after one set retains activity and keeps the session available, resuming or explicitly completing advances it once, shortened prescriptions get the intended credit, and older records retain progress.

## 9.5 Simplify Today

**High. Depends on 9.3 and 9.4.**

- Lead with unresolved recovery when present and then the next session or benchmark. Show duration, exercise count, program week, and a prominent Start action. Add Shorten and Change workout where their backing features are available.
- Attach heat, soreness, and recovery information to the decision they affect. Keep the daily goal and streak compact, add weekly progress and quick actions for a five-minute routine, walk, mobility, and logging, and retain access to challenges, achievements, and insights.
- Extract reusable views for the daily progress header, recovery card, scheduled workout, conditions, weekly progress, and quick actions. Move detailed reports and metrics into Progress.

**Verify** that the primary action is easy to find on iPhone, outdoor conditions appear before starting, no-plan and benchmark states work, existing actions stay accessible, and the layout works on iPad, with large Dynamic Type, and in English and Spanish.

## 9.6 Favorites, recents, and discovery

**High.** Organize Train around favorites, recently performed workouts, the plan, custom workouts, browse, classes and intervals, and the exercise library.

- Search names and exercises. Filter by duration, equipment, muscle group, type, low-impact availability, and indoor or outdoor activity.
- Use stable identities for favorites across regeneration and restarts. Support built-in, custom, recovery, preset interval, and class workouts. Remove references when a custom workout is deleted.
- Show last performed date and previous duration. Support repeat with appropriate input prefill and a new record ID. Offer a **Surprise me** option constrained by time, equipment, soreness, and low-impact rules.

**Verify** per-profile persistence, search and filter results, deletion cleanup, repeat behavior, and equipment eligibility.
