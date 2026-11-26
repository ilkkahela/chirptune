module Main (main) where

import Synth.Options (Options (..), parseArgs)
import Synth.Wav (writeWavFile)
import Synth.Wave (Staccato (..), generateSamples)
import System.Environment (getArgs)
import System.Exit (exitFailure, exitSuccess)
import System.IO (hPutStrLn, stderr)
import Text.Printf (printf)

main :: IO ()
main = do
  args <- getArgs
  if any (`elem` ["-h", "--help"]) args
    then putStrLn usage >> exitSuccess
    else case parseArgs args of
      Left err -> do
        hPutStrLn stderr ("Error: " ++ err)
        hPutStrLn stderr ""
        hPutStrLn stderr usage
        exitFailure
      Right opts -> runSynth opts

runSynth :: Options -> IO ()
runSynth opts = do
  let (totalSamples, samples) =
        generateSamples
          (optWave opts)
          (optInterp opts)
          (optStartFreq opts)
          (optEndFreq opts)
          (optSampleRate opts)
          (optDurationMs opts)
          (optStaccato opts)
  writeWavFile (optOutput opts) (optSampleRate opts) totalSamples samples
  printf
    "Wrote %s: %s wave, %.0f ms, %.1f Hz -> %.1f Hz (%s interpolation)%s, %d Hz sample rate, %d samples\n"
    (optOutput opts)
    (show (optWave opts))
    (optDurationMs opts)
    (optStartFreq opts)
    (optEndFreq opts)
    (show (optInterp opts))
    (maybe "" describeStaccato (optStaccato opts))
    (optSampleRate opts)
    totalSamples

describeStaccato :: Staccato -> String
describeStaccato (Staccato on off) = printf ", staccato %.0f ms on / %.0f ms off" on off

usage :: String
usage =
  unlines
    [ "chirptune - generate a synthesized test tone as a WAV file"
    , ""
    , "USAGE:"
    , "  chirptune --duration <ms> --start-freq <hz> [OPTIONS]"
    , ""
    , "OPTIONS:"
    , "  --duration <ms>         Duration of the sound in milliseconds (required)"
    , "  --wave <type>            Waveform: sine | square | sawtooth (default: sine)"
    , "  --start-freq <hz>        Starting frequency in Hz (required)"
    , "  --end-freq <hz>          Ending frequency in Hz (default: same as start-freq)"
    , "  --interp <mode>          Frequency interpolation: linear | square (default: linear)"
    , "  --sample-rate <hz>       Sample rate in Hz (default: 44100)"
    , "  --output <file>          Output WAV file path (default: output.wav)"
    , "  --staccato <on>:<off>    Alternate between <on> ms of sound and <off> ms of silence"
    , "                           (a single value like 100 means 100:100; default: off)"
    , "  -h, --help               Show this help text"
    , ""
    , "EXAMPLES:"
    , "  chirptune --duration 2000 --wave sine --start-freq 220 --end-freq 880 --interp linear --output sweep.wav"
    , "  chirptune --duration 500 --wave square --start-freq 440 --output beep.wav"
    , "  chirptune --duration 2000 --wave square --start-freq 880 --staccato 100:100 --output alarm.wav"
    ]
