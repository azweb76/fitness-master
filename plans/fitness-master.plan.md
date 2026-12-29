---
name: Arizona Fit implementation
overview: "All Arizona Fit features ship in numbered phases, same as PianoMaster. Phase 0 scaffold + design decisions + HealthKit spike → Phase 1 MVP (general fitness: strength + walk/run cardio; onboarding, benchmark, Foundations program, guided workout, set logging, streak + daily goal, Progress basics, local storage) → Phase 2 (weak-area sessions, challenges, Live Activity rest timer, more programs, richer Progress) → Phase 3 (Apple Watch, iCloud, iPad layout). No feature ships outside its phase; later work stays backlog until prior dogfood acceptance."
todos:
  # Phase 0 — scaffold, decisions, spikes
  - id: p0-scaffold
    content: "Phase 0: Repo + Xcode project mirroring PianoMaster (xcconfigs, DesignTokens, Today/Train/Progress/Settings shell, tests target). Builds and tests clean on Dan's Mac."
    status: completed
  - id: p0-decide-focus
    content: "Phase 0: Decide MVP focus → general fitness, strength + walk/run cardio (2026-12-14)."
    status: completed
  - id: p0-decide-equipment
    content: "Phase 0: Decide equipment for MVP programs: bodyweight only, home dumbbells, or full gym (affects exercise library + benchmark). → provisional default recorded in project-preferences.md (2026-12-14)."
    status: completed
  - id: p0-decide-healthkit
    content: "Phase 0: Decide HealthKit scope for MVP: read only (workouts, HR, steps, VO2max), read + write completed workouts, or skip. → provisional default recorded in project-preferences.md (2026-12-14)."
    status: completed
  - id: p0-decide-watch
    content: "Phase 0: Decide whether an Apple Watch companion is MVP or Phase 3 (proposed: Phase 3). → provisional default recorded in project-preferences.md (2026-12-14)."
    status: completed
  - id: p0-decide-goal
    content: "Phase 0: Confirm daily goal default (proposed 30 min; options 15/20/30/45/60). → provisional default recorded in project-preferences.md (2026-12-14)."
    status: completed
  - id: p0-decide-accent
    content: "Phase 0: Confirm accent color: PianoMaster blue (current) or a fitness green/orange. → provisional default recorded in project-preferences.md (2026-12-14)."
    status: completed
  - id: p0-decide-persistence
    content: "Phase 0: Pick local persistence: SwiftData vs JSON-in-Application-Support like PianoMaster. → provisional default recorded in project-preferences.md (2026-12-14)."
    status: completed
  - id: p0-healthkit-spike
    content: "Phase 0: HealthKit spike folded into p1-healthkit (HealthService: auth, steps, resting HR, HKWorkoutBuilder save). Needs on-device check by Dan."
    status: completed
  - id: p0-app-icon
    content: "Phase 0: App icon (1024) in the PianoMaster style."
    status: completed

  # Phase 1 — MVP
  - id: p1-onboarding
    content: "Phase 1: Onboarding: value pitch → daily goal → equipment → optional Health permission → benchmark."
    status: completed
  - id: p1-exercise-library
    content: "Phase 1: Exercise model + bundled library (strength + walk/run), SF Symbol, short how-to, equipment tags."
    status: completed
  - id: p1-workout-engine
    content: "Phase 1: WorkoutEngine state machine (warm-up → set → rest → next → cool-down; timed + rep-based + interval run/walk) with unit tests."
    status: completed
  - id: p1-benchmark
    content: "Phase 1: Fitness benchmark logic: tests (push-ups max, plank hold, squats in 60s, 12-min run/walk distance, resting HR), levels 1–5 per area, weak areas, re-test comparison (≥3 of 5 improved), runnable benchmark plan."
    status: completed
  - id: p1-benchmark-ui
    content: "Phase 1: Benchmark flow UI (runs FitnessBenchmark.plan on the active workout screen, distance entry, placement summary, retake)."
    status: completed
  - id: p1-program-generator
    content: "Phase 1: Foundations program (4-week block) mixing strength days and walk/run days; ProgramGenerator from benchmark + goal + equipment; progressive-overload rules unit-tested."
    status: completed
  - id: p1-active-workout-ui
    content: "Phase 1: Active workout screen: current exercise, big rounded number, one-tap Done set, rest timer bar on material, next up, pause/skip, portrait + landscape."
    status: completed
  - id: p1-set-logging
    content: "Phase 1: Set logging (reps, weight, time, RPE) with sensible prefill from last session."
    status: completed
  - id: p1-today
    content: "Phase 1: Today tab: session card, daily-goal ring (system style), streak, Start here after benchmark."
    status: completed
  - id: p1-train
    content: "Phase 1: Train tab: program week view, exercise library browser, quick workout."
    status: completed
  - id: p1-progress
    content: "Phase 1: Progress tab: benchmark history, personal records, weekly minutes (Swift Charts)."
    status: completed
  - id: p1-persistence
    content: "Phase 1: Local persistence for profile, program, sessions, benchmarks."
    status: completed
  - id: p1-healthkit
    content: "Phase 1: HealthKit integration per p0-decide-healthkit."
    status: completed
  - id: p1-health-workouts
    content: "Phase 1: Read workouts from other apps (Workout app, Watch) via HealthKit, excluding Arizona Fit's own; show in Today and Progress history; count toward daily goal, streak and weekly minutes (not program progress or PRs)."
    status: completed
  - id: p1-settings
    content: "Phase 1: Settings: goal, equipment, units (lb/kg, mi/km), rest defaults, Health permissions, About/Privacy; developer tools hidden in Release."
    status: completed
  - id: p1-privacy
    content: "Phase 1: Privacy manifest + Health usage strings; no accounts or analytics."
    status: completed
  - id: p1-testflight-dogfood
    content: "Phase 1: TestFlight build; dogfood 4 weeks; success = goal most days + re-test beats 3 of 5 benchmark tests."
    status: pending

  # Phase 2
  - id: p2-weak-areas
    content: "Phase 2: Weak areas (core endurance, push strength, leg strength, cardio base) from benchmark + missed targets → short focus sessions on Today."
    status: completed
  - id: p2-retest-cadence
    content: "Phase 2: Re-test reminder every 4 weeks with before/after comparison."
    status: completed
  - id: p2-challenges
    content: "Phase 2: Challenges (e.g. 30-day plank ladder, 100 push-ups) — the Arizona Fit take on PianoMaster's games."
    status: completed
  - id: p2-live-activity
    content: "Phase 2: Live Activity / Dynamic Island rest timer and current exercise."
    status: completed
  - id: p2-more-programs
    content: "Phase 2: More programs (Build, Peak; gym variant)."
    status: completed
  - id: p2-richer-progress
    content: "Phase 2: Richer Progress: volume per muscle group, pace trends, HR zones from Health."
    status: completed
  - id: p2-notifications
    content: "Phase 2: Gentle daily reminder at a chosen time (opt-in)."
    status: completed
  - id: p2-siri-log-exercise
    content: "Phase 2: Log an exercise with Siri (\"Log 20 push-ups in Arizona Fit\", \"I held a plank for 90 seconds\"). LogExerciseIntent (App Intents) with ExerciseEntity (IndexedEntity, so Siri / Spotlight match exercises by meaning), reps / duration / weight parameters, saved as a CompletedWorkout that counts toward goal and streak; AppShortcutsProvider phrases so it works with Siri on iOS 17+. Adopt an App Schema action when Apple ships a matching domain (iOS 27 schemas cover mail, messages, photos, tasks…; no workout domain confirmed yet), and add view annotations for on-screen exercises. Test with AppIntentsTesting."
    status: completed
  - id: p2-dogfood
    content: "Phase 2: Dogfood acceptance before Phase 3."
    status: pending

  # Phase 3
  - id: p3-watch
    content: "Phase 3: Apple Watch companion (start/follow workout, HR during sets, haptic rest end). Done: ArizonaFitWatch target sharing Core; next session + quick workouts from the phone over WatchConnectivity; finished workouts sent back and saved to Health from the watch."
    status: completed
  - id: p3-icloud
    content: "Phase 3: iCloud sync. Done: opt-in in Settings; CloudKit private DB record merged with TrainingMerge (union workouts/benchmarks, delete tombstones, newest profile/program/challenges)."
    status: completed
  - id: p3-ipad
    content: "Phase 3: iPad layout. Done: sidebar (NavigationSplitView) at regular width; wide workout layout."
    status: completed
  - id: p3-dogfood
    content: "Phase 3: Dogfood acceptance."
    status: pending

  # Phase 4
  - id: p4-backlog-household
    content: "Phase 4: Household profiles. Done: Settings → People, switcher on Today, a training file per person; Apple Health, Watch and iCloud stay the device owner's."
    status: completed
  - id: p4-backlog-form-video
    content: "Phase 4: Form notes per exercise (works, common mistakes, easier/harder, breathing) and a demo-video search link. Done."
    status: completed
  - id: p4-backlog-shortcuts
    content: "Phase 4: Siri / Shortcuts 'Start today's workout'. Done: StartWorkoutIntent App Shortcut."
    status: completed
  - id: p4-custom-workouts
    content: "Phase 4: Custom workouts (Dan, 2026-12-14). Done: build/edit/delete/start from the exercise library; counts toward goal and streak; synced and on the watch."
    status: completed
  - id: p4-backlog-app-store
    content: "Phase 4: App Store listing and review packaging. Done: docs/app-store (listing, privacy policy, release checklist). Submitting needs a paid Apple Developer Program team."
    status: completed
  - id: p4-exercises-nav-fix
    content: "Bug: tapping an exercise in Train → Exercises showed the list again. Fixed 1cb7b65."
    status: completed

  # Phase 5 (Dan, 2026-12-14)
  - id: p5-watch-improvements
    content: "Watch: pause/resume, last-3-seconds haptics, distance/pace/calories, finish stats, goal ring + streak on home, quick log, always-on mode."
    status: completed
  - id: p5-watch-complication
    content: "Watch: complication / Smart Stack widget (goal ring, streak, next session). Done: ArizonaFitWatchWidgets extension + App Group (goal/streak data needs the App Group, opt-in until the paid team is active)."
    status: completed
  - id: p5-paid-team-switch
    content: "Paid team switch. Done 2026-12-14: team 672CH36BRP is now paid (same ID); iCloud + App Group on by default (Local.xcconfig turns them off for a free team); watch complication embedded again; TestFlight via scripts/testflight.sh."
    status: completed
  - id: p5-pelvic-tilt-benefits
    content: "Pelvic tilt (Dan): pelvic tilts, hollow hold, reverse crunch, glute bridge march, couch stretch; 'Pelvic tilt fix · 10 min' routine; 'How it helps' for every exercise; purpose line on every routine."
    status: completed
  - id: p5-sitting-challenges
    content: "Sitting challenges (Dan): Pelvic tilt fix, Posture reset, Hip mobility 30, Desk break habit — 30-day routines that build weekly, each with 'how it helps'."
    status: completed
  - id: p5-desk-flexibility
    content: "Desk-reset and flexibility/balance exercises with form notes; routines (Desk reset 5 min, Posture fix, Flexibility 15 min, Hips & balance); Today desk-break card; optional weekday desk-break notifications."
    status: completed
  - id: p5-exercise-grouping
    content: "Exercises grouped by Bodyweight / Dumbbells / Gym (or type), with search; same in the custom workout picker."
    status: completed
  - id: p5-supersets
    content: "Supersets in custom workouts ('Superset with next'); engine alternates rounds with rest after each round; shown on phone, watch and session detail."
    status: completed
  - id: p5-heart-rate
    content: "Heart rate (Dan): avg/max/min + chart for every past workout (Arizona Fit and Apple Health) from HealthKit samples; live HR during phone workouts from Apple Watch (relay session, watch app opens) or a Bluetooth LE strap (Heart Rate Service 0x180D, paired in Settings > Heart rate); samples saved to Health with the workout."
    status: completed
  - id: p5-rep-counting
    content: "Automatic rep counting (Dan): Apple Watch device motion (50 Hz) counts reps live for squats, lunges, hinges, presses, curls, rows (vertical wrist motion) and push-ups (forearm tilt). Watch workouts: live count, Crown corrects. Phone workouts (Apple Watch heart-rate source + 'Count reps with Apple Watch'): watch counts each set, phone stepper fills in live and can be corrected; nothing counted falls back to the target. Heart straps have no accelerometer access via the standard profile. Later: tune thresholds from real sets; CMBatchedSensorManager (800 Hz) on Series 8+."
    status: completed
  - id: p6-strength-trends
    content: "Phase 6 (Dan approved all 10, 2026-12-15): Strength trends: estimated 1RM (Epley, sets ≤12 reps) or best reps per lift over time, volume per session, plateau alerts (no new best in 4 sessions and 3+ weeks), relative strength vs bodyweight."
    status: completed
  - id: p6-rep-quality
    content: "Phase 6 (Dan approved all 10, 2026-12-15): Rep quality from the Watch: rep times saved with each counted set; tempo, slowdown (fatigue) and steadiness shown in the workout log. Bar speed needs higher-rate motion (later)."
    status: completed
  - id: p6-readiness
    content: "Phase 6 (Dan approved all 10, 2026-12-15): Readiness score 0–100 from HRV, resting HR and sleep vs your 30-day normal; Today card and 30-day chart."
    status: completed
  - id: p6-hr-zones-recovery
    content: "Phase 6 (Dan approved all 10, 2026-12-15): Heart-rate zones (time per zone) and 60 s recovery after sets, saved per workout; weekly zone minutes and recovery trend."
    status: completed
  - id: p6-muscle-map
    content: "Phase 6 (Dan approved all 10, 2026-12-15): Muscle balance body map (front/back heat map of weekly sets per muscle), under-trained muscles and opposing-muscle imbalances. Left/right gaps need per-side logging (later)."
    status: completed
  - id: p6-correlations
    content: "Phase 6 (Dan approved all 10, 2026-12-15): Patterns: performance vs sleep (7 h+), HRV above normal, morning vs later, after a rest day; shown when each group has 3+ workouts and the gap is 3%+."
    status: completed
  - id: p6-cardio-fitness
    content: "Phase 6 (Dan approved all 10, 2026-12-15): Cardio fitness: meters per heartbeat on walks/runs over time, pace + HR list, VO2 max from Health with a rating."
    status: completed
  - id: p6-body-composition
    content: "Phase 6 (Dan approved all 10, 2026-12-15): Body composition: weight, body fat, lean mass, waist from Health (and entered in-app, saved to Health) next to strength change; recomposition read-out."
    status: completed
  - id: p6-data-export
    content: "Phase 6 (Dan approved all 10, 2026-12-15): Data export: full JSON plus sets and workouts CSV via the share sheet (Settings > Your data)."
    status: completed
  - id: p6-weekly-report
    content: "Phase 6 (Dan approved all 10, 2026-12-15): Weekly report: last week's workouts, minutes, sets, volume vs the week before, consistency, new records and next week's focus; Today card Mon–Wed and an 8-week list."
    status: completed
  - id: p7-tour-sample-data
    content: "Phase 7 (Dan approved all 8, 2026-12-15): First-run tour (5 pages, once after setup; Settings > Take the tour) and 'Preview with sample data' in Progress > Insights (8 weeks of generated training, never saved, off once you have 6 workouts)."
    status: completed
  - id: p7-feedback
    content: "Phase 7 (Dan approved all 8, 2026-12-15): Shake to send feedback (or Settings > Send feedback): note + recent app events (DiagnosticLog: workouts, watch rep counts vs saved, heart-rate status, sync errors). Email when AZFeedbackEmail is set in Info.plist, else share sheet."
    status: completed
  - id: p7-widgets
    content: "Phase 7 (Dan approved all 8, 2026-12-15): Home Screen (small, medium) and Lock Screen (circular, rectangular, inline) widget: goal ring, streak, readiness, next workout, via App Group snapshot written by the app."
    status: completed
  - id: p7-live-activity
    content: "Phase 7 (Dan approved all 8, 2026-12-15): Live Activity: heart rate, and Lock Screen / Dynamic Island buttons (skip rest, +30 s, pause, resume) via LiveActivityIntent."
    status: completed
  - id: p7-smart-progression
    content: "Phase 7 (Dan approved all 8, 2026-12-15): Smart progression: weight and rep suggestions from last session, adjusted by today's readiness, with the reason shown under the inputs."
    status: completed
  - id: p7-bar-speed
    content: "Phase 7 (Dan approved all 8, 2026-12-15): Bar speed: 200 Hz batched motion (Series 8+ / Ultra) or 50 Hz; peak upward speed per rep and velocity loss in the workout log."
    status: completed
  - id: p7-sharing
    content: "Phase 7 (Dan approved all 8, 2026-12-15): Share cards (rendered images) for personal records and weekly reports."
    status: completed
  - id: p7-a11y-l10n
    content: "Phase 7 (Dan approved all 8, 2026-12-15): Accessibility (scaled big numbers, goal ring and readiness gauge; stacked layout at accessibility sizes; chart and card VoiceOver labels) and Spanish: string catalogs for the app, widgets and watch (fixed UI text, ~300 strings) plus permission prompts. Still English: exercise names/cues, generated sentences from Core (insights, readiness advice, plural counts). Next: move Core text to String(localized:) and translate the exercise library."
    status: completed

  # Phase 8 (Dan asked for all five, 2026-12-19; each pushed to main on its own)
  - id: p8-heat
    content: "Phase 8 (Dan, 2026-12-19): Heat-smart cardio. Opt-in heat check (Today card on walk/run days, Settings toggle): feels-like temperature from Apple Weather (WeatherKit) at the phone's location (when in use), NWS heat-index bands (80/90/103 °F), the next cooler hours 5 AM–10 PM with a one-off reminder, 'Do it indoors' (treadmill at a gym, else indoor walk / jog in place; still counts as the plan session), water reminders every 20 or 15 minutes during hot outdoor workouts, UV warning, Apple Weather credit. Needs WeatherKit turned on for the App ID (Capabilities and App Services) in the developer portal."
    status: completed
  - id: p8-spoken-coach
    content: "Phase 8 (Dan, 2026-12-19): Spoken coach (AVSpeechSynthesizer, off by default): says each exercise, set and target (reps, weight, time), rests with what's next, 'halfway' on timed sets of a minute or more, '10 seconds' then 3-2-1 on timed sets and rests, the last 3 reps when Apple Watch counts them, water breaks and the finish. Voice follows the app language (English or Spanish). Ducks music. On/off in Settings > Workouts and the speaker button in a workout. CoachTracker (Core) decides what to say and is unit-tested."
    status: completed
  - id: p8-routes
    content: "Phase 8 (Dan, 2026-12-19): Walk and run routes: GPS track (CoreLocation, fitness activity, background location mode, blue indicator) during outdoor walks and runs, in step with pause; filters inaccurate readings, standing still and GPS jumps. Live distance and pace in the workout bar, the spoken coach calls each mile or km. Workout log shows the map (start/finish, one line per stretch between pauses), distance, average pace and splits. Saved with the workout (CompletedWorkout.route) and to Apple Health as walking/running distance and a workout route (Health asks once for the new types). On by default; Settings > Outdoor cardio. RouteTrack (Core) is unit-tested."
    status: completed
  - id: p8-intervals
    content: "Phase 8 (Dan, 2026-12-19): Interval timers. Train > Interval timers: four presets and a builder for EMOM (minutes, exercises take turns each minute; PlannedSet.windowSeconds makes the set and its rest fill the minute), AMRAP (minutes, circuit back to back; WorkoutPlan.interval.capSeconds ends it, pauses don't count, result in rounds + exercises) and Tabata (rounds, work and rest seconds). Workout shows 'Minute 3 of 10' / 'Round 3 of 8' / 'Round 4', the AMRAP clock and time left in the minute. Phone workouts tap the wrist at work, rest, 3-2-1 and the end while the watch app is open (WatchTapRelay); presets also run on the watch, which already taps the countdown. Unit-tested in IntervalWorkoutsTests."
    status: completed
  - id: p8-sore-spots
    content: "Phase 8 (Dan, 2026-12-19): Sore-spot swaps: mark a sore neck, shoulder, elbow, wrist, lower back, hip, knee or ankle (Today card, Settings > Plan > Sore spots; saved in the profile). Every workout started from the app (plan, quick, focus, custom, interval, indoor) swaps exercises that load it (JointLoad table, pattern defaults) for the closest stand-in that doesn't: related movement, same metric and weight type, muscle overlap, owned equipment, gentler cardio first (run -> walk, elliptical or bike); reps and holds convert when needed; left out when there's no stand-in, never emptying a workout. The preview lists the swaps (shown even when the preview would be skipped), with a see-a-professional note. Not applied to challenges, the benchmark or workouts started on the watch. Unit-tested in SoreSpotsTests."
    status: completed
  - id: p8-hiit-class
    content: "Phase 8 (Dan, 2026-12-19, after leaving gym HIIT classes): Class-style HIIT at home. Train > HIIT class: 30, 45 or 60 minutes; warm-up, cardio stations (hard pushes with easy walks; treadmill, rower or bike at a gym, else jog in place and burst moves) in turn with strength-floor stations (three moves, three rounds, 40 s on / 20 s switch), a Tabata finisher and a cool-down, all from owned equipment. Four focuses (total body, lower body, upper body + core, power) rotate by day; the same day gives the same class. Stations are labelled on screen ('Floor 1 · Round 2 of 3') and announced by the spoken coach; sore-spot swaps apply; saved to Health as HIIT (SessionKind.hiit); today's class is on the watch too. HIITClassTests."
    status: completed
  - id: p8-zone-two
    content: "Phase 8 (Dan, 2026-12-19): Zone 2 cardio. Train > Zone 2 cardio: 30, 45 or 60 minutes on one steady activity from owned equipment (walk, hike, ride, easy run; treadmill, bike, elliptical or rower at a gym): 5-minute warm-up, the steady part, 5-minute cool-down (WorkoutPlan.targetZone = 2, SessionKind.zoneTwo, saved to Health as mixed cardio). During the steady part the screen shows the Zone 2 range (60-70% of max) and in zone / ease off / pick it up; after 20 s out of zone (2 bpm of slack at the edges) the phone and the watch tap (direction up or down) and the spoken coach says so, repeating every 90 s while out, and says when it's back (ZoneCoach). Settings > Heart rate > Max heart rate: use your own number instead of 220 minus age; every zone view uses it. Weekly Zone 2 minutes (from saved time in zones, this calendar week) against a goal of 60 to 300 min, default 150. Live heart rate must be on for nudges and minutes. ZoneTwoTests."
    status: completed
  # Phase 9 — motivation (Dan picked these from the gamification ideas, 2026-12-19)
  - id: p9-just-five
    content: "Phase 9: Just 5 minutes on Today (until today has a workout): a five-minute bodyweight circuit that counts for the streak."
    status: completed
  - id: p9-streak-shields
    content: "Phase 9: Streak shields: 3 workout days in a week earn one (keep 2); each missed day past the free rest day uses one. Worked out from history (Core/Motivation/StreakShields.swift)."
    status: completed
  - id: p9-xp-levels
    content: "Phase 9: XP and levels (10 Arizona titles): 10 + 2/min per workout, +25 goal day, +30 record, +20 challenge day, +100 badge."
    status: completed
  - id: p9-badges
    content: "Phase 9: 21 badges (first workout, early bird, beat the heat, streaks, records, 100 push-ups, challenge champion, trek stops…), Level & badges screen."
    status: completed
  - id: p9-trek
    content: "Phase 9: Arizona trek: 0.1 mi per workout minute from Tucson to the Grand Canyon, 7 stops with a fact card each."
    status: completed
  - id: p9-celebration
    content: "Phase 9: Finish screen celebration: XP gained, level bar, new badges, records, trek stop, confetti (off with Reduce Motion)."
    status: completed
  - id: p9-later
    content: "Phase 9 later (not picked yet): comeback session, plan your week, weekly quests, surprise workout, household leaderboard and duels."
    status: pending
  # Phase 10 — games (Dan, 2026-12-28)
  - id: p10-games
    content: "Phase 10: Train > Games: six games driven by watts from the Echo Bike (gap jumper, hill climb with seeded courses and a ghost, rocket launch, zombie chase), Echo Rower (longship race) and Echo Ski (downhill slalom). Rules in Core/Games (PowerGamesTests), scenes in ArizonaFit/Games/Scenes. Targets scale from a steady-power setting per machine. Games of a minute or more save as a cardio workout with the machine's numbers. Needs a Mac build and a ride on each machine."
    status: pending
---

# Arizona Fit — Implementation Plan

Todos above are the source of truth; tick them off as they ship. Design and open questions: [docs/fitness-master-design.md](../docs/fitness-master-design.md). Locked decisions: [docs/project-preferences.md](../docs/project-preferences.md).

## Phasing principle (Dan)
Every feature has a phase. Nothing ships out of phase; later work stays here until the prior phase passes dogfood.

## Status (2026-12-19)
Phases 1–9 are built (Dan asked to continue past dogfood). Phase 9 (motivation: Just 5 minutes, streak shields, XP and levels, badges, Arizona trek, finish celebration) needs a Mac build. Phase 8 (heat-smart cardio, spoken coach, routes, interval timers, sore-spot swaps) was written without a Mac build: build and run the tests in Xcode first. Open: dogfood of each phase on device; App Store submission needs a paid developer team.

## Next up
1. Dan: dogfood Phases 1–4 on device (iPhone, iPad, Watch).
2. When ready to ship: paid Apple Developer Program, then docs/app-store/release-checklist.md.
