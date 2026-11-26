module Synth.Options
  ( Options (..)
  , parseArgs
  ) where

import Synth.Wave (Interp (..), Staccato (..), Waveform (..))
import Text.Read (readMaybe)

data Options = Options
  { optDurationMs :: Double
  , optWave :: Waveform
  , optStartFreq :: Double
  , optEndFreq :: Double
  , optInterp :: Interp
  , optSampleRate :: Int
  , optOutput :: FilePath
  , optStaccato :: Maybe Staccato
  }

data RawOptions = RawOptions
  { rDuration :: Maybe Double
  , rWave :: Maybe String
  , rStartFreq :: Maybe Double
  , rEndFreq :: Maybe Double
  , rInterp :: Maybe String
  , rSampleRate :: Maybe Int
  , rOutput :: Maybe String
  , rStaccato :: Maybe String
  }

emptyRaw :: RawOptions
emptyRaw = RawOptions Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing

parseArgs :: [String] -> Either String Options
parseArgs args = collect args emptyRaw >>= finalize

collect :: [String] -> RawOptions -> Either String RawOptions
collect [] r = Right r
collect (flag : rest) r = case rest of
  [] -> Left ("missing value for " ++ flag)
  (val : rest') -> applyFlag flag val rest' r

applyFlag :: String -> String -> [String] -> RawOptions -> Either String RawOptions
applyFlag flag val rest' r = case flag of
  "--duration" -> withNum (\d -> r {rDuration = Just d})
  "--wave" -> collect rest' r {rWave = Just val}
  "--start-freq" -> withNum (\d -> r {rStartFreq = Just d})
  "--end-freq" -> withNum (\d -> r {rEndFreq = Just d})
  "--interp" -> collect rest' r {rInterp = Just val}
  "--sample-rate" -> withInt (\d -> r {rSampleRate = Just d})
  "--output" -> collect rest' r {rOutput = Just val}
  "--staccato" -> collect rest' r {rStaccato = Just val}
  other -> Left ("unknown option: " ++ other)
  where
    withNum f = case readMaybe val of
      Just d -> collect rest' (f d)
      Nothing -> Left ("expected a number for " ++ flag ++ ", got: " ++ val)
    withInt f = case readMaybe val of
      Just d -> collect rest' (f d)
      Nothing -> Left ("expected an integer for " ++ flag ++ ", got: " ++ val)

finalize :: RawOptions -> Either String Options
finalize r = do
  duration <- require "--duration <ms>" (rDuration r)
  positive "--duration" duration
  start <- require "--start-freq <hz>" (rStartFreq r)
  positive "--start-freq" start
  let end = maybe start id (rEndFreq r)
  positive "--end-freq" end
  wave <- parseWave (maybe "sine" id (rWave r))
  interp <- parseInterp (maybe "linear" id (rInterp r))
  let rate = maybe 44100 id (rSampleRate r)
  if rate <= 0 then Left "--sample-rate must be positive" else Right ()
  let output = maybe "output.wav" id (rOutput r)
  staccato <- traverse parseStaccato (rStaccato r)
  Right
    Options
      { optDurationMs = duration
      , optWave = wave
      , optStartFreq = start
      , optEndFreq = end
      , optInterp = interp
      , optSampleRate = rate
      , optOutput = output
      , optStaccato = staccato
      }
  where
    require flag Nothing = Left ("missing required option " ++ flag)
    require _ (Just x) = Right x
    positive flag v = if v > 0 then Right () else Left (flag ++ " must be positive")

parseWave :: String -> Either String Waveform
parseWave s = case s of
  "sine" -> Right Sine
  "square" -> Right Square
  "sawtooth" -> Right Sawtooth
  other -> Left ("unknown --wave type: " ++ other ++ " (expected sine, square, or sawtooth)")

parseInterp :: String -> Either String Interp
parseInterp s = case s of
  "linear" -> Right Linear
  "square" -> Right Quadratic
  other -> Left ("unknown --interp mode: " ++ other ++ " (expected linear or square)")

-- | Parse "<on-ms>:<off-ms>", or a single "<ms>" meaning equal on and off.
parseStaccato :: String -> Either String Staccato
parseStaccato s = case break (== ':') s of
  (onStr, "") -> do
    on <- num onStr
    checked on on
  (onStr, _ : offStr) -> do
    on <- num onStr
    off <- num offStr
    checked on off
  where
    num str = case readMaybe str of
      Just d -> Right d
      Nothing -> Left ("expected --staccato <on-ms>:<off-ms> (e.g. 100:50), got: " ++ s)
    checked on off
      | on <= 0 = Left "--staccato on-time must be positive"
      | off < 0 = Left "--staccato off-time must not be negative"
      | otherwise = Right (Staccato on off)
