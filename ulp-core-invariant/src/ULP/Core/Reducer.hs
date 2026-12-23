{-# LANGUAGE RecordWildCards #-}

module ULP.Core.Reducer
  ( initialState
  , step
  , foldEvents
  , getCurrentMode
  ) where

import qualified Data.ByteString as BS

import ULP.Core.Types
  ( Event(..)
  , State(..)
  , Mode(..)
  , ValidationError(..)
  , Hash(..)
  )
import ULP.Core.Contract.Sabbath (nextMode, validateSabbath)

-- | Initial kernel state.
initialState :: State
initialState = State
  { stMode = Normal
  , stCount = 0
  , stLastHash = Hash (BS.replicate 32 0)
  , stLastSeq = 0
  }

-- | Single step: process one event, update state.
step :: State -> Event -> Either ValidationError State
step state event@Event{..} = do
  case validateSabbath (stMode state) event of
    Just err -> Left err
    Nothing -> Right ()
  let newMode = nextMode (stMode state) evType
  Right $ State
    { stMode = newMode
    , stCount = stCount state + 1
    , stLastHash = evHash
    , stLastSeq = evSeq
    }

-- | Fold over events, collecting errors.
foldEvents :: [Event] -> (State, [ValidationError])
foldEvents = go initialState []
  where
    go state errs [] = (state, reverse errs)
    go state errs (e:es) =
      case step state e of
        Left err -> go state (err : errs) es
        Right newState -> go newState errs es

-- | Get current mode from state.
getCurrentMode :: State -> Mode
getCurrentMode = stMode
