unit nim_abi_test_generator_tool;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

interface

uses
  Z.Core,
  Z.PascalStrings, Z.UPascalStrings,
  Z.Status, Z.UnicodeMixedLib,
  Z.ListEngine,
  Z.Pascal_Func_Model,
  Z.Parsing, code_decl_to_abi_registry;

function GenerateABIServiceTestNimCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestNimCode(Model: TPascal_Func_Model): TPascalStringList;

implementation

type
  TArryFunctionStructure = array of TFunctionStructure;

function IsStringABIType(const T: TP_String): boolean;
begin
  Result := T.Same('string') or T.Same('ansistring') or T.Same('unicodestring') or
    T.Same('tpascalstring') or T.Same('tupascalstring') or
    T.Same('tp_string') or T.Same('pchar') or T.Same('pansichar') or T.Same('pwidechar');
end;

function ABI_Type_Is_LF_Binary_Data(const T: TP_String): boolean;
begin
  Result := T.Same('tbytes') or T.Same('array of byte') or T.Same('cbytes');
end;

function ABI_Type_To_Nim_Decl(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'int32'
  else if T.Same('int64') then Result := 'int64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'uint32'
  else if T.Same('word') then Result := 'uint16'
  else if T.Same('smallint') then Result := 'int16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'int8'
  else if T.Same('byte') then Result := 'uint8'
  else if T.Same('uint64') then Result := 'uint64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'float64'
  else if T.Same('single') then Result := 'float32'
  else if IsStringABIType(T) then Result := 'string'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := 'seq[byte]'
  else Result := '';
end;

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := ABI_Type_To_Nim_Decl(T) <> '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function NimStrLit(const S: TP_String): TP_String;
var
  i: integer;
  c: TP_Char;
begin
  Result := '"';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if c = '"' then
    begin
      Result.Append('\');
      Result.Append('"');
    end
    else if c = '\' then
    begin
      Result.Append('\');
      Result.Append('\');
    end
    else if c = #10 then
    begin
      Result.Append('\');
      Result.Append('n');
    end
    else if c = #13 then
    begin
      Result.Append('\');
      Result.Append('r');
    end
    else if c = #9 then
    begin
      Result.Append('\');
      Result.Append('t');
    end
    else
      Result.Append(c);
  end;
  Result.Append('"');
end;

function CollectSupportedFunctions(Model: TPascal_Func_Model): TArryFunctionStructure;
var
  i, j: integer;
  f: TFunctionStructure;
  Supported: boolean;
begin
  SetLength(Result, 0);
  for i := 0 to Model.Funcs.Count - 1 do
  begin
    f := Model.Funcs[i];
    Supported := True;
    for j := 0 to High(f.Params) do
      if not IsSupportedABIType(f.Params[j].PascalType) then
      begin
        Supported := False;
        Break;
      end;
    if Supported and f.IsFunction and (not IsSupportedABIType(f.ReturnType)) then
      Supported := False;
    if Supported and (f.Name.Len = 0) then
      Supported := False;
    if Supported then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := f;
    end;
  end;
end;

function BuildUniqueApiNames(const Funcs: TArryFunctionStructure): TPascalStringList;
var
  i, j: integer;
  ApiName: TP_String;
begin
  Result := TPascalStringList.Create;
  for i := 0 to High(Funcs) do
  begin
    ApiName := MakeApiName(Funcs[i].Name);
    if Result.IndexOf(ApiName) >= 0 then
    begin
      j := 1;
      while Result.IndexOf(ApiName + '_' + umlIntToStr(j).Text) >= 0 do Inc(j);
      ApiName := ApiName + '_' + umlIntToStr(j).Text;
    end;
    Result.Add(ApiName);
  end;
end;

function MakeLowerFirst(const S: TP_String): TP_String;
var
  T: string;
begin
  T := S.Text;
  if (Length(T) > 0) and (T[1] >= 'A') and (T[1] <= 'Z') then
    T[1] := Chr(Ord(T[1]) + 32);
  Result := T;
end;

function SampleArg(const T: TP_String; Index: integer): string;
begin
  if T.Same('integer') or T.Same('longint') then
    Result := 'int32(' + umlIntToStr(Index + 1).Text + ')'
  else if T.Same('int64') then
    Result := 'int64(' + umlIntToStr(Index + 1).Text + ')'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then
    Result := 'uint32(' + umlIntToStr(Index + 1).Text + ')'
  else if T.Same('word') then
    Result := 'uint16(' + umlIntToStr(Index + 1).Text + ')'
  else if T.Same('smallint') then
    Result := 'int16(' + umlIntToStr(Index + 1).Text + ')'
  else if T.Same('shortint') or T.Same('int8') then
    Result := 'int8(' + umlIntToStr(Index + 1).Text + ')'
  else if T.Same('byte') then
    Result := 'uint8(' + umlIntToStr(Index + 1).Text + ')'
  else if T.Same('uint64') then
    Result := 'uint64(' + umlIntToStr(Index + 1).Text + ')'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then
    Result := 'float64(1.5)'
  else if T.Same('single') then
    Result := 'float32(1.5)'
  else if IsStringABIType(T) then
    Result := '"test"'
  else if ABI_Type_Is_LF_Binary_Data(T) then
    Result := '@[0x01''u8, 0x02''u8]'
  else
    Result := 'default(' + ABI_Type_To_Nim_Decl(T).Text + ')';
end;

function BuildArgList(const F: TFunctionStructure; const Prefix: string): string;
var
  i: integer;
begin
  Result := Prefix;
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + SampleArg(F.Params[i].PascalType, i);
  end;
end;

procedure EmitSyncTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, ExtraArg, Ind: string);
var
  CallArgs, RetType, VarName: string;
begin
  CallArgs := BuildArgList(F, ExtraArg);
  RetType := ABI_Type_To_Nim_Decl(F.ReturnType).Text;
  VarName := 'v_' + BaseName.Text;
  Lines.Add(Ind + 'try:');
  if CallArgs <> '' then
    Lines.Add(Ind + '  let ' + VarName + ' = abi.' + BaseName.Text + '(' + CallArgs + ')')
  else
    Lines.Add(Ind + '  let ' + VarName + ' = abi.' + BaseName.Text + '()');
  Lines.Add(Ind + '  discard ' + VarName);
  Lines.Add(Ind + '  reportPass(' + NimStrLit(F.Name + LabelSuffix) + ')');
  Lines.Add(Ind + 'except CatchableError as e:');
  Lines.Add(Ind + '  reportFail(' + NimStrLit(F.Name + LabelSuffix) + ', e.msg)');
end;

procedure EmitAsyncTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, ExtraArg, Ind: string);
var
  CallArgs, RetType, CallExpr, Lbl: string;
begin
  CallArgs := BuildArgList(F, ExtraArg);
  RetType := ABI_Type_To_Nim_Decl(F.ReturnType).Text;
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add(Ind + 'block:');
  Lines.Add(Ind + '  var done = false');
  Lines.Add(Ind + '  var ok = true');
  Lines.Add(Ind + '  var emsg = ""');
  if CallArgs <> '' then
    CallExpr := 'abi.' + BaseName.Text + '(' + CallArgs + ', proc(okv: bool, v: ' + RetType + ', em: string) ='
  else
    CallExpr := 'abi.' + BaseName.Text + '(proc(okv: bool, v: ' + RetType + ', em: string) =';
  Lines.Add(Ind + '  let accepted = ' + CallExpr);
  Lines.Add(Ind + '    done = true');
  Lines.Add(Ind + '    ok = okv');
  Lines.Add(Ind + '    emsg = em');
  Lines.Add(Ind + '  )');
  Lines.Add(Ind + '  if not accepted:');
  Lines.Add(Ind + '    reportFail(' + NimStrLit(Lbl) + ', "dispatch rejected")');
  Lines.Add(Ind + '  else:');
  Lines.Add(Ind + '    for i in 0..<1000:');
  Lines.Add(Ind + '      if done: break');
  Lines.Add(Ind + '      sleep(10)');
  Lines.Add(Ind + '    if done and ok:');
  Lines.Add(Ind + '      reportPass(' + NimStrLit(Lbl) + ')');
  Lines.Add(Ind + '    elif done:');
  Lines.Add(Ind + '      reportFail(' + NimStrLit(Lbl) + ', emsg)');
  Lines.Add(Ind + '    else:');
  Lines.Add(Ind + '      reportFail(' + NimStrLit(Lbl) + ', "timeout")');
end;

procedure EmitNotifyTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, ExtraArg, Ind: string);
var
  CallArgs, Lbl: string;
begin
  CallArgs := BuildArgList(F, ExtraArg);
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add(Ind + 'try:');
  if CallArgs <> '' then
    Lines.Add(Ind + '  abi.' + BaseName.Text + '(' + CallArgs + ')')
  else
    Lines.Add(Ind + '  abi.' + BaseName.Text + '()');
  Lines.Add(Ind + '  reportPass(' + NimStrLit(Lbl) + ')');
  Lines.Add(Ind + 'except CatchableError as e:');
  Lines.Add(Ind + '  reportFail(' + NimStrLit(Lbl) + ', e.msg)');
end;

function GenerateABIServiceTestNimCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, AppName, Endpoint, P2PName: TP_String;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  AppName := NormalizedUnit + '_abi';
  Endpoint := 'ipc:' + AppName.Text;
  P2PName := NormalizedUnit + '_service_test_p2p';
  Lines := TPascalStringList.Create;
  try
    Lines.Add('# Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('import std/os');
    Lines.Add('import lingofuse');
    Lines.Add('import ' + NormalizedUnit + '_abi_service');
    Lines.Add('');
    Lines.Add('const');
    Lines.Add('  ServiceEndpoint = ' + NimStrLit(Endpoint));
    Lines.Add('  ServiceAppName = ' + NimStrLit(AppName));
    Lines.Add('  ServiceP2PName = ' + NimStrLit(P2PName));
    Lines.Add('');
    Lines.Add('proc cbWhoami(inp, outp: DataHandle) =');
    Lines.Add('  try:');
    Lines.Add('    let uid = inp.callerUid');
    Lines.Add('    outp.writeUInt8(0''u8)');
    Lines.Add('    outp.writeUid(uid)');
    Lines.Add('    outp.writeString(inp.callerName)');
    Lines.Add('  except CatchableError as e:');
    Lines.Add('    outp.writeUInt8(0xFF''u8)');
    Lines.Add('    outp.writeString(e.msg)');
    Lines.Add('');
    Lines.Add('proc cbAskCallMe(inp: DataHandle) =');
    Lines.Add('  try:');
    Lines.Add('    let uid = inp.callerUid');
    Lines.Add('    if uid.isZero: return');
    Lines.Add('    discard inp.readString');
    Lines.Add('    let req = newDataHandle("LF_TEST_REPORT_SERVICE_IDENTITY")');
    Lines.Add('    try:');
    Lines.Add('      req.writeString("service initiates call")');
    Lines.Add('      req.resetCursor()');
    Lines.Add('      if not asyncCallUid(uid, req, proc(res: DataHandle) = discard res):');
    Lines.Add('        stderr.writeLine("[SERVICE] ask_call_me dispatch failed")');
    Lines.Add('    finally:');
    Lines.Add('      req.close()');
    Lines.Add('  except CatchableError as e:');
    Lines.Add('    stderr.writeLine("[SERVICE] ask_call_me: " & e.msg)');
    Lines.Add('');
    Lines.Add('proc cbReportIdentity(inp, outp: DataHandle) =');
    Lines.Add('  try:');
    Lines.Add('    outp.writeUInt8(0''u8)');
    Lines.Add('    outp.writeString("identity received")');
    Lines.Add('  except CatchableError as e:');
    Lines.Add('    outp.writeUInt8(0xFF''u8)');
    Lines.Add('    outp.writeString(e.msg)');
    Lines.Add('');
    Lines.Add('proc main() =');
    Lines.Add('  echo "=== ' + UnitName.Text + ' ABI service test (Nim) ==="');
    Lines.Add('  if not isLoaded():');
    Lines.Add('    stderr.writeLine("[FATAL] LingoFuse64.dll not found")');
    Lines.Add('    quit(1)');
    Lines.Add('  setQuiet(true)');
    Lines.Add('  setOverlapConnection(true)');
    Lines.Add('  setWaitConnectionReadyOk(false)');
    Lines.Add('  resetPrepare()');
    Lines.Add('  if prepareService(ServiceEndpoint, ServiceEndpoint) < 0:');
    Lines.Add('    stderr.writeLine("[FATAL] prepareService failed")');
    Lines.Add('    quit(1)');
    Lines.Add('  let app = CreateAndRegisterABIApp()');
    Lines.Add('  app.registerCall("LF_TEST_WHOAMI", "service-side whoami helper", cbWhoami)');
    Lines.Add('  app.registerNotify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", cbAskCallMe)');
    Lines.Add('  app.registerCall("LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", cbReportIdentity)');
    Lines.Add('  setP2PName(ServiceP2PName)');
    Lines.Add('  RegisterAllP2PABIAPIs()');
    Lines.Add('  registerP2PCall("LF_TEST_WHOAMI", "service-side whoami helper", cbWhoami)');
    Lines.Add('  registerP2PNotify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", cbAskCallMe)');
    Lines.Add('  if prepareClient(ServiceEndpoint, app) < 0:');
    Lines.Add('    stderr.writeLine("[FATAL] prepareClient failed")');
    Lines.Add('    app.close()');
    Lines.Add('    shutdown()');
    Lines.Add('    quit(1)');
    Lines.Add('  if not prepareDone():');
    Lines.Add('    stderr.writeLine("[FATAL] prepareDone failed")');
    Lines.Add('    app.close()');
    Lines.Add('    shutdown()');
    Lines.Add('    quit(1)');
    Lines.Add('  echo "[OK] Service ready on ", ServiceEndpoint');
    Lines.Add('  echo "[OK] App name : ", ServiceAppName');
    Lines.Add('  echo "[OK] P2P name : ", ServiceP2PName');
    Lines.Add('  echo "[OK] Press Enter to shut down"');
    Lines.Add('  discard stdin.readLine()');
    Lines.Add('  exitMainThread()');
    Lines.Add('  app.close()');
    Lines.Add('  shutdown()');
    Lines.Add('  echo "[OK] Shutdown complete"');
    Lines.Add('');
    Lines.Add('main()');
    Result := Lines;
  finally
  end;
end;

function GenerateABICallTestNimCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, AppName, Endpoint, P2PName: TP_String;
  i: integer;
  BaseName: TP_String;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  AppName := NormalizedUnit + '_abi';
  Endpoint := 'ipc:' + AppName.Text;
  P2PName := NormalizedUnit + '_service_test_p2p';
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('# Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('import std/[os, strutils]');
    Lines.Add('import lingofuse');
    Lines.Add('import ' + NormalizedUnit + '_abi_call as abi');
    Lines.Add('');
    Lines.Add('const');
    Lines.Add('  CallEndpoint = ' + NimStrLit(Endpoint));
    Lines.Add('  CallAppName = ' + NimStrLit(AppName));
    Lines.Add('  CallP2PName = ' + NimStrLit(P2PName));
    Lines.Add('  ClientAppName = "LF_TEST_CLIENT_SELF"');
    Lines.Add('');
    Lines.Add('var');
    Lines.Add('  gPass = 0');
    Lines.Add('  gFail = 0');
    Lines.Add('  gSkip = 0');
    Lines.Add('  gServiceUid: TP2P_UID');
    Lines.Add('  gHasUid = false');
    Lines.Add('  gReportDone = false');
    Lines.Add('  gReportUid: TP2P_UID');
    Lines.Add('  gReportUidValid = false');
    Lines.Add('');
    Lines.Add('proc reportPass(label: string) =');
    Lines.Add('  inc gPass');
    Lines.Add('  echo "[PASS] ", label');
    Lines.Add('');
    Lines.Add('proc reportFail(label, reason: string) =');
    Lines.Add('  inc gFail');
    Lines.Add('  stderr.writeLine("[FAIL] ", label, " -- ", reason)');
    Lines.Add('');
    Lines.Add('proc reportSkip(label, reason: string) =');
    Lines.Add('  inc gSkip');
    Lines.Add('  echo "[SKIP] ", label, " -- ", reason');
    Lines.Add('');
    Lines.Add('proc cbReportIdentity(inp, outp: DataHandle) =');
    Lines.Add('  try:');
    Lines.Add('    let uid = inp.callerUid');
    Lines.Add('    if not uid.isZero:');
    Lines.Add('      gReportUid = uid');
    Lines.Add('      gReportUidValid = true');
    Lines.Add('    outp.writeUInt8(0''u8)');
    Lines.Add('    outp.writeString("identity received")');
    Lines.Add('    gReportDone = true');
    Lines.Add('  except CatchableError as e:');
    Lines.Add('    try:');
    Lines.Add('      outp.writeUInt8(0xFF''u8)');
    Lines.Add('      outp.writeString(e.msg)');
    Lines.Add('    except CatchableError:');
    Lines.Add('      discard');
    Lines.Add('');
    Lines.Add('proc probeServiceUid(): bool =');
    Lines.Add('  let req = newDataHandle("LF_TEST_WHOAMI")');
    Lines.Add('  try:');
    Lines.Add('    let res = call(CallAppName, req, 5000)');
    Lines.Add('    try:');
    Lines.Add('      if res.isNil or res.size == 0: return false');
    Lines.Add('      res.pos = 0');
    Lines.Add('      if res.readUInt8 != 0''u8: return false');
    Lines.Add('      let uid = res.readUid');
    Lines.Add('      discard res.readString');
    Lines.Add('      if uid.isZero: return false');
    Lines.Add('      discard uid');
    Lines.Add('      result = true');
    Lines.Add('    finally:');
    Lines.Add('      res.close()');
    Lines.Add('  except CatchableError as e:');
    Lines.Add('    stderr.writeLine("[INFO] whoami probe: ", e.msg)');
    Lines.Add('    result = false');
    Lines.Add('  finally:');
    Lines.Add('    req.close()');
    Lines.Add('');
    Lines.Add('proc askServiceCallMe(): bool =');
    Lines.Add('  gReportDone = false');
    Lines.Add('  gReportUidValid = false');
    Lines.Add('  let req = newDataHandle("LF_TEST_ASK_SERVICE_CALL_ME")');
    Lines.Add('  try:');
    Lines.Add('    req.writeString("LF_TEST_REPORT_SERVICE_IDENTITY")');
    Lines.Add('    req.resetCursor()');
    Lines.Add('    notify(CallAppName, req)');
    Lines.Add('  finally:');
    Lines.Add('    req.close()');
    Lines.Add('  for i in 0..<500:');
    Lines.Add('    if gReportDone: break');
    Lines.Add('    sleep(10)');
    Lines.Add('  if gReportDone and gReportUidValid:');
    Lines.Add('    gServiceUid = gReportUid');
    Lines.Add('    gHasUid = true');
    Lines.Add('    result = true');
    Lines.Add('  else:');
    Lines.Add('    result = false');
    Lines.Add('');

    for i := 0 to High(Funcs) do
    begin
      BaseName := MakeLowerFirst(ApiNames[i]);
      Lines.Add('proc test_' + ApiNames[i] + '() =');
      if Funcs[i].IsFunction then
      begin
        EmitSyncTest(Lines, Funcs[i], BaseName, '(app)', '', '  ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'Async', '(app_async)', '', '  ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'AsyncSeq', '(app_asyncseq)', '', '  ');
        Lines.Add('  if not gHasUid:');
        Lines.Add('    reportSkip(' + NimStrLit(Funcs[i].Name + '(uid)') + ', "no service UID")');
        Lines.Add('    reportSkip(' + NimStrLit(Funcs[i].Name + '(uid_async)') + ', "no service UID")');
        Lines.Add('    reportSkip(' + NimStrLit(Funcs[i].Name + '(uid_asyncseq)') + ', "no service UID")');
        Lines.Add('  else:');
        EmitSyncTest(Lines, Funcs[i], BaseName + 'Uid', '(uid)', 'gServiceUid', '    ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'UidAsync', '(uid_async)', 'gServiceUid', '    ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'UidAsyncSeq', '(uid_asyncseq)', 'gServiceUid', '    ');
        EmitSyncTest(Lines, Funcs[i], BaseName + 'P2PName', '(p2pname)', 'CallP2PName', '  ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'P2PNameAsync', '(p2pname_async)', 'CallP2PName', '  ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'P2PNameAsyncSeq', '(p2pname_asyncseq)', 'CallP2PName', '  ');
      end
      else
      begin
        EmitNotifyTest(Lines, Funcs[i], BaseName, '(app)', '', '  ');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'SeqNotify', '(app_seqnotify)', '', '  ');
        Lines.Add('  if not gHasUid:');
        Lines.Add('    reportSkip(' + NimStrLit(Funcs[i].Name + '(uid)') + ', "no service UID")');
        Lines.Add('    reportSkip(' + NimStrLit(Funcs[i].Name + '(uid_seqnotify)') + ', "no service UID")');
        Lines.Add('  else:');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'UidNotify', '(uid)', 'gServiceUid', '    ');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'UidSeqNotify', '(uid_seqnotify)', 'gServiceUid', '    ');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'P2PNameNotify', '(p2pname)', 'CallP2PName', '  ');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'P2PNameSeqNotify', '(p2pname_seqnotify)', 'CallP2PName', '  ');
      end;
      Lines.Add('');
    end;

    Lines.Add('proc main() =');
    Lines.Add('  echo "=== ' + UnitName.Text + ' ABI client test (Nim) ==="');
    Lines.Add('  echo "Endpoint: ", CallEndpoint');
    Lines.Add('  echo "AppName : ", CallAppName');
    Lines.Add('  echo "P2PName : ", CallP2PName');
    Lines.Add('  if not isLoaded():');
    Lines.Add('    stderr.writeLine("[FATAL] LingoFuse64.dll not found")');
    Lines.Add('    quit(1)');
    Lines.Add('  setQuiet(true)');
    Lines.Add('  setOverlapConnection(true)');
    Lines.Add('  setWaitConnectionReadyOk(false)');
    Lines.Add('  resetPrepare()');
    Lines.Add('  let clientApp = newAppHandle(ClientAppName, "client test app")');
    Lines.Add('  clientApp.registerCall("LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", cbReportIdentity)');
    Lines.Add('  if prepareClient(CallEndpoint, clientApp) < 0:');
    Lines.Add('    stderr.writeLine("[FATAL] prepareClient failed")');
    Lines.Add('    clientApp.close()');
    Lines.Add('    shutdown()');
    Lines.Add('    quit(1)');
    Lines.Add('  if not prepareDone():');
    Lines.Add('    stderr.writeLine("[FATAL] prepareDone failed")');
    Lines.Add('    clientApp.close()');
    Lines.Add('    shutdown()');
    Lines.Add('    quit(1)');
    Lines.Add('  echo "[READY] Client online"');
    Lines.Add('  if not waitForApi(CallAppName, "Add", 20000):');
    Lines.Add('    stderr.writeLine("[WARN] service not detected; proceeding anyway")');
    Lines.Add('  else:');
    Lines.Add('    echo "[OK] service app visible"');
    Lines.Add('  if probeServiceUid():');
    Lines.Add('    echo "[OK] service reachable (whoami)"');
    Lines.Add('  else:');
    Lines.Add('    echo "[WARN] whoami probe failed"');
    Lines.Add('  if askServiceCallMe():');
    Lines.Add('    echo "[OK] service callback probe; UID captured"');
    Lines.Add('  else:');
    Lines.Add('    echo "[WARN] no service UID; UID tests will be skipped"');
    Lines.Add('  sleep(500)');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      Lines.Add('  test_' + ApiNames[i] + '()');
    Lines.Add('');
    Lines.Add('  echo "Passed: ", gPass, ", Failed: ", gFail, ", Skipped: ", gSkip');
    Lines.Add('  exitMainThread()');
    Lines.Add('  clientApp.close()');
    Lines.Add('  shutdown()');
    Lines.Add('  if gFail == 0:');
    Lines.Add('    echo "[OK] Client test complete"');
    Lines.Add('    quit(0)');
    Lines.Add('  else:');
    Lines.Add('    quit(2)');
    Lines.Add('');
    Lines.Add('main()');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('nim', 'xxx_abi_service_test.nim', gkTest,
    'Nim ABI service test program', @GenerateABIServiceTestNimCode);
  RegisterGenerator('nim', 'xxx_abi_call_test.nim', gkTest,
    'Nim ABI call test program', @GenerateABICallTestNimCode);
end.