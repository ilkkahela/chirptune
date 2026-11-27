{-# LANGUAGE ApplicativeDo #-}

-- | Command-line interface: flags in, a 'Sound' tree out.
module Options
  ( Options (..)
  , parseOptions
  , optionsSound
  ) where

import Data.Maybe (fromMaybe)
import Options.Applicative
import Options.Applicative.Help.Pretty (Doc, pretty, vsep)
import Synth.Sound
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
  , optStretch :: Maybe Double
  , optFreeze :: Maybe Freeze
  , optFlanger :: Maybe Flanger
  , optEcho :: Maybe Echo
  , optWind :: Maybe Wind
  }

-- | The tone run through the effects in their fixed command-line order:
-- staccato -> stretch/freeze -> flanger -> echo -> wind.
optionsSound :: Options -> Sound
optionsSound o =
  maybe id Windswept (optWind o)
    . maybe id Echoed (optEcho o)
    . maybe id Flanged (optFlanger o)
    . maybe id frozen (optFreeze o)
    . maybe id Stretched (optStretch o)
    . maybe id Gated (optStaccato o)
    $ Tone (Oscillator (optWave o) (optInterp o) (optStartFreq o) (optEndFreq o) (optDurationMs o))
  where
    -- --freeze points at a moment of the original tone, but the Frozen node
    -- sits outside the stretch, so it's given in stretched time.
    frozen (Freeze at hold) = Frozen (Freeze (at * fromMaybe 1 (optStretch o)) hold)

-- | Parse the command line, exiting with a usage message on errors.
parseOptions :: IO Options
parseOptions = do
  opts <- customExecParser parserPrefs parserInfo
  case crossCheck opts of
    Right ok -> return ok
    Left err -> handleParseResult (Failure (parserFailure parserPrefs parserInfo (ErrorMsg err) mempty))

-- | Checks that involve more than one flag.
crossCheck :: Options -> Either String Options
crossCheck o = case optFreeze o of
  Just (Freeze at _)
    | at >= optDurationMs o ->
        Left "--freeze point must be within the tone (less than --duration)"
  _ -> Right o

parserPrefs :: ParserPrefs
parserPrefs = prefs showHelpOnEmpty

parserInfo :: ParserInfo Options
parserInfo =
  info
    (optionsParser <**> helper)
    ( fullDesc
        <> header "chirptune - generate a synthesized test tone as a WAV file"
        <> footerDoc (Just footerText)
    )

optionsParser :: Parser Options
optionsParser = do
  duration <-
    option (positive auto) (long "duration" <> metavar "MS" <> help "Duration of the sound in milliseconds")
  wave <-
    option (eitherReader parseWave) $
      long "wave" <> metavar "TYPE" <> value Sine <> showDefault
        <> help "Waveform: sine | square | sawtooth"
  start <-
    option (positive auto) (long "start-freq" <> metavar "HZ" <> help "Starting frequency in Hz")
  end <-
    optional . option (positive auto) $
      long "end-freq" <> metavar "HZ" <> help "Ending frequency in Hz (default: same as --start-freq)"
  interp <-
    option (eitherReader parseInterp) $
      long "interp" <> metavar "MODE" <> value Linear <> showDefault
        <> help "Frequency interpolation: linear | square"
  rate <-
    option (positive auto) $
      long "sample-rate" <> metavar "HZ" <> value 44100 <> showDefault <> help "Sample rate in Hz"
  output <-
    strOption $
      long "output" <> short 'o' <> metavar "FILE" <> value "output.wav" <> showDefault
        <> help "Output WAV file path"
  staccato <-
    optional . option (eitherReader parseStaccato) $
      long "staccato" <> metavar "ON[:OFF]"
        <> help "Alternate between ON ms of sound and OFF ms of silence (a single value like 100 means 100:100)"
  stretch <-
    optional . option (eitherReader parseStretch) $
      long "stretch" <> metavar "FACTOR"
        <> help "Phase-vocoder time stretch: FACTOR times as long at the same pitch (0.1-20; below 1 speeds it up)"
  freeze <-
    optional . option (eitherReader parseFreeze) $
      long "freeze" <> metavar "AT[:HOLD]"
        <> help "Spectral freeze: hold the sound's spectrum at AT ms as a drone for HOLD ms (default 2000), then carry on"
  flanger <-
    optional . option (eitherReader parseFlanger) $
      long "flanger" <> metavar "RATE[:DEPTH[:FB]]"
        <> help "Through-zero tape flanger, the late-60s jet whoosh. RATE in Hz, DEPTH in ms (default 6), feedback -1 < FB < 1 (default 0.5)"
  echo <-
    optional . option (eitherReader parseEcho) $
      long "echo" <> metavar "DELAY[:DECAY[:REVERB]]"
        <> help "Repeating echo with a room reverb tail. Each repeat is DECAY times the last (default 0.5); REVERB is the wet level 0-1 (default 0.35, 0 = plain echo)"
  wind <-
    optional . option (eitherReader parseWind) $
      long "wind" <> metavar "AMOUNT[:GUST]"
        <> help "Wind tunnel: gusting, whistling noise under a buffeted tone. AMOUNT 0-1, GUST rate in Hz (default 0.25)"
  pure
    Options
      { optDurationMs = duration
      , optWave = wave
      , optStartFreq = start
      , optEndFreq = fromMaybe start end
      , optInterp = interp
      , optSampleRate = rate
      , optOutput = output
      , optStaccato = staccato
      , optStretch = stretch
      , optFreeze = freeze
      , optFlanger = flanger
      , optEcho = echo
      , optWind = wind
      }

footerText :: Doc
footerText =
  vsep . map pretty $
    [ "Effects are applied in this order: stretch/freeze -> flanger -> echo -> wind."
    , "All default to off. For other orders and combinations, build a Sound tree"
    , "with the Synth.Sound library module."
    , ""
    , "Examples:"
    , "  chirptune --duration 2000 --wave sine --start-freq 220 --end-freq 880 --output sweep.wav"
    , "  chirptune --duration 500 --wave square --start-freq 440 --output beep.wav"
    , "  chirptune --duration 2000 --wave square --start-freq 880 --staccato 100:100 --output alarm.wav"
    , "  chirptune --duration 4000 --wave sawtooth --start-freq 110 --flanger 0.15:8:0.6 --output jet.wav"
    , "  chirptune --duration 300 --wave square --start-freq 660 --echo 250:0.55:0.3 --output echo.wav"
    , "  chirptune --duration 1000 --wave sawtooth --start-freq 200 --end-freq 800 --stretch 4 --output slow.wav"
    , "  chirptune --duration 1000 --wave square --start-freq 300 --end-freq 900 --freeze 500:3000 --output frozen.wav"
    ]

-- * Value readers

positive :: (Num a, Ord a) => ReadM a -> ReadM a
positive r = do
  v <- r
  if v > 0 then return v else readerError "must be positive"

parseWave :: String -> Either String Waveform
parseWave s = case s of
  "sine" -> Right Sine
  "square" -> Right Square
  "sawtooth" -> Right Sawtooth
  other -> Left ("unknown waveform: " ++ other ++ " (expected sine, square, or sawtooth)")

parseInterp :: String -> Either String Interp
parseInterp s = case s of
  "linear" -> Right Linear
  "square" -> Right Quadratic
  other -> Left ("unknown interpolation: " ++ other ++ " (expected linear or square)")

-- | "<on-ms>:<off-ms>", or a single "<ms>" meaning equal on and off.
parseStaccato :: String -> Either String Staccato
parseStaccato s = do
  vals <- parseParams "ON[:OFF] (e.g. 100:50)" [] s
  case vals of
    [on] -> checked on on
    [on, off] -> checked on off
    _ -> Left ("expected ON[:OFF] (e.g. 100:50), got: " ++ s)
  where
    checked on off
      | on <= 0 = Left "on-time must be positive"
      | off < 0 = Left "off-time must not be negative"
      | otherwise = Right (Staccato on off)

parseStretch :: String -> Either String Double
parseStretch s = case readMaybe s of
  Just f
    | f < 0.1 || f > 20 -> Left "factor must be between 0.1 and 20"
    | otherwise -> Right f
  Nothing -> Left ("expected a number, got: " ++ s)

-- | "<at-ms>[:<hold-ms>]"
parseFreeze :: String -> Either String Freeze
parseFreeze s = do
  vals <- parseParams "AT[:HOLD] (e.g. 500:3000)" [2000] s
  case vals of
    [at, hold]
      | at < 0 -> Left "freeze point must not be negative"
      | hold <= 0 || hold > 60000 -> Left "hold must be greater than 0 and at most 60000 ms"
      | otherwise -> Right (Freeze at hold)
    _ -> Left "internal error parsing --freeze"

-- | "<delay-ms>[:<decay>[:<reverb>]]"
parseEcho :: String -> Either String Echo
parseEcho s = do
  vals <- parseParams "DELAY[:DECAY[:REVERB]] (e.g. 300:0.5:0.4)" [0.5, 0.35] s
  case vals of
    [delay, decay, reverb]
      | delay <= 0 -> Left "delay must be positive"
      | decay <= 0 || decay >= 1 -> Left "decay must be between 0 and 1 (exclusive)"
      | reverb < 0 || reverb > 1 -> Left "reverb must be between 0 and 1"
      | otherwise -> Right (Echo delay decay reverb)
    _ -> Left "internal error parsing --echo"

-- | "<amount>[:<gust-hz>]"
parseWind :: String -> Either String Wind
parseWind s = do
  vals <- parseParams "AMOUNT[:GUST] (e.g. 0.6:0.3)" [0.25] s
  case vals of
    [amount, gust]
      | amount <= 0 || amount > 1 -> Left "amount must be greater than 0 and at most 1"
      | gust <= 0 -> Left "gust rate must be positive"
      | otherwise -> Right (Wind amount gust)
    _ -> Left "internal error parsing --wind"

-- | "<rate-hz>[:<depth-ms>[:<feedback>]]"
parseFlanger :: String -> Either String Flanger
parseFlanger s = do
  vals <- parseParams "RATE[:DEPTH[:FB]] (e.g. 0.2:6:0.5)" [6, 0.5] s
  case vals of
    [rate, depth, feedback]
      | rate <= 0 -> Left "rate must be positive"
      | depth <= 0 || depth > 50 -> Left "depth must be greater than 0 and at most 50 ms"
      | abs feedback >= 1 -> Left "feedback must be between -1 and 1 (exclusive)"
      | otherwise -> Right (Flanger rate depth feedback)
    _ -> Left "internal error parsing --flanger"

-- | Split a colon-separated list of numbers ("300:0.5:0.4"). Takes at least
-- one and at most @length defaults + 1@ values; missing trailing values come
-- from @defaults@. With no defaults, any count of one or more is accepted.
parseParams :: String -> [Double] -> String -> Either String [Double]
parseParams syntax defaults s
  | null parts || (not (null defaults) && length parts > length defaults + 1) = bad
  | otherwise = do
      vals <- traverse num parts
      Right (vals ++ drop (length vals - 1) defaults)
  where
    parts = splitOn ':' s
    num part = maybe bad Right (readMaybe part)
    bad = Left ("expected " ++ syntax ++ ", got: " ++ s)

splitOn :: Char -> String -> [String]
splitOn c xs = case break (== c) xs of
  (a, []) -> [a]
  (a, _ : rest) -> a : splitOn c rest
