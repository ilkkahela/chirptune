{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE FlexibleContexts #-}

-- | Audio effects, each a plain transformation of a 'Signal'. "Synth.Sound"
-- strings them together as nodes of a sound tree; they can also be used
-- directly.
module Synth.Effects
  ( -- * Parameters
    Echo (..)
  , Wind (..)
  , Freeze (..)
  , Flanger (..)
  , WarpStep (..)

    -- * Effects
  , echoWithReverb
  , flanger
  , windTunnel
  , timeWarp
  , finish
  ) where

import Control.Monad (forM_)
import Data.Array.ST (readArray, runSTUArray, writeArray)
import Data.Array.Unboxed (elems, listArray, (!))
import Data.Bits (shiftL, shiftR, xor)
import Data.Word (Word32)
import Synth.Signal
import Synth.Spectral (phaseVocoder)

-- | Echo with a reverb tail. Each repeat comes 'echoDelayMs' after the
-- previous one at 'echoDecay' times its level; 'echoReverb' is the wet level
-- of a room reverb applied on top of the echoes.
data Echo = Echo
  { echoDelayMs :: Double
  , echoDecay :: Double
  , echoReverb :: Double
  }
  deriving (Eq, Show)

-- | Wind tunnel: gusting, resonant filtered noise plus a low rumble mixed
-- under the tone, with the tone itself buffeted by the gusts. 'windAmount'
-- is the wind level, 'windGustHz' how fast the gusts come and go.
data Wind = Wind
  { windAmount :: Double
  , windGustHz :: Double
  }
  deriving (Eq, Show)

-- | Through-zero "tape" flanger, the jet-plane whoosh of late-60s studio
-- flanging: a copy of the signal is delayed by a slowly sweeping amount
-- (0 to 'flangerDepthMs') and mixed with the dry signal, which is itself
-- delayed by half the depth so the two cross over mid-sweep.
data Flanger = Flanger
  { flangerRateHz :: Double
  , flangerDepthMs :: Double
  , flangerFeedback :: Double
  }
  deriving (Eq, Show)

-- | Spectral freeze: at 'freezeAtMs' into the sound, its spectrum is held
-- for 'freezeHoldMs' as a sustained drone, then the sound carries on from
-- where it stopped.
data Freeze = Freeze
  { freezeAtMs :: Double
  , freezeHoldMs :: Double
  }
  deriving (Eq, Show)

-- * Time stretch / spectral freeze

-- | One step of a time warp, in milliseconds.
data WarpStep
  = Stretch Double
  -- ^ Play @factor@ times as long at the same pitch.
  | Hold Freeze
  -- ^ Spectral freeze; the point is in the timeline of whatever the step
  -- applies to.
  deriving (Eq, Show)

-- | Apply a chain of time warps, outermost first, in a single phase-vocoder
-- pass. Each step only remaps time (output position to input position), so
-- a whole chain composes into one map and the sound is resynthesised once,
-- however many stretches and freezes are stacked.
timeWarp :: Double -> [WarpStep] -> Signal -> Signal
timeWarp _ [] input = input
timeWarp fs steps input
  | outLen <= 0 = input
  | otherwise = mapSignal ceiling' (phaseVocoder fs outLen timeMap input)
  where
    inLen = fromIntegral (sigLen input)
    -- Lengths of each step's input, innermost first, then each step's
    -- output length.
    lens = scanl (flip stepLen) inLen (reverse steps)
    outLen = round (last lens) :: Int
    -- Compose outermost first: output time -> ... -> input time.
    timeMap t = foldl (\u (step, l) -> stepMap step l u) t (zip steps (reverse (init lens)))

    stepLen (Stretch k) l = l * k
    stepLen (Hold (Freeze _ holdMs)) l = l + ms holdMs

    -- @l@ is the length of the step's input, so a freeze point past the
    -- end holds the last moment.
    stepMap (Stretch k) _ u = u / k
    stepMap (Hold (Freeze atMs holdMs)) l u
      | u < at = u
      | u < at + hold = at
      | otherwise = u - hold
      where
        at = min l (ms atMs)
        hold = ms holdMs

    ms x = x / 1000 * fs

    level = peakLevel input
    ceiling' x
      | level <= 0 = x
      | otherwise = level * softCeiling (x / level)

-- | The vocoder keeps every partial's loudness but not how the partials line
-- up with each other, so the sharp edges of square and sawtooth waves turn
-- into peaks up to ~2.5x higher at the same loudness. Left alone, 'finish'
-- would scale the whole clip down to fit them. Instead, anything past the
-- input's own peak level is rounded off by a tanh knee that never exceeds
-- 1.1 times that level: a sine passes through untouched, sawtooth spikes
-- are blunted, and a phase-scrambled square is squeezed back towards a
-- square.
softCeiling :: Double -> Double
softCeiling x
  | abs x <= 1 = x
  | otherwise = signum x * (1 + c * tanh ((abs x - 1) / c))
  where
    c = 0.1

-- * Echo / reverb

-- | Longest tail (seconds) an effect may add, so extreme settings can't
-- produce enormous files.
maxTailSeconds :: Double
maxTailSeconds = 10

echoWithReverb :: Double -> Echo -> Signal -> Signal
echoWithReverb fs (Echo delayMs decay reverb) input
  | reverb > 0 = mixSignals 1 echoed reverb (freeverb fs echoed)
  | otherwise = echoed
  where
    d = max 1 (round (delayMs / 1000 * fs)) :: Int
    -- Repeats until they fall below -60 dB.
    repeats = ceiling (logBase decay 0.001) :: Int
    echoTail = repeats * d
    reverbTail = if reverb > 0 then round (1.0 * fs) else 0
    tailLen = min (round (maxTailSeconds * fs)) (echoTail + reverbTail)
    padded = padSignal tailLen input
    n = sigLen padded
    -- y[i] = decay * (x[i-d] + y[i-d]); out = x + y
    echoed = runSTUArray $ do
      ys <- newBuf n
      forM_ [d .. n - 1] $ \i -> do
        prev <- readArray ys (i - d)
        writeArray ys i (decay * (padded ! (i - d) + prev))
      forM_ [0 .. n - 1] $ \i -> do
        y <- readArray ys i
        writeArray ys i (padded ! i + y)
      return ys

-- | Mono Freeverb-style room: eight damped feedback combs in parallel,
-- followed by four allpass diffusers. Delay lengths are the classic
-- Freeverb tunings, scaled for the sample rate.
freeverb :: Double -> Signal -> Signal
freeverb fs input = foldl (\s d -> allpass (scale d) 0.5 s) combed allpassDelays
  where
    scale :: Int -> Int
    scale d = max 1 (round (fromIntegral d * fs / 44100))
    combDelays = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617]
    allpassDelays = [556, 441, 341, 225]
    roomSize = 0.84
    damping = 0.2
    inputGain = 0.015
    scaledIn = mapSignal (* inputGain) input
    combed = foldl1 (\a b -> mixSignals 1 a 1 b) [comb (scale d) roomSize damping scaledIn | d <- combDelays]

comb :: Int -> Double -> Double -> Signal -> Signal
comb d g damp input = runSTUArray $ do
  let n = sigLen input
  out <- newBuf n
  buf <- newBuf d
  let go !i !filt
        | i >= n = return ()
        | otherwise = do
            let k = i `mod` d
            y <- readArray buf k
            let filt' = y * (1 - damp) + filt * damp
            writeArray buf k (input ! i + filt' * g)
            writeArray out i y
            go (i + 1) filt'
  go 0 0
  return out

allpass :: Int -> Double -> Signal -> Signal
allpass d g input = runSTUArray $ do
  let n = sigLen input
  out <- newBuf n
  buf <- newBuf d
  forM_ [0 .. n - 1] $ \i -> do
    let k = i `mod` d
        x = input ! i
    b <- readArray buf k
    writeArray out i (b - x)
    writeArray buf k (x + b * g)
  return out

-- * Wind tunnel

windTunnel :: Double -> Wind -> Signal -> Signal
windTunnel fs (Wind amount gustHz) input =
  listArray (0, n - 1) (zipWith3 mix [0 ..] (elems input) (elems windLayer))
  where
    n = sigLen input
    mix :: Int -> Double -> Double -> Double
    mix i dry w = dry * buffet i + amount * w
    -- The tone dips as gusts drop away, as if pushed around by the airflow.
    buffet i = 1 - 0.5 * amount * (1 - gustEnv (time i))
    time i = fromIntegral i / fs

    lfo :: Double -> Double -> Double -> Double
    lfo ratio phase t = sin (2 * pi * gustHz * ratio * t + phase)

    -- Slow, irregular gust envelope in roughly [0.1, 1].
    gustEnv t = clamp 0.1 1 (0.55 + 0.3 * lfo 1 0 t + 0.15 * lfo 0.61 1.3 t)

    -- Resonant band sweeps with the gusts: low and hollow when calm,
    -- whistling higher as the wind picks up.
    centreFreq t =
      min (fs / 8) (500 * 2 ** (1.6 * (0.6 * lfo 1 0 t + 0.3 * lfo 0.61 1.3 t + 0.1 * lfo 2.3 0.4 t)))

    rumbleCoeff = 1 - exp (-2 * pi * 120 / fs)
    q = 0.25 -- 1/Q of the state-variable filter; Q = 4 gives a whistly edge

    rawWind = runSTUArray $ do
      out <- newBuf (max 1 n)
      let go !i !seed !low !band !rumble
            | i >= n = return ()
            | otherwise = do
                let seed' = xorshift seed
                    noise = fromIntegral seed' / 2147483647.5 - 1
                    t = time i
                    f = 2 * sin (pi * centreFreq t / fs)
                    low' = low + f * band
                    high = noise - low' - q * band
                    band' = band + f * high
                    rumble' = rumble + rumbleCoeff * (noise - rumble)
                writeArray out i (gustEnv t * (band' + 3 * rumble'))
                go (i + 1) seed' low' band' rumble'
      go 0 (0x9E3779B9 :: Word32) 0 0 0
      return out

    -- Normalise the wind to a fixed loudness so 'amount' means the same at
    -- every sample rate, and fade it in/out like wind rising and dying.
    windLayer = mapIndexed (\i w -> w * level * edgeFade i) rawWind
    level = if rms > 0 then 0.6 / rms else 0
    rms = sqrt (sum [w * w | w <- elems rawWind] / fromIntegral (max 1 n))
    fadeLen = max 1 (min (n `div` 4) (round (0.25 * fs))) :: Int
    edgeFade i = min 1 (fromIntegral (min i (n - 1 - i)) / fromIntegral fadeLen)

xorshift :: Word32 -> Word32
xorshift x0 = x3
  where
    x1 = x0 `xor` (x0 `shiftL` 13)
    x2 = x1 `xor` (x1 `shiftR` 17)
    x3 = x2 `xor` (x2 `shiftL` 5)

-- * Flanger

flanger :: Double -> Flanger -> Signal -> Signal
flanger fs (Flanger rateHz depthMs feedback) input = runSTUArray $ do
  let n = sigLen padded
  wet <- newBuf n -- feedback line: w[i] = x[i] + fb * w[i - d(i)]
  out <- newBuf n
  forM_ [0 .. n - 1] $ \i -> do
    let t = fromIntegral i / fs
        -- Sweep 0 -> depth -> 0; the feedback path needs at least one
        -- sample of delay.
        d = max 1 (depth * (1 - cos (2 * pi * rateHz * t)) / 2)
        pos = fromIntegral i - d
        j = floor pos :: Int
        frac = pos - fromIntegral j
    a <- if j >= 0 then readArray wet j else return 0
    b <- if j + 1 >= 0 && j + 1 < i then readArray wet (j + 1) else return a
    let delayed = a + (b - a) * frac
        dry = sampleAt padded (fromIntegral i - depth / 2)
    writeArray wet i (padded ! i + feedback * delayed)
    writeArray out i (0.5 * (dry + delayed))
  return out
  where
    depth = depthMs / 1000 * fs
    -- Room for the delayed copy plus the feedback ringing out to -60 dB.
    ringRepeats
      | abs feedback < 1e-6 = 0
      | otherwise = ceiling (logBase (abs feedback) 0.001) :: Int
    tailLen = min (round (maxTailSeconds * fs)) (ceiling depth * (1 + ringRepeats) + 1)
    padded = padSignal tailLen input

-- * Output

-- | Scale down if anything would clip (echo feedback or a mix can push
-- peaks past full scale), and, if asked, fade the last 5ms so a truncated
-- tail can't click.
finish :: Double -> Bool -> Signal -> Signal
finish fs fadeTail s
  | not fadeTail && gain == 1 = s
  | otherwise = mapIndexed (\i x -> x * gain * tailFade i) s
  where
    n = sigLen s
    peak = maximum (0 : map abs (elems s))
    gain = if peak > 1 then 1 / peak else 1
    fadeLen = max 1 (min (n `div` 2) (round (0.005 * fs))) :: Int
    tailFade i
      | fadeTail = min 1 (fromIntegral (n - 1 - i) / fromIntegral fadeLen)
      | otherwise = 1
