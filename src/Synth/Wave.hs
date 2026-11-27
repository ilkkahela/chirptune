module Synth.Wave
  ( Waveform (..)
  , Interp (..)
  , Staccato (..)
  , generateSamples
  , applyStaccato
  ) where

import Data.List (mapAccumL)

data Waveform = Sine | Square | Sawtooth
  deriving (Eq)

instance Show Waveform where
  show Sine = "sine"
  show Square = "square"
  show Sawtooth = "sawtooth"

data Interp = Linear | Quadratic
  deriving (Eq)

instance Show Interp where
  show Linear = "linear"
  show Quadratic = "square"

-- | Alternating on/off gating: the tone sounds for 'staccatoOnMs', is silent
-- for 'staccatoOffMs', and repeats for the length of the clip.
data Staccato = Staccato
  { staccatoOnMs :: Double
  , staccatoOffMs :: Double
  }
  deriving (Eq, Show)

-- | Generate samples in the range [-1, 1] for a (possibly swept) tone.
-- Frequency is integrated into phase sample-by-sample so a start-hz/end-hz
-- sweep stays phase-continuous (no clicks), and a short fade in/out is
-- applied so the clip doesn't pop at the edges.
generateSamples
  :: Waveform
  -> Interp
  -> Double -- ^ start frequency (Hz)
  -> Double -- ^ end frequency (Hz)
  -> Int    -- ^ sample rate (Hz)
  -> Double -- ^ duration (ms)
  -> Maybe Staccato -- ^ optional on/off gating
  -> (Int, [Double])
generateSamples wave interp startFreq endFreq sampleRate durationMs staccato =
  (totalSamples, applyFade sampleRate totalSamples (gated raw))
  where
    totalSamples = max 0 (round (durationMs / 1000 * fromIntegral sampleRate))
    dt = 1 / fromIntegral sampleRate

    freqAt :: Int -> Double
    freqAt n = startFreq + (endFreq - startFreq) * shape t
      where
        t
          | totalSamples <= 1 = 0
          | otherwise = fromIntegral n / fromIntegral (totalSamples - 1)
        shape = case interp of
          Linear -> id
          Quadratic -> \x -> x * x

    step :: Double -> Int -> (Double, Double)
    step phase n = phase' `seq` (phase', waveformValue wave phase)
      where
        phase' = phase + 2 * pi * freqAt n * dt

    (_, raw) = mapAccumL step 0 [0 .. totalSamples - 1]

    gated = maybe id (applyStaccato sampleRate) staccato

waveformValue :: Waveform -> Double -> Double
waveformValue Sine p = sin p
waveformValue Square p = if sin p >= 0 then 1 else -1
waveformValue Sawtooth p = 2 * (x - fromIntegral (floor (x + 0.5) :: Integer))
  where
    x = p / (2 * pi)

-- | Gate the signal on and off. The underlying sound (and any frequency sweep)
-- keeps running through the silent gaps, so each note picks up the sweep
-- where it would have been. Each note gets its own short fade (up to 5ms,
-- capped to a quarter of the note) so the gating doesn't click.
applyStaccato :: Int -> Staccato -> [Double] -> [Double]
applyStaccato sampleRate (Staccato onMs offMs) xs
  | offLen <= 0 = xs
  | otherwise = zipWith (*) xs (map envelope [0 ..])
  where
    msToSamples ms = round (ms / 1000 * fromIntegral sampleRate) :: Int
    onLen = max 1 (msToSamples onMs)
    offLen = max 0 (msToSamples offMs)
    period = onLen + offLen
    fadeLen = max 1 (min (onLen `div` 4) (sampleRate * 5 `div` 1000))
    envelope :: Int -> Double
    envelope i
      | pos >= onLen = 0
      | pos < fadeLen = fromIntegral pos / fromIntegral fadeLen
      | pos >= onLen - fadeLen = fromIntegral (onLen - 1 - pos) / fromIntegral fadeLen
      | otherwise = 1
      where
        pos = i `mod` period

-- | Linear 5ms fade in/out (capped to half the clip) to avoid edge clicks.
applyFade :: Int -> Int -> [Double] -> [Double]
applyFade sampleRate totalSamples xs = zipWith (*) xs (map envelope [0 ..])
  where
    fadeLen = max 1 (min (totalSamples `div` 2) (sampleRate * 5 `div` 1000))
    envelope i
      | totalSamples <= 1 = 1
      | i < fadeLen = fromIntegral i / fromIntegral fadeLen
      | i >= totalSamples - fadeLen = fromIntegral (totalSamples - 1 - i) / fromIntegral fadeLen
      | otherwise = 1
