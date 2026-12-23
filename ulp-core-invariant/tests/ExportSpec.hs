{-# LANGUAGE OverloadedStrings #-}

module ExportSpec (spec) where

import Test.Hspec
import System.Directory (doesFileExist, removeFile)

import ULP.IO.Export

spec :: Spec
spec = do
  describe "Export bundle" $ do
    it "creates a bundle and verifies it" $ do
      let portalDir = "examples/demo_export_layout"
          output = "tests/tmp_export_bundle.tar.gz"
          opts = (defaultExportOptions "demo-portal" output)
      bundle <- createExportBundle opts portalDir
      emVersion (ebManifest bundle) `shouldBe` 1
      emPortalId (ebManifest bundle) `shouldBe` "demo-portal"
      writeExportBundle opts bundle
      exists <- doesFileExist output
      exists `shouldBe` True
      result <- verifyExportBundle output
      result `shouldSatisfy` isRight
      removeFile output

isRight :: Either a b -> Bool
isRight (Right _) = True
isRight _ = False
