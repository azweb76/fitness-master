# FitnessMaster — Product & Technical Design (DRAFT)

**Owner:** Dan Clayton
**Platform:** iPhone first (iOS 17+), iPad layout later; Apple Watch optional later
**Sibling app:** PianoMaster. Same design system, same phased approach, same "coach + log" model.

> Status: proposal for review. Items marked **❓ Open** need Dan's call before Phase 1 is locked. Once decided they move to `project-preferences.md`.

---

## 1. Vision

FitnessMaster is a personal training coach on Dan's iPhone. It measures where he is with a short **fitness benchmark**, builds a **plan** sized to his daily goal, coaches each session with a calm guided workout screen, and turns weak spots into targeted work — the same loop PianoMaster uses for piano (benchmark → plan → practice → issues → re-test).

### Outcomes (proposed)
After regular use Dan should be able to:
1. Follow a weekly plan on most days with a clear daily target (default **30 min**).
2. See measurable improvement on benchmark tests every 4 weeks.
3. Log strength work fast (one tap per set) with progressive overload handled for him.
4. Know his weak areas and get sessions that target them.

### v1 success metric (proposed)
- **Habit:** hit the daily goal most days of a month (streak).
- **Proof:** a re-test that beats the first benchmark on at least 3 of 5 tests.

## 2. Mapping from PianoMaster

| PianoMaster | FitnessMaster |
| --- | --- |
| HP704 over Bluetooth MIDI | HealthKit (workouts, heart rate, steps) + manual set logging ❓ |
| Skill benchmark (Probes A–D) | Fitness benchmark: push-ups, plank hold, squats in 60s, 1-mile walk/run (or 12-min distance), resting HR from Health |
| Curriculum units | Programs (e.g. Foundations → Build → Peak), 4-week blocks |
| Practice session (tempo, grading) | Guided workout: sets, reps, timers, rest, RPE |
| Practice issues → auto lessons | Weak areas (e.g. core endurance, push strength, cardio base) → targeted sessions |
| Skill games | Challenges (e.g. 30-day plank ladder) — Phase 2 |
| Streak + 20-min goal | Streak + daily goal (default 30 min, choose 15–60) |

## 3. Primary journeys

1. **First launch:** value pitch → pick daily goal → pick equipment (none / dumbbells / gym) → optional Health permission → **benchmark** → placement → Today shows "Start here".
2. **Daily session:** Today → today's session card → guided workout → summary (time, volume, effort) → streak updated; saved to Health as a workout ❓.
3. **Re-test:** every 4 weeks Today offers the benchmark again; Progress charts before/after.
4. **Weak area:** benchmark or missed targets flag an area → Today suggests a short focus session.

## 4. Screens (tab bar, matching PianoMaster)

| Tab | Content |
| --- | --- |
| **Today** | Session card, streak + goal ring (system style, not Apple Fitness rings), weak-area suggestion, Health summary |
| **Train** | Program, week view, exercise library (SF Symbol + short how-to), quick workouts |
| **Progress** | Benchmark history, personal records, volume and cardio trends (Swift Charts), weak areas |
| **Settings** | Daily goal, equipment, units, Health permissions, rest-timer defaults, About/Privacy |

Full-screen: **Benchmark**, **Active workout** (current exercise, big rounded number, Done-set button, rest timer bar on material, next up).

## 5. Architecture (mirrors PianoMaster)

- SwiftUI, iOS 17+, `AppModel` composition root with feature stores injected as environment objects.
- Feature folders: `App/`, `Design/`, `Today/`, `Train/`, `Workout/`, `Benchmark/`, `Program/`, `Progress/`, `Health/`, `Settings/`.
- **Persistence:** local only for MVP (SwiftData ❓ vs JSON files like PianoMaster); iCloud later.
- **HealthKit:** `HealthStore` wrapper — read workouts/HR/steps/VO₂max, write completed workouts ❓.
- **WorkoutEngine:** pure Swift state machine (set → rest → next) with unit tests, like PianoMaster's `PracticeEngine`.
- **ProgramGenerator:** deterministic plan builder from benchmark + goal + equipment; progressive overload rules unit-tested.
- Live Activity for rest timer (Phase 2), Watch app (Phase 3+).
- Privacy: no accounts, no analytics, data stays on device (and in Health).

## 6. Proposed phases

| Phase | Scope |
| --- | --- |
| 0 | Scaffold (done), HealthKit read/write spike |
| 1 MVP | Onboarding, benchmark (strength + cardio tests), one Foundations program mixing strength days (bodyweight + dumbbells) and walk/run days, guided workout, set logging, streak + daily goal, Progress basics, local storage |
| 2 | Weak-area sessions, challenges, Live Activity rest timer, more programs (gym), richer charts |
| 3 | Apple Watch companion (HR during sets), iCloud sync, iPad layout |
| 4+ | Backlog |

## 7. ❓ Open questions for Dan

1. ~~**Focus**~~ — **Decided:** general fitness, strength + cardio (2026-12-14).
2. **Equipment:** bodyweight only, home dumbbells, or full gym?
3. **HealthKit:** read only, read + write workouts, or skip in MVP?
4. **Apple Watch:** needed in MVP or later?
5. **Daily goal default:** 30 min OK?
6. **Accent color:** same blue as PianoMaster, or a fitness green/orange?
