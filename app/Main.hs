module Main (main) where

import Data.List (intercalate)
import Options (Options (..), optionsSound, parseOptions)
import Synth.Sound
import Text.Printf (printf)

main :: IO ()
main = do
  opts <- parseOptions
  total <- writeSound (optOutput opts) (optSampleRate opts) (optionsSound opts)
  printf
    "Wrote %s: %s wave, %.0f ms, %.1f Hz -> %.1f Hz (%s interpolation)%s%s, %d Hz sample rate, %d samples\n"
    (optOutput opts)
    (show (optWave opts))
    (optDurationMs opts)
    (optStartFreq opts)
    (optEndFreq opts)
    (show (optInterp opts))
    (maybe "" describeStaccato (optStaccato opts))
    (describeEffects opts)
    (optSampleRate opts)
    total

describeStaccato :: Staccato -> String
describeStaccato (Staccato on off) = printf ", staccato %.0f ms on / %.0f ms off" on off

describeEffects :: Options -> String
describeEffects o
  | null effects = ""
  | otherwise = ", effects: " ++ intercalate " -> " effects
  where
    effects =
      concat
        [ maybe [] (\f -> [printf "stretch x%.2f" f]) (optStretch o)
        , maybe [] (\(Freeze a h) -> [printf "freeze at %.0f ms for %.0f ms" a h]) (optFreeze o)
        , maybe [] (\(Flanger r d f) -> [printf "flanger %.2f Hz / %.1f ms / fb %.2f" r d f]) (optFlanger o)
        , maybe [] (\(Echo d k v) -> [printf "echo %.0f ms / decay %.2f / reverb %.2f" d k v]) (optEcho o)
        , maybe [] (\(Wind a g) -> [printf "wind %.2f / gusts %.2f Hz" a g]) (optWind o)
        ]
