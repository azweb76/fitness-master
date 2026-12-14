# Fitness Master design system

Shared with PianoMaster: Apple-like / HIG restraint — Fitness / Health clarity, not neon gamification.

## Tokens
- Spacing: 4 / 8 / 12 / 16 / 24 / 32 (`DesignTokens`)
- Corner radius: 12 continuous
- Typography: SF Pro via system text styles + Dynamic Type; SF Pro Rounded for big numbers (reps, time, weight)
- Colors: semantic system colors; accent (same blue as PianoMaster) used sparingly; complete / partial / missed = green / orange / red
- Materials: `.thinMaterial` / `.regularMaterial` for chips, cards, bars; `.fmCard()` for grouped cards
- Icons: SF Symbols only (`figure.*` family for exercises)
- Charts: Swift Charts, system colors, no 3D or gradients

## Workout overlays
- Active workout screen stays calm: one exercise, one big number, one primary action
- Rest timer and next-up live in a bottom bar on `.regularMaterial`
- Large tap targets usable mid-set (sweaty hands, phone on the floor)

## Do / Don't
- Do: large titles, tab bar, grouped lists, portrait + landscape, Live Activity for the rest timer
- Don't: neon rings that copy Apple Fitness, purple glow, badge/sticker clutter, stock-photo hero images, portrait lock
