{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}

module ULP.Core.Canonical
  ( canonicalEventBytes
  ) where

import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as BB
import qualified Data.ByteString.Lazy as BSL
import qualified Data.Text.Encoding as TE

import ULP.Core.Types (Event(..), EventType(..))
import ULP.Core.Hash (hashToB64)

-- | Canonical encoding for hash computation.
-- Order: version, seq, time, type, actor, payload_b64, prev_hash.
-- All strings UTF-8, stable across platforms.
canonicalEventBytes :: Event -> BS.ByteString
canonicalEventBytes Event{..} = BSL.toStrict $ BB.toLazyByteString $
  BB.word64BE (fromIntegral evVersion) <>
  BB.word64BE evSeq <>
  BB.byteString (TE.encodeUtf8 evTime) <>
  BB.byteString (eventTypeToBytes evType) <>
  BB.byteString (TE.encodeUtf8 evActor) <>
  BB.byteString evPayloadB64 <>
  BB.byteString (hashToB64 evPrevHash)

eventTypeToBytes :: EventType -> BS.ByteString
eventTypeToBytes = \case
  Utterance -> "Utterance"
  Attestation -> "Attestation"
  AttestationSuspended -> "AttestationSuspended"
  AttestationResumed -> "AttestationResumed"
  Ceremony -> "Ceremony"
  Checkpoint -> "Checkpoint"
