module Synth.Wav (writeWavFile) where

import Data.Int (Int16)
import qualified Data.ByteString.Builder as BB
import qualified Data.ByteString.Lazy as BL

-- | Write mono 16-bit PCM samples (range [-1, 1]) as a WAV file.
writeWavFile :: FilePath -> Int -> Int -> [Double] -> IO ()
writeWavFile path sampleRate totalSamples samples =
  BL.writeFile path (BB.toLazyByteString (wavBuilder sampleRate totalSamples samples))

wavBuilder :: Int -> Int -> [Double] -> BB.Builder
wavBuilder sampleRate totalSamples samples =
  header <> foldMap sampleBuilder samples
  where
    numChannels = 1 :: Int
    bitsPerSample = 16 :: Int
    bytesPerSample = bitsPerSample `div` 8
    byteRate = sampleRate * numChannels * bytesPerSample
    blockAlign = numChannels * bytesPerSample
    dataSize = totalSamples * bytesPerSample * numChannels
    chunkSize = 36 + dataSize

    header =
      mconcat
        [ BB.string7 "RIFF"
        , BB.word32LE (fromIntegral chunkSize)
        , BB.string7 "WAVE"
        , BB.string7 "fmt "
        , BB.word32LE 16 -- Subchunk1Size (PCM)
        , BB.word16LE 1 -- AudioFormat (1 = PCM)
        , BB.word16LE (fromIntegral numChannels)
        , BB.word32LE (fromIntegral sampleRate)
        , BB.word32LE (fromIntegral byteRate)
        , BB.word16LE (fromIntegral blockAlign)
        , BB.word16LE (fromIntegral bitsPerSample)
        , BB.string7 "data"
        , BB.word32LE (fromIntegral dataSize)
        ]

    sampleBuilder :: Double -> BB.Builder
    sampleBuilder x = BB.int16LE (toPcm x)

    toPcm :: Double -> Int16
    toPcm x = round (clamp (x * amplitude))
      where
        amplitude = 0.85 * 32767 :: Double
        clamp v = max (-32768) (min 32767 v)
