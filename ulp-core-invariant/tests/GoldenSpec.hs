{-# LANGUAGE OverloadedStrings #-}

module GoldenSpec (spec) where

import Test.Hspec
import qualified Data.Aeson as A
import qualified Data.ByteString.Lazy as BSL
import System.Directory (listDirectory)
import System.FilePath ((</>), takeBaseName)
import Data.List (isSuffixOf)

import ULP.Core.Verify (verifyTraceFile, defaultOptions, VerificationOptions(..))

spec :: Spec
spec = do
  describe "Golden traces" $ do
    traces <- runIO $ listDirectory "tests/golden/traces"
    let ndjsonFiles = filter (isSuffixOf ".ndjson") traces
    mapM_ runGolden ndjsonFiles

runGolden :: FilePath -> Spec
runGolden traceFile = it traceFile $ do
  let base = takeBaseName traceFile
      expectedFile = "tests/golden/expected" </> base ++ ".report.json"
      opts = case base of
        "with_checkpoints" -> defaultOptions { voCheckpointInterval = Just 2 }
        _ -> defaultOptions
  report <- verifyTraceFile opts ("tests/golden/traces" </> traceFile)
  expected <- BSL.readFile expectedFile
  case (A.eitherDecode expected :: Either String A.Value) of
    Right expectedVal -> A.toJSON report `shouldBe` expectedVal
    Left err -> expectationFailure err
