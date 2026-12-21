# Phase 12 — Outdoor training, audio, and scalability

[Roadmap index](../arizona-fit-improvement-roadmap.md) · [Sol workflow and verification](implementation-context.md) · [Phase 11](phase-11-training-and-progress.md)

## 12.1 Outdoor routes and personal bests

**Medium.**

Use Apple Workout or another workout app for new GPS recording. Keep route history from earlier Arizona Fit releases, including names, favorites, workout replay, and comparisons of distance, pace, elapsed time, and splits. Keep historical weather where it was saved. Evaluate GPS quality and route similarity before assigning records. Share aggregate statistics without coordinates.

**Verify** route comparison with representative good and poor GPS tracks, consistent record eligibility, and the shared result after privacy controls are applied.

## 12.2 Audio and workout experience

**Lower priority.**

Extend spoken coaching with minimal, standard, and detailed guidance, configurable countdowns, sound and haptic preferences, music compatibility, and playback controls where supported.

**Verify** preferences, playback alongside external music, recovery from calls and interruptions, continued workout tracking through audio failure, and existing spoken cues.

## 12.3 iCloud scalability and release hardening

**Medium. Begin performance measurement early.**

Benchmark startup, save latency, peak memory, encoded and upload size, merge time, and restoration with 10, 500, 2,000, and 5,000 workouts and route-heavy histories. Use results to decide if incremental records for profiles, programs, schedules, workouts, feedback, routes, custom workouts, benchmarks, and deletions are warranted.

If warranted, keep the existing sync path available until a migration has been verified. Validate migrated data, preserve stable IDs and deletions, support interrupted and repeated migration, avoid duplicate imports, and retain a recovery path. **Verify** performance and correctness with large histories, conflicts, and devices running different app versions.

### Local storage baseline

The [storage benchmark](../../scripts/TrainingStorageBenchmark.swift) uses the production JSON encoder, atomic writer, decoder, and merge. Each process runs one synthetic fixture. Route-heavy fixtures use 120 points per workout. All fixtures restored and merged back to the original data.

| Workouts | Plain JSON | Route-heavy JSON | Route-heavy save | Route-heavy load | Route-heavy peak RSS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 10 | 3.2 KB | 92 KB | 8 ms | 2 ms | 10 MB |
| 500 | 118 KB | 4.6 MB | 116 ms | 100 ms | 78 MB |
| 2,000 | 469 KB | 18.3 MB | 437 ms | 397 ms | 331 MB |
| 5,000 | 1.17 MB | 45.7 MB | 1.07 s | 1.02 s | 814 MB |

These are single optimized macOS runs. Peak RSS includes the original and restored fixtures. Restore time measures local file loading and decoding, and payload size measures uncompressed JSON. Route-heavy merge ranged from under 1 ms to 8 ms with identical inputs. App startup, backup rotation, CloudKit transfer, divergent large histories, and physical-device memory still need separate measurements. The large route payload makes incremental route storage a priority for investigation. The current iCloud format is unchanged.

Run from the repository root using zsh.

```sh
benchmark_dir=$(mktemp -d /tmp/arizonafit-storage-benchmark.XXXXXX)
core_files=("${(@f)$(rg --files Core -g '*.swift')}")
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -O -whole-module-optimization \
  -module-cache-path "$benchmark_dir/cache" "${core_files[@]}" scripts/TrainingStorageBenchmark.swift \
  -o "$benchmark_dir/training-storage-benchmark"
for points in 0 120; do
  for workouts in 10 500 2000 5000; do
    "$benchmark_dir/training-storage-benchmark" "$workouts" "$points"
  done
done
```
