-- | Mono sample buffers and the small helpers the renderer and effects share.
module Synth.Signal
  ( Signal
  , newBuf
  , toSignal
  , silence
  , sigLen
  , padSignal
  , mapSignal
  , mapIndexed
  , mixSignals
  , mixAll
  , concatSignals
  , multiplySignals
  , peakLevel
  , sampleAt
  , clamp
  ) where

import Control.Monad.ST (ST)
import Data.Array.ST (STUArray, newArray)
import Data.Array.Unboxed (UArray, bounds, elems, listArray, (!))

-- | Samples, nominally in [-1, 1], indexed from 0.
type Signal = UArray Int Double

-- | A zeroed, unboxed working buffer of @n@ samples.
newBuf :: Int -> ST s (STUArray s Int Double)
newBuf n = newArray (0, n - 1) 0

toSignal :: [Double] -> Signal
toSignal xs = listArray (0, length xs - 1) xs

silence :: Int -> Signal
silence n = listArray (0, max 0 n - 1) (replicate n 0)

sigLen :: Signal -> Int
sigLen s = let (lo, hi) = bounds s in hi - lo + 1

-- | Append @extra@ samples of silence.
padSignal :: Int -> Signal -> Signal
padSignal extra s = listArray (0, sigLen s + extra - 1) (elems s ++ replicate extra 0)

mapSignal :: (Double -> Double) -> Signal -> Signal
mapSignal f s = listArray (bounds s) (map f (elems s))

mapIndexed :: (Int -> Double -> Double) -> Signal -> Signal
mapIndexed f s = listArray (bounds s) (zipWith f [0 ..] (elems s))

-- | a * x + b * y, sample by sample (signals must be the same length).
mixSignals :: Double -> Signal -> Double -> Signal -> Signal
mixSignals a x b y = listArray (bounds x) (zipWith (\p r -> a * p + b * r) (elems x) (elems y))

-- | Sum of signals of any lengths, all starting together; as long as the
-- longest.
mixAll :: [Signal] -> Signal
mixAll ss = listArray (0, n - 1) [sum [at s i | s <- ss] | i <- [0 .. n - 1]]
  where
    n = maximum (0 : map sigLen ss)
    at s i = if i < sigLen s then s ! i else 0

concatSignals :: [Signal] -> Signal
concatSignals = toSignal . concatMap elems

-- | Sample-by-sample product, as long as the shorter signal.
multiplySignals :: Signal -> Signal -> Signal
multiplySignals x y = toSignal (zipWith (*) (elems x) (elems y))

peakLevel :: Signal -> Double
peakLevel s = maximum (0 : map abs (elems s))

-- | Linearly interpolated read at a fractional position; zero outside.
sampleAt :: Signal -> Double -> Double
sampleAt s pos
  | pos < 0 = 0
  | otherwise = (1 - frac) * at i + frac * at (i + 1)
  where
    i = floor pos
    frac = pos - fromIntegral i
    at k = if k >= 0 && k < sigLen s then s ! k else 0

clamp :: Double -> Double -> Double -> Double
clamp lo hi = max lo . min hi
