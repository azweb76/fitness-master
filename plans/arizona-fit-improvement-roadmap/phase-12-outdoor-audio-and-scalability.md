# Phase 12 — Outdoor training, audio, and scalability

[Roadmap index](../arizona-fit-improvement-roadmap.md) · [Sol workflow and verification](implementation-context.md) · [Phase 11](phase-11-training-and-progress.md)

## 12.1 Outdoor routes and personal bests

**Medium.**

Support naming, favoriting, and repeating a route. Compare distance, pace, elapsed time, and splits. Show historical weather when available. Evaluate GPS quality and route similarity before assigning records. Provide sharing controls to hide sensitive start and end locations.

**Verify** route comparison with representative good and poor GPS tracks, consistent record eligibility, and the shared result after privacy controls are applied.

## 12.2 Audio and workout experience

**Lower priority.**

Extend spoken coaching with minimal, standard, and detailed guidance, configurable countdowns, sound and haptic preferences, music compatibility, and playback controls where supported.

**Verify** preferences, playback alongside external music, recovery from calls and interruptions, continued workout tracking through audio failure, and existing spoken cues.

## 12.3 iCloud scalability and release hardening

**Medium. Begin performance measurement early.**

Benchmark startup, save latency, peak memory, encoded and upload size, merge time, and restoration with 10, 500, 2,000, and 5,000 workouts and route-heavy histories. Use results to decide if incremental records for profiles, programs, schedules, workouts, feedback, routes, custom workouts, benchmarks, and deletions are warranted.

If warranted, keep the existing sync path available until a migration has been verified. Validate migrated data, preserve stable IDs and deletions, support interrupted and repeated migration, avoid duplicate imports, and retain a recovery path. **Verify** performance and correctness with large histories, conflicts, and devices running different app versions.
