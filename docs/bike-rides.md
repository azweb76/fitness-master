# Bike rides

Train > Bike rides is a ride on a smart trainer, on a new trail every time. You see the trail from behind the bike, coming toward you, or from the side. The trainer acts out the hills, the Zwift Ride's shifters change gears, and its other buttons steer, sprint and more.

## The rides

- **Intervals.** Each piece of work is a climb and each rest is the way down: 45 seconds, 3 minutes or 8 minutes, at a multiple of your steady power. A climb is as long as it takes at the target watts, so holding them gets you over the top on time. Holding 95% counts.
- **Zone 2.** By heart rate, with the app's own Zone 2 range. The hills you feel ease off when your heart rate heads over the zone, and come back when it settles (`HillKeeper` in `Core/Rides/BikeRide.swift`). Without a heart rate they stay moderate.
- **Free ride.** Hills as they come, bigger than on a Zone 2 ride, with nothing to hold.
- **Target watts.** Any ride can have its own target, with a start and an end. The same number in both is steady. On a Zone 2 or a free ride it runs between the warm-up and the cool-down, moving evenly with the distance. On an interval ride it takes the place of the climbs' share of steady power, and each climb asks for the watts the ramp has reached where it starts. The trainer still acts out the hills: it doesn't hold the watts for you.
- **Trail or road.** A mountain bike trail is slower, with rollers and jumps. The bumps are only drawn: the trainer gets the hills.
- **Any distance** from 500 m up. The trail is made as you ride, so a long ride costs no more than a short one.
- **Made up by an algorithm.** One random number decides the hills, the bends, the forks and rocks, the features, the landscapes, the time of day and the weather (`Core/Rides/TrailCourse.swift`, `ArizonaFit/Bike/Rides/WildArt.swift`). The same number makes the same ride again. Some stretches use Expedition's landscapes, and the others are made up too. Hills are drawn a little over twice as steep as they are, so they show on a phone.

## From behind the bike

The usual view (`ArizonaFit/Bike/Rides/RoadScene.swift`). It's a flat drawing made to look deep: the trail is cut into slices, each is placed where a camera behind you would see it, and they're painted from the farthest to the nearest. It uses the same landscapes as the view from the side. Hills are drawn twice as steep as they are. "From the side" in the setup brings the old view back.

- **Bends.** Only for the eyes. The trail follows them by itself.
- **Forks.** Now and then the trail splits for 180 to 300 m, never on a climb you're working on. One line goes 3 to 6 m over a hill and the other stays low. A yellow sign with an arrow stands on the hill's side, and the banner says which side that is. Whichever side of the trail you're on where it splits is the line you take. Dead centre stays low. Both lines are the same length.
- **Rocks.** On mountain bike trails, never on a climb you're working on, a jump or a fork. Steer around them. Hitting one takes 40% of your speed, and a jump carries you over.
- **Rocks and forks** can be turned off in the setup. From the side there are none, because there's no telling left from right.

## The buttons

On the Zwift frame (`Core/Trainer/RideShifterReader.swift`, `BikeRideRunner.press`):

| Button | Does |
| --- | --- |
| D-pad left and right | Steer, for as long as they're held |
| A | Sprint: for 8 seconds the bike goes as if you pushed 30% harder. It fills up again over 75 seconds of pedaling. Your own watts are what's saved. |
| B | Lap: the time and average watts since the last one show on the banner and in the result |
| Y | Pause, and resume |
| D-pad up | Zone 2 auto shift on or off: the bike test's "Hold Zone 2 for me", on any kind of ride |
| D-pad down | Hide or show the pacer |

The d-pad is on the left half of the handlebar. Without it, steering buttons show at the screen's edges. Sprint and lap are always on the screen too. Z, the power-up buttons and the on/off buttons aren't used.

The positions of these buttons are from the same notes by other riders as the shifters, and only the left arrow is in a published example. Check them on the bike: Bike test > Last button names each one as you press it.

## The pacer

A rider who holds a set power on the same trail, from the same start (`BikeRide.Pacer`). Turn it on in the setup and set its watts. It feels the hills as you do, eased ones included, and rides the low line of a fork. On an interval ride it does each climb and rest at that part's share of its power, so a pacer at your steady power rides the plan. You see it on the trail with its watts over its head, "Pacer ahead" or "Pacer behind" with the gap in time, a banner when one of you goes by the other, and the gap in time at the finish in the result.

A ride starts when you pedal and pauses when you stand still for 15 seconds, switch apps or lose the trainer. The trainer goes back to the flat whenever a ride isn't running. Every ride is saved as a cardio workout, also when it's cut short.

The ride's rules are pure Swift with tests (`BikeRideTests`). The setup is saved on the device with the games, in `games.json`.

## Check on the Mac

1. Run the whole test plan.
2. In a simulator, open Train > Bike rides. Pick Intervals and 5 miles, and tap Ride a new trail.
3. Tap Practice without a trainer (development builds only) and use the slider for watts. Look for: the climb sign and banner, the target bar turning green, the gear number with plus and minus, pause and resume, End ride, and the result. Practice rides aren't saved.
4. Pick Zone 2 with Mountain bike and ride until there's a jump. Do the same on the road.
5. On the mountain bike trail, hold the arrows at the screen's edges to steer around a rock, then ride into one: the bike slows. At a fork, take each side once: the hill's side is steeper for a while.
6. Turn on the pacer, 20 W under the slider's watts. Pass it, then drop the slider and let it pass you. Tap the bolt to sprint and the flag for a lap.
7. Pick Free ride, and From the side: no rocks, forks or steering buttons, and the pacer is a purple ghost.
8. Type a distance such as 62.5 and tap Ride a new trail without closing the keyboard. "To go" should start at 62.5.
9. Look at the setup, a ride and the result upright and sideways, with a large text size, and in Spanish.
10. Play one Expedition level and one air bike game: they share drawing code with the rides and should look as before.

## Check on the bike

Do the [bike test](bike-test.md) first.

1. Open Train > Bike rides and start a short interval ride. Both devices should connect by themselves.
2. Pedal. After the countdown, the pedals should get heavier on a climb and lighter on the way down, a moment after the picture.
3. Shift on a climb. Easier gears should let you spin at the same watts. The gears and the calibration are those of the bike test.
4. Pause on a climb: the trainer should go light.
5. Ride Zone 2 with live heart rate on. Push over the zone for a minute: the next hill should feel easier than it looks.
6. Finish, then find the ride in Progress with its distance, watts and heart rate.
7. Press every button on the frame once during a ride and compare with the table above. If one does something else, note what Bike test > Last button says for it.
8. Steer through a fork and around rocks with the d-pad. A rock you hit should buzz the handlebar.
9. Press d-pad up with live heart rate on: the banner says auto shift is on, and the gears change by themselves as in the bike test.

## Backlog

Ideas for later. None of this is built.

- **Bends you steer through.** Today the trail follows them for you.
- **Choosing what each button does.**
