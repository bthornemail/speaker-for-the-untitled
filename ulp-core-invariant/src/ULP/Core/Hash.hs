{-# LANGUAGE OverloadedStrings #-}

module ULP.Core.Hash
  ( sha256
  , hashToHex
  , hexToHash
  , hashToB64
  , b64ToHash
  , encodeHashText
  , decodeHashText
  ) where

import Crypto.Hash (Digest, SHA256, hash)
import qualified Data.ByteArray as BA
import qualified Data.ByteString as BS
import qualified Data.ByteString.Base16 as B16
import qualified Data.ByteString.Base64 as B64
import qualified Data.ByteString.Char8 as BSC
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE

import ULP.Core.Types (Hash(..))

-- | Compute SHA-256 hash.
sha256 :: BS.ByteString -> Hash
sha256 bs = Hash (BA.convert (hash bs :: Digest SHA256))

-- | Convert hash to lowercase hex bytes.
hashToHex :: Hash -> BS.ByteString
hashToHex (Hash bs) = B16.encode bs

-- | Parse hex bytes to hash.
hexToHash :: BS.ByteString -> Maybe Hash
hexToHash bs = case B16.decode bs of
  Left _ -> Nothing
  Right raw -> Just (Hash raw)

-- | Convert hash to base64 (URL-safe, no padding).
hashToB64 :: Hash -> BS.ByteString
hashToB64 (Hash bs) = trimPadding (B64.encode bs)

-- | Parse base64 to hash.
b64ToHash :: BS.ByteString -> Maybe Hash
b64ToHash bs = case B64.decode (addPadding bs) of
  Left _ -> Nothing
  Right raw -> Just (Hash raw)

-- | Encode hash as "sha256:..." text.
encodeHashText :: Hash -> T.Text
encodeHashText h = "sha256:" <> TE.decodeUtf8 (hashToHex h)

-- | Decode "sha256:..." text to a hash.
decodeHashText :: T.Text -> Maybe Hash
decodeHashText txt = do
  hexText <- T.stripPrefix "sha256:" txt
  hexToHash (TE.encodeUtf8 hexText)

trimPadding :: BS.ByteString -> BS.ByteString
trimPadding = BSC.takeWhile (/= '=')

addPadding :: BS.ByteString -> BS.ByteString
addPadding bs =
  let len = BS.length bs
      rem4 = len `mod` 4
      padLen = if rem4 == 0 then 0 else 4 - rem4
  in bs <> BS.replicate padLen (fromIntegral (fromEnum '='))
