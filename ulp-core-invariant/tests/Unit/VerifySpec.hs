{-# LANGUAGE OverloadedStrings #-}

module Unit.VerifySpec (spec) where

import Test.Hspec

import ULP.Core.Verify (verifyTraceFile, defaultOptions, VerificationReport(..))

spec :: Spec
spec = do
  describe "Verify" $ do
    it "accepts minimal trace" $ do
      report <- verifyTraceFile defaultOptions "tests/golden/traces/minimal.ndjson"
      vrValid report `shouldBe` True
    it "flags sabbath gap" $ do
      report <- verifyTraceFile defaultOptions "tests/golden/traces/sabbath_gap.ndjson"
      vrValid report `shouldBe` False
