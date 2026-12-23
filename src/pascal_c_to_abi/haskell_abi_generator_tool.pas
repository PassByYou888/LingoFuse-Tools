unit haskell_abi_generator_tool;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

interface

uses
  SysUtils, Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Status, Z.UnicodeMixedLib,
  Z.ListEngine, Z.Pascal_Func_Model, Z.Parsing, code_decl_to_abi_registry;

function GenerateABIServiceHaskellCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallHaskellCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABIServiceTestHaskellCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestHaskellCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABITestSetupHaskell(Model: TPascal_Func_Model): TPascalStringList;

implementation

type TArryFunctionStructure = array of TFunctionStructure;

function IsStringType(const T: TP_String): boolean;
begin Result := T.Same('string') or T.Same('ansistring') or T.Same('unicodestring') or T.Same('tpascalstring') or T.Same('tupascalstring') or T.Same('tp_string') or T.Same('pchar') or T.Same('pansichar') or T.Same('pwidechar'); end;
function IsBlobType(const T: TP_String): boolean;
begin Result := T.Same('tbytes') or T.Same('array of byte') or T.Same('cbytes'); end;
function IsFloatType(const T: TP_String): boolean;
begin Result := T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single'); end;
function IsSupportedType(const T: TP_String): boolean;
begin Result := T.Same('integer') or T.Same('longint') or T.Same('int64') or T.Same('cardinal') or T.Same('dword') or T.Same('longword') or T.Same('word') or T.Same('smallint') or T.Same('shortint') or T.Same('int8') or T.Same('byte') or T.Same('uint64') or T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single') or IsStringType(T) or IsBlobType(T); end;

function HsType(const T: TP_String): string;
begin
  if T.Same('int64') or T.Same('integer') then Result := 'Int64'
  else if T.Same('uint64') then Result := 'Word64'
  else if T.Same('single') then Result := 'Float'
  else if IsFloatType(T) then Result := 'Double'
  else if IsStringType(T) then Result := 'String'
  else if IsBlobType(T) then Result := 'BS.ByteString'
  else Result := 'Int32';
end;
function HsCap(const T: TP_String): string;
begin
  if T.Same('int64') or T.Same('integer') then Result := 'I64'
  else if T.Same('uint64') then Result := 'U64'
  else if T.Same('uint32') or T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'U32'
  else if T.Same('word') then Result := 'U16'
  else if T.Same('smallint') then Result := 'I16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'I8'
  else if T.Same('byte') then Result := 'U8'
  else if T.Same('single') then Result := 'F32'
  else if IsFloatType(T) then Result := 'F64'
  else if IsStringType(T) then Result := 'String'
  else Result := 'I32';
end;
function MakeApiName(const S: TP_String): TP_String;
var T: string; i: integer;
begin
  T := S.Text; Result := '';
  for i := 1 to length(T) do if T[i] in ['a'..'z','A'..'Z','0'..'9','_'] then Result := Result + T[i];
  if Result.Len = 0 then Result := 'SampleModel';
end;
function MakeParam(const Name: TP_String; Index: integer): TP_String;
var T: string;
begin T := Name.Text; if (length(T) > 2) and (Copy(T,1,2) = 'p_') then Result := T else Result := 'p_' + IntToStr(Index + 1); end;
function LowerFirst(const S: TP_String): string;
begin Result := S.Text; if Result <> '' then Result[1] := LowerCase(Result[1]); end;
function HsLit(const S: TP_String): string;
var T: string;
begin T := StringReplace(S.Text, '\', '\\', [rfReplaceAll]); T := StringReplace(T, '"', '\"', [rfReplaceAll]); T := StringReplace(T, #13, '\r', [rfReplaceAll]); T := StringReplace(T, #10, '\n', [rfReplaceAll]); Result := '"' + T + '"'; end;
function StripComment(const Line: TP_String): TP_String;
var T: string; p: integer;
begin T := Line.Text; p := Pos('//', T); if p > 0 then T := Copy(T,1,p-1); Result := Trim(T); end;
function FullDesc(const Comment: TP_String): TP_String;
var T: string;
begin T := Trim(StripComment(Comment).Text); if T = '' then T := 'LingoFuse ABI API'; Result := T; end;
function CollectFuncs(Model: TPascal_Func_Model): TArryFunctionStructure;
var i, j: integer; f: TFunctionStructure; ok: boolean;
begin SetLength(Result, 0); if Model = nil then Exit; for i := 0 to Model.Funcs.Count - 1 do begin f := Model.Funcs[i]; ok := True; for j := 0 to High(f.Params) do if not IsSupportedType(f.Params[j].PascalType) then begin ok := False; Break; end; if ok and f.IsFunction and not IsSupportedType(f.ReturnType) then ok := False; if ok and (f.Name.Len = 0) then ok := False; if ok then begin SetLength(Result, Length(Result)+1); Result[High(Result)] := f; end; end; end;
function HasReturn(const F: TFunctionStructure): boolean;
begin Result := F.IsFunction and (F.ReturnType.Len > 0); end;
function DefaultVal(const T: TP_String): string;
begin if IsStringType(T) then Result := '""' else if IsBlobType(T) then Result := 'BS.empty' else if IsFloatType(T) then Result := '0.0' else Result := '0'; end;
function ParamList(const F: TFunctionStructure): string;
var i: integer;
begin Result := ''; for i := 0 to High(F.Params) do begin if Result <> '' then Result := Result + ' -> '; Result := Result + HsType(F.Params[i].PascalType); end; end;
function HsSig(const F: TFunctionStructure): string;
var i: integer;
begin Result := 'Framework -> '; for i := 0 to High(F.Params) do Result := Result + HsType(F.Params[i].PascalType) + ' -> '; if HasReturn(F) then Result := Result + 'IO ' + HsType(F.ReturnType) else Result := Result + 'IO ()'; end;
function HsTailSig(const F: TFunctionStructure): string;
begin Result := HsSig(F); if Copy(Result,1,13) = 'Framework -> ' then Result := Copy(Result,14,length(Result)); end;
function ArrowParams(const F: TFunctionStructure): string;
begin if ParamList(F) <> '' then Result := ' -> ' + ParamList(F) else Result := ''; end;
function ParamTail(const F: TFunctionStructure): string;
begin
  if ParamList(F) <> '' then Result := ' -> ' + ParamList(F) else Result := '';
end;
function ArgNames(const F: TFunctionStructure): string;
var i: integer; P: TP_String;
begin Result := ''; for i := 0 to High(F.Params) do begin P := MakeParam(F.Params[i].Name, i); if Result <> '' then Result := Result + ' '; Result := Result + P.Text; end; end;
function SampleArg(const T: TP_String; Idx: integer): string;
begin if IsStringType(T) then Result := '"str' + IntToStr(Idx) + '"' else if IsBlobType(T) then Result := 'BS.empty' else if IsFloatType(T) then Result := '1.5' else Result := IntToStr(Idx + 1); end;
function SampleArgs(const F: TFunctionStructure): string;
var i: integer;
begin Result := ''; for i := 0 to High(F.Params) do begin if Result <> '' then Result := Result + ' '; Result := Result + SampleArg(F.Params[i].PascalType, i); end; end;
procedure EmitHsReads(L: TPascalStringList; const F: TFunctionStructure; const Inp, Indent: string);
var i: integer; N: string;
begin for i := 0 to High(F.Params) do begin N := MakeParam(F.Params[i].Name, i).Text; if IsStringType(F.Params[i].PascalType) then L.Add(Indent + '_ <- readString ' + Inp) else if IsBlobType(F.Params[i].PascalType) then L.Add(Indent + '_ <- readUid ' + Inp) else L.Add(Indent + '_ <- read' + HsCap(F.Params[i].PascalType) + ' ' + Inp); end; end;
procedure EmitHsWrites(L: TPascalStringList; const F: TFunctionStructure; const H, Indent: string);
var i: integer; N: string;
begin for i := 0 to High(F.Params) do begin N := MakeParam(F.Params[i].Name, i).Text; if IsStringType(F.Params[i].PascalType) then L.Add(Indent + 'void $ writeString ' + H + ' ' + N) else if IsBlobType(F.Params[i].PascalType) then L.Add(Indent + 'void $ writeUid ' + H + ' ' + N) else L.Add(Indent + 'void $ write' + HsCap(F.Params[i].PascalType) + ' ' + H + ' ' + N); end; end;

function GenerateABIServiceHaskellCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; Funcs: TArryFunctionStructure; i: integer; F: TFunctionStructure; N, Api, Low, AppApi: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model); N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('{-# LANGUAGE OverloadedStrings #-}'); L.Add('-- Generated by LingoFuse pascal_c_to_abi (Haskell). Do not edit by hand.');
  L.Add('module ' + N + 'AbiService where'); L.Add('import LingoFuse'); L.Add('import Control.Monad (void)'); L.Add('');
  L.Add('lfAppName :: String'); L.Add('lfAppName = ' + HsLit(N + '_abi')); L.Add('lfAppDesc :: String'); L.Add('lfAppDesc = ' + HsLit('ABI service for ' + N)); L.Add('');
  for i := 0 to length(Funcs) - 1 do begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text;
    if HasReturn(F) then begin
      L.Add('callback_' + Api + ' :: DataHandle -> DataHandle -> IO ()');
      L.Add('callback_' + Api + ' inp outp = do');
      EmitHsReads(L, F, 'inp', '  ');
      L.Add('  void $ writeU8 outp 0');
      if IsStringType(F.ReturnType) then L.Add('  void $ writeString outp ""')
      else if IsBlobType(F.ReturnType) then L.Add('  void $ writeU8 outp 0')
      else L.Add('  void $ write' + HsCap(F.ReturnType) + ' outp ' + DefaultVal(F.ReturnType));
    end else begin
      L.Add('callback_' + Api + ' :: DataHandle -> IO ()'); L.Add('callback_' + Api + ' inp = do'); EmitHsReads(L, F, 'inp', '  '); L.Add('  return ()');
    end; L.Add('');
  end;
  L.Add('registerAppApis :: Framework -> AppHandle -> IO ()'); L.Add('registerAppApis fw app = do');
  for i := 0 to length(Funcs) - 1 do begin F := Funcs[i]; Api := MakeApiName(F.Name).Text;
    if HasReturn(F) then L.Add('  void $ registerCall fw app ' + HsLit(Api) + ' ' + HsLit(FullDesc(F.Comment)) + ' callback_' + Api)
    else L.Add('  void $ registerNotify fw app ' + HsLit(Api) + ' ' + HsLit(FullDesc(F.Comment)) + ' callback_' + Api); end;
  L.Add('  return ()'); L.Add('');
  L.Add('registerP2pApis :: Framework -> IO ()'); L.Add('registerP2pApis fw = do');
  for i := 0 to length(Funcs) - 1 do begin F := Funcs[i]; Api := MakeApiName(F.Name).Text;
    if HasReturn(F) then L.Add('  void $ registerP2pCall fw ' + HsLit(Api) + ' ' + HsLit(FullDesc(F.Comment)) + ' callback_' + Api)
    else L.Add('  void $ registerP2pNotify fw ' + HsLit(Api) + ' ' + HsLit(FullDesc(F.Comment)) + ' callback_' + Api); end;
  L.Add('  return ()'); L.Add('');
  L.Add('createAndRegisterApp :: Framework -> IO AppHandle'); L.Add('createAndRegisterApp fw = do'); L.Add('  app <- newApp fw lfAppName lfAppDesc'); L.Add('  registerAppApis fw app'); L.Add('  return app');
  Result := L;
end;

function GenerateABICallHaskellCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; Funcs: TArryFunctionStructure; i: integer; F: TFunctionStructure; N, Api, Low, Target: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model); N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('{-# LANGUAGE OverloadedStrings #-}'); L.Add('-- Generated by LingoFuse pascal_c_to_abi (Haskell). Do not edit by hand.');
  L.Add('module ' + N + 'AbiCall where'); L.Add('import LingoFuse'); L.Add('import Control.Monad (void)'); L.Add('import Data.IORef'); L.Add('import Data.Int'); L.Add('import Data.Word'); L.Add('import qualified Data.ByteString as BS'); L.Add('');
  L.Add('targetApp :: String'); L.Add('targetApp = ' + HsLit(N + '_abi')); L.Add('p2pName :: String'); L.Add('p2pName = ' + HsLit(N + '_service_test_p2p')); L.Add('');
  for i := 0 to length(Funcs) - 1 do begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text; Low := LowerFirst(Api);
    if HasReturn(F) then begin
      L.Add(low + ' :: ' + HsSig(F));
      L.Add(low + ' fw ' + ArgNames(F) + ' = do'); L.Add('  p <- newDataHandle ' + HsLit(Api)); EmitHsWrites(L, F, 'p', '  '); L.Add('  setPos p 0'); L.Add('  r <- call fw targetApp p 5000'); L.Add('  closeDataHandle p'); L.Add('  setPos r 0'); L.Add('  st <- readU8 r'); L.Add('  if st /= 0 then fail "' + Api + ' failed" else return ()');
      if IsStringType(F.ReturnType) then L.Add('  v <- readString r') else if IsBlobType(F.ReturnType) then L.Add('  v <- readUid r') else L.Add('  v <- read' + HsCap(F.ReturnType) + ' r'); L.Add('  closeDataHandle r'); L.Add('  return v'); L.Add('');
      L.Add(low + 'Uid :: Framework -> BS.ByteString -> ' + HsTailSig(F));
      L.Add(low + 'Uid fw uid ' + ArgNames(F) + ' = do'); L.Add('  p <- newDataHandle ' + HsLit(Api)); EmitHsWrites(L, F, 'p', '  '); L.Add('  setPos p 0'); L.Add('  r <- callUid fw uid p 5000'); L.Add('  closeDataHandle p'); L.Add('  setPos r 0'); L.Add('  st <- readU8 r'); L.Add('  if st /= 0 then fail "' + Api + ' uid failed" else return ()');
      if IsStringType(F.ReturnType) then L.Add('  v <- readString r') else if IsBlobType(F.ReturnType) then L.Add('  v <- readUid r') else L.Add('  v <- read' + HsCap(F.ReturnType) + ' r'); L.Add('  closeDataHandle r'); L.Add('  return v'); L.Add('');
      L.Add(low + 'P2p :: Framework -> String -> ' + HsTailSig(F));
      L.Add(low + 'P2p fw name ' + ArgNames(F) + ' = do'); L.Add('  p <- newDataHandle ' + HsLit(Api)); EmitHsWrites(L, F, 'p', '  '); L.Add('  setPos p 0'); L.Add('  r <- callP2p fw name p 5000'); L.Add('  closeDataHandle p'); L.Add('  setPos r 0'); L.Add('  st <- readU8 r'); L.Add('  if st /= 0 then fail "' + Api + ' p2p failed" else return ()');
      if IsStringType(F.ReturnType) then L.Add('  v <- readString r') else if IsBlobType(F.ReturnType) then L.Add('  v <- readUid r') else L.Add('  v <- read' + HsCap(F.ReturnType) + ' r'); L.Add('  closeDataHandle r'); L.Add('  return v'); L.Add('');
      L.Add(low + 'Async :: Framework -> IORef (Bool, Bool) -> Int32' + ArrowParams(F) + ' -> IO Bool');
      L.Add(low + 'Async fw ref tag ' + ArgNames(F) + ' = do'); L.Add('  p <- newDataHandle ' + HsLit(Api)); EmitHsWrites(L, F, 'p', '  '); L.Add('  setPos p 0'); L.Add('  registerAsync fw tag (\st res -> do { ok <- if st /= 0 then do { s <- readU8 res; return (s == 0) } else return False; writeIORef ref (True, ok); closeDataHandle res })'); L.Add('  ok <- asyncCall fw targetApp p tag'); L.Add('  closeDataHandle p'); L.Add('  return ok'); L.Add('');
      L.Add(low + 'UidAsync :: Framework -> BS.ByteString -> IORef (Bool, Bool) -> Int32' + ArrowParams(F) + ' -> IO Bool');
      L.Add(low + 'UidAsync fw uid ref tag ' + ArgNames(F) + ' = do'); L.Add('  p <- newDataHandle ' + HsLit(Api)); EmitHsWrites(L, F, 'p', '  '); L.Add('  setPos p 0'); L.Add('  registerAsync fw tag (\st res -> do { ok <- if st /= 0 then do { s <- readU8 res; return (s == 0) } else return False; writeIORef ref (True, ok); closeDataHandle res })'); L.Add('  ok <- asyncCallUid fw uid p tag'); L.Add('  closeDataHandle p'); L.Add('  return ok'); L.Add('');
      L.Add(low + 'P2pAsync :: Framework -> String -> IORef (Bool, Bool) -> Int32' + ArrowParams(F) + ' -> IO Bool');
      L.Add(low + 'P2pAsync fw name ref tag ' + ArgNames(F) + ' = do'); L.Add('  p <- newDataHandle ' + HsLit(Api)); EmitHsWrites(L, F, 'p', '  '); L.Add('  setPos p 0'); L.Add('  registerAsync fw tag (\st res -> do { ok <- if st /= 0 then do { s <- readU8 res; return (s == 0) } else return False; writeIORef ref (True, ok); closeDataHandle res })'); L.Add('  ok <- asyncCallP2p fw name p tag'); L.Add('  closeDataHandle p'); L.Add('  return ok'); L.Add('');
    end else begin
      L.Add(low + ' :: ' + HsSig(F));
      L.Add(low + ' fw ' + ArgNames(F) + ' = do'); L.Add('  p <- newDataHandle ' + HsLit(Api)); EmitHsWrites(L, F, 'p', '  '); L.Add('  setPos p 0'); L.Add('  notify fw targetApp p'); L.Add('  closeDataHandle p'); L.Add('');
      L.Add(low + 'Uid :: Framework -> BS.ByteString -> ' + HsTailSig(F));
      L.Add(low + 'Uid fw uid ' + ArgNames(F) + ' = do'); L.Add('  p <- newDataHandle ' + HsLit(Api)); EmitHsWrites(L, F, 'p', '  '); L.Add('  setPos p 0'); L.Add('  notifyUid fw uid p'); L.Add('  closeDataHandle p'); L.Add('');
      L.Add(low + 'P2p :: Framework -> String -> ' + HsTailSig(F));
      L.Add(low + 'P2p fw name ' + ArgNames(F) + ' = do'); L.Add('  p <- newDataHandle ' + HsLit(Api)); EmitHsWrites(L, F, 'p', '  '); L.Add('  setPos p 0'); L.Add('  notifyP2p fw name p'); L.Add('  closeDataHandle p'); L.Add('');
    end;
  end;
  Result := L;
end;

function GenerateABIServiceTestHaskellCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; N: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('{-# LANGUAGE OverloadedStrings #-}'); L.Add('module Main where'); L.Add('import LingoFuse'); L.Add('import qualified ' + N + 'AbiService as S'); L.Add('import Control.Monad (void, replicateM_)'); L.Add('import System.Environment (lookupEnv)'); L.Add('import Data.IORef'); L.Add('import Data.Int'); L.Add('import Data.Word'); L.Add('import qualified Data.ByteString as BS'); L.Add('import Data.Word'); L.Add('import Data.Int'); L.Add('');
  L.Add('endpoint = ' + HsLit('ipc:' + N + '_abi')); L.Add('p2pN = ' + HsLit(N + '_service_test_p2p')); L.Add('');
  L.Add('main :: IO ()'); L.Add('main = do'); L.Add('  _ <- loadRuntime "X:/LingoFuse/Binary/LingoFuse64.dll"'); L.Add('  setQuiet True'); L.Add('  setOverlapConnection True'); L.Add('  setOption "Wait_Connection_ReadyOk" "0"'); L.Add('  resetPrepare'); L.Add('  okSvc <- prepareService endpoint endpoint'); L.Add('  if not okSvc then fail "prepareService failed" else return ()'); L.Add('  fw <- newFramework'); L.Add('  app <- S.createAndRegisterApp fw'); L.Add('  void $ registerCall fw app "LF_TEST_WHOAMI" "whoami" $ \inp outp -> do { u <- p2pUid inp; n <- p2pName inp; void $ writeU8 outp 0; void $ writeUid outp u; void $ writeString outp n }'); L.Add('  void $ registerNotify fw app "LF_TEST_ASK_SERVICE_CALL_ME" "ask" $ \inp -> do { u <- p2pUid inp; _ <- readString inp; req <- newDataHandle "LF_TEST_REPORT_SERVICE_IDENTITY"; void $ writeString req "service initiates call"; setPos req 0; void $ asyncCallUid fw u req 900001; closeDataHandle req }'); L.Add('  void $ registerCall fw app "LF_TEST_REPORT_SERVICE_IDENTITY" "report" $ \_ outp -> do { void $ writeU8 outp 0; void $ writeString outp "identity received" }'); L.Add('  setP2pName p2pN'); L.Add('  S.registerP2pApis fw'); L.Add('  void $ registerP2pCall fw "LF_TEST_WHOAMI" "whoami" $ \inp outp -> do { u <- p2pUid inp; n <- p2pName inp; void $ writeU8 outp 0; void $ writeUid outp u; void $ writeString outp n }'); L.Add('  void $ registerP2pNotify fw "LF_TEST_ASK_SERVICE_CALL_ME" "ask" $ \inp -> do { u <- p2pUid inp; _ <- readString inp; req <- newDataHandle "LF_TEST_REPORT_SERVICE_IDENTITY"; void $ writeString req "service initiates call"; setPos req 0; void $ asyncCallUid fw u req 900001; closeDataHandle req }'); L.Add('  okCli <- prepareClient endpoint app'); L.Add('  if not okCli then fail "prepareClient failed" else return ()'); L.Add('  okDone <- prepareDone'); L.Add('  if not okDone then fail "prepareDone failed" else return ()'); L.Add('  putStrLn "[OK] Service ready"'); L.Add('  replicateM_ 1000 (void (pumpOnce fw 20))'); L.Add('  closeApp app'); L.Add('  shutdown'); L.Add('  putStrLn "[OK] Shutdown complete"');
  Result := L;
end;

function GenerateABICallTestHaskellCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; Funcs: TArryFunctionStructure; i: integer; F: TFunctionStructure; N, Api, Low, Args: string; HR: boolean;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model); N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('{-# LANGUAGE OverloadedStrings #-}'); L.Add('module Main where'); L.Add('import LingoFuse'); L.Add('import qualified ' + N + 'AbiCall as C'); L.Add('import Control.Monad (void, replicateM_)'); L.Add('import System.Exit (exitFailure)'); L.Add('import System.IO (hPutStrLn, stderr)'); L.Add('import Control.Exception (try, SomeException)'); L.Add('import Data.IORef'); L.Add('import Data.Int'); L.Add('import Data.Word'); L.Add('import qualified Data.ByteString as BS'); L.Add('');
  L.Add('endpoint = ' + HsLit('ipc:' + N + '_abi')); L.Add('p2pN = ' + HsLit(N + '_service_test_p2p')); L.Add('');
  L.Add('pass :: IORef (Int, Int) -> String -> IO ()'); L.Add('pass st label = do { modifyIORef st (\(p,f) -> (p+1,f)); putStrLn ("[PASS] " ++ label) }');
  L.Add('failT :: IORef (Int, Int) -> String -> String -> IO ()'); L.Add('failT st label msg = do { modifyIORef st (\(p,f) -> (p,f+1)); hPutStrLn stderr ("[FAIL] " ++ label ++ " -- " ++ msg) }');
  L.Add('tryCall st label act = do { r <- try (act >> return ()) :: IO (Either SomeException ()); case r of { Left _ -> failT st label "exception"; Right _ -> pass st label } }');
  L.Add('');
  L.Add('waitAsync :: Framework -> IORef (Bool, Bool) -> IORef (Bool, Bool) -> IORef (Int, Int) -> String -> IO ()');
  L.Add('waitAsync fw _ ref st label = go (300 :: Int) where'); L.Add('  go 0 = failT st label "timeout"'); L.Add('  go n = do { (done, ok) <- readIORef ref; if done then do { if ok then pass st label else failT st label "async not ok" } else do { void (pumpOnce fw 20); go (n - 1) } }');
  L.Add('main :: IO ()'); L.Add('main = do'); L.Add('  _ <- loadRuntime "X:/LingoFuse/Binary/LingoFuse64.dll"'); L.Add('  setQuiet True'); L.Add('  setOverlapConnection True'); L.Add('  setOption "Wait_Connection_ReadyOk" "0"'); L.Add('  resetPrepare'); L.Add('  okSvc <- prepareService endpoint endpoint'); L.Add('  if not okSvc then fail "prepareService" else return ()'); L.Add('  fw <- newFramework'); L.Add('  client <- newApp fw "LF_TEST_CLIENT_SELF" "client test app"'); L.Add('  svcUidRef <- newIORef BS.empty'); L.Add('  void $ registerCall fw client "LF_TEST_REPORT_SERVICE_IDENTITY" "report" $ \inp outp -> do { u <- p2pUid inp; writeIORef svcUidRef u; _ <- readString inp; void $ writeU8 outp 0; void $ writeString outp "identity received" }'); L.Add('  okCli <- prepareClient endpoint client'); L.Add('  if not okCli then fail "prepareClient" else return ()'); L.Add('  okDone <- prepareDone'); L.Add('  if not okDone then fail "prepareDone" else return ()'); L.Add('  req <- newDataHandle "LF_TEST_ASK_SERVICE_CALL_ME"'); L.Add('  void $ writeString req "please identify"'); L.Add('  setPos req 0'); L.Add('  notify fw C.targetApp req'); L.Add('  closeDataHandle req'); L.Add('  let waitUid 0 = return ()'); L.Add('      waitUid n = do { u <- readIORef svcUidRef; if BS.length u == 32 then return () else do { void (pumpOnce fw 20); waitUid (n-1) } }'); L.Add('  waitUid 250'); L.Add('  uid <- readIORef svcUidRef'); L.Add('  putStrLn "[OK] service callback probe; UID captured"'); L.Add('  st <- newIORef (0, 0)');
  for i := 0 to length(Funcs) - 1 do begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text; Low := LowerFirst(Api); Args := SampleArgs(F); HR := HasReturn(F);
    if HR then begin
      L.Add('  tryCall st "' + Api + '(app)" (C.' + Low + ' fw ' + Args + ' >> return ())');
      L.Add('  tryCall st "' + Api + '(uid)" (C.' + Low + 'Uid fw uid ' + Args + ' >> return ())');
      L.Add('  tryCall st "' + Api + '(p2p)" (C.' + Low + 'P2p fw p2pN ' + Args + ' >> return ())');
      L.Add('  r1 <- newIORef (False, False)'); L.Add('  _ <- C.' + Low + 'Async fw r1 101 ' + Args); L.Add('  waitAsync fw r1 r1 st "' + Api + '(app_async)"');
      L.Add('  r2 <- newIORef (False, False)'); L.Add('  _ <- C.' + Low + 'UidAsync fw uid r2 102 ' + Args); L.Add('  waitAsync fw r2 r2 st "' + Api + '(uid_async)"');
      L.Add('  r3 <- newIORef (False, False)'); L.Add('  _ <- C.' + Low + 'P2pAsync fw p2pN r3 103 ' + Args); L.Add('  waitAsync fw r3 r3 st "' + Api + '(p2p_async)"');
    end else begin
      L.Add('  tryCall st "' + Api + '(app)" (C.' + Low + ' fw ' + Args + ')');
      L.Add('  tryCall st "' + Api + '(uid)" (C.' + Low + 'Uid fw uid ' + Args + ')');
      L.Add('  tryCall st "' + Api + '(p2p)" (C.' + Low + 'P2p fw p2pN ' + Args + ')');
    end;
  end;
  L.Add('  (p, f) <- readIORef st'); L.Add('  putStrLn ("Passed: " ++ show p ++ ", Failed: " ++ show f)'); L.Add('  closeApp client'); L.Add('  shutdown'); L.Add('  if f == 0 then putStrLn "[OK] Client test complete" else do { hPutStrLn stderr "[FAIL] Client test failed"; exitFailure }');
  Result := L;
end;

function GenerateABITestSetupHaskell(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; N: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('# setup_haskell_tests.ps1 -- generated by LingoFuse pascal_c_to_abi (Haskell)');
  L.Add('$ErrorActionPreference = "Stop"');
  L.Add('$dir = Split-Path -Parent $MyInvocation.MyCommand.Path');
  L.Add('$ghc = if ($env:LF_GHC) { $env:LF_GHC } else { "D:\\Temp\\lf\\toolchains\\ghc\\ghc-9.12.5-x86_64-unknown-mingw32\\bin\\ghc.exe" }');
  L.Add('Write-Host "Build: $ghc -O1 -iX:\\LingoFuse\\haskell\\lingofuse $dir\\' + N + 'AbiService.hs"');
  L.Add('Write-Host "Build: $ghc -O1 -iX:\\LingoFuse\\haskell\\lingofuse $dir\\' + N + 'AbiCall.hs"');
  Result := L;
end;

initialization
  RegisterGenerator('haskell', 'xxx_abi_service.hs', gkService, 'Haskell ABI service implementation', @GenerateABIServiceHaskellCode);
  RegisterGenerator('haskell', 'xxx_abi_call.hs', gkCall, 'Haskell ABI call implementation', @GenerateABICallHaskellCode);
  RegisterGenerator('haskell', 'xxx_abi_service_test.hs', gkTest, 'Haskell ABI service test', @GenerateABIServiceTestHaskellCode);
  RegisterGenerator('haskell', 'xxx_abi_call_test.hs', gkTest, 'Haskell ABI call test', @GenerateABICallTestHaskellCode);
  RegisterGenerator('haskell', 'setup_haskell_tests.ps1', gkScript, 'Haskell ABI test setup', @GenerateABITestSetupHaskell);
end.










