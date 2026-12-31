# Bike test

Train > Bike test connects a smart trainer and the Zwift Ride handlebar, and lets the shifters change the trainer's resistance. It's the first step toward bike rides.

## How it works

- **Trainer.** Tacx NEO trainers take FE-C over Bluetooth, not the standard fitness machine service (FTMS). The app speaks both, prefers FE-C, and sends the rider's weight and a slope.
- **Handlebar.** The Zwift Ride's buttons are read with the unencrypted protocol other riders worked out. It isn't published by Zwift, and firmware 1.3 may change it. The left side passes on both sides' buttons.
- **Gears.** 24 virtual gears, from 0.50 to 5.49. Gear 12 and up match Zwift's, and the ones below reach lower. The left shifters go easier and the right ones harder. The app works out the slope that makes the trainer push back as the road would in that gear (`Core/Trainer/VirtualGears.swift`). The test road is a steady 2% climb, so every gear feels different.
- **Shifts.** A shift goes to the trainer the moment the button is pressed, ahead of the usual quarter-second pause between slopes. For 0.4 seconds it asks for half again more (or less) than the new gear needs, so you feel it (`ShiftKick`). The handlebar and the phone also vibrate, unless workout haptics are off in a ride. The handlebar's vibration command isn't published by Zwift either.
- **Resistance level.** 40% to 150% of the real road, in every gear, saved for each person.
- **Safety.** The slope stays between -3% and 20%. The trainer goes back to the flat when you stop pedaling, leave the screen, switch apps or disconnect. If the phone dies in the middle, the last slope can stay on: unplug the trainer or connect again.
- **Remembered.** The last trainer and handlebar are saved for each person and connect by themselves the next time.

## Check on the Mac

1. Run the whole test plan. `SmartTrainerTests` covers the messages, the gears and the buttons.
2. In a simulator, open Train > Bike test. There's no Bluetooth, so both devices say so. The gear buttons on the screen still work, from 1 to 24.
3. Look at it sideways, with the largest text size, and in Spanish.

## Check on the bike

1. Close Zwift and the Tacx app on every device. The trainer talks to one app at a time.
2. Open Train > Bike test. Pedal to wake the trainer, and press a button on each side of the handlebar.
3. Both should say Connected.
4. Keep an even cadence and press a right shifter a few times: the gear number goes up and the pedals get heavier. The left shifters go back down. "Resistance" is the trainer's own measurement, in newtons, so it should follow.
5. Each shift should come with a short push in the pedals and a buzz in the left side of the handlebar. If the push comes late, that's the trainer's own delay.
6. Go down to gear 1: it should be light. Change the resistance level and feel it in the same gear. Leave the screen and come back: the level is still there.
7. If the handlebar doesn't connect, use the plus and minus on the screen. That tests the trainer alone.
8. If something fails, the screen says which device and what it found. "Copy results" puts the details on the clipboard, without device names or addresses.
