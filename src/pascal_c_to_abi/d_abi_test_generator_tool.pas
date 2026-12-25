unit d_abi_test_generator_tool;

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

function GenerateABIServiceTestDCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestDCode(Model: TPascal_Func_Model): TPascalStringList;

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

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := T.Same('integer') or T.Same('longint') or T.Same('int64') or
    T.Same('cardinal') or T.Same('dword') or T.Same('longword') or
    T.Same('word') or T.Same('smallint') or T.Same('shortint') or T.Same('int8') or
    T.Same('byte') or T.Same('uint64') or T.Same('double') or T.Same('extended') or
    T.Same('real') or T.Same('single') or IsStringABIType(T) or ABI_Type_Is_LF_Binary_Data(T);
end;

function IsFloatABIType(const T: TP_String): boolean;
begin
  Result := T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single');
end;

function ABI_Type_To_D_Decl(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'int'
  else if T.Same('int64') then Result := 'long'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'uint'
  else if T.Same('word') then Result := 'ushort'
  else if T.Same('smallint') then Result := 'short'
  else if T.Same('shortint') or T.Same('int8') then Result := 'byte'
  else if T.Same('byte') then Result := 'ubyte'
  else if T.Same('uint64') then Result := 'ulong'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'double'
  else if T.Same('single') then Result := 'float'
  else if IsStringABIType(T) then Result := 'string'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := 'ubyte[]'
  else Result := '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeLowerFirst(const S: TP_String): TP_String;
begin
  Result := S;
  if Result.Len > 0 then
  begin
    if (Result[1] >= 'A') and (Result[1] <= 'Z') then
      Result[1] := Chr(Ord(Result[1]) + 32);
  end;
end;

function DStrLit(const S: TP_String): TP_String;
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

function SampleArg(const T: TP_String; Index: integer): string;
begin
  if T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single') then
    Result := '1.5'
  else if IsStringABIType(T) then
    Result := '"test"'
  else if ABI_Type_Is_LF_Binary_Data(T) then
    Result := 'cast(ubyte[])[1, 2]'
  else if T.Same('uint64') then
    Result := 'cast(ulong) ' + umlIntToStr(Index + 1).Text
  else if T.Same('int64') then
    Result := 'cast(long) ' + umlIntToStr(Index + 1).Text
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then
    Result := 'cast(uint) ' + umlIntToStr(Index + 1).Text
  else if T.Same('word') then
    Result := 'cast(ushort) ' + umlIntToStr(Index + 1).Text
  else if T.Same('smallint') then
    Result := 'cast(short) ' + umlIntToStr(Index + 1).Text
  else if T.Same('shortint') or T.Same('int8') then
    Result := 'cast(byte) ' + umlIntToStr(Index + 1).Text
  else if T.Same('byte') then
    Result := 'cast(ubyte) ' + umlIntToStr(Index + 1).Text
  else
    Result := umlIntToStr(Index + 1).Text;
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

function GenerateABIServiceTestDCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi (D). Do not edit by hand.');
    Lines.Add('module ' + NormalizedUnit.Text + '_abi_service_test;');
    Lines.Add('import lingofuse;');
    Lines.Add('import std.stdio;');
    Lines.Add('import std.conv;');
    Lines.Add('import std.process : environment;');
    Lines.Add('import ' + NormalizedUnit.Text + '_abi_service;');
    Lines.Add('');
    Lines.Add('enum string ServiceEndpoint = ' + DStrLit(Endpoint) + ';');
    Lines.Add('enum string ServiceAppName = ' + DStrLit(AppName) + ';');
    Lines.Add('enum string ServiceP2PName = ' + DStrLit(P2PName) + ';');
    Lines.Add('');
    Lines.Add('Framework g_fw;');
    Lines.Add('');
    Lines.Add('void cbWhoami(DataHandle inp, DataHandle outp)');
    Lines.Add('{');
    Lines.Add('    try');
    Lines.Add('    {');
    Lines.Add('        auto uid = inp.p2pUid();');
    Lines.Add('        outp.writeU8(0);');
    Lines.Add('        outp.writeUid(uid);');
    Lines.Add('        outp.writeString(inp.p2pName());');
    Lines.Add('    }');
    Lines.Add('    catch (Exception e)');
    Lines.Add('    {');
    Lines.Add('        outp.writeU8(255);');
    Lines.Add('        outp.writeString(e.msg);');
    Lines.Add('    }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('void onAskResult(int tag, DataHandle res)');
    Lines.Add('{');
    Lines.Add('    if (tag == 0 && res.isNil()) {}');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('void cbAskCallMe(DataHandle inp)');
    Lines.Add('{');
    Lines.Add('    try');
    Lines.Add('    {');
    Lines.Add('        auto uid = inp.p2pUid();');
    Lines.Add('        inp.readString();');
    Lines.Add('        auto req = newDataHandle("LF_TEST_REPORT_SERVICE_IDENTITY");');
    Lines.Add('        req.writeString("service initiates call");');
    Lines.Add('        req.rewind();');
    Lines.Add('        g_fw.sendUidAsync(uid, req, 900001, delegate(int tag, DataHandle res) { onAskResult(tag, res); });');
    Lines.Add('        req.close();');
    Lines.Add('    }');
    Lines.Add('    catch (Exception e)');
    Lines.Add('    {');
    Lines.Add('        stderr.writeln("[SERVICE] ask_call_me: ", e.msg);');
    Lines.Add('    }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('void cbReportIdentity(DataHandle inp, DataHandle outp)');
    Lines.Add('{');
    Lines.Add('    outp.writeU8(0);');
    Lines.Add('    outp.writeString("identity received");');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('int main()');
    Lines.Add('{');
    Lines.Add('    writeln("=== ' + UnitName.Text + ' ABI service test (D) ===");');
    Lines.Add('    if (!isLoaded())');
    Lines.Add('    {');
    Lines.Add('        auto rt = environment.get("LF_RUNTIME", "LingoFuse64.dll");');
    Lines.Add('        if (!loadRuntime(rt))');
    Lines.Add('        {');
    Lines.Add('            stderr.writeln("[FATAL] LingoFuse64.dll not found: ", lastError());');
    Lines.Add('            return 1;');
    Lines.Add('        }');
    Lines.Add('    }');
    Lines.Add('    setQuiet(true);');
    Lines.Add('    setOverlapConnection(true);');
    Lines.Add('    setWaitConnectionReadyOk(false);');
    Lines.Add('    resetPrepare();');
    Lines.Add('    if (prepareService(ServiceEndpoint, ServiceEndpoint) < 0)');
    Lines.Add('    {');
    Lines.Add('        stderr.writeln("[FATAL] prepareService failed");');
    Lines.Add('        return 1;');
    Lines.Add('    }');
    Lines.Add('    auto fw = new Framework();');
    Lines.Add('    g_fw = fw;');
    Lines.Add('    auto app = createAndRegisterApp(fw);');
    Lines.Add('    fw.registerCall(app, "LF_TEST_WHOAMI", "service-side whoami helper", delegate(DataHandle a, DataHandle b) { cbWhoami(a, b); });');
    Lines.Add('    fw.registerNotify(app, "LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", delegate(DataHandle a) { cbAskCallMe(a); });');
    Lines.Add('    fw.registerCall(app, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", delegate(DataHandle a, DataHandle b) { cbReportIdentity(a, b); });');
    Lines.Add('    setP2pName(ServiceP2PName);');
    Lines.Add('    registerP2pApis(fw);');
    Lines.Add('    fw.registerP2pCall("LF_TEST_WHOAMI", "service-side whoami helper", delegate(DataHandle a, DataHandle b) { cbWhoami(a, b); });');
    Lines.Add('    fw.registerP2pNotify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", delegate(DataHandle a) { cbAskCallMe(a); });');
    Lines.Add('    if (prepareClient(ServiceEndpoint, app) < 0)');
    Lines.Add('    {');
    Lines.Add('        stderr.writeln("[FATAL] prepareClient failed");');
    Lines.Add('        app.close();');
    Lines.Add('        shutdown();');
    Lines.Add('        return 1;');
    Lines.Add('    }');
    Lines.Add('    if (!prepareDone())');
    Lines.Add('    {');
    Lines.Add('        stderr.writeln("[FATAL] prepareDone failed");');
    Lines.Add('        app.close();');
    Lines.Add('        shutdown();');
    Lines.Add('        return 1;');
    Lines.Add('    }');
    Lines.Add('    writeln("[OK] Service ready on ", ServiceEndpoint);');
    Lines.Add('    writeln("[OK] App name : ", ServiceAppName);');
    Lines.Add('    writeln("[OK] P2P name : ", ServiceP2PName);');
    Lines.Add('    auto runSecStr = environment.get("LF_TEST_SECONDS", "");');
    Lines.Add('    if (runSecStr.length > 0 && to!long(runSecStr) > 0)');
    Lines.Add('    {');
    Lines.Add('        auto endAt = nowMs() + to!long(runSecStr) * 1000;');
    Lines.Add('        while (nowMs() < endAt) fw.pumpOnce(50);');
    Lines.Add('    }');
    Lines.Add('    else');
    Lines.Add('    {');
    Lines.Add('        writeln("[OK] Press Enter to shut down");');
    Lines.Add('        readln();');
    Lines.Add('    }');
    Lines.Add('    app.close();');
    Lines.Add('    shutdown();');
    Lines.Add('    writeln("[OK] Shutdown complete");');
    Lines.Add('    return 0;');
    Lines.Add('}');
    Result := Lines;
  finally
  end;
end;

procedure EmitSyncTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, PrefixArgs: string);
var
  CallArgs, Lbl: string;
begin
  CallArgs := BuildArgList(F, PrefixArgs);
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add('    {');
  Lines.Add('        try');
  Lines.Add('        {');
  if F.IsFunction then
    Lines.Add('            auto v = ' + BaseName.Text + '(' + CallArgs + ');')
  else
    Lines.Add('            ' + BaseName.Text + '(' + CallArgs + ');');
  Lines.Add('            reportPass(' + DStrLit(Lbl).Text + ');');
  Lines.Add('        }');
  Lines.Add('        catch (Exception e) { reportFail(' + DStrLit(Lbl).Text + ', e.msg); }');
  Lines.Add('    }');
end;

procedure EmitAsyncTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, PrefixArgs: string);
var
  CallArgs, Lbl, RetDecl: string;
begin
  CallArgs := BuildArgList(F, PrefixArgs);
  Lbl := F.Name.Text + LabelSuffix;
  RetDecl := ABI_Type_To_D_Decl(F.ReturnType).Text;
  Lines.Add('    {');
  Lines.Add('        bool done = false;');
  Lines.Add('        bool aok = false;');
  Lines.Add('        string amsg = "";');
  if CallArgs <> '' then
    Lines.Add('        auto accepted = ' + BaseName.Text + '(g_fw, ' + CallArgs +
      ', delegate(bool ok, ' + RetDecl + ' v, string em) { done = true; aok = ok; amsg = em; });')
  else
    Lines.Add('        auto accepted = ' + BaseName.Text +
      '(g_fw, delegate(bool ok, ' + RetDecl + ' v, string em) { done = true; aok = ok; amsg = em; });');
  Lines.Add('        if (!accepted)');
  Lines.Add('            reportFail(' + DStrLit(Lbl).Text + ', "dispatch rejected");');
  Lines.Add('        else');
  Lines.Add('        {');
  Lines.Add('            auto endAt = nowMs() + 5000;');
  Lines.Add('            while (!done && nowMs() < endAt) g_fw.pumpOnce(20);');
  Lines.Add('            if (done && aok) reportPass(' + DStrLit(Lbl).Text + ');');
  Lines.Add('            else if (done) reportFail(' + DStrLit(Lbl).Text + ', amsg);');
  Lines.Add('            else reportFail(' + DStrLit(Lbl).Text + ', "timeout");');
  Lines.Add('        }');
  Lines.Add('    }');
end;

procedure EmitNotifyTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, PrefixArgs: string);
var
  CallArgs, Lbl: string;
begin
  CallArgs := BuildArgList(F, PrefixArgs);
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add('    {');
  Lines.Add('        try');
  Lines.Add('        {');
  Lines.Add('            ' + BaseName.Text + '(' + CallArgs + ');');
  Lines.Add('            reportPass(' + DStrLit(Lbl).Text + ');');
  Lines.Add('        }');
  Lines.Add('        catch (Exception e) { reportFail(' + DStrLit(Lbl).Text + ', e.msg); }');
  Lines.Add('    }');
end;

function GenerateABICallTestDCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, AppName, Endpoint, P2PName, BaseName, WaitApi: TP_String;
  i: integer;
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
  if Length(Funcs) > 0 then WaitApi := ApiNames[0] else WaitApi := 'Add';
  Lines := TPascalStringList.Create;
  try
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi (D). Do not edit by hand.');
    Lines.Add('module ' + NormalizedUnit.Text + '_abi_call_test;');
    Lines.Add('import lingofuse;');
    Lines.Add('import std.stdio;');
    Lines.Add('import std.process : environment;');
    Lines.Add('import core.stdc.stdlib : exit;');
    Lines.Add('import ' + NormalizedUnit.Text + '_abi_call;');
    Lines.Add('');
    Lines.Add('enum string CallEndpoint = ' + DStrLit(Endpoint) + ';');
    Lines.Add('enum string CallAppName = ' + DStrLit(AppName) + ';');
    Lines.Add('enum string CallP2PName = ' + DStrLit(P2PName) + ';');
    Lines.Add('enum string ClientAppName = "LF_TEST_CLIENT_SELF";');
    Lines.Add('');
    Lines.Add('int g_pass = 0;');
    Lines.Add('int g_fail = 0;');
    Lines.Add('int g_skip = 0;');
    Lines.Add('bool g_has_uid = false;');
    Lines.Add('ubyte[32] g_service_uid;');
    Lines.Add('bool g_report_done = false;');
    Lines.Add('ubyte[32] g_report_uid;');
    Lines.Add('bool g_report_uid_valid = false;');
    Lines.Add('Framework g_fw;');
    Lines.Add('');
    Lines.Add('void reportPass(string label) { g_pass++; writeln("[PASS] ", label); }');
    Lines.Add('void reportFail(string label, string reason) { g_fail++; stderr.writeln("[FAIL] ", label, " -- ", reason); }');
    Lines.Add('void reportSkip(string label, string reason) { g_skip++; writeln("[SKIP] ", label, " -- ", reason); }');
    Lines.Add('');
    Lines.Add('bool isValidUid(const(ubyte)[] uid)');
    Lines.Add('{');
    Lines.Add('    if (uid.length < 32) return false;');
    Lines.Add('    foreach (b; uid[0 .. 32]) if (b != 0) return true;');
    Lines.Add('    return false;');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('void cbReportIdentity(DataHandle inp, DataHandle outp)');
    Lines.Add('{');
    Lines.Add('    try');
    Lines.Add('    {');
    Lines.Add('        auto uid = inp.p2pUid();');
    Lines.Add('        if (isValidUid(uid))');
    Lines.Add('        {');
    Lines.Add('            g_report_uid = uid;');
    Lines.Add('            g_report_uid_valid = true;');
    Lines.Add('        }');
    Lines.Add('        outp.writeU8(0);');
    Lines.Add('        outp.writeString("identity received");');
    Lines.Add('        g_report_done = true;');
    Lines.Add('    }');
    Lines.Add('    catch (Exception e)');
    Lines.Add('    {');
    Lines.Add('        outp.writeU8(255);');
    Lines.Add('        outp.writeString(e.msg);');
    Lines.Add('    }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('bool probeServiceUid()');
    Lines.Add('{');
    Lines.Add('    auto req = newDataHandle("LF_TEST_WHOAMI");');
    Lines.Add('    scope(exit) req.close();');
    Lines.Add('    try');
    Lines.Add('    {');
    Lines.Add('        auto res = call(CallAppName, req, 5000);');
    Lines.Add('        scope(exit) res.close();');
    Lines.Add('        if (res.isNil() || res.size() == 0) return false;');
    Lines.Add('        res.rewind();');
    Lines.Add('        if (res.readU8() != 0) return false;');
    Lines.Add('        auto uid = res.readUid();');
    Lines.Add('        res.readString();');
    Lines.Add('        return isValidUid(uid);');
    Lines.Add('    }');
    Lines.Add('    catch (Exception e)');
    Lines.Add('    {');
    Lines.Add('        stderr.writeln("[INFO] whoami probe: ", e.msg);');
    Lines.Add('        return false;');
    Lines.Add('    }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('bool askServiceCallMe()');
    Lines.Add('{');
    Lines.Add('    g_report_done = false;');
    Lines.Add('    g_report_uid_valid = false;');
    Lines.Add('    auto req = newDataHandle("LF_TEST_ASK_SERVICE_CALL_ME");');
    Lines.Add('    try');
    Lines.Add('    {');
    Lines.Add('        req.writeString("LF_TEST_REPORT_SERVICE_IDENTITY");');
    Lines.Add('        req.rewind();');
    Lines.Add('        notify(CallAppName, req);');
    Lines.Add('    }');
    Lines.Add('    catch (Exception e)');
    Lines.Add('    {');
    Lines.Add('        stderr.writeln("[INFO] ask_service_call_me: ", e.msg);');
    Lines.Add('        req.close();');
    Lines.Add('        return false;');
    Lines.Add('    }');
    Lines.Add('    req.close();');
    Lines.Add('    auto endAt = nowMs() + 5000;');
    Lines.Add('    while (!g_report_done && nowMs() < endAt) g_fw.pumpOnce(50);');
    Lines.Add('    if (g_report_done && g_report_uid_valid)');
    Lines.Add('    {');
    Lines.Add('        g_service_uid = g_report_uid;');
    Lines.Add('        g_has_uid = true;');
    Lines.Add('        return true;');
    Lines.Add('    }');
    Lines.Add('    return false;');
    Lines.Add('}');
    Lines.Add('');

    for i := 0 to High(Funcs) do
    begin
      BaseName := MakeLowerFirst(ApiNames[i]);
      Lines.Add('void test_' + ApiNames[i].Text + '()');
      Lines.Add('{');
      if Funcs[i].IsFunction then
      begin
        EmitSyncTest(Lines, Funcs[i], BaseName, '(app)', '');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'Async', '(app_async)', '');
        Lines.Add('    if (!g_has_uid)');
        Lines.Add('    {');
        Lines.Add('        reportSkip(' + DStrLit(Funcs[i].Name + '(uid)').Text + ', "no service UID");');
        Lines.Add('        reportSkip(' + DStrLit(Funcs[i].Name + '(uid_async)').Text + ', "no service UID");');
        Lines.Add('    }');
        Lines.Add('    else');
        Lines.Add('    {');
        EmitSyncTest(Lines, Funcs[i], BaseName + 'Uid', '(uid)', 'g_service_uid');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'UidAsync', '(uid_async)', 'g_service_uid');
        Lines.Add('    }');
        EmitSyncTest(Lines, Funcs[i], BaseName + 'P2pName', '(p2pname)', 'CallP2PName');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'P2pNameAsync', '(p2pname_async)', 'CallP2PName');
      end
      else
      begin
        EmitNotifyTest(Lines, Funcs[i], BaseName, '(app)', '');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'SeqNotify', '(app_seqnotify)', '');
        Lines.Add('    if (!g_has_uid) reportSkip(' + DStrLit(Funcs[i].Name + '(uid)').Text + ', "no service UID");');
        Lines.Add('    else');
        Lines.Add('    {');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'UidNotify', '(uid)', 'g_service_uid');
        Lines.Add('    }');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'P2pNameNotify', '(p2pname)', 'CallP2PName');
      end;
      Lines.Add('}');
      Lines.Add('');
    end;

    Lines.Add('int main()');
    Lines.Add('{');
    Lines.Add('    writeln("=== ' + UnitName.Text + ' ABI client test (D) ===");');
    Lines.Add('    writeln("Endpoint: ", CallEndpoint);');
    Lines.Add('    writeln("AppName : ", CallAppName);');
    Lines.Add('    writeln("P2PName : ", CallP2PName);');
    Lines.Add('    if (!isLoaded())');
    Lines.Add('    {');
    Lines.Add('        auto rt = environment.get("LF_RUNTIME", "LingoFuse64.dll");');
    Lines.Add('        if (!loadRuntime(rt))');
    Lines.Add('        {');
    Lines.Add('            stderr.writeln("[FATAL] LingoFuse64.dll not found: ", lastError());');
    Lines.Add('            return 1;');
    Lines.Add('        }');
    Lines.Add('    }');
    Lines.Add('    setQuiet(true);');
    Lines.Add('    setOverlapConnection(true);');
    Lines.Add('    setWaitConnectionReadyOk(false);');
    Lines.Add('    resetPrepare();');
    Lines.Add('    auto fw = new Framework();');
    Lines.Add('    g_fw = fw;');
    Lines.Add('    auto clientApp = fw.newApp(ClientAppName, "client test app");');
    Lines.Add('    fw.registerCall(clientApp, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", delegate(DataHandle a, DataHandle b) { cbReportIdentity(a, b); });');
    Lines.Add('    if (prepareClient(CallEndpoint, clientApp) < 0)');
    Lines.Add('    {');
    Lines.Add('        stderr.writeln("[FATAL] prepareClient failed");');
    Lines.Add('        clientApp.close();');
    Lines.Add('        shutdown();');
    Lines.Add('        return 1;');
    Lines.Add('    }');
    Lines.Add('    if (!prepareDone())');
    Lines.Add('    {');
    Lines.Add('        stderr.writeln("[FATAL] prepareDone failed");');
    Lines.Add('        clientApp.close();');
    Lines.Add('        shutdown();');
    Lines.Add('        return 1;');
    Lines.Add('    }');
    Lines.Add('    writeln("[READY] Client online");');
    Lines.Add('    if (!waitForApi(CallAppName, ' + DStrLit(WaitApi).Text + ', 20000))');
    Lines.Add('        stderr.writeln("[WARN] service not detected; proceeding anyway");');
    Lines.Add('    else');
    Lines.Add('        writeln("[OK] service app visible");');
    Lines.Add('    if (probeServiceUid())');
    Lines.Add('        writeln("[OK] service reachable (whoami)");');
    Lines.Add('    else');
    Lines.Add('        writeln("[WARN] whoami probe failed");');
    Lines.Add('    if (askServiceCallMe())');
    Lines.Add('        writeln("[OK] service callback probe; UID captured");');
    Lines.Add('    else');
    Lines.Add('        writeln("[WARN] no service UID; UID tests will be skipped");');
    Lines.Add('    sleepMs(500);');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      Lines.Add('    test_' + ApiNames[i].Text + '();');
    Lines.Add('');
    Lines.Add('    writeln("Passed: ", g_pass, ", Failed: ", g_fail, ", Skipped: ", g_skip);');
    Lines.Add('    clientApp.close();');
    Lines.Add('    shutdown();');
    Lines.Add('    if (g_fail == 0)');
    Lines.Add('    {');
    Lines.Add('        writeln("[OK] Client test complete");');
    Lines.Add('        return 0;');
    Lines.Add('    }');
    Lines.Add('    return 2;');
    Lines.Add('}');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('d', 'xxx_abi_service_test.d', gkTest,
    'D ABI service test program', @GenerateABIServiceTestDCode);
  RegisterGenerator('d', 'xxx_abi_call_test.d', gkTest,
    'D ABI call test program', @GenerateABICallTestDCode);
end.