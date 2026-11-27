{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE ScopedTypeVariables #-}

-- | Phase-vocoder resynthesis: a radix-2 FFT plus a short-time Fourier
-- transform engine that re-reads the input along an arbitrary time map.
--
-- The output is built frame by frame. For each output frame the time map
-- says which point of the input to analyse; the magnitudes are taken from
-- there, and each bin's phase is advanced by its measured frequency, so the
-- partials keep running smoothly however the input is being read (slower,
-- faster, or standing still). That one mechanism gives both time stretching
-- (read the input slower than it plays) and spectral freeze (keep re-reading
-- the same instant).
module Synth.Spectral
  ( TimeMap
  , phaseVocoder
  ) where

import Control.Monad (filterM, forM_, when)
import Control.Monad.ST (ST)
import Data.Array.ST (STUArray, newArray, readArray, runSTUArray, writeArray)
import Data.Array.Unboxed (UArray, bounds, listArray, (!))
import Data.Bits (shiftL, shiftR, testBit, (.|.))
import Synth.Signal (Signal, newBuf)

-- | Maps an output sample position to the input position (in samples) that
-- should be heard there.
type TimeMap = Double -> Double

-- | Resynthesise @input@ into @outLen@ samples, reading it along @timeMap@.
--
-- Frames are Hann-windowed, about 46 ms long, with 75% overlap. Bins are
-- phase-locked to the nearest spectral peak (Laroche & Dolson's "identity
-- phase locking"), which keeps each partial's sidebands in step with it and
-- avoids most of the smeared, "phasey" sound of a plain phase vocoder.
phaseVocoder :: Double -> Int -> TimeMap -> Signal -> Signal
phaseVocoder fs outLen timeMap input = runSTUArray $ do
  out <- newBuf (max 1 outLen)
  norm <- newBuf (max 1 outLen)
  re <- newBuf n
  im <- newBuf n
  re2 <- newBuf n
  im2 <- newBuf n
  mag <- newBuf bins
  anaPh <- newBuf bins
  omega <- newBuf bins
  prevOmega <- newBuf bins
  synPh <- newBuf bins
  isPeak <- newArray (0, bins - 1) False :: ST s (STUArray s Int Bool)

  let lastFrame = (outLen + half) `div` hop
  loop 0 (lastFrame + 1) $ \m -> do
    let tOut = m * hop
        tIn = round (timeMap (fromIntegral tOut)) :: Int

    -- Analyse the input just before and just after tIn, and measure each
    -- bin's true frequency at tIn from how far its phase moved in between.
    loadFrame window input re im (tIn - ifHop `div` 2)
    fft plan (-1) re im
    loadFrame window input re2 im2 (tIn + ifHop `div` 2)
    fft plan (-1) re2 im2
    loop 0 bins $ \k -> do
      r1 <- readArray re k
      i1 <- readArray im k
      r2 <- readArray re2 k
      i2 <- readArray im2 k
      let p1 = atan2 i1 r1
          p2 = atan2 i2 r2
          wk = 2 * pi * fromIntegral k / fromIntegral n
          dev = princarg (p2 - p1 - wk * fromIntegral ifHop)
          w = wk + dev / fromIntegral ifHop
      writeArray mag k (sqrt (r1 * r1 + i1 * i1))
      -- Phase as it would read in a frame centred exactly on tIn.
      writeArray anaPh k (p1 + w * fromIntegral (ifHop `div` 2))
      writeArray omega k w

    -- Synthesis phases. Peaks advance by their frequency averaged over the
    -- hop (trapezoid rule, so sweeping partials stay in step between
    -- frames); every other bin keeps the phase offset it had from its peak
    -- in the analysis.
    if m == 0
      then loop 0 bins $ \k -> readArray anaPh k >>= writeArray synPh k
      else do
        loop 0 bins $ \k -> do
          c <- readArray mag k
          let neighbour j
                | j < 0 || j >= bins = return 0
                | otherwise = readArray mag j
          l2 <- neighbour (k - 2)
          l1 <- neighbour (k - 1)
          r1 <- neighbour (k + 1)
          r2 <- neighbour (k + 2)
          writeArray isPeak k (c > 0 && c > l1 && c >= r1 && c > l2 && c >= r2)
        peaks <- filterM (readArray isPeak) [0 .. bins - 1]
        forM_ peaks $ \p -> do
          prev <- readArray synPh p
          w0 <- readArray prevOmega p
          w1 <- readArray omega p
          writeArray synPh p (princarg (prev + 0.5 * (w0 + w1) * fromIntegral hop))
        lockToPeaks bins peaks anaPh synPh
    loop 0 bins $ \k -> readArray omega k >>= writeArray prevOmega k

    -- Build the full conjugate-symmetric spectrum and invert it.
    loop 0 bins $ \k -> do
      a <- readArray mag k
      ph <- readArray synPh k
      if k == 0 || k == half
        then do
          -- DC and Nyquist are real: keep the analysed value.
          p <- readArray anaPh k
          writeArray re k (a * cos p)
          writeArray im k 0
        else do
          writeArray re k (a * cos ph)
          writeArray im k (a * sin ph)
          writeArray re (n - k) (a * cos ph)
          writeArray im (n - k) (negate (a * sin ph))
    fft plan 1 re im

    -- Window again and overlap-add, tracking the summed window energy so
    -- the result can be normalised exactly (including at the edges).
    loop 0 n $ \j -> do
      let i = tOut - half + j
      when (i >= 0 && i < outLen) $ do
        x <- readArray re j
        let w = window ! j
        acc <- readArray out i
        writeArray out i (acc + w * x / fromIntegral n)
        e <- readArray norm i
        writeArray norm i (e + w * w)

  loop 0 outLen $ \i -> do
    e <- readArray norm i
    x <- readArray out i
    writeArray out i (if e > 1e-3 then x / e else 0)
  return out
  where
    -- ~46 ms frames (2048 samples at 44.1 kHz), rounded to a power of two.
    n = max 256 (nextPow2 (ceiling (0.046 * fs)))
    half = n `div` 2
    bins = half + 1
    hop = n `div` 4
    -- Gap between the two analysis frames used to measure frequency. Small
    -- enough that a partial anywhere in a Hann main lobe (+-2 bins) moves
    -- less than half a turn, so the phase difference can't wrap ambiguously.
    ifHop = n `div` 8
    plan = mkPlan n
    window = listArray (0, n - 1) [0.5 - 0.5 * cos (2 * pi * fromIntegral j / fromIntegral n) | j <- [0 .. n - 1]] :: UArray Int Double

-- | Windowed input centred on sample @c@ (zero outside the clip).
loadFrame :: UArray Int Double -> Signal -> STUArray s Int Double -> STUArray s Int Double -> Int -> ST s ()
loadFrame window input re im c = loop 0 n $ \j -> do
  let i = c - half + j
      x = if i >= 0 && i < inLen then input ! i else 0
  writeArray re j (x * window ! j)
  writeArray im j 0
  where
    n = let (_, hi) = bounds window in hi + 1
    half = n `div` 2
    inLen = let (lo, hi) = bounds input in hi - lo + 1

-- | Each bin follows the nearest peak; boundaries sit halfway between peaks.
lockToPeaks :: Int -> [Int] -> STUArray s Int Double -> STUArray s Int Double -> ST s ()
lockToPeaks _ [] _ _ = return ()
lockToPeaks bins peaks anaPh synPh = go 0 peaks
  where
    go !k ps
      | k >= bins = return ()
      | otherwise = case ps of
          (p : rest@(q : _))
            | 2 * k > p + q -> go k rest
            | otherwise -> lock k p >> go (k + 1) ps
          [p] -> lock k p >> go (k + 1) ps
          [] -> return ()
    lock k p = when (k /= p) $ do
      ak <- readArray anaPh k
      ap <- readArray anaPh p
      sp <- readArray synPh p
      writeArray synPh k (sp + ak - ap)

-- | @loop from to body@ runs @body@ on @from .. to - 1@.
loop :: Int -> Int -> (Int -> ST s ()) -> ST s ()
loop from to = loopStep from to 1
{-# INLINE loop #-}

loopStep :: Int -> Int -> Int -> (Int -> ST s ()) -> ST s ()
loopStep from to step body = go from
  where
    go !i
      | i >= to = return ()
      | otherwise = body i >> go (i + step)
{-# INLINE loopStep #-}

-- | Wrap a phase into (-pi, pi].
princarg :: Double -> Double
princarg x = x - 2 * pi * fromIntegral (round (x / (2 * pi)) :: Int)

nextPow2 :: Int -> Int
nextPow2 k = go 1
  where
    go p = if p >= k then p else go (p `shiftL` 1)

-- * FFT

-- | Precomputed tables for an @n@-point FFT (@n@ a power of two).
-- Fields: size, bit-reversal permutation, cos and sin twiddle tables.
data Plan = Plan !Int (UArray Int Int) (UArray Int Double) (UArray Int Double)

mkPlan :: Int -> Plan
mkPlan n = Plan n rev cosT sinT
  where
    bits = length (takeWhile (< n) (iterate (* 2) 1))
    rev = listArray (0, n - 1) [bitReverse i | i <- [0 .. n - 1]]
    bitReverse i = foldl (\acc b -> (acc `shiftL` 1) .|. (if testBit i b then 1 else 0)) 0 [0 .. bits - 1]
    angles = [2 * pi * fromIntegral k / fromIntegral n | k <- [0 .. n `div` 2 - 1]]
    cosT = listArray (0, n `div` 2 - 1) (map cos angles)
    sinT = listArray (0, n `div` 2 - 1) (map sin angles)

-- | In-place iterative radix-2 FFT. @dir@ is -1 for the forward transform
-- and +1 for the inverse; the inverse is not scaled by 1/n.
fft :: forall s. Plan -> Double -> STUArray s Int Double -> STUArray s Int Double -> ST s ()
fft (Plan n rev cosT sinT) dir re im = do
  loop 0 n $ \i -> do
    let j = rev ! i
    when (j > i) $ do
      swap re i j
      swap im i j
  let stage :: Int -> ST s ()
      stage size
        | size > n = return ()
        | otherwise = do
            let halfSize = size `shiftR` 1
                step = n `div` size
            loopStep 0 n size $ \start ->
              loop 0 halfSize $ \k -> do
                let wr = cosT ! (k * step)
                    wi = dir * sinT ! (k * step)
                    a = start + k
                    b = a + halfSize
                br <- readArray re b
                bi <- readArray im b
                ar <- readArray re a
                ai <- readArray im a
                let tr = wr * br - wi * bi
                    ti = wr * bi + wi * br
                writeArray re a (ar + tr)
                writeArray im a (ai + ti)
                writeArray re b (ar - tr)
                writeArray im b (ai - ti)
            stage (size * 2)
  stage 2
  where
    swap :: STUArray s Int Double -> Int -> Int -> ST s ()
    swap arr i j = do
      x <- readArray arr i
      y <- readArray arr j
      writeArray arr i y
      writeArray arr j x
