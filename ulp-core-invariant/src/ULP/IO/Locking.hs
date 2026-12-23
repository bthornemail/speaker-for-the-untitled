module ULP.IO.Locking
  ( withExclusiveLock
  , lockPath
  ) where

import System.FileLock (withFileLock, SharedExclusive(Exclusive))
import System.FilePath ((<.>))

-- | Lock file path derived from a target file.
lockPath :: FilePath -> FilePath
lockPath path = path <.> "lock"

-- | Acquire an exclusive lock while running the action.
withExclusiveLock :: FilePath -> IO a -> IO a
withExclusiveLock path action =
  withFileLock (lockPath path) Exclusive (\_ -> action)
