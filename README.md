# chirptune

Command-line sound synthesizer. Generates a WAV file from a waveform,
duration, and a start/end frequency sweep, with optional time-stretch,
spectral-freeze, echo/reverb, wind-tunnel and flanger effects.

Underneath the command line is a small Haskell library where a sound is a
tree of operations (tones, mixes, sequences, effects) that you can put
together freely. See [Building sounds in Haskell](#building-sounds-in-haskell).

## Build

```
stack build
```

(`cabal build all` works too.)

## Usage

```
chirptune --duration <ms> --start-freq <hz> [OPTIONS]
```

| Flag              | Required | Default          | Notes                              |
|-------------------|----------|------------------|-------------------------------------|
| `--duration <ms>` | yes      | -                | Length of the clip in milliseconds |
| `--start-freq <hz>` | yes    | -                | Frequency at t=0                   |
| `--wave <type>`   | no       | `sine`           | `sine` \| `square` \| `sawtooth`   |
| `--end-freq <hz>` | no       | same as start    | Frequency at the end of the clip   |
| `--interp <mode>` | no       | `linear`         | `linear` \| `square` (quadratic ease from start to end) |
| `--sample-rate <hz>` | no    | `44100`          |                                     |
| `-o`, `--output <file>` | no | `output.wav`     |                                     |
| `--staccato <on>:<off>` | no | off              | Alternate `<on>` ms of sound with `<off>` ms of silence. A single value (`--staccato 100`) means equal on/off |
| `--stretch <factor>` | no    | off              | Phase-vocoder time stretch: `<factor>` times as long at the same pitch (0.1–20; below 1 speeds it up) |
| `--freeze <at>[:<hold>]` | no  | off              | Spectral freeze: hold the sound at `<at>` ms as a drone for `<hold>` ms (default `2000`), then carry on |
| `--flanger <rate>[:<depth>[:<fb>]]` | no | off      | Through-zero tape flanger. Sweep rate in Hz, depth in ms (default `6`), feedback −1…1 (default `0.5`) |
| `--echo <delay>[:<decay>[:<reverb>]]` | no | off      | Echo every `<delay>` ms, each repeat `<decay>` × the last (default `0.5`), plus a room reverb at wet level 0–1 (default `0.35`) |
| `--wind <amount>[:<gust-hz>]` | no | off              | Wind tunnel: gusting, whistling noise under a buffeted tone. Amount 0–1, gust rate in Hz (default `0.25`) |

Run with `--help` for the same summary on the command line. Values can also
be given as `--duration=500`.

## Examples

Run these with `stack exec chirptune -- <flags>`.

1. **Plain A440 tone** — the default sine wave, no sweep:
   ```
   stack exec chirptune -- --duration 1000 --start-freq 440 --output a440.wav
   ```

2. **Short UI beep** — a square wave, useful for notification-style sounds:
   ```
   stack exec chirptune -- --duration 150 --wave square --start-freq 880 --output beep.wav
   ```

3. **Rising sine sweep** — classic "chirp" from low to high, linear ramp:
   ```
   stack exec chirptune -- --duration 2000 --wave sine --start-freq 220 --end-freq 1760 --interp linear --output rising-chirp.wav
   ```

4. **Falling sawtooth sweep** — buzzy descending tone, e.g. a "power down" effect:
   ```
   stack exec chirptune -- --duration 1200 --wave sawtooth --start-freq 1000 --end-freq 100 --output power-down.wav
   ```

5. **Square-eased sweep** — sweep that accelerates toward the end frequency (quadratic interpolation) instead of moving at a constant rate:
   ```
   stack exec chirptune -- --duration 1500 --wave sine --start-freq 300 --end-freq 3000 --interp square --output accelerating-sweep.wav
   ```

6. **Sub-bass test tone** — long low sine tone for testing speakers/subwoofers:
   ```
   stack exec chirptune -- --duration 5000 --wave sine --start-freq 40 --end-freq 40 --output sub-bass.wav
   ```

7. **Full audible-range sweep** — 20 Hz to 20 kHz, useful for checking frequency response:
   ```
   stack exec chirptune -- --duration 10000 --wave sine --start-freq 20 --end-freq 20000 --interp linear --output frequency-sweep.wav
   ```

8. **Low sample rate / lo-fi tone** — 8 kHz sample rate for a deliberately crunchy, aliased sound:
   ```
   stack exec chirptune -- --duration 800 --wave square --start-freq 220 --sample-rate 8000 --output lofi-square.wav
   ```

9. **8-bit game "coin" sound** — quick rising square sweep:
   ```
   stack exec chirptune -- --duration 200 --wave square --start-freq 600 --end-freq 1200 --interp square --output coin.wav
   ```

10. **Sawtooth siren** — oscillate-feeling effect by chaining two calls, one sweeping up and one down, then concatenating the files (e.g. with `sox a.wav b.wav siren.wav` or any WAV-aware tool):
    ```
    stack exec chirptune -- --duration 500 --wave sawtooth --start-freq 400 --end-freq 900 --output siren-up.wav
    stack exec chirptune -- --duration 500 --wave sawtooth --start-freq 900 --end-freq 400 --output siren-down.wav
    ```

### Staccato (on/off gating)

`--staccato <on>:<off>` chops the tone into repeating notes: `<on>` ms of sound,
then `<off>` ms of silence, for the whole `--duration`. The sweep keeps running
underneath the gaps, so a gated sweep sounds like a series of rising (or falling)
notes rather than restarting from the start frequency each time.

11. **Alarm beeper** — evenly spaced square-wave beeps (shorthand: one value = equal on/off):
    ```
    stack exec chirptune -- --duration 2000 --wave square --start-freq 880 --staccato 100 --output alarm.wav
    ```

12. **Busy signal** — 480 Hz tone, half a second on, half a second off:
    ```
    stack exec chirptune -- --duration 3000 --wave sine --start-freq 480 --staccato 500:500 --output busy.wav
    ```

13. **Morse-style "dits"** — very short notes with longer gaps:
    ```
    stack exec chirptune -- --duration 1000 --wave sine --start-freq 700 --staccato 40:80 --output dits.wav
    ```

14. **Staccato rising sweep** — a chirp broken into stepped notes, like a "level up" jingle:
    ```
    stack exec chirptune -- --duration 1200 --wave square --start-freq 300 --end-freq 1200 --staccato 60:40 --output level-up.wav
    ```

15. **Stuttering power-down** — falling sawtooth with an accelerating sweep and tight gating:
    ```
    stack exec chirptune -- --duration 1500 --wave sawtooth --start-freq 900 --end-freq 80 --interp square --staccato 30:20 --output stutter-down.wav
    ```

16. **Geiger-ish ticks** — tiny on-time with long gaps turns a tone into clicks:
    ```
    stack exec chirptune -- --duration 2000 --wave square --start-freq 2000 --staccato 5:120 --output ticks.wav
    ```

### Effects

Five effects can be layered on any tone. Every parameter after the first is
optional, so `--echo 300`, `--wind 0.5` and `--flanger 0.2` all work on their own.
When combined, they always run in the same order,
**stretch/freeze → flanger → echo → wind**: the time effects reshape the dry
tone first, the flanger sweep gets echoed, and the wind blows over the whole
clip, including the echo tail.

The echo and flanger make the file **longer than `--duration`**, because the
repeats and the reverb tail need time to die away (capped at 10 s of extra tail).
Stretch and freeze change the length on purpose (see below).

#### Time stretch — `--stretch <factor>`

Plays the tone `<factor>` times slower **without changing its pitch**: a
1-second 220→880 Hz sweep at `--stretch 4` takes 4 seconds, but still starts
at 220 Hz and ends at 880 Hz. (Simply resampling would also drop it two
octaves.) Values below 1 speed it up instead.

It's a phase vocoder: the sound is cut into overlapping ~46 ms frames, each
turned into a spectrum with an FFT, and the frames are re-laid at a different
spacing. Every frequency component's phase is advanced by its own measured
frequency so the partials keep running smoothly across the new spacing, and
the bins around each spectral peak are phase-locked to it to keep the sound
from going smeared and "phasey".

Steady and slowly gliding tones stretch cleanly. Sharp attacks get softened
(they are smeared across a frame), so staccato notes come out with rounder
edges, which is often a nice effect in itself.

17. **Slow-motion siren**: a falling sawtooth sweep, five times slower, same pitch range:
    ```
    stack exec chirptune -- --duration 1000 --wave sawtooth --start-freq 900 --end-freq 300 --stretch 5 --output slow-siren.wav
    ```

18. **Melting arpeggio**: the staccato "level up" jingle stretched until the notes blur into each other:
    ```
    stack exec chirptune -- --duration 1200 --wave square --start-freq 300 --end-freq 1200 --staccato 60:40 --stretch 3 --output melting.wav
    ```

19. **Fast-forward**: squeeze a 3-second sweep into one second without the chipmunk effect:
    ```
    stack exec chirptune -- --duration 3000 --wave sine --start-freq 200 --end-freq 2000 --stretch 0.33 --output fast-sweep.wav
    ```

#### Spectral freeze — `--freeze <at-ms>[:<hold-ms>]`

Stops time at one instant: at `<at>` ms into the tone, its spectrum is
captured and held as a sustained drone for `<hold>` ms, then the tone carries
on from exactly where it stopped. The file gets `<hold>` ms longer. It uses
the same phase-vocoder engine as `--stretch`, which simply re-reads the same
frame over and over, so the transitions in and out are seamless.

Freezing the middle of a sweep catches whatever was sounding in that ~46 ms
window. On a fast sweep that's a small cluster of neighbouring frequencies,
so the drone shimmers and beats gently rather than sounding like a plain
steady tone. `<at>` is measured in the original tone, before any stretch.

20. **Frozen chirp**: a rising square sweep that hangs at its midpoint for three seconds:
    ```
    stack exec chirptune -- --duration 1000 --wave square --start-freq 300 --end-freq 900 --freeze 500:3000 --output frozen-chirp.wav
    ```

21. **Suspended power-down**: stretch and freeze together, then a cathedral reverb on top:
    ```
    stack exec chirptune -- --duration 1200 --wave sawtooth --start-freq 1000 --end-freq 100 --stretch 2 --freeze 300:4000 --echo 400:0.4:0.8 --output suspended.wav
    ```

#### Echo / reverb — `--echo <delay-ms>[:<decay>[:<reverb>]]`

A repeating echo: each repeat arrives `<delay>` ms after the previous one at
`<decay>` times its level. On top of that sits a room reverb (a Freeverb-style
network of damped combs and allpass diffusers). `<reverb>` sets its wet level,
and `0` gives a dry, plain echo.

22. **Canyon "hello"**: a short square blip that bounces back many times:
    ```
    stack exec chirptune -- --duration 300 --wave square --start-freq 660 --echo 250:0.55:0.3 --output canyon.wav
    ```

23. **Rockabilly slapback**: one quick, dry repeat, no reverb:
    ```
    stack exec chirptune -- --duration 400 --wave sawtooth --start-freq 330 --echo 110:0.35:0 --output slapback.wav
    ```

24. **Cathedral bell**: a long sine with a slow echo and a big wet reverb:
    ```
    stack exec chirptune -- --duration 800 --wave sine --start-freq 523 --echo 400:0.4:0.9 --output cathedral.wav
    ```

25. **Sci-fi sonar ping**: a falling chirp with tight, many-times repeats:
    ```
    stack exec chirptune -- --duration 250 --wave sine --start-freq 1500 --end-freq 900 --echo 180:0.7:0.5 --output sonar.wav
    ```

26. **Echoing arpeggio**: staccato notes whose echoes fall into the gaps between them:
    ```
    stack exec chirptune -- --duration 1600 --wave square --start-freq 300 --end-freq 1200 --staccato 80:120 --echo 100:0.5:0.25 --output echo-arp.wav
    ```

#### Wind tunnel — `--wind <amount>[:<gust-hz>]`

Mixes in roaring, gusting air: noise through a resonant filter whose pitch
rises and falls with the gusts (low and hollow when calm, whistling when it
picks up), plus a low rumble. The tone itself is pushed around too, dipping in
level as the gusts drop. `<amount>` (0–1) is the wind level; `<gust-hz>` sets
how quickly gusts come and go (0.25 Hz ≈ one swell every four seconds).

27. **Lonely drone in the wind**: a steady low tone with moderate wind:
    ```
    stack exec chirptune -- --duration 8000 --wave sine --start-freq 110 --wind 0.5 --output windy-drone.wav
    ```

28. **Storm**: mostly wind, with fast, violent gusts:
    ```
    stack exec chirptune -- --duration 6000 --wave sine --start-freq 80 --wind 1:0.8 --output storm.wav
    ```

29. **Wind-tunnel test run**: a rising "motor spin-up" sawtooth with the wind building behind it:
    ```
    stack exec chirptune -- --duration 6000 --wave sawtooth --start-freq 40 --end-freq 400 --interp square --wind 0.7:0.15 --output wind-tunnel.wav
    ```

#### Flanger — `--flanger <rate-hz>[:<depth-ms>[:<feedback>]]`

The jet-plane "whoosh" of late-60s psychedelic records, famously the swirling
end of Jimi Hendrix's "Bold as Love" (1967). In the studio it
was made by playing the same recording on two tape machines and slowing one
with a thumb on the reel's flange (hence the name). Here, a copy of the
signal is delayed by an amount that sweeps from 0 to `<depth>` ms and back at
`<rate>` Hz, then mixed with the dry signal, which is itself delayed by half
the depth. The two cross over mid-sweep (*through-zero* flanging, like real
tape), and that crossing gives the sound its characteristic swoop. `<feedback>`
sharpens the effect into a resonant, metallic jet; negative values give a
hollower tone.

Flanging is a comb filter sweeping across the harmonics, so it needs a sound
with plenty of harmonics: use `sawtooth` or `square`. On a pure sine it only
makes the volume wobble.

30. **Hendrix-style jet flange**: a slow, deep sweep with strong feedback on a buzzy low note:
    ```
    stack exec chirptune -- --duration 8000 --wave sawtooth --start-freq 110 --flanger 0.12:8:0.6 --output jet-flange.wav
    ```

31. **Subtle tape flange**: shallow, no feedback, the gentle "swirl" of tape flanging on a whole mix:
    ```
    stack exec chirptune -- --duration 6000 --wave square --start-freq 196 --flanger 0.2:3:0 --output tape-swirl.wav
    ```

32. **Metallic robot voice**: fast rate and strong negative feedback:
    ```
    stack exec chirptune -- --duration 3000 --wave sawtooth --start-freq 150 --flanger 2:2:-0.8 --output robot.wav
    ```

33. **Flanged power-down**: the falling sawtooth from example 4 with a jet sweep on top:
    ```
    stack exec chirptune -- --duration 3000 --wave sawtooth --start-freq 1000 --end-freq 100 --flanger 0.4:6:0.7 --output flanged-power-down.wav
    ```

#### Combining effects

34. **Psychedelic outro**: flanged chord-ish buzz, echoed into a big room:
    ```
    stack exec chirptune -- --duration 6000 --wave sawtooth --start-freq 82 --flanger 0.15:7:0.6 --echo 375:0.45:0.4 --output outro.wav
    ```

35. **Haunted corridor**: a staccato sine call, echoing down a windy tunnel:
    ```
    stack exec chirptune -- --duration 3000 --wave sine --start-freq 440 --end-freq 330 --staccato 300:700 --echo 350:0.6:0.6 --wind 0.6:0.3 --output haunted.wav
    ```

36. **Lo-fi pile-up**: a square wave at 8 kHz with flanger, echo and wind:
    ```
    stack exec chirptune -- --duration 2000 --wave square --start-freq 220 --sample-rate 8000 --flanger 0.5 --echo 200 --wind 0.5 --output lofi-fx.wav
    ```

## Building sounds in Haskell

The command line always makes the same shape of sound: one tone through the
effects in a fixed order. The `Synth.Sound` module exposes what's underneath,
a `Sound` data type describing a tree of audio operations, so you can mix,
sequence and nest them any way you like:

```haskell
import Synth.Sound

-- Two detuned saws drifting apart under one flanger, then an echoing blip.
swirl :: Sound
swirl =
  Sequence
    [ Flanged (Flanger 0.3 6 0.6) $
        Mix [sweep Sawtooth 220 330 2000, sweep Sawtooth 222 300 2000]
    , Echoed (Echo 250 0.5 0.3) (tone Square 880 120)
    ]

main :: IO ()
main = () <$ writeSound "swirl.wav" 44100 swirl
```

Times are in milliseconds and frequencies in Hz. The parameter records
(`Echo`, `Flanger`, `Wind`, `Freeze`, `Staccato`) take the same values as the
matching command-line flags, in the same order.

| Node | What it does |
|------|--------------|
| `Tone (Oscillator wave interp fromHz toHz ms)` | An oscillator, with 5 ms fades at each end. `tone w hz ms` and `sweep w from to ms` are shorthands |
| `Silence ms` | Nothing, for a while |
| `Gated (Staccato on off) s` | Chop `s` into notes; it keeps running under the gaps |
| `Stretched factor s` | Phase-vocoder time stretch, same pitch |
| `Frozen (Freeze at hold) s` | Spectral freeze at `at` ms into `s`, held for `hold` ms |
| `Flanged (Flanger rate depth fb) s` | Tape flanger |
| `Echoed (Echo delay decay reverb) s` | Echo with reverb |
| `Windswept (Wind amount gust) s` | Wind tunnel |
| `Gain g s` | Multiply the level |
| `Envelope [(ms, gain)] s` | Shape the level over time: breakpoints joined by straight lines, e.g. `[(0, 0), (500, 1)]` fades in over half a second |
| `Delayed ms s` | Start `s` after `ms` of silence |
| `Mix [s]` | Play together from the same start; as long as the longest |
| `Sequence [s]` | Play one after another |
| `RingMod a b` | Multiply two sounds: their sum and difference frequencies, the classic robot voice. As long as the shorter |

Some things to know:

- **Each node sees its child's whole output.** Effects that add a tail
  (echo, flanger) or change the length (stretch, freeze) make the node
  longer, and a `Sequence` places the next sound after the tail.
- **Levels aren't limited inside the tree.** A `Mix` of two full-scale tones
  peaks at 2. The finished clip is scaled down once at the end if it would
  clip, so use `Gain` to balance parts against each other.
- **Stacked stretches and freezes cost one pass.** Directly nested
  `Stretched` and `Frozen` nodes are combined into a single phase-vocoder
  pass, so `Frozen f (Stretched 2 s)` sounds no more processed than either
  on its own. A freeze point is measured in the timeline of the node it
  wraps, which for `Frozen f (Stretched 2 s)` is the stretched one.
- **The command line is just one tree.** `--stretch 2 --freeze 300:4000 --echo 400:0.4:0.8`
  builds `Echoed (Echo 400 0.4 0.8) (Frozen (Freeze 600 4000) (Stretched 2 tone))`
  (the 300 ms freeze point becomes 600 ms of stretched time).
- `writeSound` checks every parameter first (`validate` does it on its own) and
  throws an `IOError` naming the bad node. `render` and `renderClip` give you
  the samples instead of a file.

### Rendering the demo compositions

`examples/Demo.hs` is a small program full of sound trees, built as the
`chirptune-demo` executable. It writes these files:

| File | What it is |
|------|------------|
| `swirl.wav` | Two detuned saws drifting apart under one flanger, then an echoing blip |
| `robot.wav` | A rising sine ring-modulated by a low one: a sci-fi robot voice |
| `arpeggio-drone.wav` | Four notes, the last frozen into a drone; echoed, *then* flanged |
| `slow-chord.wav` | A chord built from staggered entries, stretched to 4× as a whole |
| `storm-siren.wav` | A gated siren with wind blowing over it |
| `mountain-king.wav` | Grieg's "In the Hall of the Mountain King" (1875): the theme four times, faster and with more voices each time |
| `zarathustra.wav` | The "Sunrise" opening of Strauss's "Also sprach Zarathustra" (1896): organ pedal, trumpet call, major/minor chords, timpani |

Both pieces are public domain. Render all of them into a directory (created
if missing; the default is the current one) and play one:

```
stack exec chirptune-demo -- demo        # or: cabal run chirptune-demo -- demo
aplay demo/zarathustra.wav               # or pw-play, paplay, ffplay -autoexit -nodisp, afplay (macOS)
```

To change a composition, edit `examples/Demo.hs` and run the same command
again: it rebuilds first. Or work on it in the REPL, as below.

### REPL cookbook

The REPL is the quickest way to try sounds out. Start it on the demo, so
the whole `Synth.Sound` library and the demo's compositions and helpers are
in scope, and load the `:play` command from `chirptune.ghci`:

```
cabal repl chirptune-demo --repl-options=-ghci-script=chirptune.ghci
# or: stack ghci chirptune:lib chirptune:exe:chirptune-demo --ghci-options=-ghci-script=chirptune.ghci
```

(Inside an already running REPL, `:script chirptune.ghci` does the same.)
`:play <expression>` renders any `Sound` to `/tmp/chirp-play.wav` and plays it
with `aplay`; edit `chirptune.ghci` to use another player. It isn't named
`.ghci`, because GHCi ignores a `.ghci` in a directory that others can write
to, and loading it explicitly works everywhere.

Besides the library, the demo gives you these helpers:

| Helper | Use |
|--------|-----|
| `midiHz m` | MIDI note number to Hz (60 = middle C, 69 = A 440) |
| `note wave bpm m beats` | A detached note: sounds for 60% of its length |
| `brass m ms` | A trumpet-like note with attack and release |
| `chord ms envelope notes top` | An orchestra chord with a louder top voice |
| `timpani` | The Zarathustra timpani figure |
| `theme` | The Mountain King theme as `(MIDI note, beats)` pairs |

**Play the demos.**

```haskell
ghci> :play mountainKing
ghci> :play zarathustra
```

**Tones, sweeps and chords.**

```haskell
ghci> :play tone Sine 440 500                    -- A440 for half a second
ghci> :play sweep Sawtooth 110 880 2000          -- three octaves up in two seconds
ghci> :play Gain 0.3 (Mix [tone Sawtooth (midiHz m) 1500 | m <- [60, 64, 67]])   -- C major
```

**Melodies.** Use `let` to name a sound, then build on it:

```haskell
ghci> let scale = Sequence [note Square 160 m 0.5 | m <- [60, 62, 64, 65, 67, 69, 71, 72]]
ghci> :play scale
ghci> :play Sequence (replicate 3 (Gated (Staccato 60 40) (sweep Square 300 1200 1200)))
```

**Shaping notes with envelopes.**

```haskell
ghci> :play Envelope [(0, 1), (400, 0)] (tone Sawtooth 220 400)              -- a pluck
ghci> :play Sequence [Envelope [(0, 1), (300, 0)] (tone Sawtooth (midiHz m) 300) | m <- [48, 55, 60, 64, 67, 72]]
ghci> :play Envelope [(0, 0), (2000, 1), (2500, 0)] (tone Square 110 2500)  -- a slow swell
```

**Effects, in any order.** The order changes the sound:

```haskell
ghci> :play Echoed (Echo 300 0.5 0.4) scale
ghci> :play Flanged (Flanger 0.5 6 0.7) (Echoed (Echo 300 0.5 0.4) scale)   -- the echoes swirl too
ghci> :play Echoed (Echo 300 0.5 0.4) (Flanged (Flanger 0.5 6 0.7) scale)   -- clean echoes of a flanged scale
ghci> :play Windswept (Wind 0.6 0.4) (Stretched 4 (Sequence [note Sine 90 m b | (m, b) <- take 7 theme]))
```

**Time stretch, freeze and ring modulation.**

```haskell
ghci> :play Stretched 3 scale                                    -- slower, same pitch
ghci> :play Frozen (Freeze 300 3000) (sweep Square 300 900 1000) -- a sweep caught mid-flight
ghci> :play RingMod (sweep Sine 300 900 2500) (tone Sine 55 2500)
```

**Layers and canons.** Multi-line definitions go between `:{` and `:}`:

```haskell
ghci> :{
ghci| let melody = Sequence [note Square 200 m b | (m, b) <- theme]
ghci|     drone  = Gain 0.3 (tone Sawtooth (midiHz 35) 8000)
ghci| :}
ghci> :play Mix [melody, drone]                                  -- the theme over a low B drone
ghci> :play Mix [melody, Delayed 2000 (Gain 0.7 (Sequence [note Sawtooth 200 (m + 7) b | (m, b) <- theme]))]
```

The last one is a canon: a second voice enters two seconds later, a fifth higher.

**Borrow parts of the demo.**

```haskell
ghci> :play timpani
ghci> :play Sequence [brass 60 1500, brass 67 1500, brass 72 1500]   -- the Zarathustra trumpet call
```

**Save, check and inspect.**

```haskell
ghci> writeSound "my-sound.wav" 44100 (Echoed (Echo 250 0.5 0.3) scale)   -- returns the sample count
ghci> validate (Echoed (Echo 300 1.5 0.3) scale)
Left "Echoed decay must be in (0, 1)"
ghci> print (Gated (Staccato 60 40) (tone Square 440 500))   -- trees are plain data
```

After editing `examples/Demo.hs` or the library, `:r` reloads everything;
`:play` stays defined.

## Implementation notes

- Frequency sweeps integrate instantaneous frequency into phase sample-by-sample,
  so the sweep stays phase-continuous instead of clicking.
- A short 5ms fade-in/out is applied automatically so clips don't pop at the edges.
- With `--staccato`, each note also gets its own fade (5ms, or a quarter of the
  on-time for very short notes) so the gating doesn't click.
- Effects work on the finished tone (after the fades and staccato gating). If
  echo or flanger feedback pushes the peak level past full scale, the whole clip
  is scaled down to fit instead of clipping, and the last 5ms are faded so a
  truncated tail can't click.
- Stretch and freeze keep each partial's loudness but not the exact
  alignment between partials, so the sharp edges of square and sawtooth waves
  come out peakier at the same loudness. Rather than letting the whole clip be
  scaled down to fit those peaks, anything past the input's own peak level is
  rounded off by a soft tanh ceiling (a sine is never touched). Loudness then stays within
  about 1–2.5 dB of the original.
- The FFT and phase vocoder are written from scratch in `Synth.Spectral`.
  The library needs only `base`, `array` and `bytestring`; the command line
  adds `optparse-applicative`, and the demo `directory` and `filepath`.
- Modules: `Synth.Sound` (the tree and renderer), `Synth.Effects` (each effect
  as a `Signal -> Signal` function), `Synth.Spectral` (FFT and vocoder),
  `Synth.Wave` (oscillators), `Synth.Signal` (sample buffers), `Synth.Wav`
  (file output). The CLI is `app/Main.hs` and `app/Options.hs`.
- The wind noise comes from a fixed-seed generator, so the same command always
  produces the same file.
- Output is always mono, 16-bit PCM WAV.
