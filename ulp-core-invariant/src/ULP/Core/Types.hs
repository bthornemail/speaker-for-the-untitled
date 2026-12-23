{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}

module ULP.Core.Types
  ( Hash(..)
  , Mode(..)
  , EventType(..)
  , Event(..)
  , State(..)
  , ValidationError(..)
  ) where

import Data.Aeson (FromJSON(..), ToJSON(..), Value(..), withText, withObject, (.:), (.=), object)
import Data.ByteString (ByteString)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Word (Word64)
import GHC.Generics (Generic)

import qualified Data.ByteString.Base16 as B16

-- | Cryptographic hash (SHA-256).
newtype Hash = Hash ByteString
  deriving (Eq, Ord, Show, Generic)

instance ToJSON Hash where
  toJSON (Hash bs) = String ("sha256:" <> TE.decodeUtf8 (B16.encode bs))

instance FromJSON Hash where
  parseJSON = withText "Hash" $ \txt ->
    case T.stripPrefix "sha256:" txt of
      Nothing -> fail "Invalid hash encoding"
      Just hexText ->
        case B16.decode (TE.encodeUtf8 hexText) of
          Left _ -> fail "Invalid hash encoding"
          Right raw -> pure (Hash raw)

-- | Kernel operational mode.
data Mode = Normal | Sabbath
  deriving (Eq, Show, Read, Enum, Bounded, Generic, ToJSON, FromJSON)

-- | Event type enumeration (kernel gates on these).
data EventType
  = Utterance
  | Attestation
  | AttestationSuspended
  | AttestationResumed
  | Ceremony
  | Checkpoint
  deriving (Eq, Show, Read, Enum, Bounded, Generic)

instance ToJSON EventType where
  toJSON = String . T.pack . show

instance FromJSON EventType where
  parseJSON = withText "EventType" $ \txt ->
    case reads (T.unpack txt) of
      [(v, "")] -> pure v
      _ -> fail "Invalid event type"

-- | Core event structure (trace line).
data Event = Event
  { evVersion :: !Int
  , evSeq :: !Word64
  , evTime :: !Text
  , evType :: !EventType
  , evActor :: !Text
  , evPayloadB64 :: !ByteString
  , evPrevHash :: !Hash
  , evHash :: !Hash
  } deriving (Eq, Show, Generic)

instance ToJSON Event where
  toJSON Event{..} = object
    [ "v" .= evVersion
    , "seq" .= evSeq
    , "time" .= evTime
    , "type" .= evType
    , "actor" .= evActor
    , "payload_b64" .= TE.decodeUtf8 evPayloadB64
    , "prev" .= evPrevHash
    , "hash" .= evHash
    ]

instance FromJSON Event where
  parseJSON = withObject "Event" $ \v -> do
    payloadText <- v .: "payload_b64"
    let payloadBytes = TE.encodeUtf8 payloadText
    Event
      <$> v .: "v"
      <*> v .: "seq"
      <*> v .: "time"
      <*> v .: "type"
      <*> v .: "actor"
      <*> pure payloadBytes
      <*> v .: "prev"
      <*> v .: "hash"

-- | Kernel state (minimal).
data State = State
  { stMode :: !Mode
  , stCount :: !Word64
  , stLastHash :: !Hash
  , stLastSeq :: !Word64
  } deriving (Eq, Show, Generic, ToJSON, FromJSON)

-- | Validation errors.
data ValidationError
  = HashMismatch !Word64
  | ChainBroken !Word64
  | SabbathViolation !Word64
  | InvalidModeTransition !Word64
  | DuplicateSeq !Word64
  | MissingSeq !Word64
  | InvalidVersion !Word64
  deriving (Eq, Show, Generic)

instance ToJSON ValidationError where
  toJSON err = case err of
    HashMismatch seqNo -> object ["type" .= String "HashMismatch", "seq" .= seqNo]
    ChainBroken seqNo -> object ["type" .= String "ChainBroken", "seq" .= seqNo]
    SabbathViolation seqNo -> object ["type" .= String "SabbathViolation", "seq" .= seqNo]
    InvalidModeTransition seqNo -> object ["type" .= String "InvalidModeTransition", "seq" .= seqNo]
    DuplicateSeq seqNo -> object ["type" .= String "DuplicateSeq", "seq" .= seqNo]
    MissingSeq seqNo -> object ["type" .= String "MissingSeq", "seq" .= seqNo]
    InvalidVersion seqNo -> object ["type" .= String "InvalidVersion", "seq" .= seqNo]

instance FromJSON ValidationError where
  parseJSON = withObject "ValidationError" $ \v -> do
    tag <- v .: "type"
    seqNo <- v .: "seq"
    case (tag :: Text) of
      "HashMismatch" -> pure (HashMismatch seqNo)
      "ChainBroken" -> pure (ChainBroken seqNo)
      "SabbathViolation" -> pure (SabbathViolation seqNo)
      "InvalidModeTransition" -> pure (InvalidModeTransition seqNo)
      "DuplicateSeq" -> pure (DuplicateSeq seqNo)
      "MissingSeq" -> pure (MissingSeq seqNo)
      "InvalidVersion" -> pure (InvalidVersion seqNo)
      _ -> fail "Unknown validation error"
