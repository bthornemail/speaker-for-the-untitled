{-# LANGUAGE OverloadedStrings #-}

module Unit.HashSpec (spec) where

import Test.Hspec
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BSC

import ULP.Core.Hash
import ULP.Core.Types (Hash(..))

spec :: Spec
spec = do
  describe "Hash module" $ do
    it "computes SHA-256 hash" $ do
      let Hash raw = sha256 "foo"
      BS.length raw `shouldBe` 32
    it "converts hash to hex" $ do
      let h = sha256 "foo"
      hashToHex h `shouldBe` BSC.pack "2c26b46b68ffc68ff99b453c1d30413413422d706483bfa0f98a5e886266e7ae"
    it "round-trips hex" $ do
      let h = sha256 "foo"
      hexToHash (hashToHex h) `shouldBe` Just h
