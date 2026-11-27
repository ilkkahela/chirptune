-- | Sounds the command line can't make: effects in any order, sounds mixed,
-- sequenced and ring-modulated. Writes a few WAV files to the current
-- directory, or to the directory given as the first argument (created if
-- missing).
module Main (main) where

import Control.Monad (forM_)
import System.Directory (createDirectoryIfMissing)
import System.Environment (getArgs)
import System.FilePath ((</>))
import Synth.Sound
import Text.Printf (printf)

demos :: [(FilePath, Sound)]
demos =
  [ -- Two detuned saws drifting apart under one flanger, then an echoing blip.
    ( "swirl.wav"
    , Sequence
        [ Flanged (Flanger 0.3 6 0.6) $
            Mix [sweep Sawtooth 220 330 2000, sweep Sawtooth 222 300 2000]
        , Echoed (Echo 250 0.5 0.3) (tone Square 880 120)
        ]
    )
  , -- A rising sine ring-modulated by a low one: a classic sci-fi robot voice.
    ("robot.wav", Gain 0.8 (RingMod (sweep Sine 300 900 2500) (tone Sine 55 2500)))
  , -- A four-note arpeggio whose last note freezes into a drone, echoed and
    -- then flanged (the reverse of the command-line order).
    ( "arpeggio-drone.wav"
    , Flanged (Flanger 0.2 4 0.5) . Echoed (Echo 300 0.45 0.5) $
        Sequence
          [ tone Square 262 150
          , tone Square 330 150
          , tone Square 392 150
          , Frozen (Freeze 100 2500) (tone Square 523 400)
          ]
    )
  , -- A chord built from delayed entries, stretched as a whole to four times
    -- its length: one vocoder pass over the mix.
    ( "slow-chord.wav"
    , Stretched 4 . Gain 0.4 $
        Mix
          [ tone Sawtooth 196 1200
          , Delayed 150 (tone Sawtooth 247 1050)
          , Delayed 300 (tone Sawtooth 294 900)
          , Delayed 450 (sweep Sine 392 370 750)
          ]
    )
  , -- A siren in a storm, with the wind blowing over a gated sweep.
    ( "storm-siren.wav"
    , Windswept (Wind 0.7 0.5) . Gated (Staccato 400 100) $
        Sequence (concat (replicate 3 [sweep Sawtooth 500 900 600, sweep Sawtooth 900 500 600]))
    )
  , ("mountain-king.wav", mountainKing)
  , ("zarathustra.wav", zarathustra)
  ]

-- * Also sprach Zarathustra, the "Sunrise" opening (Strauss, 1896; public domain)

-- | Over a deep organ pedal, the trumpets rise C - G - C three times. The
-- orchestra answers with a chord that turns from major to minor, then from
-- minor to major, with the timpani pounding after each. The third time the
-- line climbs on, through F and G, to the huge C major chord, and the organ
-- holds on after the orchestra stops. (The third climb is simplified.)
zarathustra :: Sound
zarathustra =
  Echoed (Echo 90 0.35 0.9) $ -- a big, wet concert hall
    Mix [pedal total, Sequence (map snd sections)]
  where
    sections =
      [ (2500, Silence 2500) -- the pedal alone, rising out of nothing
      , phrase 64 63 -- E then E flat: major to minor
      , phrase 63 64 -- and back: minor to major
      , climax
      ]
    total = sum (map fst sections)

    -- Trumpet call, two orchestra chords (short, then long) that differ only
    -- in their top note, then timpani.
    phrase first second =
      timed
        [ (1500, brass 60 1500)
        , (1500, brass 67 1500)
        , (1500, brass 72 1500)
        , (350, chord 350 stab openC first)
        , (1800, chord 1800 sforzando openC second)
        , (2300, timpani)
        ]

    climax =
      timed
        [ (1500, brass 60 1500)
        , (1500, brass 67 1500)
        , (1500, brass 72 1500)
        , (350, chord 350 stab openC 64)
        , (450, chord 450 stab [41, 53, 60, 65, 69, 72] 77) -- F major
        , (900, chord 900 swell [43, 55, 62, 67, 71, 74] 79) -- G major
        , (6000, finalChord)
        ]

    -- C without its third: the top voice (E or E flat) makes it major or minor.
    openC = [48, 55, 60, 67, 72]

    -- Final C major: full orchestra for 4.5 s, the organ holding on after.
    finalChord =
      Mix
        [ chord 4500 [(0, 0), (40, 1), (3800, 0.9), (4500, 0)] [36, 48, 55, 60, 64, 67, 72, 76] 84
        , Envelope [(0, 0), (300, 0.6), (4500, 0.6), (6000, 0)] $
            Mix [Gain 0.3 (tone Sine (midiHz m) 6000) | m <- [36, 48, 55, 60, 64, 67, 72]]
        ]

    -- Envelopes: a short accented stab, an accent that falls back, a swell.
    stab = [(0, 0), (20, 1), (250, 0.9), (350, 0)]
    sforzando = [(0, 0), (20, 1), (300, 0.55), (1500, 0.4), (1800, 0)]
    swell = [(0, 0), (40, 0.6), (850, 1), (900, 0.9)]

-- | Lay sections end to end, each taking exactly its given length (longer
-- content runs on underneath the next section).
timed :: [(Double, Sound)] -> (Double, Sound)
timed parts = (sum (map fst parts), Mix [Delayed t s | (t, s) <- zip starts (map snd parts)])
  where
    starts = scanl (+) 0 (map fst parts)

-- | A trumpet note: bright sawtooth with a quick attack and a short release.
brass :: Int -> Double -> Sound
brass m ms =
  Envelope [(0, 0), (60, 1), (ms - 200, 0.85), (ms, 0)] $
    Mix [tone Sawtooth (midiHz m) ms, Gain 0.3 (tone Sine (midiHz (m + 12)) ms)]

-- | Orchestra chord: the given notes in sawtooth, plus a top voice.
chord :: Double -> [(Double, Double)] -> [Int] -> Int -> Sound
chord ms env notes top =
  Envelope env . Gain 0.3 $
    Mix (Gain 2 (tone Sawtooth (midiHz top) ms) : [tone Sawtooth (midiHz m) ms | m <- notes])

-- | Timpani pounding between C and G, getting louder, ending on a ringing C.
timpani :: Sound
timpani =
  Mix
    [ Delayed (fromIntegral i * 170) (Gain (0.45 + 0.05 * fromIntegral i) (drum pitch ring))
    | (i, pitch, ring) <- zip3 [0 :: Int ..] (take 10 (cycle [36, 31]) ++ [36]) (replicate 10 350 ++ [600])
    ]
  where
    -- A thump that drops slightly in pitch as it decays, with the drum's
    -- inharmonic overtones (about 1.5x and 2x) fading faster.
    drum m ms =
      Mix
        [ Envelope [(0, 1), (60, 0.6), (ms, 0)] (sweep Sine (midiHz m * 1.03) (midiHz m) ms)
        , Envelope [(0, 0.4), (40, 0.1), (150, 0)] (tone Sine (midiHz m * 1.5) 150)
        , Envelope [(0, 0.25), (30, 0.05), (100, 0)] (tone Sine (midiHz m * 2) 100)
        ]

-- | The organ's low C (two octaves of it, and a little reed), swelling in
-- and dying away with the final chord.
pedal :: Double -> Sound
pedal ms =
  Envelope [(0, 0), (2500, 0.9), (ms - 1500, 1), (ms, 0)] $
    Mix
      [ tone Sine (midiHz 24) ms
      , Gain 0.7 (tone Sine (midiHz 36) ms)
      , Gain 0.12 (tone Sawtooth (midiHz 36) ms)
      ]

-- * In the Hall of the Mountain King (Grieg, 1875; public domain)

-- | The theme four times, each faster, louder and with more voices, like
-- the original's runaway accelerando, ending on a crashing B minor chord.
mountainKing :: Sound
mountainKing =
  Sequence
    [ pass 120 0.35 [(1, Square, -12)]
    , pass 150 0.5 [(1, Square, 0)]
    , pass 190 0.7 [(1, Sawtooth, 0), (0.6, Square, -12)]
    , pass 240 1.0 [(1, Sawtooth, 0), (0.5, Square, 12), (0.6, Sawtooth, -12)]
    , Echoed (Echo 180 0.5 0.6) . Gain 0.5 $
        Mix [tone Sawtooth (midiHz m) 500 | m <- [47, 54, 59, 62, 66]]
    ]
  where
    -- All voices of one pass play the theme together at one tempo. A voice
    -- is (level, waveform, transposition in semitones).
    pass bpm level voices =
      Gain level $
        Mix [Gain g (Sequence [note w bpm (m + shift) beats | (m, beats) <- theme]) | (g, w, shift) <- voices]

-- | The theme in B minor as (MIDI note, beats). Every note is played short
-- and detached, the way the bassoons first creep in.
theme :: [(Int, Double)]
theme =
  [ (59, 0.5), (61, 0.5), (62, 0.5), (64, 0.5), (66, 0.5), (62, 0.5), (66, 1) -- B C# D E F# D F#
  , (65, 0.5), (61, 0.5), (65, 1), (64, 0.5), (60, 0.5), (64, 1) -- E# C# E#  E C E
  , (59, 0.5), (61, 0.5), (62, 0.5), (64, 0.5), (66, 0.5), (62, 0.5), (66, 0.5), (71, 0.5) -- B C# D E F# D F# B
  , (69, 0.5), (66, 0.5), (62, 0.5), (66, 0.5), (69, 2) -- A F# D F#  A
  ]

-- | A staccato note: sounds for 60% of its length, then rests.
note :: Waveform -> Double -> Int -> Double -> Sound
note wave bpm midi beats = Sequence [tone wave (midiHz midi) (0.6 * len), Silence (0.4 * len)]
  where
    len = beats * 60000 / bpm

-- | Equal temperament, A4 (MIDI 69) = 440 Hz.
midiHz :: Int -> Double
midiHz m = 440 * 2 ** (fromIntegral (m - 69) / 12)

main :: IO ()
main = do
  args <- getArgs
  let dir = case args of
        (d : _) -> d
        [] -> "."
  createDirectoryIfMissing True dir
  forM_ demos $ \(name, sound) -> do
    n <- writeSound (dir </> name) 44100 sound
    printf "Wrote %s (%.2f s)\n" (dir </> name) (fromIntegral n / 44100 :: Double)
