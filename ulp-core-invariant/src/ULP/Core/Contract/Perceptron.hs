{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE DeriveAnyClass #-}

module ULP.Core.Contract.Perceptron
  ( PerceptronAttestation(..)
  ) where

import Data.Aeson (FromJSON, ToJSON)
import Data.Text (Text)
import GHC.Generics (Generic)

-- | Minimal perceptron attestation payload.
data PerceptronAttestation = PerceptronAttestation
  { paConfidence :: !Double
  , paPattern :: !Text
  } deriving (Eq, Show, Generic, ToJSON, FromJSON)
