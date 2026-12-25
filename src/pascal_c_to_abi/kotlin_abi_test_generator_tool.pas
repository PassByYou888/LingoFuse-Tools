unit kotlin_abi_test_generator_tool;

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

function GenerateABIServiceTestKotlinCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestKotlinCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_Kotlin_Decl(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'Int'
  else if T.Same('int64') then Result := 'Long'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'Long'
  else if T.Same('word') then Result := 'Int'
  else if T.Same('smallint') then Result := 'Short'
  else if T.Same('shortint') or T.Same('int8') then Result := 'Byte'
  else if T.Same('byte') then Result := 'Int'
  else if T.Same('uint64') then Result := 'Long'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'Double'
  else if T.Same('single') then Result := 'Float'
  else if IsStringABIType(T) then Result := 'String'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := 'ByteArray'
  else Result := '';
end;

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := ABI_Type_To_Kotlin_Decl(T) <> '';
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

function KotlinStrLit(const S: TP_String): TP_String;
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
    else if c = '$' then
    begin
      Result.Append('\');
      Result.Append('$');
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
  if T.Same('integer') or T.Same('longint') then
    Result := umlIntToStr(Index + 1).Text
  else if T.Same('int64') or T.Same('cardinal') or T.Same('dword') or
    T.Same('longword') or T.Same('uint64') then
    Result := umlIntToStr(Index + 1).Text + 'L'
  else if T.Same('word') then
    Result := umlIntToStr(Index + 1).Text
  else if T.Same('smallint') then
    Result := umlIntToStr(Index + 1).Text + '.toShort()'
  else if T.Same('shortint') or T.Same('int8') then
    Result := umlIntToStr(Index + 1).Text + '.toByte()'
  else if T.Same('byte') then
    Result := umlIntToStr(Index + 1).Text
  else if T.Same('double') or T.Same('extended') or T.Same('real') then
    Result := '1.5'
  else if T.Same('single') then
    Result := '1.5f'
  else if IsStringABIType(T) then
    Result := '"test"'
  else if ABI_Type_Is_LF_Binary_Data(T) then
    Result := 'byteArrayOf(1, 2)'
  else
    Result := '0';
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
  CallArgs, Lbl: string;
begin
  CallArgs := BuildArgList(F, ExtraArg);
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add(Ind + 'try {');
  Lines.Add(Ind + '    ' + BaseName.Text + '(' + CallArgs + ')');
  Lines.Add(Ind + '    reportPass(' + KotlinStrLit(Lbl) + ')');
  Lines.Add(Ind + '} catch (e: Throwable) {');
  Lines.Add(Ind + '    reportFail(' + KotlinStrLit(Lbl) + ', e.message ?: e.toString())');
  Lines.Add(Ind + '}');
end;

procedure EmitAsyncTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, ExtraArg, Ind: string);
var
  CallArgs, Lbl: string;
begin
  CallArgs := BuildArgList(F, ExtraArg);
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add(Ind + 'run {');
  Lines.Add(Ind + '    val done = java.util.concurrent.atomic.AtomicBoolean(false)');
  Lines.Add(Ind + '    val ok = java.util.concurrent.atomic.AtomicBoolean(true)');
  Lines.Add(Ind + '    val emsg = java.util.concurrent.atomic.AtomicReference("")');
  if CallArgs <> '' then
    Lines.Add(Ind + '    val accepted = ' + BaseName.Text + '(' + CallArgs + ') { okv, _, em ->')
  else
    Lines.Add(Ind + '    val accepted = ' + BaseName.Text + ' { okv, _, em ->');
  Lines.Add(Ind + '        ok.set(okv)');
  Lines.Add(Ind + '        emsg.set(em)');
  Lines.Add(Ind + '        done.set(true)');
  Lines.Add(Ind + '    }');
  Lines.Add(Ind + '    if (!accepted) {');
  Lines.Add(Ind + '        reportFail(' + KotlinStrLit(Lbl) + ', "dispatch rejected")');
  Lines.Add(Ind + '    } else {');
  Lines.Add(Ind + '        var i = 0');
  Lines.Add(Ind + '        while (i < 1000 && !done.get()) { Thread.sleep(10); i++ }');
  Lines.Add(Ind + '        if (done.get() && ok.get()) {');
  Lines.Add(Ind + '            reportPass(' + KotlinStrLit(Lbl) + ')');
  Lines.Add(Ind + '        } else if (done.get()) {');
  Lines.Add(Ind + '            reportFail(' + KotlinStrLit(Lbl) + ', emsg.get())');
  Lines.Add(Ind + '        } else {');
  Lines.Add(Ind + '            reportFail(' + KotlinStrLit(Lbl) + ', "timeout")');
  Lines.Add(Ind + '        }');
  Lines.Add(Ind + '    }');
  Lines.Add(Ind + '}');
end;

procedure EmitNotifyTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, ExtraArg, Ind: string);
var
  CallArgs, Lbl: string;
begin
  CallArgs := BuildArgList(F, ExtraArg);
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add(Ind + 'try {');
  Lines.Add(Ind + '    ' + BaseName.Text + '(' + CallArgs + ')');
  Lines.Add(Ind + '    reportPass(' + KotlinStrLit(Lbl) + ')');
  Lines.Add(Ind + '} catch (e: Throwable) {');
  Lines.Add(Ind + '    reportFail(' + KotlinStrLit(Lbl) + ', e.message ?: e.toString())');
  Lines.Add(Ind + '}');
end;

function GenerateABIServiceTestKotlinCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('import kotlin.system.exitProcess');
    Lines.Add('import lingofuse.AppHandle');
    Lines.Add('import lingofuse.DataHandle');
    Lines.Add('import lingofuse.Framework');
    Lines.Add('import lingofuse.Options');
    Lines.Add('import lingofuse.P2PRegistry');
    Lines.Add('import lingofuse.address.Target');
    Lines.Add('');
    Lines.Add('const val SERVICE_ENDPOINT: String = ' + KotlinStrLit(Endpoint));
    Lines.Add('const val SERVICE_APP_NAME: String = ' + KotlinStrLit(AppName));
    Lines.Add('const val SERVICE_P2P_NAME: String = ' + KotlinStrLit(P2PName));
    Lines.Add('');
    Lines.Add('fun cbWhoami(inp: DataHandle, outp: DataHandle) {');
    Lines.Add('    try {');
    Lines.Add('        val uid = inp.p2pUid()');
    Lines.Add('        outp.writeUInt8(0)');
    Lines.Add('        outp.writeUid(uid)');
    Lines.Add('        outp.writeString("service")');
    Lines.Add('    } catch (e: Throwable) {');
    Lines.Add('        outp.position = 0L');
    Lines.Add('        outp.setSize(0L)');
    Lines.Add('        outp.writeUInt8(0xFF)');
    Lines.Add('        outp.writeString(e.message ?: e.toString())');
    Lines.Add('    }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fun cbAskCallMe(inp: DataHandle) {');
    Lines.Add('    try {');
    Lines.Add('        val uid = inp.p2pUid()');
    Lines.Add('        if (uid.all { it == 0.toByte() }) return');
    Lines.Add('        inp.readString()');
    Lines.Add('        val req = DataHandle("LF_TEST_REPORT_SERVICE_IDENTITY")');
    Lines.Add('        try {');
    Lines.Add('            req.writeString("service initiates call")');
    Lines.Add('            req.position = 0L');
    Lines.Add('            Framework.asyncCall(Target.Uid(uid), req)');
    Lines.Add('        } finally {');
    Lines.Add('            req.close()');
    Lines.Add('        }');
    Lines.Add('    } catch (e: Throwable) {');
    Lines.Add('        System.err.println("[SERVICE] ask_call_me: " + (e.message ?: e.toString()))');
    Lines.Add('    }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fun cbReportIdentity(inp: DataHandle, outp: DataHandle) {');
    Lines.Add('    try {');
    Lines.Add('        outp.writeUInt8(0)');
    Lines.Add('        outp.writeString("identity received")');
    Lines.Add('    } catch (e: Throwable) {');
    Lines.Add('        outp.position = 0L');
    Lines.Add('        outp.setSize(0L)');
    Lines.Add('        outp.writeUInt8(0xFF)');
    Lines.Add('        outp.writeString(e.message ?: e.toString())');
    Lines.Add('    }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fun main() {');
    Lines.Add('    println("=== ' + UnitName.Text + ' ABI service test (Kotlin) ===")');
    Lines.Add('    Options.setQuiet(true)');
    Lines.Add('    Options.setOverlapConnection(true)');
    Lines.Add('    Options.setWaitConnectionReadyOk(false)');
    Lines.Add('    Framework.resetPrepare()');
    Lines.Add('    if (Framework.prepareService(SERVICE_ENDPOINT, SERVICE_ENDPOINT) <= 0) {');
    Lines.Add('        System.err.println("[FATAL] prepareService failed")');
    Lines.Add('        exitProcess(1)');
    Lines.Add('    }');
    Lines.Add('    val app = CreateAndRegisterABIApp()');
    Lines.Add('    app.registerCall("LF_TEST_WHOAMI", "service-side whoami helper", ::cbWhoami)');
    Lines.Add('    app.registerNotify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", ::cbAskCallMe)');
    Lines.Add('    app.registerCall("LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", ::cbReportIdentity)');
    Lines.Add('    Options.setP2pName(SERVICE_P2P_NAME)');
    Lines.Add('    RegisterAllP2PABIAPIs()');
    Lines.Add('    P2PRegistry.registerCall("LF_TEST_WHOAMI", "service-side whoami helper", ::cbWhoami)');
    Lines.Add('    P2PRegistry.registerNotify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", ::cbAskCallMe)');
    Lines.Add('    if (Framework.prepareClient(SERVICE_ENDPOINT, app) <= 0) {');
    Lines.Add('        System.err.println("[FATAL] prepareClient failed")');
    Lines.Add('        P2PRegistry.clear()');
    Lines.Add('        app.close()');
    Lines.Add('        Framework.shutdown()');
    Lines.Add('        exitProcess(1)');
    Lines.Add('    }');
    Lines.Add('    if (Framework.prepareDone() != 1) {');
    Lines.Add('        System.err.println("[FATAL] prepareDone failed")');
    Lines.Add('        P2PRegistry.clear()');
    Lines.Add('        app.close()');
    Lines.Add('        Framework.shutdown()');
    Lines.Add('        exitProcess(1)');
    Lines.Add('    }');
    Lines.Add('    println("[OK] Service ready on " + SERVICE_ENDPOINT)');
    Lines.Add('    println("[OK] App name : " + SERVICE_APP_NAME)');
    Lines.Add('    println("[OK] P2P name : " + SERVICE_P2P_NAME)');
    Lines.Add('    println("[OK] Press Enter to shut down")');
    Lines.Add('    System.`in`.read()');
    Lines.Add('    Framework.exitMainThread()');
    Lines.Add('    P2PRegistry.clear()');
    Lines.Add('    app.close()');
    Lines.Add('    Framework.shutdown()');
    Lines.Add('    println("[OK] Shutdown complete")');
    Lines.Add('}');
    Result := Lines;
  finally
  end;
end;

function GenerateABICallTestKotlinCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('import kotlin.system.exitProcess');
    Lines.Add('import lingofuse.DataHandle');
    Lines.Add('import lingofuse.Framework');
    Lines.Add('import lingofuse.LingoFuseStatus');
    Lines.Add('import lingofuse.Options');
    Lines.Add('import lingofuse.address.Target');
    Lines.Add('');
    Lines.Add('const val CALL_ENDPOINT: String = ' + KotlinStrLit(Endpoint));
    Lines.Add('const val CALL_APP_NAME: String = ' + KotlinStrLit(AppName));
    Lines.Add('const val CALL_P2P_NAME: String = ' + KotlinStrLit(P2PName));
    Lines.Add('const val CLIENT_APP_NAME: String = "LF_TEST_CLIENT_SELF"');
    Lines.Add('');
    Lines.Add('object TestState {');
    Lines.Add('    @Volatile var reportDone: Boolean = false');
    Lines.Add('    @Volatile var reportUid: ByteArray? = null');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('var gPass: Int = 0');
    Lines.Add('var gFail: Int = 0');
    Lines.Add('var gSkip: Int = 0');
    Lines.Add('var gServiceUid: ByteArray? = null');
    Lines.Add('');
    Lines.Add('fun reportPass(label: String) {');
    Lines.Add('    gPass++');
    Lines.Add('    println("[PASS] " + label)');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fun reportFail(label: String, reason: String) {');
    Lines.Add('    gFail++');
    Lines.Add('    System.err.println("[FAIL] " + label + " -- " + reason)');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fun reportSkip(label: String, reason: String) {');
    Lines.Add('    gSkip++');
    Lines.Add('    println("[SKIP] " + label + " -- " + reason)');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fun cbReportIdentity(inp: DataHandle, outp: DataHandle) {');
    Lines.Add('    try {');
    Lines.Add('        val uid = inp.p2pUid()');
    Lines.Add('        if (uid.any { it != 0.toByte() }) TestState.reportUid = uid');
    Lines.Add('        outp.writeUInt8(0)');
    Lines.Add('        outp.writeString("identity received")');
    Lines.Add('        TestState.reportDone = true');
    Lines.Add('    } catch (e: Throwable) {');
    Lines.Add('        try {');
    Lines.Add('            outp.position = 0L');
    Lines.Add('            outp.setSize(0L)');
    Lines.Add('            outp.writeUInt8(0xFF)');
    Lines.Add('            outp.writeString(e.message ?: e.toString())');
    Lines.Add('        } catch (_: Throwable) {');
    Lines.Add('        }');
    Lines.Add('    }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fun probeServiceUid(): Boolean {');
    Lines.Add('    val req = DataHandle("LF_TEST_WHOAMI")');
    Lines.Add('    try {');
    Lines.Add('        val res = Framework.call(Target.App(CALL_APP_NAME), req, 5000L)');
    Lines.Add('        try {');
    Lines.Add('            if (res.size == 0L) return false');
    Lines.Add('            res.position = 0L');
    Lines.Add('            if (res.readUInt8() != 0) return false');
    Lines.Add('            val uid = res.readUid()');
    Lines.Add('            res.readString()');
    Lines.Add('            return uid.any { it != 0.toByte() }');
    Lines.Add('        } finally {');
    Lines.Add('            res.close()');
    Lines.Add('        }');
    Lines.Add('    } catch (e: Throwable) {');
    Lines.Add('        System.err.println("[INFO] whoami probe: " + (e.message ?: e.toString()))');
    Lines.Add('        return false');
    Lines.Add('    } finally {');
    Lines.Add('        req.close()');
    Lines.Add('    }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fun askServiceCallMe(): Boolean {');
    Lines.Add('    TestState.reportDone = false');
    Lines.Add('    TestState.reportUid = null');
    Lines.Add('    val req = DataHandle("LF_TEST_ASK_SERVICE_CALL_ME")');
    Lines.Add('    try {');
    Lines.Add('        req.writeString("LF_TEST_REPORT_SERVICE_IDENTITY")');
    Lines.Add('        req.position = 0L');
    Lines.Add('        Framework.notify(Target.App(CALL_APP_NAME), req)');
    Lines.Add('    } finally {');
    Lines.Add('        req.close()');
    Lines.Add('    }');
    Lines.Add('    var i = 0');
    Lines.Add('    while (i < 500 && !TestState.reportDone) { Thread.sleep(10); i++ }');
    Lines.Add('    val uid = TestState.reportUid');
    Lines.Add('    if (TestState.reportDone && uid != null && uid.any { it != 0.toByte() }) {');
    Lines.Add('        gServiceUid = uid');
    Lines.Add('        return true');
    Lines.Add('    }');
    Lines.Add('    return false');
    Lines.Add('}');
    Lines.Add('');

    for i := 0 to High(Funcs) do
    begin
      BaseName := MakeLowerFirst(ApiNames[i]);
      Lines.Add('fun test_' + ApiNames[i] + '() {');
      if Funcs[i].IsFunction then
      begin
        EmitSyncTest(Lines, Funcs[i], BaseName, '(app)', '', '    ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'Async', '(app_async)', '', '    ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'AsyncSeq', '(app_asyncseq)', '', '    ');
        Lines.Add('    val suid = gServiceUid');
        Lines.Add('    if (suid == null) {');
        Lines.Add('        reportSkip(' + KotlinStrLit(Funcs[i].Name + '(uid)') + ', "no service UID")');
        Lines.Add('        reportSkip(' + KotlinStrLit(Funcs[i].Name + '(uid_async)') + ', "no service UID")');
        Lines.Add('        reportSkip(' + KotlinStrLit(Funcs[i].Name + '(uid_asyncseq)') + ', "no service UID")');
        Lines.Add('    } else {');
        EmitSyncTest(Lines, Funcs[i], BaseName + 'Uid', '(uid)', 'suid', '        ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'UidAsync', '(uid_async)', 'suid', '        ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'UidAsyncSeq', '(uid_asyncseq)', 'suid', '        ');
        Lines.Add('    }');
        EmitSyncTest(Lines, Funcs[i], BaseName + 'P2PName', '(p2pname)', 'CALL_P2P_NAME', '    ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'P2PNameAsync', '(p2pname_async)', 'CALL_P2P_NAME', '    ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'P2PNameAsyncSeq', '(p2pname_asyncseq)', 'CALL_P2P_NAME', '    ');
      end
      else
      begin
        EmitNotifyTest(Lines, Funcs[i], BaseName, '(app)', '', '    ');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'SeqNotify', '(app_seqnotify)', '', '    ');
        Lines.Add('    val suid = gServiceUid');
        Lines.Add('    if (suid == null) {');
        Lines.Add('        reportSkip(' + KotlinStrLit(Funcs[i].Name + '(uid)') + ', "no service UID")');
        Lines.Add('        reportSkip(' + KotlinStrLit(Funcs[i].Name + '(uid_seqnotify)') + ', "no service UID")');
        Lines.Add('    } else {');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'UidNotify', '(uid)', 'suid', '        ');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'UidSeqNotify', '(uid_seqnotify)', 'suid', '        ');
        Lines.Add('    }');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'P2PNameNotify', '(p2pname)', 'CALL_P2P_NAME', '    ');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'P2PNameSeqNotify', '(p2pname_seqnotify)', 'CALL_P2P_NAME', '    ');
      end;
      Lines.Add('}');
      Lines.Add('');
    end;

    Lines.Add('fun main() {');
    Lines.Add('    println("=== ' + UnitName.Text + ' ABI client test (Kotlin) ===")');
    Lines.Add('    println("Endpoint: " + CALL_ENDPOINT)');
    Lines.Add('    println("AppName : " + CALL_APP_NAME)');
    Lines.Add('    println("P2PName : " + CALL_P2P_NAME)');
    Lines.Add('    Options.setQuiet(true)');
    Lines.Add('    Options.setOverlapConnection(true)');
    Lines.Add('    Options.setWaitConnectionReadyOk(false)');
    Lines.Add('    Framework.resetPrepare()');
    Lines.Add('    val clientApp = lingofuse.AppHandle(CLIENT_APP_NAME, "client test app")');
    Lines.Add('    clientApp.registerCall("LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", ::cbReportIdentity)');
    Lines.Add('    if (Framework.prepareClient(CALL_ENDPOINT, clientApp) <= 0) {');
    Lines.Add('        System.err.println("[FATAL] prepareClient failed")');
    Lines.Add('        clientApp.close()');
    Lines.Add('        Framework.shutdown()');
    Lines.Add('        exitProcess(1)');
    Lines.Add('    }');
    Lines.Add('    if (Framework.prepareDone() != 1) {');
    Lines.Add('        System.err.println("[FATAL] prepareDone failed")');
    Lines.Add('        clientApp.close()');
    Lines.Add('        Framework.shutdown()');
    Lines.Add('        exitProcess(1)');
    Lines.Add('    }');
    Lines.Add('    println("[READY] Client online")');
    Lines.Add('    if (!LingoFuseStatus.waitForApi(CALL_APP_NAME, "Add", 20000L)) {');
    Lines.Add('        System.err.println("[WARN] service not detected; proceeding anyway")');
    Lines.Add('    } else {');
    Lines.Add('        println("[OK] service app visible")');
    Lines.Add('    }');
    Lines.Add('    if (probeServiceUid()) {');
    Lines.Add('        println("[OK] service reachable (whoami)")');
    Lines.Add('    } else {');
    Lines.Add('        System.err.println("[WARN] whoami probe failed")');
    Lines.Add('    }');
    Lines.Add('    if (askServiceCallMe()) {');
    Lines.Add('        println("[OK] service callback probe; UID captured")');
    Lines.Add('    } else {');
    Lines.Add('        System.err.println("[WARN] no service UID; UID tests will be skipped")');
    Lines.Add('    }');
    Lines.Add('    Thread.sleep(500)');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      Lines.Add('    test_' + ApiNames[i] + '()');
    Lines.Add('');
    Lines.Add('    println("Passed: " + gPass + ", Failed: " + gFail + ", Skipped: " + gSkip)');
    Lines.Add('    Framework.exitMainThread()');
    Lines.Add('    clientApp.close()');
    Lines.Add('    Framework.shutdown()');
    Lines.Add('    if (gFail == 0) {');
    Lines.Add('        println("[OK] Client test complete")');
    Lines.Add('        exitProcess(0)');
    Lines.Add('    } else {');
    Lines.Add('        exitProcess(2)');
    Lines.Add('    }');
    Lines.Add('}');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('kotlin', 'xxx_abi_service_test.kt', gkTest,
    'Kotlin ABI service test program', @GenerateABIServiceTestKotlinCode);
  RegisterGenerator('kotlin', 'xxx_abi_call_test.kt', gkTest,
    'Kotlin ABI call test program', @GenerateABICallTestKotlinCode);
end.
