-- | Sounds as data: a tree of oscillators, combinators and effects that
-- 'render' turns into samples.
--
-- The command-line tool always builds the same shape (a tone through a
-- fixed effect chain), but any tree works:
--
-- > import Synth.Sound
-- >
-- > -- Two detuned saws sweeping apart, flanged, with an echoing blip after.
-- > swirl :: Sound
-- > swirl =
-- >   Sequence
-- >     [ Flanged (Flanger 0.3 6 0.6) $
-- >         Mix [sweep Sawtooth 220 330 2000, sweep Sawtooth 222 300 2000]
-- >     , Echoed (Echo 250 0.5 0.3) (tone Square 880 120)
-- >     ]
-- >
-- > main :: IO ()
-- > main = () <$ writeSound "swirl.wav" 44100 swirl
--
-- Every node produces a mono signal; children are rendered first and the
-- node transforms or combines them. Levels are not limited inside the tree
-- (a 'Mix' of two full-scale tones peaks at 2), only once at the end, when
-- 'renderClip' scales the whole clip down if it would clip.
module Synth.Sound
  ( -- * Sound trees
    Sound (..)
  , Oscillator (..)
  , tone
  , sweep

    -- * Rendering
  , render
  , renderClip
  , writeSound
  , validate

    -- * Parameters
  , Waveform (..)
  , Interp (..)
  , Staccato (..)
  , Echo (..)
  , Flanger (..)
  , Wind (..)
  , Freeze (..)
  ) where

import Data.Array.Unboxed (elems)
import Synth.Effects
import Synth.Signal
import Synth.Wav (writeWavFile)
import Synth.Wave (Interp (..), Staccato (..), Waveform (..), applyStaccato, generateSamples)

-- | A tone generator: a waveform whose frequency glides from 'oscStartHz'
-- to 'oscEndHz' over 'oscDurationMs', with 5 ms fades at each end.
data Oscillator = Oscillator
  { oscWave :: Waveform
  , oscInterp :: Interp
  , oscStartHz :: Double
  , oscEndHz :: Double
  , oscDurationMs :: Double
  }
  deriving (Eq, Show)

-- | An audio operation tree. Times are in milliseconds.
data Sound
  = -- | An oscillator.
    Tone Oscillator
  | -- | Nothing, for this long.
    Silence Double
  | -- | Chop into notes: on for a while, off for a while, repeating. The
    -- sound keeps running underneath the gaps.
    Gated Staccato Sound
  | -- | Phase-vocoder time stretch: this many times as long, same pitch.
    Stretched Double Sound
  | -- | Spectral freeze: hold the sound's spectrum at 'freezeAtMs' (in the
    -- child's timeline) for 'freezeHoldMs', then carry on.
    Frozen Freeze Sound
  | -- | Through-zero tape flanger (lengthens the sound by its tail).
    Flanged Flanger Sound
  | -- | Repeating echo with reverb (lengthens the sound by its tail).
    Echoed Echo Sound
  | -- | Gusting wind mixed under the sound, which is buffeted by it.
    Windswept Wind Sound
  | -- | Multiply the level.
    Gain Double Sound
  | -- | Shape the level over time with breakpoints @(ms, gain)@, joined by
    -- straight lines: @Envelope [(0, 0), (500, 1)]@ fades in over half a
    -- second. Before the first point and after the last, their gain holds.
    Envelope [(Double, Double)] Sound
  | -- | Start after this much silence.
    Delayed Double Sound
  | -- | Play all at once, from the same start; as long as the longest.
    Mix [Sound]
  | -- | Play one after another.
    Sequence [Sound]
  | -- | Ring modulation: multiply two sounds sample by sample, giving their
    -- sum and difference frequencies. As long as the shorter one.
    RingMod Sound Sound
  deriving (Eq, Show)

-- | A steady tone: waveform, frequency (Hz), duration (ms).
tone :: Waveform -> Double -> Double -> Sound
tone w hz = sweep w hz hz

-- | A linear sweep: waveform, start and end frequency (Hz), duration (ms).
sweep :: Waveform -> Double -> Double -> Double -> Sound
sweep w from to ms = Tone (Oscillator w Linear from to ms)

-- | Render a tree at the given sample rate. Levels are left as they come
-- out, so the result may exceed [-1, 1]; see 'renderClip'.
render :: Int -> Sound -> Signal
render rate = go
  where
    fs = fromIntegral rate :: Double
    samples ms = max 0 (round (ms / 1000 * fs)) :: Int

    go sound = case sound of
      Tone osc -> oscillate osc Nothing
      -- Gating a tone directly is folded into the oscillator.
      Gated st (Tone osc) -> oscillate osc (Just st)
      Gated st s -> toSignal (applyStaccato rate st (elems (go s)))
      Silence ms -> silence (samples ms)
      Stretched {} -> warpChain [] sound
      Frozen {} -> warpChain [] sound
      Flanged p s -> flanger fs p (go s)
      Echoed p s -> echoWithReverb fs p (go s)
      Windswept p s -> windTunnel fs p (go s)
      Gain g s -> mapSignal (* g) (go s)
      Envelope pts s -> mapIndexed (\i x -> x * envelopeAt pts (fromIntegral i * 1000 / fs)) (go s)
      Delayed ms s -> concatSignals [silence (samples ms), go s]
      Mix ss -> mixAll (map go ss)
      Sequence ss -> concatSignals (map go ss)
      RingMod a b -> multiplySignals (go a) (go b)

    oscillate (Oscillator w i from to ms) st =
      toSignal (snd (generateSamples w i from to rate ms st))

    -- Directly nested stretches and freezes collapse into one vocoder pass,
    -- so stacking them doesn't degrade the sound more than one would.
    warpChain acc (Stretched k s) = warpChain (acc ++ [Stretch k]) s
    warpChain acc (Frozen f s) = warpChain (acc ++ [Hold f]) s
    warpChain acc s = timeWarp fs acc (go s)

-- | The gain of a breakpoint envelope at time @t@ (ms).
envelopeAt :: [(Double, Double)] -> Double -> Double
envelopeAt [] _ = 1
envelopeAt ((t0, g0) : rest) t
  | t <= t0 = g0
  | otherwise = case rest of
      (t1, g1) : _ | t < t1 -> g0 + (g1 - g0) * (t - t0) / (t1 - t0)
      [] -> g0
      _ -> envelopeAt rest t

-- | Render for output: if anything would clip, the whole clip is scaled
-- down to fit. If the tree has effects, whose tails may be cut off (at
-- 10 s), the last 5 ms are also faded so the end can't click; without them
-- the clip already ends inside a tone's own fade, or in silence.
renderClip :: Int -> Sound -> Signal
renderClip rate sound = finish (fromIntegral rate) (hasEffects sound) (render rate sound)

hasEffects :: Sound -> Bool
hasEffects sound = case sound of
  Tone _ -> False
  Silence _ -> False
  Gated _ s -> hasEffects s
  Gain _ s -> hasEffects s
  Envelope _ s -> hasEffects s
  Delayed _ s -> hasEffects s
  Mix ss -> any hasEffects ss
  Sequence ss -> any hasEffects ss
  RingMod a b -> hasEffects a || hasEffects b
  Stretched {} -> True
  Frozen {} -> True
  Flanged {} -> True
  Echoed {} -> True
  Windswept {} -> True

-- | Validate, render and write a mono 16-bit WAV file. Returns the number
-- of samples written; throws an 'IOError' if the tree is invalid.
writeSound :: FilePath -> Int -> Sound -> IO Int
writeSound path rate sound = case validate sound of
  Left err -> ioError (userError err)
  Right ok -> do
    let out = renderClip rate ok
    writeWavFile path rate (sigLen out) (elems out)
    return (sigLen out)

-- | Check every node's parameters are in range (e.g. an echo decay below
-- 1, so the repeats die away). Rendering an invalid tree may loop, divide
-- by zero or produce noise.
validate :: Sound -> Either String Sound
validate root = root <$ check root
  where
    check sound = case sound of
      Tone (Oscillator _ _ from to ms) -> do
        need (from > 0 && to > 0) "Tone frequencies must be positive"
        need (ms >= 0) "Tone duration must not be negative"
      Silence ms -> need (ms >= 0) "Silence must not be negative"
      Gated (Staccato on off) s -> do
        need (on > 0) "Gated on-time must be positive"
        need (off >= 0) "Gated off-time must not be negative"
        check s
      Stretched k s -> need (k > 0 && k <= 100) "Stretched factor must be in (0, 100]" >> check s
      Frozen (Freeze at hold) s -> do
        need (at >= 0) "Frozen point must not be negative"
        need (hold >= 0) "Frozen hold must not be negative"
        check s
      Flanged (Flanger rate depth fb) s -> do
        need (rate > 0) "Flanged rate must be positive"
        need (depth > 0 && depth <= 50) "Flanged depth must be in (0, 50] ms"
        need (abs fb < 1) "Flanged feedback must be in (-1, 1)"
        check s
      Echoed (Echo delay decay reverb) s -> do
        need (delay > 0) "Echoed delay must be positive"
        need (decay > 0 && decay < 1) "Echoed decay must be in (0, 1)"
        need (reverb >= 0 && reverb <= 1) "Echoed reverb must be in [0, 1]"
        check s
      Windswept (Wind amount gust) s -> do
        need (amount > 0 && amount <= 1) "Windswept amount must be in (0, 1]"
        need (gust > 0) "Windswept gust rate must be positive"
        check s
      Gain g s -> need (finite g) "Gain must be finite" >> check s
      Envelope pts s -> do
        let times = map fst pts
        need (all (>= 0) times) "Envelope times must not be negative"
        need (and (zipWith (<=) times (drop 1 times))) "Envelope times must not go backwards"
        need (all (finite . snd) pts) "Envelope gains must be finite"
        check s
      Delayed ms s -> need (ms >= 0) "Delayed time must not be negative" >> check s
      Mix ss -> mapM_ check ss
      Sequence ss -> mapM_ check ss
      RingMod a b -> check a >> check b
    need ok msg = if ok then Right () else Left msg
    finite x = not (isNaN x || isInfinite x)
