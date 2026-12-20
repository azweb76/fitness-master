# Phase 10 — Personalized coaching

[Roadmap index](../arizona-fit-improvement-roadmap.md) · [Sol workflow and verification](implementation-context.md) · [Phase 9](phase-09-reliability-and-usability.md)

## 10.1 Adaptive daily recommendation

**High. Depends on Phase 9.**

Implement deterministic, offline logic in shared Core. Pass scheduled sessions, training history, eligible external activity and recovery signals, workload, progression, equipment, movement preferences, soreness, and heat advice as inputs. Add duration, session feedback, and scheduling inputs as their features ship.

Prioritize recovery of interrupted workouts, then the planned session, benchmark or starter routine, and next block or re-test. Apply equipment and movement preferences. Offer a lighter alternative when recent activity and readiness support it, an indoor or cooler option when conditions warrant, a shorter option when time is limited, and a schedule adjustment for missed or overlapping activity. Give one primary action with plain-language reasons, a small set of alternatives, and a user override. Use existing policies for heat and readiness.

**Verify** identical inputs give identical results, missing permissions and offline operation work, profiles stay isolated, preferences are respected, selection never marks a session complete, and Today, Siri, and widget recommendations agree where their inputs are shared.

## 10.2 Flexible duration

**High. Depends on 10.1.**

Offer 5, 10, 15, 20, and 30 minutes and the full workout. Preview the resulting duration and prescription. Use existing estimates, retain the original program, and offer a dedicated short routine if the minimum usable prescription exceeds the budget.

- For strength, reduce accessory sets or exercises while preserving main patterns, warm-up, cooldown, required recovery, and valid supersets.
- For cardio, adjust the main activity while preserving the purpose, introductory and finishing periods, and relevant route, water, and zone settings.
- For intervals, use complete rounds and preserve work/rest relationships. Keep standardized benchmarks comparable and clearly explain abbreviated challenge eligibility.

Record the original session and estimate, duration selection, reason, performed plan, and completion status. **Verify** full plans remain intact, estimates fit the selected budgets where feasible, all generated structures are valid, and adapted sessions receive the intended credit.

## 10.3 Post-workout feedback

**High. Depends on 9.3 and 10.1.**

Add a skippable summary check-in with **Too easy**, **Just right**, and **Too hard**, plus optional session exertion, discomfort, and notes. Timestamp feedback and make it editable. Use existing set-level effort and performance signals to moderate progression changes. Offer applicable substitutions or sore-spot settings for discomfort.

Use timestamped updates or a separately merged collection because the existing workout merge treats records by ID as immutable. **Verify** that saving or editing feedback never duplicates a workout, persists through relaunch and sync conflicts, and produces predictable coaching changes with and without feedback.

## 10.4 Weekly training calendar

**High. Depends on 9.4 and 10.1.**

Separate program prescriptions from dated schedule entries. Add a calendar from Today and Train showing planned, complete, missed, and rest days. Support preferred weekdays, weekly training frequency, moves and swaps, pauses and vacations, early completion, and associating an imported workout with a planned session.

Suggest feasible rescheduling after a miss, taking remaining days, workload, and rest into account. Show substantial schedule changes for review and avoid stacking demanding sessions on one day. Connect scheduling to Today, Train, Siri, reminders, Watch, widgets, and weekly adherence reports.

**Verify** that moves preserve session identity and history, misses remain visible, pauses resume predictably, imported activity is credited once, recommendations update, and time zones, daylight saving, and week-start settings are handled correctly.

## 10.5 Equipment locations

**Medium. Depends on 10.1.**

Migrate current equipment to a Home configuration. Offer Home, Gym, Travel, Outdoors, and custom setups with a default and a manual picker in workout preview. Adapt the current prescription to the selected equipment while retaining the existing block, movement preferences, and exercise history. Explain substitutions.

**Verify** migration, per-profile isolation, temporary switching without program regeneration, equipment eligibility, preview clarity, and safe edits or deletion.
