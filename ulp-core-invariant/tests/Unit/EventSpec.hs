{-# LANGUAGE OverloadedStrings #-}

module Unit.EventSpec (spec) where

import Test.Hspec
import Data.Time (UTCTime)
import Data.Time.Format (defaultTimeLocale, parseTimeOrError)

import ULP.Core.Event
import ULP.Core.Types
import ULP.Core.Hash (sha256)

spec :: Spec
spec = do
  describe "Event validation" $ do
    it "accepts valid event" $ do
      let time = parseTimeOrError True defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" "2026-01-24T00:00:00Z" :: UTCTime
          ev = createEvent 1 time Utterance "actor" "" (sha256 "")
      validateEvent ev `shouldBe` Nothing
    it "rejects hash mismatch" $ do
      let time = parseTimeOrError True defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" "2026-01-24T00:00:00Z" :: UTCTime
          ev = createEvent 1 time Utterance "actor" "" (sha256 "")
          bad = ev { evHash = sha256 "bad" }
      validateEvent bad `shouldBe` Just (HashMismatch 1)
    it "detects missing sequence" $ do
      let time = parseTimeOrError True defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" "2026-01-24T00:00:00Z" :: UTCTime
          ev1 = createEvent 1 time Utterance "actor" "" (sha256 "")
          ev3 = createEvent 3 time Utterance "actor" "" (evHash ev1)
      validateEventChain [ev1, ev3] `shouldContain` [MissingSeq 3]
