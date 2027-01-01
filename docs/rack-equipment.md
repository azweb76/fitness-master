# Rack systems and attachments

Settings → Equipment → a location → **Add a rack system** lists racks, shows what comes with each one, and adds the
ticked equipment to that location in one go. It only ever adds: equipment already on the list stays, and nothing else
in the profile changes. No new fields are saved, just more entries in the equipment lists.

## Where things live

- `Core/Exercises/Exercise.swift`: the equipment list and its categories.
- `Core/Training/RackSystem.swift`: the racks. To add one, add an entry to `RackSystem.all` and its Spanish names to
  `ArizonaFit/Localizable.xcstrings`. Only list contents checked against the maker's own list.
- `Core/Exercises/RackExercises.swift`: exercises for rack stations and attachments.
- `ArizonaFit/Settings/RackSystemViews.swift`: the picker.

Exercises that were there before keep their requirements (a lat pulldown still needs only a cable machine), so a saved
list loses nothing. Only the new exercises ask for an attachment.

## Sources (checked December 31, 2026)

- C20: Force USA support article "Which Attachments Are Included with the C20, and What Is Compatible?" (22 included
  attachments) and the C20 product page (add-ons).
- Functional Trainer Rack: Force USA support article "What Comes with the FTR, and Which Attachments Fit It?"
- G20 Pro, G15 Pro, G6 and G3: their Force USA product pages.
- Left out: jammer arms as a C20 add-on (Force USA doesn't confirm that they fit its 3x3 uprights), the C10 (its page
  gives two different lists) and the G12 (its page has no list).

## Checks on the Mac

Nothing here has been compiled in Xcode yet.

1. Build, then run the whole test plan. `RackSystemTests` is new, and two tests in `ExerciseGroupingTests` changed.
   `WatchTodayTests.testContextCarriesTodayAndExercises` was already there and fails in the first 20 minutes after midnight.
2. Before installing, copy the training data off the phone. Afterwards, check that the workouts and equipment match.
3. Settings → Equipment → Home → Add a rack system → Force USA C20:
   - everything under Built in and Comes with it starts ticked, add-ons start unticked unless already owned;
   - equipment already on the list reads "Already on your list" and can't be unticked;
   - unticking a row lowers "Equipment to add" and "New exercises";
   - Add closes the sheet and the list shows the new equipment by category, with the old equipment still there.
4. Swipe to delete one item in the middle of a category, and check that only that one goes.
5. Add equipment: search "rope", and check that the sections and ticks work.
6. Exercises: search "smith", "landmine" and "dip".
7. Repeat step 3 sideways, at the largest text size, in Spanish and with VoiceOver.

An older build can't read a training file that has the new equipment in it. Once the C20 is added on the phone, don't
install a branch that doesn't include this commit.
