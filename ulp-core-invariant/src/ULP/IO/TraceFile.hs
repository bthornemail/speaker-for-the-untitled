{-# LANGUAGE OverloadedStrings #-}

module ULP.IO.TraceFile
  ( readTraceFile
  , writeEvent
  , appendEvent
  , withTraceFile
  , TraceFileError(..)
  ) where

import qualified Data.ByteString.Lazy as BSL
import qualified Data.Aeson as A
import Control.Exception (try, SomeException)
import System.IO (IOMode(AppendMode), withFile)

import ULP.Core.Types (Event)
import ULP.Core.Event (parseEventLine)
import ULP.IO.Locking (withExclusiveLock)

-- | Trace file errors.
data TraceFileError
  = ParseError !Int !String
  | IOError !String
  deriving (Eq, Show)

-- | Read entire trace file into memory.
readTraceFile :: FilePath -> IO [Event]
readTraceFile filepath = do
  content <- BSL.readFile filepath
  pure (parseTraceContent content)

parseTraceContent :: BSL.ByteString -> [Event]
parseTraceContent content =
  let ls = filter (not . BSL.null) (BSL.split 10 content)
  in zipWith decodeLine [1..] ls
  where
    decodeLine lineNum line =
      case parseEventLine (BSL.toStrict line) of
        Left err -> error ("Line " ++ show lineNum ++ ": " ++ err)
        Right event -> event

-- | Write single event to file (overwrites).
writeEvent :: FilePath -> Event -> IO ()
writeEvent filepath event = do
  let json = A.encode event
  BSL.writeFile filepath (json <> "\n")

-- | Append event to trace file with locking.
appendEvent :: FilePath -> Event -> IO ()
appendEvent filepath event =
  withExclusiveLock filepath $
    withFile filepath AppendMode $ \handle -> do
      let json = A.encode event
      BSL.hPutStr handle (json <> "\n")

-- | Read-write transaction on trace file.
withTraceFile :: FilePath -> ([Event] -> IO [Event]) -> IO (Either TraceFileError ())
withTraceFile filepath transaction = do
  result <- try (readTraceFile filepath) :: IO (Either SomeException [Event])
  case result of
    Left err -> pure (Left (IOError (show err)))
    Right events -> do
      newEvents <- transaction events
      withExclusiveLock filepath $ do
        let content = BSL.intercalate "\n" (map A.encode newEvents)
        BSL.writeFile filepath (content <> if null newEvents then "" else "\n")
      pure (Right ())
