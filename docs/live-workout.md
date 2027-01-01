# Live workouts: getting ready, resting, and changing reps and weight

## How it works

- **Ready screen.** A workout with at least one weight exercise waits for Start, on the iPhone and on the watch, wherever it
  was opened (plan, calendar, a saved workout, Siri, the watch). HIIT classes and intervals wait too when they use weights.
  Cardio, bodyweight workouts, games and rides start as before. Nothing is timed or logged until Start. The watch may
  already be measuring heart rate for the iPhone; readings from before Start are left out.
- **Reps and weight** can change on the ready screen, during a set and during a rest. `WorkoutEngine.changeInputs` holds the
  rules: equal sets of an exercise move together, a set that was planned heavier or lighter keeps its own value, and reps
  entered during a set are what was done, so later sets keep their target. The plan itself never changes, so "Review weight
  and rep changes" at the end can still offer to save them.
- **Two devices.** The iPhone owns a workout that was started on it. It sends the watch a `WatchPhoneWorkout` with the ready
  list or the current `WorkoutMoment`, and the watch sends back whole values, never steps. A workout started on the watch
  runs there and reaches the iPhone when it's done, as before.
- **Starting weights.** The watch has no training history, so the iPhone sends each option's `startingWeights`.
- **Saved data.** Only the recovery checkpoint got new fields, all optional. History is unchanged.

## Checks on the Mac

Nothing here has been compiled in Xcode yet. New tests: `LiveWorkoutInputsTests`, and two in `AppModelTests`.

1. Build the iPhone and watch apps, then run the whole test plan.
2. iPhone simulator, a saved workout with weights: Start opens the ready screen, no countdown. Change an exercise's weight and
   reps, then one set under Set-by-set targets. Change the location or length, and check that the changes stay.
   Press Start, finish a set, and check that the rest shows the new values and that changing them there is what gets logged.
3. The same from the calendar. Then a bodyweight workout: it still starts as before.
4. Rest screen upright, sideways, at the largest text size (the time moves to the bar at the bottom), in Spanish and with VoiceOver.
5. A timed exercise with weights (a carry): the weight can be changed during the set and is logged when the time runs out.
6. Watch simulator, 41 mm and the largest: ready list, Start, the set, the rest, and the editor with the Digital Crown, − and +.
   Check that everything fits, and the dimmed screen (Always On) during a rest.
7. iPhone and watch together: the ready list appears on the watch; a change on either one shows on the other; Start on the watch
   starts the iPhone; +15 s and Skip work from the watch.

## On the real devices

- The iPhone locked during a rest: the watch keeps counting, taps at the end and moves on to the next set.
- Reading the rest from the bench, and whether the crown's steps feel right.
