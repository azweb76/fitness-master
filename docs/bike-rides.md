# Bike rides

Train > Bike rides is a side-scrolling ride on a smart trainer, on a new trail every time. The trainer acts out the hills, and the Zwift Ride's shifters change gears.

## The rides

- **Intervals.** Each piece of work is a climb and each rest is the way down: 45 seconds, 3 minutes or 8 minutes, at a multiple of your steady power. A climb is as long as it takes at the target watts, so holding them gets you over the top on time. Holding 95% counts.
- **Zone 2.** By heart rate, with the app's own Zone 2 range. The hills you feel ease off when your heart rate heads over the zone, and come back when it settles (`HillKeeper` in `Core/Rides/BikeRide.swift`). Without a heart rate they stay moderate.
- **Trail or road.** A mountain bike trail is slower, with rollers and jumps. The bumps are only drawn: the trainer gets the hills.
- **Any distance** from 500 m up. The trail is made as you ride, so a long ride costs no more than a short one.
- **Made up by an algorithm.** One random number decides the hills, the features, the landscapes, the time of day and the weather (`Core/Rides/TrailCourse.swift`, `ArizonaFit/Bike/Rides/WildArt.swift`). The same number makes the same ride again. Some stretches use Expedition's landscapes, and the others are made up too. Hills are drawn a little over twice as steep as they are, so they show on a phone.

A ride starts when you pedal and pauses when you stand still for 15 seconds, switch apps or lose the trainer. The trainer goes back to the flat whenever a ride isn't running. Every ride is saved as a cardio workout, also when it's cut short.

The ride's rules are pure Swift with tests (`BikeRideTests`). The setup is saved on the device with the games, in `games.json`.

## Check on the Mac

1. Run the whole test plan.
2. In a simulator, open Train > Bike rides. Pick Intervals and 5 miles, and tap Ride a new trail.
3. Tap Practice without a trainer (development builds only) and use the slider for watts. Look for: the climb sign and banner, the target bar turning green, the gear number with plus and minus, pause and resume, End ride, and the result. Practice rides aren't saved.
4. Pick Zone 2 with Mountain bike and ride until there's a jump. Do the same on the road.
5. Type a distance such as 62.5 and tap Ride a new trail without closing the keyboard. "To go" should start at 62.5.
6. Look at the setup, a ride and the result upright and sideways, with a large text size, and in Spanish.
7. Play one Expedition level and one air bike game: they share drawing code with the rides and should look as before.

## Check on the bike

Do the [bike test](bike-test.md) first.

1. Open Train > Bike rides and start a short interval ride. Both devices should connect by themselves.
2. Pedal. After the countdown, the pedals should get heavier on a climb and lighter on the way down, a moment after the picture.
3. Shift on a climb. Easier gears should let you spin at the same watts. The gears and the calibration are those of the bike test.
4. Pause on a climb: the trainer should go light.
5. Ride Zone 2 with live heart rate on. Push over the zone for a minute: the next hill should feel easier than it looks.
6. Finish, then find the ride in Progress with its distance, watts and heart rate.

## Backlog

Ideas for later. None of this is built.

- **A 3D trail ride.** The trail comes toward you, and the d-pad on the Zwift frame steers: pick a fork, dodge rocks on the mountain bike sections.
- **Quick buttons.** The frame's other buttons for pause, lap, and turning Zone 2 auto shift on or off.
- **A sprint boost.** One button for a short burst on a climb.
