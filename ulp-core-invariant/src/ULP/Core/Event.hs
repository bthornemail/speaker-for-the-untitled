{-# LANGUAGE RecordWildCards #-}
{-# LANGUAGE OverloadedStrings #-}

module ULP.Core.Event
  ( createEvent
  , computeEventHash
  , validateEvent
  , validateEventChain
  , parseEventLine
  ) where

import qualified Data.Aeson as A
import qualified Data.ByteString as BS
import qualified Data.Text as T
import Data.Time (UTCTime, formatTime, defaultTimeLocale)
import Data.Word (Word64)

import ULP.Core.Types
  ( Event(..)
  , EventType(..)
  , Hash(..)
  , ValidationError(..)
  )
import ULP.Core.Hash (sha256)
import ULP.Core.Canonical (canonicalEventBytes)

-- | Create a new event (for trace writing tools).
createEvent
  :: Word64
  -> UTCTime
  -> EventType
  -> T.Text
  -> BS.ByteString
  -> Hash
  -> Event
createEvent seqNo timeStamp evType actor payloadB64 prevHash =
  let timeStr = T.pack $ formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" timeStamp
      baseEvent = Event
        { evVersion = 1
        , evSeq = seqNo
        , evTime = timeStr
        , evType = evType
        , evActor = actor
        , evPayloadB64 = payloadB64
        , evPrevHash = prevHash
        , evHash = Hash BS.empty
        }
      computedHash = computeEventHash baseEvent
  in baseEvent { evHash = computedHash }

-- | Compute hash of an event (excluding the hash field itself).
computeEventHash :: Event -> Hash
computeEventHash event = sha256 (canonicalEventBytes event)

-- | Validate a single event's internal consistency.
validateEvent :: Event -> Maybe ValidationError
validateEvent event@Event{..}
  | evVersion /= 1 = Just (InvalidVersion evSeq)
  | evHash /= computeEventHash event = Just (HashMismatch evSeq)
  | otherwise = Nothing

-- | Validate entire chain of events in order.
validateEventChain :: [Event] -> [ValidationError]
validateEventChain = go Nothing []
  where
    go _ errs [] = reverse errs
    go Nothing errs (e:es) =
      let errs' = maybe errs (: errs) (validateEvent e)
      in go (Just e) errs' es
    go (Just prev) errs (e:es) =
      let errs' = foldr (:) errs (concat
            [ maybe [] (: []) (validateEvent e)
            , case compare (evSeq e) (evSeq prev + 1) of
                EQ -> []
                GT -> [MissingSeq (evSeq e)]
                LT -> [DuplicateSeq (evSeq e)]
            , if evPrevHash e == evHash prev
                then []
                else [ChainBroken (evSeq e)]
            ])
      in go (Just e) errs' es

-- | Parse an event from an NDJSON line.
parseEventLine :: BS.ByteString -> Either String Event
parseEventLine = A.eitherDecodeStrict
