{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}

module ULP.Core.Checkpoint
  ( Checkpoint(..)
  , CheckpointEvent(..)
  , computeStateHash
  , checkpointFromState
  , createCheckpointEvent
  , decodeCheckpointPayload
  , validateCheckpoint
  ) where

import qualified Data.Aeson as A
import qualified Data.ByteString as BS
import qualified Data.ByteString.Base64 as B64
import qualified Data.ByteString.Char8 as BSC
import qualified Data.Text as T
import qualified Data.ByteString.Lazy as BSL
import qualified Data.ByteString.Char8 as BSC8
import Data.Time (UTCTime)
import Data.Word (Word64)

import qualified ULP.Core.Types as Types
import ULP.Core.Types
  ( Event(..)
  , Hash(..)
  , Mode(..)
  , State(..)
  )
import ULP.Core.Hash (sha256, hashToB64)
import ULP.Core.Event (createEvent)

-- | Checkpoint data structure.
data Checkpoint = Checkpoint
  { cpSequence :: !Word64
  , cpStateHash :: !Hash
  , cpEventCount :: !Word64
  , cpMode :: !Mode
  , cpErrors :: !Bool
  } deriving (Eq, Show)

instance A.ToJSON Checkpoint where
  toJSON Checkpoint{..} = A.object
    [ "sequence" A..= cpSequence
    , "state_hash" A..= cpStateHash
    , "event_count" A..= cpEventCount
    , "mode" A..= show cpMode
    , "errors" A..= cpErrors
    ]

instance A.FromJSON Checkpoint where
  parseJSON = A.withObject "Checkpoint" $ \v -> do
    modeText <- v A..: "mode"
    mode <- case (modeText :: T.Text) of
      "Normal" -> pure Normal
      "Sabbath" -> pure Sabbath
      _ -> fail "Invalid mode"
    Checkpoint
      <$> v A..: "sequence"
      <*> v A..: "state_hash"
      <*> v A..: "event_count"
      <*> pure mode
      <*> v A..: "errors"

-- | Checkpoint event payload.
data CheckpointEvent = CheckpointEvent
  { cpeCheckpoint :: !Checkpoint
  , cpeNote :: !(Maybe T.Text)
  , cpeTags :: ![T.Text]
  } deriving (Eq, Show)

instance A.ToJSON CheckpointEvent where
  toJSON CheckpointEvent{..} = A.object
    [ "checkpoint" A..= cpeCheckpoint
    , "note" A..= cpeNote
    , "tags" A..= cpeTags
    ]

instance A.FromJSON CheckpointEvent where
  parseJSON = A.withObject "CheckpointEvent" $ \v ->
    CheckpointEvent
      <$> v A..: "checkpoint"
      <*> v A..:? "note"
      <*> v A..:? "tags" A..!= []

-- | Compute deterministic hash of state.
computeStateHash :: State -> Hash
computeStateHash State{..} = sha256 $ BS.concat
  [ "ULP_STATE_V1"
  , BSC.pack (show stCount)
  , BSC.pack (show stLastSeq)
  , modeBytes stMode
  , hashToB64 stLastHash
  ]
  where
    modeBytes Normal = "N"
    modeBytes Sabbath = "S"

-- | Create a checkpoint from current state.
checkpointFromState :: Word64 -> State -> Bool -> Checkpoint
checkpointFromState seqNo state hasErrors = Checkpoint
  { cpSequence = seqNo
  , cpStateHash = computeStateHash state
  , cpEventCount = stCount state
  , cpMode = stMode state
  , cpErrors = hasErrors
  }

-- | Create a checkpoint event for the trace.
createCheckpointEvent
  :: UTCTime
  -> Word64
  -> State
  -> Bool
  -> T.Text
  -> Maybe T.Text
  -> Hash
  -> Event
createCheckpointEvent time seqNo state hasErrors actor note prevHash =
  let checkpoint = checkpointFromState seqNo state hasErrors
      payload = CheckpointEvent
        { cpeCheckpoint = checkpoint
        , cpeNote = note
        , cpeTags = ["system", "checkpoint"]
        }
      payloadB64 = base64EncodeUnpadded (BSL.toStrict (A.encode payload))
  in createEvent (seqNo + 1) time Types.Checkpoint actor payloadB64 prevHash

-- | Decode checkpoint payload from base64.
decodeCheckpointPayload :: BS.ByteString -> Either T.Text CheckpointEvent
decodeCheckpointPayload b64 =
  case B64.decode (addPadding b64) of
    Left err -> Left (T.pack err)
    Right bytes ->
      case A.eitherDecodeStrict bytes of
        Left err -> Left (T.pack err)
        Right payload -> Right payload

-- | Validate that a checkpoint event matches computed state.
validateCheckpoint :: Event -> State -> Bool -> Either T.Text ()
validateCheckpoint event state hasErrors =
  case evType event of
    Types.Checkpoint -> do
      payload <- decodeCheckpointPayload (evPayloadB64 event)
      let expected = checkpointFromState (evSeq event - 1) state hasErrors
      if cpeCheckpoint payload == expected
        then Right ()
        else Left "Checkpoint does not match computed state"
    _ -> Left "Not a checkpoint event"

base64EncodeUnpadded :: BS.ByteString -> BS.ByteString
base64EncodeUnpadded = trimPadding . B64.encode

trimPadding :: BS.ByteString -> BS.ByteString
trimPadding = BSC8.takeWhile (/= '=')

addPadding :: BS.ByteString -> BS.ByteString
addPadding bs =
  let len = BS.length bs
      rem4 = len `mod` 4
      padLen = if rem4 == 0 then 0 else 4 - rem4
  in bs <> BS.replicate padLen (fromIntegral (fromEnum '='))
