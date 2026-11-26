# chirptune

Command-line sound synthesizer. Generates a WAV file from a waveform,
duration, and a start/end frequency sweep.

## Build

```
stack build
```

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
| `--output <file>` | no       | `output.wav`     |                                     |
| `--staccato <on>:<off>` | no | off              | Alternate `<on>` ms of sound with `<off>` ms of silence. A single value (`--staccato 100`) means equal on/off |

Run with `--help` for the same summary on the command line.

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

## Implementation notes

- Frequency sweeps integrate instantaneous frequency into phase sample-by-sample,
  so the sweep stays phase-continuous instead of clicking.
- A short 5ms fade-in/out is applied automatically so clips don't pop at the edges.
- With `--staccato`, each note also gets its own fade (5ms, or a quarter of the
  on-time for very short notes) so the gating doesn't click.
- Output is always mono, 16-bit PCM WAV.
