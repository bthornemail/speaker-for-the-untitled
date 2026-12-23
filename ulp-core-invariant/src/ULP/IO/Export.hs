{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}

module ULP.IO.Export
  ( ExportBundle(..)
  , ExportManifest(..)
  , ExportOptions(..)
  , createExportBundle
  , writeExportBundle
  , readExportBundle
  , verifyExportBundle
  , defaultExportOptions
  ) where

import qualified Codec.Archive.Tar as Tar
import qualified Codec.Archive.Tar.Entry as TarEntry
import qualified Codec.Compression.GZip as GZip
import qualified Data.Aeson as A
import qualified Data.Aeson.Encode.Pretty as AP
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BSL
import qualified Data.Map.Strict as Map
import qualified Data.Text as T
import Data.Maybe (catMaybes)
import Data.Time (getCurrentTime, defaultTimeLocale, formatTime)
import System.Directory
  ( createDirectoryIfMissing
  , doesDirectoryExist
  , doesFileExist
  , listDirectory
  )
import System.FilePath ((</>))

import ULP.Core.Hash (sha256, encodeHashText)
import ULP.Core.Types (Event)
import ULP.IO.TraceFile (readTraceFile)

-- | Export bundle structure.
data ExportBundle = ExportBundle
  { ebManifest :: ExportManifest
  , ebTrace :: [Event]
  , ebConfig :: Maybe A.Value
  , ebDiagrams :: Map.Map FilePath BS.ByteString
  , ebPerceptron :: Map.Map FilePath BS.ByteString
  , ebMetadata :: Map.Map T.Text A.Value
  } deriving (Eq, Show)

-- | Export manifest.
data ExportManifest = ExportManifest
  { emVersion :: !Int
  , emPortalId :: !T.Text
  , emCreatedAt :: !T.Text
  , emTraceHash :: !T.Text
  , emTraceEvents :: !Int
  , emFileHashes :: !(Map.Map FilePath T.Text)
  , emExporter :: !T.Text
  , emNotes :: !(Maybe T.Text)
  , emTags :: ![T.Text]
  } deriving (Eq, Show)

instance A.ToJSON ExportManifest where
  toJSON ExportManifest{..} = A.object
    [ "version" A..= emVersion
    , "portal_id" A..= emPortalId
    , "created_at" A..= emCreatedAt
    , "trace_hash" A..= emTraceHash
    , "trace_events" A..= emTraceEvents
    , "file_hashes" A..= emFileHashes
    , "exporter" A..= emExporter
    , "notes" A..= emNotes
    , "tags" A..= emTags
    ]

instance A.FromJSON ExportManifest where
  parseJSON = A.withObject "ExportManifest" $ \v ->
    ExportManifest
      <$> v A..: "version"
      <*> v A..: "portal_id"
      <*> v A..: "created_at"
      <*> v A..: "trace_hash"
      <*> v A..: "trace_events"
      <*> v A..: "file_hashes"
      <*> v A..: "exporter"
      <*> v A..:? "notes"
      <*> v A..:? "tags" A..!= []

-- | Export options.
data ExportOptions = ExportOptions
  { eoPortalId :: !T.Text
  , eoOutputFile :: !FilePath
  , eoIncludeDiagrams :: !Bool
  , eoIncludePerceptron :: !Bool
  , eoCompress :: !Bool
  , eoNotes :: !(Maybe T.Text)
  , eoTags :: ![T.Text]
  } deriving (Eq, Show)

defaultExportOptions :: T.Text -> FilePath -> ExportOptions
defaultExportOptions portalId outputFile = ExportOptions
  { eoPortalId = portalId
  , eoOutputFile = outputFile
  , eoIncludeDiagrams = True
  , eoIncludePerceptron = True
  , eoCompress = True
  , eoNotes = Nothing
  , eoTags = ["export", "bundle"]
  }

-- | Create export bundle from portal directory.
createExportBundle :: ExportOptions -> FilePath -> IO ExportBundle
createExportBundle ExportOptions{..} portalDir = do
  let tracePath = portalDir </> "trace.ndjson"
  traceEvents <- readTraceFile tracePath
  let traceBytes = BSL.toStrict (encodeTrace traceEvents)

  config <- readConfigFile (portalDir </> "config.json")

  diagrams <- if eoIncludeDiagrams
    then readDirectoryFiles (portalDir </> "diagrams")
    else pure Map.empty

  perceptron <- if eoIncludePerceptron
    then readDirectoryFiles (portalDir </> "perceptron")
    else pure Map.empty

  now <- getCurrentTime
  let timestamp = T.pack $ formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" now
      traceHash = hashText traceBytes
      fileHashes = computeFileHashes traceBytes config diagrams perceptron
      manifest = ExportManifest
        { emVersion = 1
        , emPortalId = eoPortalId
        , emCreatedAt = timestamp
        , emTraceHash = traceHash
        , emTraceEvents = length traceEvents
        , emFileHashes = fileHashes
        , emExporter = "ulp-core-export"
        , emNotes = eoNotes
        , emTags = eoTags
        }

  pure ExportBundle
    { ebManifest = manifest
    , ebTrace = traceEvents
    , ebConfig = config
    , ebDiagrams = diagrams
    , ebPerceptron = perceptron
    , ebMetadata = Map.empty
    }

-- | Write export bundle to file (tar.gz or directory).
writeExportBundle :: ExportOptions -> ExportBundle -> IO ()
writeExportBundle ExportOptions{..} bundle =
  if eoCompress
    then writeTarGz eoOutputFile bundle
    else writeDirectory eoOutputFile bundle

-- | Read export bundle from file or directory.
readExportBundle :: FilePath -> IO (Either String ExportBundle)
readExportBundle path = do
  isDir <- doesDirectoryExist path
  if isDir
    then readDirectoryBundle path
    else readTarGzBundle path

-- | Verify export bundle integrity.
verifyExportBundle :: FilePath -> IO (Either String ExportManifest)
verifyExportBundle path = do
  result <- readExportBundle path
  case result of
    Left err -> pure (Left err)
    Right ExportBundle{..} -> do
      let computed = computeFileHashesFromBundle ebTrace ebConfig ebDiagrams ebPerceptron
      if computed == emFileHashes ebManifest
        then pure (Right ebManifest)
        else pure (Left "File hash mismatch in bundle")

hashText :: BS.ByteString -> T.Text
hashText bs = encodeHashText (sha256 bs)

computeFileHashes
  :: BS.ByteString
  -> Maybe A.Value
  -> Map.Map FilePath BS.ByteString
  -> Map.Map FilePath BS.ByteString
  -> Map.Map FilePath T.Text
computeFileHashes traceBytes config diagrams perceptron =
  Map.unions
    [ Map.singleton "trace.ndjson" (hashText traceBytes)
    , maybe Map.empty (\cfg -> Map.singleton "config.json" (hashText (BSL.toStrict (A.encode cfg)))) config
    , Map.mapKeys ("diagrams/" ++) (Map.map hashText diagrams)
    , Map.mapKeys ("perceptron/" ++) (Map.map hashText perceptron)
    ]

computeFileHashesFromBundle
  :: [Event]
  -> Maybe A.Value
  -> Map.Map FilePath BS.ByteString
  -> Map.Map FilePath BS.ByteString
  -> Map.Map FilePath T.Text
computeFileHashesFromBundle traceEvents config diagrams perceptron =
  let traceBytes = BSL.toStrict (BSL.intercalate "\n" (map A.encode traceEvents) <> "\n")
  in computeFileHashes traceBytes config diagrams perceptron

readConfigFile :: FilePath -> IO (Maybe A.Value)
readConfigFile path = do
  exists <- doesFileExist path
  if not exists
    then pure Nothing
    else do
      content <- BSL.readFile path
      case A.eitherDecode content of
        Left _ -> pure Nothing
        Right cfg -> pure (Just cfg)

readDirectoryFiles :: FilePath -> IO (Map.Map FilePath BS.ByteString)
readDirectoryFiles dir = do
  exists <- doesDirectoryExist dir
  if not exists
    then pure Map.empty
    else do
      files <- listDirectory dir
      pairs <- mapM (\name -> do
        let path = dir </> name
        bytes <- BS.readFile path
        pure (name, bytes)) files
      pure (Map.fromList pairs)

writeDirectory :: FilePath -> ExportBundle -> IO ()
writeDirectory baseDir ExportBundle{..} = do
  createDirectoryIfMissing True baseDir
  BSL.writeFile (baseDir </> "manifest.json") (AP.encodePretty ebManifest)
  writeTraceFile (baseDir </> "trace.ndjson") ebTrace
  case ebConfig of
    Just cfg -> BSL.writeFile (baseDir </> "config.json") (AP.encodePretty cfg)
    Nothing -> pure ()
  writeFiles (baseDir </> "diagrams") ebDiagrams
  writeFiles (baseDir </> "perceptron") ebPerceptron

writeFiles :: FilePath -> Map.Map FilePath BS.ByteString -> IO ()
writeFiles baseDir files =
  if Map.null files
    then pure ()
    else do
      createDirectoryIfMissing True baseDir
      mapM_ (\(name, bytes) -> BS.writeFile (baseDir </> name) bytes) (Map.toList files)

writeTraceFile :: FilePath -> [Event] -> IO ()
writeTraceFile path events = do
  let content = BSL.intercalate "\n" (map A.encode events)
  BSL.writeFile path (content <> if null events then "" else "\n")

writeTarGz :: FilePath -> ExportBundle -> IO ()
writeTarGz output ExportBundle{..} = do
  let entries = bundleEntries ebManifest ebTrace ebConfig ebDiagrams ebPerceptron
      tarData = Tar.write entries
      gzData = GZip.compress tarData
  BSL.writeFile output gzData

bundleEntries
  :: ExportManifest
  -> [Event]
  -> Maybe A.Value
  -> Map.Map FilePath BS.ByteString
  -> Map.Map FilePath BS.ByteString
  -> [Tar.Entry]
bundleEntries manifest trace cfg diagrams perceptron =
  let baseEntries =
        [ tarEntry "manifest.json" (AP.encodePretty manifest)
        , tarEntry "trace.ndjson" (encodeTrace trace)
        ]
      cfgEntry = case cfg of
        Just v -> [tarEntry "config.json" (AP.encodePretty v)]
        Nothing -> []
      diagramEntries = map (\(name, bytes) -> tarEntry ("diagrams/" ++ name) (BSL.fromStrict bytes)) (Map.toList diagrams)
      perceptronEntries = map (\(name, bytes) -> tarEntry ("perceptron/" ++ name) (BSL.fromStrict bytes)) (Map.toList perceptron)
  in baseEntries ++ cfgEntry ++ diagramEntries ++ perceptronEntries

encodeTrace :: [Event] -> BSL.ByteString
encodeTrace events =
  BSL.intercalate "\n" (map A.encode events) <> if null events then "" else "\n"

tarEntry :: FilePath -> BSL.ByteString -> Tar.Entry
tarEntry path content =
  case TarEntry.toTarPath False path of
    Left err -> error err
    Right tarPath -> TarEntry.fileEntry tarPath content

readTarGzBundle :: FilePath -> IO (Either String ExportBundle)
readTarGzBundle path = do
  content <- BSL.readFile path
  let tarData = GZip.decompress content
  readTarEntries (Tar.read tarData)

readTarEntries :: Tar.Entries Tar.FormatError -> IO (Either String ExportBundle)
readTarEntries entries =
  case Tar.foldEntries collect (Right Map.empty) (Left . show) entries of
    Left err -> pure (Left err)
    Right files -> buildBundleFromFiles files
  where
    collect entry acc =
      case acc of
        Left err -> Left err
        Right mp ->
          case TarEntry.entryContent entry of
            TarEntry.NormalFile bs _ -> Right (Map.insert (TarEntry.entryPath entry) (BSL.toStrict bs) mp)
            _ -> Right mp

readDirectoryBundle :: FilePath -> IO (Either String ExportBundle)
readDirectoryBundle baseDir = do
  let manifestPath = baseDir </> "manifest.json"
  exists <- doesFileExist manifestPath
  if not exists
    then pure (Left "manifest.json not found")
    else do
      files <- collectDirectoryFiles baseDir
      buildBundleFromFiles files

collectDirectoryFiles :: FilePath -> IO (Map.Map FilePath BS.ByteString)
collectDirectoryFiles baseDir = do
  let directFiles = ["manifest.json", "trace.ndjson", "config.json"]
  direct <- mapM (\name -> do
    let path = baseDir </> name
    exists <- doesFileExist path
    if exists
      then do
        bytes <- BS.readFile path
        pure (Just (name, bytes))
      else pure Nothing) directFiles
  diagrams <- collectSubdir (baseDir </> "diagrams") "diagrams/"
  perceptron <- collectSubdir (baseDir </> "perceptron") "perceptron/"
  let allPairs = concat [catMaybes direct, diagrams, perceptron]
  pure (Map.fromList allPairs)

collectSubdir :: FilePath -> FilePath -> IO [(FilePath, BS.ByteString)]
collectSubdir dir prefix = do
  exists <- doesDirectoryExist dir
  if not exists
    then pure []
    else do
      files <- listDirectory dir
      mapM (\name -> do
        bytes <- BS.readFile (dir </> name)
        pure (prefix ++ name, bytes)) files

buildBundleFromFiles :: Map.Map FilePath BS.ByteString -> IO (Either String ExportBundle)
buildBundleFromFiles files = do
  case Map.lookup "manifest.json" files of
    Nothing -> pure (Left "manifest.json missing")
    Just manifestBytes ->
      case A.eitherDecodeStrict manifestBytes of
        Left err -> pure (Left err)
        Right manifest -> do
          trace <- case Map.lookup "trace.ndjson" files of
            Nothing -> pure []
            Just traceBytes -> readTraceLines traceBytes
          config <- case Map.lookup "config.json" files of
            Nothing -> pure Nothing
            Just cfgBytes ->
              case A.eitherDecodeStrict cfgBytes of
                Left _ -> pure Nothing
                Right cfg -> pure (Just cfg)
          let diagrams = Map.mapKeys (dropPrefix "diagrams/") $ Map.filterWithKey (\k _ -> "diagrams/" `isPrefixOf` k) files
              perceptron = Map.mapKeys (dropPrefix "perceptron/") $ Map.filterWithKey (\k _ -> "perceptron/" `isPrefixOf` k) files
          pure (Right ExportBundle
            { ebManifest = manifest
            , ebTrace = trace
            , ebConfig = config
            , ebDiagrams = diagrams
            , ebPerceptron = perceptron
            , ebMetadata = Map.empty
            })
  where
    dropPrefix prefix path =
      case stripPrefix prefix path of
        Just rest -> rest
        Nothing -> path

readTraceLines :: BS.ByteString -> IO [Event]
readTraceLines bytes = do
  let ls = filter (not . BS.null) (BS.split 10 bytes)
  pure (map decodeLine ls)
  where
    decodeLine line =
      case A.eitherDecodeStrict line of
        Left err -> error ("Failed to parse trace line: " ++ err)
        Right event -> event

stripPrefix :: Eq a => [a] -> [a] -> Maybe [a]
stripPrefix [] xs = Just xs
stripPrefix _ [] = Nothing
stripPrefix (p:ps) (x:xs)
  | p == x = stripPrefix ps xs
  | otherwise = Nothing

isPrefixOf :: Eq a => [a] -> [a] -> Bool
isPrefixOf prefix xs = case stripPrefix prefix xs of
  Just _ -> True
  Nothing -> False
