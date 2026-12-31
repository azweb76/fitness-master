# Bike test

Train > Bike rides > Bike test connects a smart trainer and the Zwift Ride handlebar, and lets the shifters change the trainer's resistance. The rides themselves are in [bike-rides.md](bike-rides.md).

## How it works

- **Trainer.** Tacx NEO trainers take FE-C over Bluetooth, not the standard fitness machine service (FTMS). The app speaks both, prefers FE-C, and sends the rider's weight and a slope.
- **Handlebar.** The Zwift Ride's buttons are read with the unencrypted protocol other riders worked out. It isn't published by Zwift, and firmware 1.3 may change it. The left side passes on both sides' buttons.
- **Gears.** 21 virtual gears, as on a bike with three chainrings and seven cogs. The left shifters go easier and the right ones harder. Gear 1 pushes back like a real gear of 0.8 (turns of the wheel for each turn of the pedals) and gear 21 like one of 5.0. The gears between divide the difference evenly, so every shift changes the resistance by the same amount, on any road and at any cadence (`Core/Trainer/VirtualGears.swift`). At a usual level, 80 turns a minute and an 84 kg rider and bike, that's about 30 W in gear 1 and 31 W more for each shift. The test road is a steady 2% climb. Only the trainer's highest slope, 20%, can flatten the top gears, on a steep hill at a high level.
- **Shifts.** A shift goes to the trainer the moment the button is pressed, ahead of the usual quarter-second pause between slopes. For 0.4 seconds it goes one gear further than the new gear, so you feel it. A push much bigger than that would make the new gear feel like a step back. The handlebar and the phone also vibrate, unless workout haptics are off in a ride. The handlebar's vibration command isn't published by Zwift either.
- **Calibration.** Saved for each person, and it works while you pedal.
  - *Resistance level*, 30% to 250%: every gear. 100% stands for what each person had set before (a share of the real road's resistance), or 60% of the real road for someone new. The old number is only ever read, so nothing is converted twice.
  - *Gear 1*, 50% to 300%: how light the easiest gear is. The others move along with it.
  - *Shift size*, 50% to 200%: what one shift changes.
  - *Push when you shift*: off, or one, two or three gears further for a moment.
- **Hold Zone 2.** Shifts by itself to keep your heart rate in the app's own Zone 2, from the Apple Watch or a Bluetooth sensor (`Core/Trainer/ZoneShifter.swift`). It goes by where your heart rate will be in about half a minute, shifts one gear at a time, waits about 45 seconds before a harder gear and 10 to 22 before an easier one. It doesn't shift without a heart rate from the last 20 seconds, when you stop pedaling, or to a harder gear under 55 turns a minute. Your own shifts still count: after you go easier, it doesn't go above that gear until you go harder yourself. `ZoneShifterTests` tries it on made-up riders whose heart rate follows late.
- **Safety.** The slope stays between -3% and 20%. The trainer goes back to the flat when you stop pedaling, leave the screen, switch apps or disconnect. If the phone dies in the middle, the last slope can stay on: unplug the trainer or connect again.
- **Remembered.** The last trainer and handlebar are saved for each person and connect by themselves the next time.

## Check on the Mac

1. Run the whole test plan. `SmartTrainerTests` covers the messages, the gears, the calibration and the buttons, and `ZoneShifterTests` the shifting by heart rate.
2. In a simulator, open Train > Bike rides > Bike test. There's no Bluetooth, so both devices say so. The gear buttons on the screen still work, from 1 to 21, starting at 5. Change every calibration setting, leave and come back.
3. Turn on Hold Zone 2 for me with live heart rate off: the heart rate settings open. Close them: it says to choose a watch or a sensor, and the gear doesn't move. In the simulator there may be no max heart rate. Then the switch is off until you enter one under Heart rate settings.
4. Look at it sideways, with the largest text size, and in Spanish.

## Check on the bike

1. Close Zwift and the Tacx app on every device. The trainer talks to one app at a time.
2. Open Train > Bike rides > Bike test. Pedal to wake the trainer, and press a button on each side of the handlebar.
3. Both should say Connected.
4. Keep an even cadence and press a right shifter a few times: the gear number goes up and the pedals get heavier. The left shifters go back down. "Resistance" is the trainer's own measurement, in newtons, so it should follow.
5. Go from gear 1 to 21 at an even cadence. "Resistance" should go up by about the same number of newtons at every shift (about 4 or 5), and you should feel each one. Each shift comes with a short push in the pedals and a buzz in the left side of the handlebar. If the push comes late, that's the trainer's own delay.
6. In Calibration the resistance level should read 100% and feel like the level you had before. Gear 5 now is about what gear 12 was. Change each setting and feel it in the same gear. Leave the screen and come back: they're still there. "Back to the usual" undoes them.
7. Turn on Hold Zone 2 for me. Pick the watch (keep Arizona Fit open on it) or a sensor. Your heart rate should show within about 20 seconds. Pedal at an even 75 to 85 turns a minute for 15 to 20 minutes, and let it shift. It should get to Zone 2 in a few minutes without shooting past it, and then shift only now and then. "Time in Zone 2" says how well it did.
8. While it holds the zone, take the watch or strap off for a minute: it should say it's not shifting, and the gear should stay. Shift easier yourself: it shouldn't go back up on its own.
9. If the handlebar doesn't connect, use the plus and minus on the screen. That tests the trainer alone.
10. If something fails, the screen says which device and what it found. "Copy results" puts the details on the clipboard, without device names or addresses.
