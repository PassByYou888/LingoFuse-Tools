unit vb_abi_test_generator_tool;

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

function GenerateABIServiceTestVBCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestVBCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_VB_Decl(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'Integer'
  else if T.Same('int64') then Result := 'Long'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'UInteger'
  else if T.Same('word') then Result := 'UShort'
  else if T.Same('smallint') then Result := 'Short'
  else if T.Same('shortint') or T.Same('int8') then Result := 'SByte'
  else if T.Same('byte') then Result := 'Byte'
  else if T.Same('uint64') then Result := 'ULong'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'Double'
  else if T.Same('single') then Result := 'Single'
  else if IsStringABIType(T) then Result := 'String'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := 'Byte()'
  else Result := '';
end;

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := ABI_Type_To_VB_Decl(T) <> '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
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

function SafeVBProcName(const S: TP_String): TP_String;
begin
  Result := S;
  if S.Same('sub') or S.Same('function') or S.Same('property') or S.Same('get') or
     S.Same('set') or S.Same('read') or S.Same('write') or S.Same('close') or
     S.Same('open') or S.Same('print') or S.Same('input') or S.Same('type') or
     S.Same('error') or S.Same('resume') or S.Same('declare') or S.Same('call') or
     S.Same('event') or S.Same('operator') or S.Same('delegate') or S.Same('class') or
     S.Same('module') or S.Same('string') or S.Same('object') or S.Same('default') or
     S.Same('new') or S.Same('delete') or S.Same('end') or S.Same('if') or
     S.Same('then') or S.Same('else') or S.Same('for') or S.Same('next') or
     S.Same('while') or S.Same('do') or S.Same('loop') or S.Same('return') or
     S.Same('exit') or S.Same('select') or S.Same('case') or S.Same('try') or
     S.Same('catch') or S.Same('finally') or S.Same('throw') or S.Same('using') or
     S.Same('with') or S.Same('namespace') or S.Same('interface') or S.Same('enum') or
     S.Same('structure') or S.Same('boolean') or S.Same('integer') or S.Same('long') or
     S.Same('short') or S.Same('byte') or S.Same('single') or S.Same('double') or
     S.Same('char') or S.Same('date') or S.Same('decimal') or S.Same('true') or
     S.Same('false') or S.Same('nothing') or S.Same('me') or S.Same('shared') or
     S.Same('static') or S.Same('dim') or S.Same('const') or S.Same('imports') or
     S.Same('inherits') or S.Same('implements') or S.Same('handles') or S.Same('async') or
     S.Same('await') or S.Same('yield') or S.Same('from') or S.Same('in') or
     S.Same('is') or S.Same('as') or S.Same('and') or S.Same('or') or
     S.Same('not') or S.Same('xor') or S.Same('mod') then
    Result := S + '_';
end;
function VBStrLit(const S: TP_String): TP_String;
var
  i: integer;
  c: TP_Char;
begin
  Result := '"';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if c = '"' then
      Result.Append('""')
    else if (c = #10) or (c = #13) or (c = #9) then
      Result.Append(' ')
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
  else if T.Same('int64') then
    Result := umlIntToStr(Index + 1).Text + 'L'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then
    Result := umlIntToStr(Index + 1).Text + 'UI'
  else if T.Same('word') then
    Result := umlIntToStr(Index + 1).Text + 'US'
  else if T.Same('smallint') then
    Result := umlIntToStr(Index + 1).Text + 'S'
  else if T.Same('shortint') or T.Same('int8') then
    Result := 'CType(' + umlIntToStr(Index + 1).Text + ', SByte)'
  else if T.Same('byte') then
    Result := 'CByte(' + umlIntToStr(Index + 1).Text + ')'
  else if T.Same('uint64') then
    Result := umlIntToStr(Index + 1).Text + 'UL'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then
    Result := '1.5'
  else if T.Same('single') then
    Result := '1.5F'
  else if IsStringABIType(T) then
    Result := '"test"'
  else if ABI_Type_Is_LF_Binary_Data(T) then
    Result := 'New Byte() {1, 2}'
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
  Lines.Add(Ind + 'Try');
  if F.IsFunction then
    Lines.Add(Ind + '    Dim v = ' + BaseName.Text + '(' + CallArgs + ')')
  else
    Lines.Add(Ind + '    ' + BaseName.Text + '(' + CallArgs + ')');
  Lines.Add(Ind + '    ReportPass(' + VBStrLit(Lbl) + ')');
  Lines.Add(Ind + 'Catch ex As Exception');
  Lines.Add(Ind + '    ReportFail(' + VBStrLit(Lbl) + ', ex.Message)');
  Lines.Add(Ind + 'End Try');
end;

procedure EmitAsyncTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, ExtraArg, Ind: string);
var
  CallArgs, Lbl: string;
begin
  CallArgs := BuildArgList(F, ExtraArg);
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add(Ind + 'Try');
  Lines.Add(Ind + '    Dim v = ' + BaseName.Text + '(' + CallArgs + ').GetAwaiter().GetResult()');
  Lines.Add(Ind + '    ReportPass(' + VBStrLit(Lbl) + ')');
  Lines.Add(Ind + 'Catch ex As Exception');
  Lines.Add(Ind + '    ReportFail(' + VBStrLit(Lbl) + ', ex.Message)');
  Lines.Add(Ind + 'End Try');
end;

procedure EmitNotifyTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, ExtraArg, Ind: string);
var
  CallArgs, Lbl: string;
begin
  CallArgs := BuildArgList(F, ExtraArg);
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add(Ind + 'Try');
  Lines.Add(Ind + '    ' + BaseName.Text + '(' + CallArgs + ')');
  Lines.Add(Ind + '    ReportPass(' + VBStrLit(Lbl) + ')');
  Lines.Add(Ind + 'Catch ex As Exception');
  Lines.Add(Ind + '    ReportFail(' + VBStrLit(Lbl) + ', ex.Message)');
  Lines.Add(Ind + 'End Try');
end;

function GenerateABIServiceTestVBCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  UnitName, NormalizedUnit, AppName, Endpoint, P2PName: TP_String;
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
  Lines := TPascalStringList.Create;
  try
    Lines.Add(''' Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('Imports LingoFuse');
    Lines.Add('Imports System.Threading.Tasks');
    Lines.Add('');
    Lines.Add('Module Program');
    Lines.Add('');
    Lines.Add('    Private Const SERVICE_ENDPOINT As String = ' + VBStrLit(Endpoint));
    Lines.Add('    Private Const SERVICE_APP_NAME As String = ' + VBStrLit(AppName));
    Lines.Add('    Private Const SERVICE_P2P_NAME As String = ' + VBStrLit(P2PName));
    Lines.Add('');
    Lines.Add('    Private Sub CbWhoami(inp As LfData, outp As LfData)');
    Lines.Add('        Try');
    Lines.Add('            Dim uid As LfUid = inp.GetSenderUid()');
    Lines.Add('            outp.WriteUInt8(0)');
    Lines.Add('            outp.WriteBytes(uid.ToByteArray())');
    Lines.Add('            outp.WriteString("service")');
    Lines.Add('        Catch ex As Exception');
    Lines.Add('            outp.Position = 0');
    Lines.Add('            outp.Size = 0');
    Lines.Add('            outp.WriteUInt8(&HFF)');
    Lines.Add('            outp.WriteString(ex.Message)');
    Lines.Add('        End Try');
    Lines.Add('    End Sub');
    Lines.Add('');
    Lines.Add('    Private Sub CbAskCallMe(inp As LfData)');
    Lines.Add('        Try');
    Lines.Add('            Dim uid As LfUid = inp.GetSenderUid()');
    Lines.Add('            If uid.IsEmpty Then Return');
    Lines.Add('            inp.ReadString()');
    Lines.Add('            Task.Run(Sub()');
    Lines.Add('                Dim req As New LfData("LF_TEST_REPORT_SERVICE_IDENTITY")');
    Lines.Add('                Try');
    Lines.Add('                    req.WriteString("service initiates call")');
    Lines.Add('                    req.Position = 0');
    Lines.Add('                    Dim rep As LfData = LfFramework.CallByUid(uid, req, 5000UL)');
    Lines.Add('                    If rep IsNot Nothing Then rep.Dispose()');
    Lines.Add('                Catch ex As Exception');
    Lines.Add('                    Console.Error.WriteLine("[SERVICE] ask_call_me: " & ex.Message)');
    Lines.Add('                Finally');
    Lines.Add('                    req.Dispose()');
    Lines.Add('                End Try');
    Lines.Add('            End Sub)');
    Lines.Add('        Catch ex As Exception');
    Lines.Add('            Console.Error.WriteLine("[SERVICE] ask_call_me: " & ex.Message)');
    Lines.Add('        End Try');
    Lines.Add('    End Sub');
    Lines.Add('');
    Lines.Add('    Private Sub CbReportIdentity(inp As LfData, outp As LfData)');
    Lines.Add('        Try');
    Lines.Add('            outp.WriteUInt8(0)');
    Lines.Add('            outp.WriteString("identity received")');
    Lines.Add('        Catch ex As Exception');
    Lines.Add('            outp.Position = 0');
    Lines.Add('            outp.Size = 0');
    Lines.Add('            outp.WriteUInt8(&HFF)');
    Lines.Add('            outp.WriteString(ex.Message)');
    Lines.Add('        End Try');
    Lines.Add('    End Sub');
    Lines.Add('');
    Lines.Add('    Private Sub UnregisterAllP2P()');
    Lines.Add('        LfFramework.UnregisterP2P("LF_TEST_WHOAMI")');
    Lines.Add('        LfFramework.UnregisterP2P("LF_TEST_ASK_SERVICE_CALL_ME")');
    for i := 0 to High(Funcs) do
      Lines.Add('        LfFramework.UnregisterP2P(' + VBStrLit(ApiNames[i]) + ')');
    Lines.Add('    End Sub');
    Lines.Add('');
    Lines.Add('    Sub Main()');
    Lines.Add('        Console.WriteLine("=== ' + UnitName.Text + ' ABI service test (Visual Basic) ===")');
    Lines.Add('        LfOptions.Quiet = True');
    Lines.Add('        LfOptions.OverlapConnection = True');
    Lines.Add('        LfOptions.WaitConnectionReadyOk = False');
    Lines.Add('        LfFramework.ResetPrepare()');
    Lines.Add('        If LfFramework.PrepareService(SERVICE_ENDPOINT, SERVICE_ENDPOINT) = -1 Then');
    Lines.Add('            Console.Error.WriteLine("[FATAL] PrepareService failed")');
    Lines.Add('            Environment.Exit(1)');
    Lines.Add('        End If');
    Lines.Add('        Dim app As LfApp = CreateAndRegisterABIApp()');
    Lines.Add('        app.RegisterCall("LF_TEST_WHOAMI", "service-side whoami helper", AddressOf CbWhoami)');
    Lines.Add('        app.RegisterNotify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", AddressOf CbAskCallMe)');
    Lines.Add('        app.RegisterCall("LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", AddressOf CbReportIdentity)');
    Lines.Add('        LfOptions.P2PName = SERVICE_P2P_NAME');
    Lines.Add('        RegisterAllP2PABIAPIs()');
    Lines.Add('        LfFramework.RegisterP2PCall("LF_TEST_WHOAMI", "service-side whoami helper", AddressOf CbWhoami)');
    Lines.Add('        LfFramework.RegisterP2PNotify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", AddressOf CbAskCallMe)');
    Lines.Add('        If LfFramework.PrepareClient(SERVICE_ENDPOINT, app) = -1 Then');
    Lines.Add('            Console.Error.WriteLine("[FATAL] PrepareClient failed")');
    Lines.Add('            app.Dispose()');
    Lines.Add('            LfFramework.Shutdown()');
    Lines.Add('            Environment.Exit(1)');
    Lines.Add('        End If');
    Lines.Add('        Dim done As Integer = LfFramework.PrepareDone()');
    Lines.Add('        If done <> 1 AndAlso Not LfFramework.CheckMainThread() Then');
    Lines.Add('            Console.Error.WriteLine("[FATAL] PrepareDone failed")');
    Lines.Add('            app.Dispose()');
    Lines.Add('            LfFramework.Shutdown()');
    Lines.Add('            Environment.Exit(1)');
    Lines.Add('        End If');
    Lines.Add('        Console.WriteLine("[OK] Service ready on " & SERVICE_ENDPOINT)');
    Lines.Add('        Console.WriteLine("[OK] App name : " & SERVICE_APP_NAME)');
    Lines.Add('        Console.WriteLine("[OK] P2P name : " & SERVICE_P2P_NAME)');
    Lines.Add('        Console.WriteLine("[OK] Press Enter to shut down")');
    Lines.Add('        Console.ReadLine()');
    Lines.Add('        LfFramework.ExitMainThread()');
    Lines.Add('        UnregisterAllP2P()');
    Lines.Add('        app.Dispose()');
    Lines.Add('        LfFramework.Shutdown()');
    Lines.Add('        Console.WriteLine("[OK] Shutdown complete")');
    Lines.Add('    End Sub');
    Lines.Add('');
    Lines.Add('End Module');
    Result := Lines;
  finally
  end;
end;

function GenerateABICallTestVBCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add(''' Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('Imports LingoFuse');
    Lines.Add('Imports System.Threading');
    Lines.Add('Imports System.Threading.Tasks');
    Lines.Add('');
    Lines.Add('Module Program');
    Lines.Add('');
    Lines.Add('    Private Const CALL_ENDPOINT As String = ' + VBStrLit(Endpoint));
    Lines.Add('    Private Const CALL_APP_NAME As String = ' + VBStrLit(AppName));
    Lines.Add('    Private Const CALL_P2P_NAME As String = ' + VBStrLit(P2PName));
    Lines.Add('    Private Const CLIENT_APP_NAME As String = "LF_TEST_CLIENT_SELF"');
    Lines.Add('');
    Lines.Add('    Private ReadOnly gLock As New Object()');
    Lines.Add('    Private gPass As Integer = 0');
    Lines.Add('    Private gFail As Integer = 0');
    Lines.Add('    Private gSkip As Integer = 0');
    Lines.Add('    Private gServiceUid As LfUid');
    Lines.Add('    Private gHasUid As Boolean = False');
    Lines.Add('    Private gReportDone As Boolean = False');
    Lines.Add('    Private gReportUid As LfUid');
    Lines.Add('    Private gReportUidValid As Boolean = False');
    Lines.Add('');
    Lines.Add('    Private Sub ReportPass(label As String)');
    Lines.Add('        gPass += 1');
    Lines.Add('        Console.WriteLine("[PASS] " & label)');
    Lines.Add('    End Sub');
    Lines.Add('');
    Lines.Add('    Private Sub ReportFail(label As String, reason As String)');
    Lines.Add('        gFail += 1');
    Lines.Add('        Console.Error.WriteLine("[FAIL] " & label & " -- " & reason)');
    Lines.Add('    End Sub');
    Lines.Add('');
    Lines.Add('    Private Sub ReportSkip(label As String, reason As String)');
    Lines.Add('        gSkip += 1');
    Lines.Add('        Console.WriteLine("[SKIP] " & label & " -- " & reason)');
    Lines.Add('    End Sub');
    Lines.Add('');
    Lines.Add('    Private Sub CbReportIdentity(inp As LfData, outp As LfData)');
    Lines.Add('        Try');
    Lines.Add('            Dim uid As LfUid = inp.GetSenderUid()');
    Lines.Add('            outp.WriteUInt8(0)');
    Lines.Add('            outp.WriteString("identity received")');
    Lines.Add('            SyncLock gLock');
    Lines.Add('                If Not uid.IsEmpty Then');
    Lines.Add('                    gReportUid = uid');
    Lines.Add('                    gReportUidValid = True');
    Lines.Add('                End If');
    Lines.Add('                gReportDone = True');
    Lines.Add('            End SyncLock');
    Lines.Add('        Catch ex As Exception');
    Lines.Add('            Try');
    Lines.Add('                outp.Position = 0');
    Lines.Add('                outp.Size = 0');
    Lines.Add('                outp.WriteUInt8(&HFF)');
    Lines.Add('                outp.WriteString(ex.Message)');
    Lines.Add('            Catch');
    Lines.Add('            End Try');
    Lines.Add('        End Try');
    Lines.Add('    End Sub');
    Lines.Add('');
    Lines.Add('    Private Function ProbeServiceUid() As Boolean');
    Lines.Add('        Dim req As New LfData("LF_TEST_WHOAMI")');
    Lines.Add('        Try');
    Lines.Add('            Dim res As LfData = LfFramework.Call(CALL_APP_NAME, req, 5000UL)');
    Lines.Add('            Try');
    Lines.Add('                If res.Size = 0 Then Return False');
    Lines.Add('                res.Position = 0');
    Lines.Add('                If res.ReadUInt8() <> 0 Then Return False');
    Lines.Add('                Dim uid As LfUid = LfUid.FromBytes(res.ReadBytesExact(LfUid.SizeInBytes))');
    Lines.Add('                res.ReadString()');
    Lines.Add('                Return Not uid.IsEmpty');
    Lines.Add('            Finally');
    Lines.Add('                res.Dispose()');
    Lines.Add('            End Try');
    Lines.Add('        Catch ex As Exception');
    Lines.Add('            Console.Error.WriteLine("[INFO] whoami probe: " & ex.Message)');
    Lines.Add('            Return False');
    Lines.Add('        Finally');
    Lines.Add('            req.Dispose()');
    Lines.Add('        End Try');
    Lines.Add('    End Function');
    Lines.Add('');
    Lines.Add('    Private Function AskServiceCallMe() As Boolean');
    Lines.Add('        SyncLock gLock');
    Lines.Add('            gReportDone = False');
    Lines.Add('            gReportUidValid = False');
    Lines.Add('        End SyncLock');
    Lines.Add('        Dim req As New LfData("LF_TEST_ASK_SERVICE_CALL_ME")');
    Lines.Add('        Try');
    Lines.Add('            req.WriteString("LF_TEST_REPORT_SERVICE_IDENTITY")');
    Lines.Add('            req.Position = 0');
    Lines.Add('            LfFramework.Notify(CALL_APP_NAME, req)');
    Lines.Add('        Finally');
    Lines.Add('            req.Dispose()');
    Lines.Add('        End Try');
    Lines.Add('        Dim i As Integer = 0');
    Lines.Add('        While i < 500');
    Lines.Add('            SyncLock gLock');
    Lines.Add('                If gReportDone Then Exit While');
    Lines.Add('            End SyncLock');
    Lines.Add('            Thread.Sleep(10)');
    Lines.Add('            i += 1');
    Lines.Add('        End While');
    Lines.Add('        SyncLock gLock');
    Lines.Add('            If gReportDone AndAlso gReportUidValid Then');
    Lines.Add('                gServiceUid = gReportUid');
    Lines.Add('                gHasUid = True');
    Lines.Add('                Return True');
    Lines.Add('            End If');
    Lines.Add('        End SyncLock');
    Lines.Add('        Return False');
    Lines.Add('    End Function');
    Lines.Add('');

    for i := 0 to High(Funcs) do
    begin
      BaseName := SafeVBProcName(MakeLowerFirst(ApiNames[i]));
      Lines.Add('    Private Sub Test_' + ApiNames[i] + '()');
      if Funcs[i].IsFunction then
      begin
        EmitSyncTest(Lines, Funcs[i], BaseName, '(app)', '', '        ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'Async', '(app_async)', '', '        ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'AsyncSeq', '(app_asyncseq)', '', '        ');
        Lines.Add('        If Not gHasUid Then');
        Lines.Add('            ReportSkip(' + VBStrLit(Funcs[i].Name + '(uid)') + ', "no service UID")');
        Lines.Add('            ReportSkip(' + VBStrLit(Funcs[i].Name + '(uid_async)') + ', "no service UID")');
        Lines.Add('            ReportSkip(' + VBStrLit(Funcs[i].Name + '(uid_asyncseq)') + ', "no service UID")');
        Lines.Add('        Else');
        EmitSyncTest(Lines, Funcs[i], BaseName + 'Uid', '(uid)', 'gServiceUid', '            ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'UidAsync', '(uid_async)', 'gServiceUid', '            ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'UidAsyncSeq', '(uid_asyncseq)', 'gServiceUid', '            ');
        Lines.Add('        End If');
        EmitSyncTest(Lines, Funcs[i], BaseName + 'P2PName', '(p2pname)', 'CALL_P2P_NAME', '        ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'P2PNameAsync', '(p2pname_async)', 'CALL_P2P_NAME', '        ');
        EmitAsyncTest(Lines, Funcs[i], BaseName + 'P2PNameAsyncSeq', '(p2pname_asyncseq)', 'CALL_P2P_NAME', '        ');
      end
      else
      begin
        EmitNotifyTest(Lines, Funcs[i], BaseName, '(app)', '', '        ');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'SeqNotify', '(app_seqnotify)', '', '        ');
        Lines.Add('        If Not gHasUid Then');
        Lines.Add('            ReportSkip(' + VBStrLit(Funcs[i].Name + '(uid)') + ', "no service UID")');
        Lines.Add('            ReportSkip(' + VBStrLit(Funcs[i].Name + '(uid_seqnotify)') + ', "no service UID")');
        Lines.Add('        Else');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'UidNotify', '(uid)', 'gServiceUid', '            ');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'UidSeqNotify', '(uid_seqnotify)', 'gServiceUid', '            ');
        Lines.Add('        End If');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'P2PNameNotify', '(p2pname)', 'CALL_P2P_NAME', '        ');
        EmitNotifyTest(Lines, Funcs[i], BaseName + 'P2PNameSeqNotify', '(p2pname_seqnotify)', 'CALL_P2P_NAME', '        ');
      end;
      Lines.Add('    End Sub');
      Lines.Add('');
    end;

    Lines.Add('    Function Main() As Integer');
    Lines.Add('        Console.WriteLine("=== ' + UnitName.Text + ' ABI client test (Visual Basic) ===")');
    Lines.Add('        Console.WriteLine("Endpoint: " & CALL_ENDPOINT)');
    Lines.Add('        Console.WriteLine("AppName : " & CALL_APP_NAME)');
    Lines.Add('        Console.WriteLine("P2PName : " & CALL_P2P_NAME)');
    Lines.Add('        LfOptions.Quiet = True');
    Lines.Add('        LfOptions.OverlapConnection = True');
    Lines.Add('        LfOptions.WaitConnectionReadyOk = False');
    Lines.Add('        LfFramework.ResetPrepare()');
    Lines.Add('        Dim clientApp As New LfApp(CLIENT_APP_NAME, "client test app")');
    Lines.Add('        clientApp.RegisterCall("LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", AddressOf CbReportIdentity)');
    Lines.Add('        If LfFramework.PrepareClient(CALL_ENDPOINT, clientApp) = -1 Then');
    Lines.Add('            Console.Error.WriteLine("[FATAL] PrepareClient failed")');
    Lines.Add('            clientApp.Dispose()');
    Lines.Add('            LfFramework.Shutdown()');
    Lines.Add('            Return 1');
    Lines.Add('        End If');
    Lines.Add('        Dim done As Integer = LfFramework.PrepareDone()');
    Lines.Add('        If done <> 1 AndAlso Not LfFramework.CheckMainThread() Then');
    Lines.Add('            Console.Error.WriteLine("[FATAL] PrepareDone failed")');
    Lines.Add('            clientApp.Dispose()');
    Lines.Add('            LfFramework.Shutdown()');
    Lines.Add('            Return 1');
    Lines.Add('        End If');
    Lines.Add('        Console.WriteLine("[READY] Client online")');
    Lines.Add('        Dim deadline As DateTime = DateTime.UtcNow.AddMilliseconds(20000)');
    Lines.Add('        While DateTime.UtcNow < deadline AndAlso Not (LfFramework.CheckApp(CALL_APP_NAME) AndAlso LfFramework.CheckApi(CALL_APP_NAME, "Add"))');
    Lines.Add('            Thread.Sleep(50)');
    Lines.Add('        End While');
    Lines.Add('        If LfFramework.CheckApp(CALL_APP_NAME) Then');
    Lines.Add('            Console.WriteLine("[OK] service app visible")');
    Lines.Add('        Else');
    Lines.Add('            Console.Error.WriteLine("[WARN] service not detected; proceeding anyway")');
    Lines.Add('        End If');
    Lines.Add('        If ProbeServiceUid() Then');
    Lines.Add('            Console.WriteLine("[OK] service reachable (whoami)")');
    Lines.Add('        Else');
    Lines.Add('            Console.Error.WriteLine("[WARN] whoami probe failed")');
    Lines.Add('        End If');
    Lines.Add('        If AskServiceCallMe() Then');
    Lines.Add('            Console.WriteLine("[OK] service callback probe; UID captured")');
    Lines.Add('        Else');
    Lines.Add('            Console.Error.WriteLine("[WARN] no service UID; UID tests will be skipped")');
    Lines.Add('        End If');
    Lines.Add('        Thread.Sleep(500)');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      Lines.Add('        Test_' + ApiNames[i] + '()');
    Lines.Add('');
    Lines.Add('        Console.WriteLine("Passed: " & gPass & ", Failed: " & gFail & ", Skipped: " & gSkip)');
    Lines.Add('        LfFramework.ExitMainThread()');
    Lines.Add('        clientApp.Dispose()');
    Lines.Add('        LfFramework.Shutdown()');
    Lines.Add('        If gFail = 0 Then');
    Lines.Add('            Console.WriteLine("[OK] Client test complete")');
    Lines.Add('            Return 0');
    Lines.Add('        End If');
    Lines.Add('        Return 2');
    Lines.Add('    End Function');
    Lines.Add('');
    Lines.Add('End Module');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('vb', 'xxx_abi_service_test.vb', gkTest,
    'Visual Basic ABI service test program', @GenerateABIServiceTestVBCode);
  RegisterGenerator('vb', 'xxx_abi_call_test.vb', gkTest,
    'Visual Basic ABI call test program', @GenerateABICallTestVBCode);
end.


