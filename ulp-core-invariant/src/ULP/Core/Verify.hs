{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}

module ULP.Core.Verify
  ( VerificationReport(..)
  , ModeSegment(..)
  , VerificationOptions(..)
  , defaultOptions
  , verifyTrace
  , verifyTraceFile
  , produceReport
  ) where

import qualified Data.Aeson as A
import qualified Data.Aeson.Encode.Pretty as AP
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BSL
import qualified Data.Text as T
import Data.List (foldl')
import Data.Maybe (listToMaybe)
import Data.Word (Word64)

import qualified ULP.Core.Types as Types
import ULP.Core.Types
  ( Event(..)
  , Mode(..)
  , State(..)
  , ValidationError(..)
  )
import ULP.Core.Event (validateEventChain, parseEventLine)
import ULP.Core.Reducer (initialState, step)
import ULP.Core.Checkpoint (Checkpoint(..), computeStateHash)
import ULP.Core.Hash (encodeHashText)

-- | Verification report structure.
data VerificationReport = VerificationReport
  { vrValid :: !Bool
  , vrEventsProcessed :: !Word64
  , vrFirstError :: !(Maybe ValidationError)
  , vrAllErrors :: ![ValidationError]
  , vrModeSegments :: ![ModeSegment]
  , vrViolations :: ![ValidationError]
  , vrChainHead :: !(Maybe T.Text)
  , vrCheckpoints :: ![Checkpoint]
  , vrMetadata :: !A.Value
  } deriving (Eq, Show)

instance A.ToJSON VerificationReport where
  toJSON VerificationReport{..} = A.object
    [ "valid" A..= vrValid
    , "events_processed" A..= vrEventsProcessed
    , "first_error" A..= vrFirstError
    , "all_errors" A..= vrAllErrors
    , "mode_segments" A..= vrModeSegments
    , "violations" A..= vrViolations
    , "chain_head" A..= vrChainHead
    , "checkpoints" A..= vrCheckpoints
    , "metadata" A..= vrMetadata
    ]

-- | Continuous segment of the same mode.
data ModeSegment = ModeSegment
  { msStart :: !Word64
  , msEnd :: !Word64
  , msMode :: !Mode
  } deriving (Eq, Show)

instance A.ToJSON ModeSegment where
  toJSON ModeSegment{..} = A.object
    [ "start" A..= msStart
    , "end" A..= msEnd
    , "mode" A..= show msMode
    ]

-- | Verification options.
data VerificationOptions = VerificationOptions
  { voCheckpointInterval :: !(Maybe Word64)
  , voStopOnFirstError :: !Bool
  , voStrictSequence :: !Bool
  } deriving (Eq, Show)

defaultOptions :: VerificationOptions
defaultOptions = VerificationOptions
  { voCheckpointInterval = Nothing
  , voStopOnFirstError = False
  , voStrictSequence = True
  }

-- | Full trace verification.
verifyTrace :: VerificationOptions -> [Event] -> VerificationReport
verifyTrace opts events =
  let basicErrors = validateEventChain events
      (_finalState, transitionErrors) = foldEventsWithStop opts events
      sabbathViolations = filter isSabbathViolation transitionErrors
      segments = computeModeSegments events
      checkpoints = case voCheckpointInterval opts of
        Just interval -> computeCheckpoints interval events
        Nothing -> []
      chainHead = case reverse events of
        [] -> Nothing
        (e:_) -> Just (encodeHashText (evHash e))
      allErrors = basicErrors ++ transitionErrors
      isValid = null allErrors
  in VerificationReport
    { vrValid = isValid
    , vrEventsProcessed = fromIntegral (length events)
    , vrFirstError = listToMaybe allErrors
    , vrAllErrors = allErrors
    , vrModeSegments = segments
    , vrViolations = sabbathViolations
    , vrChainHead = chainHead
    , vrCheckpoints = checkpoints
    , vrMetadata = A.object []
    }
  where
    foldEventsWithStop VerificationOptions{..} =
      foldl' (applyStep voStopOnFirstError) (initialState, [])

    applyStep stopOnFirst (state, errs) event =
      case step state event of
        Left err ->
          if stopOnFirst
            then (state, errs ++ [err])
            else (state, errs ++ [err])
        Right newState -> (newState, errs)

-- | Compute mode segments from events.
computeModeSegments :: [Event] -> [ModeSegment]
computeModeSegments events =
  if null events
    then []
    else reverse (snd (foldl' go (initialState, []) events))
  where
    go (state, segs) event =
      let displayMode = case evType event of
            Types.AttestationResumed -> Normal
            _ -> stMode state
          seqNo = evSeq event
          segs' = case segs of
            [] -> [ModeSegment seqNo seqNo displayMode]
            (seg:rest) ->
              if msMode seg == displayMode
                then seg { msEnd = seqNo } : rest
                else ModeSegment seqNo seqNo displayMode : seg : rest
          nextState = case step state event of
            Left _ -> state
            Right s -> s
      in (nextState, segs')

-- | Compute checkpoints at intervals.
computeCheckpoints :: Word64 -> [Event] -> [Checkpoint]
computeCheckpoints interval events =
  let targets = [interval, interval * 2 .. fromIntegral (length events)]
  in map (checkpointAt events) targets

checkpointAt :: [Event] -> Word64 -> Checkpoint
checkpointAt events targetSeq =
  let prefix = takeWhile (\e -> evSeq e <= targetSeq) events
      (state, errors) = foldl' apply (initialState, []) prefix
      apply (s, errs) e =
        case step s e of
          Left err -> (s, errs ++ [err])
          Right s' -> (s', errs)
  in Checkpoint
      { cpSequence = targetSeq
      , cpStateHash = computeStateHash state
      , cpEventCount = fromIntegral (length prefix)
      , cpMode = stMode state
      , cpErrors = not (null errors)
      }

isSabbathViolation :: ValidationError -> Bool
isSabbathViolation (SabbathViolation _) = True
isSabbathViolation _ = False

-- | Verify trace from file.
verifyTraceFile :: VerificationOptions -> FilePath -> IO VerificationReport
verifyTraceFile opts filepath = do
  content <- BSL.readFile filepath
  let events = parseTraceContent content
  pure (verifyTrace opts events)

parseTraceContent :: BSL.ByteString -> [Event]
parseTraceContent content =
  let ls = filter (not . BSL.null) (BSL.split 10 content)
  in map decodeLine ls
  where
    decodeLine line =
      case parseEventLine (BSL.toStrict line) of
        Left err -> error ("Failed to parse trace line: " ++ err)
        Right event -> event

-- | Produce pretty JSON report.
produceReport :: VerificationReport -> BS.ByteString
produceReport = BSL.toStrict . AP.encodePretty
