{-# LANGUAGE OverloadedStrings #-}

module Unit.ReducerSpec (spec) where

import Test.Hspec
import Data.Time (UTCTime)
import Data.Time.Format (defaultTimeLocale, parseTimeOrError)

import ULP.Core.Event (createEvent)
import ULP.Core.Hash (sha256)
import ULP.Core.Reducer (initialState, step)
import ULP.Core.Types

spec :: Spec
spec = do
  describe "Reducer" $ do
    it "advances state on valid events" $ do
      let time = parseTimeOrError True defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" "2026-01-24T00:00:00Z" :: UTCTime
          ev1 = createEvent 1 time Utterance "actor" "" (sha256 "")
      step initialState ev1 `shouldSatisfy` isRight
    it "detects Sabbath violations" $ do
      let time = parseTimeOrError True defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" "2026-01-24T00:00:00Z" :: UTCTime
          ev1 = createEvent 1 time AttestationSuspended "system" "" (sha256 "")
          ev2 = createEvent 2 time Attestation "perceptron" "" (evHash ev1)
      case step initialState ev1 of
        Left err -> expectationFailure (show err)
        Right st1 -> step st1 ev2 `shouldBe` Left (SabbathViolation 2)

isRight :: Either a b -> Bool
isRight (Right _) = True
isRight _ = False
