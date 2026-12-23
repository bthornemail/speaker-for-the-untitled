{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}

module Main where

import qualified Data.Aeson as A
import qualified Data.Aeson.Encode.Pretty as AP
import qualified Data.ByteString.Lazy as BSL
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import Data.Maybe (fromMaybe)
import Data.Version (showVersion)
import Control.Monad (when)
import System.Exit (exitFailure, exitSuccess)
import System.FilePath ((</>), takeBaseName)
import System.Directory (doesDirectoryExist, doesFileExist)
import System.IO (stderr)

import Options.Applicative
  ( Parser, ParserInfo, execParser
  , helper, info, fullDesc, progDesc, header
  , command, subparser, strArgument, strOption, option, auto
  , long, short, metavar, optional, switch, value, showDefault, many
  , (<**>)
  )

import Paths_ulp_core_invariant (version)

import ULP.Core.Types (EventType(..), State(..), evSeq, evType)
import ULP.Core.Verify (VerificationReport(..), VerificationOptions(..), defaultOptions, verifyTraceFile)
import ULP.Core.Checkpoint (Checkpoint(..), computeStateHash)
import ULP.Core.Reducer (foldEvents)
import ULP.IO.TraceFile (readTraceFile)
import ULP.IO.Export
  ( ExportOptions(..)
  , defaultExportOptions
  , createExportBundle
  , writeExportBundle
  , verifyExportBundle
  )

-- | Command-line data structure.
data Command
  = Verify VerifyArgs
  | Commit CommitArgs
  | Stats StatsArgs
  | Tail TailArgs
  | Export ExportArgs
  | Version
  deriving (Show)

data VerifyArgs = VerifyArgs
  { vaTraceFile :: FilePath
  , vaCheckpointInterval :: Maybe Int
  , vaStopOnFirstError :: Bool
  , vaOutput :: Maybe FilePath
  , vaPretty :: Bool
  } deriving (Show)

data CommitArgs = CommitArgs
  { caTraceFile :: FilePath
  , caAtSeq :: Maybe Int
  , caOutput :: Maybe FilePath
  } deriving (Show)

data StatsArgs = StatsArgs
  { saTraceFile :: FilePath
  , saPretty :: Bool
  } deriving (Show)

data TailArgs = TailArgs
  { taTraceFile :: FilePath
  , taLast :: Int
  , taPretty :: Bool
  } deriving (Show)

data ExportArgs = ExportArgs
  { eaPortalDir :: FilePath
  , eaOutputFile :: FilePath
  , eaPortalId :: Maybe String
  , eaNoCompress :: Bool
  , eaNoDiagrams :: Bool
  , eaNoPerceptron :: Bool
  , eaNotes :: Maybe String
  , eaTags :: [String]
  } deriving (Show)

verifyParser :: Parser Command
verifyParser = Verify <$> (VerifyArgs
  <$> strArgument (metavar "TRACE_FILE")
  <*> optional (option auto
        ( long "checkpoint-interval"
        <> short 'c'
        <> metavar "N"
        ))
  <*> switch (long "stop-on-first-error")
  <*> optional (strOption
        ( long "output"
        <> short 'o'
        <> metavar "FILE"
        ))
  <*> switch (long "pretty")
  )

commitParser :: Parser Command
commitParser = Commit <$> (CommitArgs
  <$> strArgument (metavar "TRACE_FILE")
  <*> optional (option auto
        ( long "at-seq"
        <> short 's'
        <> metavar "N"
        ))
  <*> optional (strOption
        ( long "output"
        <> short 'o'
        <> metavar "FILE"
        ))
  )

statsParser :: Parser Command
statsParser = Stats <$> (StatsArgs
  <$> strArgument (metavar "TRACE_FILE")
  <*> switch (long "pretty")
  )

tailParser :: Parser Command
tailParser = Tail <$> (TailArgs
  <$> strArgument (metavar "TRACE_FILE")
  <*> option auto
        ( long "last"
        <> short 'n'
        <> metavar "N"
        <> value 10
        <> showDefault
        )
  <*> switch (long "pretty")
  )

exportParser :: Parser Command
exportParser = Export <$> (ExportArgs
  <$> strArgument (metavar "PORTAL_DIR")
  <*> strArgument (metavar "OUTPUT_FILE")
  <*> optional (strOption
        ( long "portal-id"
        <> short 'i'
        <> metavar "ID"
        ))
  <*> switch (long "no-compress")
  <*> switch (long "no-diagrams")
  <*> switch (long "no-perceptron")
  <*> optional (strOption
        ( long "notes"
        <> metavar "TEXT"
        ))
  <*> many (strOption
        ( long "tag"
        <> metavar "TAG"
        ))
  )

commandParser :: Parser Command
commandParser = subparser
  ( command "verify" (info verifyParser (progDesc "Verify trace file integrity" <> header "Verify ULP trace file"))
  <> command "commit" (info commitParser (progDesc "Compute state commitment" <> header "Generate checkpoint"))
  <> command "stats" (info statsParser (progDesc "Show trace statistics" <> header "Trace stats"))
  <> command "tail" (info tailParser (progDesc "Show last N events" <> header "Tail trace"))
  <> command "export" (info exportParser (progDesc "Export portal bundle" <> header "Export portal"))
  <> command "version" (info (pure Version) (progDesc "Show version information"))
  )

mainParser :: ParserInfo Command
mainParser = info (commandParser <**> helper)
  ( fullDesc
  <> progDesc "ULP Core Invariant - Deterministic ceremonial runtime kernel"
  <> header "ulp-core"
  )

main :: IO ()
main = do
  cmd <- execParser mainParser
  dispatch cmd

-- | Dispatch commands.
dispatch :: Command -> IO ()
dispatch cmd = case cmd of
  Verify args -> handleVerify args
  Commit args -> handleCommit args
  Stats args -> handleStats args
  Tail args -> handleTail args
  Export args -> handleExport args
  Version -> handleVersion

handleVerify :: VerifyArgs -> IO ()
handleVerify VerifyArgs{..} = do
  let opts = defaultOptions
        { voCheckpointInterval = fmap fromIntegral vaCheckpointInterval
        , voStopOnFirstError = vaStopOnFirstError
        }
  report <- verifyTraceFile opts vaTraceFile
  let jsonBytes = if vaPretty then AP.encodePretty report else A.encode report
  case vaOutput of
    Just outFile -> BSL.writeFile outFile jsonBytes
    Nothing -> BSL.putStr jsonBytes
  if vrValid report then exitSuccess else exitFailure

handleCommit :: CommitArgs -> IO ()
handleCommit CommitArgs{..} = do
  events <- readTraceFile caTraceFile
  if null events
    then do
      TIO.hPutStrLn stderr "Empty trace file"
      exitFailure
    else do
      let lastSeq = evSeq (last events)
          targetSeq = fromMaybe (fromIntegral lastSeq) (fmap fromIntegral caAtSeq)
          prefix = takeWhile (\e -> evSeq e <= fromIntegral targetSeq) events
          (state, errors) = foldEvents prefix
          checkpoint = Checkpoint
            { cpSequence = fromIntegral targetSeq
            , cpStateHash = computeStateHash state
            , cpEventCount = fromIntegral (length prefix)
            , cpMode = stMode state
            , cpErrors = not (null errors)
            }
      let jsonBytes = AP.encodePretty checkpoint
      case caOutput of
        Just outFile -> BSL.writeFile outFile jsonBytes
        Nothing -> BSL.putStr jsonBytes

handleStats :: StatsArgs -> IO ()
handleStats StatsArgs{..} = do
  events <- readTraceFile saTraceFile
  let countType typ = length (filter (\e -> evType e == typ) events)
      stats = A.object
        [ "total_events" A..= length events
        , "event_types" A..= A.object
            [ "utterance" A..= countType Utterance
            , "attestation" A..= countType Attestation
            , "attestation_suspended" A..= countType AttestationSuspended
            , "attestation_resumed" A..= countType AttestationResumed
            , "ceremony" A..= countType Ceremony
            , "checkpoint" A..= countType Checkpoint
            ]
        , "sequence_range" A..= A.object
            [ "first" A..= if null events then (0 :: Int) else evSeq (head events)
            , "last" A..= if null events then (0 :: Int) else evSeq (last events)
            ]
        ]
      jsonBytes = if saPretty then AP.encodePretty stats else A.encode stats
  BSL.putStr jsonBytes

handleTail :: TailArgs -> IO ()
handleTail TailArgs{..} = do
  events <- readTraceFile taTraceFile
  let lastEvents = take taLast (reverse events)
      output = if taPretty then AP.encodePretty lastEvents else A.encode lastEvents
  BSL.putStr output

handleExport :: ExportArgs -> IO ()
handleExport ExportArgs{..} = do
  dirExists <- doesDirectoryExist eaPortalDir
  if not dirExists
    then do
      TIO.hPutStrLn stderr ("Portal directory not found: " <> T.pack eaPortalDir)
      exitFailure
    else do
      let traceFile = eaPortalDir </> "trace.ndjson"
      traceExists <- doesFileExist traceFile
      if not traceExists
        then do
          TIO.hPutStrLn stderr ("Trace file not found: " <> T.pack traceFile)
          exitFailure
        else do
          let portalId = fromMaybe (takeBaseName eaPortalDir) eaPortalId
              opts = ExportOptions
                { eoPortalId = T.pack portalId
                , eoOutputFile = eaOutputFile
                , eoIncludeDiagrams = not eaNoDiagrams
                , eoIncludePerceptron = not eaNoPerceptron
                , eoCompress = not eaNoCompress
                , eoNotes = fmap T.pack eaNotes
                , eoTags = map T.pack eaTags
                }
          bundle <- createExportBundle opts eaPortalDir
          writeExportBundle opts bundle
          when (eoCompress opts) $ do
            result <- verifyExportBundle eaOutputFile
            case result of
              Left err -> do
                TIO.hPutStrLn stderr ("Bundle verification failed: " <> T.pack err)
                exitFailure
              Right _ -> pure ()
          exitSuccess

handleVersion :: IO ()
handleVersion = do
  putStrLn ("ulp-core " ++ showVersion version)
  putStrLn "Universal Life Protocol Core Invariant Kernel"
  exitSuccess
