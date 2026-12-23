unit lean_abi_test_generator_tool;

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

function GenerateABIServiceTestLeanCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestLeanCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_Lean_Decl(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'Int32'
  else if T.Same('int64') then Result := 'Int64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'UInt32'
  else if T.Same('word') then Result := 'UInt16'
  else if T.Same('smallint') then Result := 'Int16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'Int8'
  else if T.Same('byte') then Result := 'UInt8'
  else if T.Same('uint64') then Result := 'UInt64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'Float'
  else if T.Same('single') then Result := 'Float32'
  else if IsStringABIType(T) then Result := 'String'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := 'List UInt8'
  else Result := '';
end;

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := ABI_Type_To_Lean_Decl(T) <> '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeLeanParam(const Name: TP_String; Index: integer): TP_String;
var
  i: integer;
  c: TP_Char;
begin
  Result := 'p_';
  if Name.Len = 0 then
  begin
    Result := Result + 'arg' + umlIntToStr(Index).Text;
    Exit;
  end;
  for i := 1 to Name.Len do
  begin
    c := Name[i];
    if (c = '_') or ((c >= 'a') and (c <= 'z')) or ((c >= 'A') and (c <= 'Z')) or
       ((i > 1) and (c >= '0') and (c <= '9')) then
      Result.Append(c)
    else
      Result.Append('_');
  end;
end;

function LeanStrLit(const S: TP_String): string;
var
  i: integer;
  c: TP_Char;
begin
  Result := '"';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if c = '"' then Result := Result + '\"'
    else if c = '\' then Result := Result + '\\'
    else if c = #10 then Result := Result + '\n'
    else if c = #13 then Result := Result + '\r'
    else if c = #9 then Result := Result + '\t'
    else Result := Result + c;
  end;
  Result := Result + '"';
end;

function StripCommentMarkers(const Line: TP_String): TP_String;
var
  T: TP_String;
begin
  T := Line.TrimChar(#32#9);
  if (T.Len >= 2) and (T[1] = '/') and (T[2] = '/') then T := T.GetString(3, T.Len + 1).TrimChar(#32#9);
  if T.Len > 0 then
  begin
    if T[1] = '{' then T := T.GetString(2, T.Len + 1).TrimChar(#32#9)
    else if (T.Len >= 2) and (T[1] = '(') and (T[2] = '*') then T := T.GetString(3, T.Len + 1).TrimChar(#32#9);
  end;
  if T.Len > 0 then
  begin
    if T[T.Len] = '}' then T := T.GetString(1, T.Len).TrimChar(#32#9)
    else if (T.Len >= 2) and (T[T.Len - 1] = '*') and (T[T.Len] = ')') then T := T.GetString(1, T.Len - 1).TrimChar(#32#9);
  end;
  Result := T;
end;

function GetFullDescription(const Comment: TP_String): TP_String;
var
  i, j: integer;
  Line: TP_String;
begin
  Result := '';
  if Comment.Len = 0 then Exit;
  i := 1;
  while i <= Comment.Len do
  begin
    j := i;
    while (j <= Comment.Len) and (Comment[j] <> #10) and (Comment[j] <> #13) do Inc(j);
    if j > i then
    begin
      Line := StripCommentMarkers(Comment.GetString(i, j));
      if (Line.Len > 0) and (Line[1] <> '@') then
      begin
        if Result.Len > 0 then Result.Append(' ');
        Result.Append(Line);
      end;
    end;
    i := j;
    while (i <= Comment.Len) and ((Comment[i] = #10) or (Comment[i] = #13)) do Inc(i);
  end;
  if Result.Len > 400 then Result := Result.GetString(1, 401);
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
  if ABI_Type_Is_LF_Binary_Data(T) then
    Result := '([1, 2, 3] : List UInt8)'
  else if IsStringABIType(T) then
    Result := LeanStrLit('test' + umlIntToStr(Index).Text)
  else if T.Same('single') then
    Result := '(2.5 : Float32)'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then
    Result := '(2.5 : Float)'
  else
    Result := umlIntToStr(1 + Index).Text;
end;

function SampleArgList(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ' ';
    Result := Result + SampleArg(F.Params[i].PascalType, i);
  end;
  if Result <> '' then Result := ' ' + Result;
end;

procedure EmitServiceTest(Lines: TPascalStringList; const UnitName, AppName, Endpoint, P2PName: TP_String);
begin
  Lines.Add('-- Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
  Lines.Add('import LingoFuse.Binding');
  Lines.Add('import ' + UnitName + '_abi_service');
  Lines.Add('open LingoFuse');
  Lines.Add('');
  Lines.Add('def serviceEndpoint : String := ' + LeanStrLit(Endpoint));
  Lines.Add('def serviceAppName : String := ' + LeanStrLit(AppName));
  Lines.Add('def serviceP2pName : String := ' + LeanStrLit(P2PName));
  Lines.Add('');
  Lines.Add('initialize gSvcFw : IO.Ref (Option Framework) ← IO.mkRef none');
  Lines.Add('initialize gSvcClientUid : IO.Ref (Option String) ← IO.mkRef none');
  Lines.Add('');
  Lines.Add('def abiAnyNonZero (s : String) : Bool := s.any (fun c => c != ''0'')');
  Lines.Add('');
  Lines.Add('def abiHexVal (c : Char) : UInt8 :=');
  Lines.Add('  if c >= ''0'' && c <= ''9'' then UInt8.ofNat (c.toNat - 48)');
  Lines.Add('  else if c >= ''a'' && c <= ''f'' then UInt8.ofNat (c.toNat - 87)');
  Lines.Add('  else if c >= ''A'' && c <= ''F'' then UInt8.ofNat (c.toNat - 55)');
  Lines.Add('  else 0');
  Lines.Add('');
  Lines.Add('def abiWriteUidHex (h : DataHandle) (s : String) : IO Unit := do');
  Lines.Add('  let cs := s.toList');
  Lines.Add('  for k in [0:32] do');
  Lines.Add('    let hi := abiHexVal (cs.getD (2 * k) ''0'')');
  Lines.Add('    let lo := abiHexVal (cs.getD (2 * k + 1) ''0'')');
  Lines.Add('    let _ ← writeU8 h (hi * 16 + lo)');
  Lines.Add('    pure ()');
  Lines.Add('');
  Lines.Add('def abiSvcWhoami (inp : DataHandle) (outp : DataHandle) : IO Unit := do');
  Lines.Add('  let uid ← p2pUid inp');
  Lines.Add('  if abiAnyNonZero uid then gSvcClientUid.set (some uid)');
  Lines.Add('  let _ ← setPos outp 0');
  Lines.Add('  let _ ← setSize outp 0');
  Lines.Add('  let _ ← writeU8 outp 0');
  Lines.Add('  abiWriteUidHex outp uid');
  Lines.Add('  let _ ← writeString outp "service"');
  Lines.Add('  pure ()');
  Lines.Add('');
  Lines.Add('def abiSvcAsyncIgnore (_tag : Nat) (_res : Option DataHandle) (_ok : Bool) : IO Unit := pure ()');
  Lines.Add('');
  Lines.Add('def abiSvcAskCallMe (inp : DataHandle) : IO Unit := do');
  Lines.Add('  let uid ← p2pUid inp');
  Lines.Add('  let _ ← readString inp');
  Lines.Add('  let mut target := uid');
  Lines.Add('  if !abiAnyNonZero target then');
  Lines.Add('    match ← gSvcClientUid.get with');
  Lines.Add('    | some cached => target := cached');
  Lines.Add('    | none => pure ()');
  Lines.Add('  if abiAnyNonZero target && target.length == 64 then');
  Lines.Add('    let req ← newData "LF_TEST_REPORT_SERVICE_IDENTITY"');
  Lines.Add('    let _ ← writeString req "service initiates call"');
  Lines.Add('    let _ ← setPos req 0');
  Lines.Add('    match ← gSvcFw.get with');
  Lines.Add('    | some fw =>');
  Lines.Add('      let ok ← uidAsyncCall fw target req 9001 abiSvcAsyncIgnore');
  Lines.Add('      destroy req');
  Lines.Add('      if !ok then pure () else pure ()');
  Lines.Add('    | none => destroy req');
  Lines.Add('  else');
  Lines.Add('    pure ()');
  Lines.Add('');
  Lines.Add('def abiSvcReportIdentity (inp : DataHandle) (outp : DataHandle) : IO Unit := do');
  Lines.Add('  let _ := inp');
  Lines.Add('  let _ ← setPos outp 0');
  Lines.Add('  let _ ← setSize outp 0');
  Lines.Add('  let _ ← writeU8 outp 0');
  Lines.Add('  let _ ← writeString outp "identity received"');
  Lines.Add('  pure ()');
  Lines.Add('');
  Lines.Add('partial def main : IO Unit := do');
  Lines.Add('  IO.println "=== ' + UnitName.Text + ' ABI service test (Lean 4) ==="');
  Lines.Add('  let rt := (← IO.getEnv "LF_RUNTIME").getD ""');
  Lines.Add('  let loaded ← loadRuntime rt');
  Lines.Add('  if !loaded then');
  Lines.Add('    let err ← lastError');
  Lines.Add('    IO.eprintln s!"[FATAL] cannot load LingoFuse runtime: {err}"');
  Lines.Add('    IO.Process.exit 2');
  Lines.Add('  setQuiet true');
  Lines.Add('  setOverlapConnection true');
  Lines.Add('  setWaitConnectionReadyOk false');
  Lines.Add('  resetPrepare');
  Lines.Add('  let rc ← prepareService serviceEndpoint serviceEndpoint');
  Lines.Add('  if rc < 0 then');
  Lines.Add('    IO.eprintln "[FATAL] prepare_service failed"');
  Lines.Add('    IO.Process.exit 1');
  Lines.Add('  let f ← newFramework');
  Lines.Add('  gSvcFw.set (some f)');
  Lines.Add('  let app ← abiCreateAndRegisterApp f');
  Lines.Add('  let _ ← registerCall f app "LF_TEST_WHOAMI" "service-side whoami helper" abiSvcWhoami');
  Lines.Add('  let _ ← registerNotify f app "LF_TEST_ASK_SERVICE_CALL_ME" "ask service to call back client" abiSvcAskCallMe');
  Lines.Add('  let _ ← registerCall f app "LF_TEST_REPORT_SERVICE_IDENTITY" "report identity" abiSvcReportIdentity');
  Lines.Add('  setP2PName serviceP2pName');
  Lines.Add('  abiRegisterAllP2pApis f');
  Lines.Add('  let _ ← registerP2PCall f "LF_TEST_WHOAMI" "service-side whoami helper" abiSvcWhoami');
  Lines.Add('  let _ ← registerP2PNotify f "LF_TEST_ASK_SERVICE_CALL_ME" "ask service to call back client" abiSvcAskCallMe');
  Lines.Add('  let rc2 ← prepareClient serviceEndpoint app');
  Lines.Add('  if rc2 < 0 then');
  Lines.Add('    IO.eprintln "[FATAL] prepare_client failed"');
  Lines.Add('    shutdown');
  Lines.Add('    IO.Process.exit 1');
  Lines.Add('  let pd ← prepareDone');
  Lines.Add('  let mta ← mainThreadActive');
  Lines.Add('  if !pd && !mta then');
  Lines.Add('    IO.eprintln "[FATAL] prepare_done failed"');
  Lines.Add('    shutdown');
  Lines.Add('    IO.Process.exit 1');
  Lines.Add('  IO.println s!"[OK] Service ready on {serviceEndpoint}"');
  Lines.Add('  IO.println s!"[OK] App name : {serviceAppName}"');
  Lines.Add('  IO.println s!"[OK] P2P name : {serviceP2pName}"');
  Lines.Add('  pumpFor f 300');
  Lines.Add('  exitMainThread');
  Lines.Add('  closeApp app');
  Lines.Add('  shutdown');
  Lines.Add('  IO.println "[OK] Shutdown complete"');
  Lines.Add('');
end;

procedure EmitAsyncBlock(Lines: TPascalStringList; const Indent, TestLabel, CallHead: string);
var
  I, I2, I3, I4: string;
begin
  I := Indent;
  I2 := Indent + '  ';
  I3 := Indent + '    ';
  I4 := Indent + '      ';
  Lines.Add(I + 'let tag ← abiNextTag st');
  Lines.Add(I + 'let doneRef ← IO.mkRef false');
  Lines.Add(I + 'let okRef ← IO.mkRef false');
  Lines.Add(I + 'let sub ← ' + CallHead + ' tag (fun _ res status => do');
  Lines.Add(I2 + 'doneRef.set true');
  Lines.Add(I2 + 'match res with');
  Lines.Add(I2 + '| some r =>');
  Lines.Add(I3 + 'if status then');
  Lines.Add(I3 + '  let sz ← size r');
  Lines.Add(I3 + '  if sz > 0 then');
  Lines.Add(I4 + 'let _ ← setPos r 0');
  Lines.Add(I4 + 'match ← readU8 r with');
  Lines.Add(I4 + '| some b => if b == 0 then okRef.set true');
  Lines.Add(I4 + '| none => pure ()');
  Lines.Add(I3 + '  else pure ()');
  Lines.Add(I3 + 'else pure ()');
  Lines.Add(I2 + '| none => pure ())');
  Lines.Add(I + 'if sub then');
  Lines.Add(I2 + 'let start ← nowMs');
  Lines.Add(I2 + 'let mut running := true');
  Lines.Add(I2 + 'while running do');
  Lines.Add(I2 + '  let done ← doneRef.get');
  Lines.Add(I2 + '  if done then running := false');
  Lines.Add(I2 + '  else');
  Lines.Add(I2 + '    let t ← nowMs');
  Lines.Add(I2 + '    if t >= start + 5000 then running := false');
  Lines.Add(I2 + '    else');
  Lines.Add(I2 + '      let _ ← pumpOnce f 20');
  Lines.Add(I2 + '      pure ()');
  Lines.Add(I + 'let done ← doneRef.get');
  Lines.Add(I + 'let okAsync ← okRef.get');
  Lines.Add(I + 'abiPass st ' + LeanStrLit(TestLabel) + ' (sub && done && okAsync)');
end;

procedure EmitClientTest(Lines: TPascalStringList; const Funcs: TArryFunctionStructure;
  const ApiNames: TPascalStringList; const UnitName, AppName, Endpoint, P2PName: TP_String);
var
  i: integer;
  F: TFunctionStructure;
  ApiName: TP_String;
  Args, CallArgs, CallHead: string;
  IsFunc: boolean;
begin
  Lines.Add('-- Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
  Lines.Add('import LingoFuse.Binding');
  Lines.Add('import ' + UnitName + '_abi_call');
  Lines.Add('open LingoFuse');
  Lines.Add('');
  Lines.Add('def callEndpoint : String := ' + LeanStrLit(Endpoint));
  Lines.Add('def callAppName : String := ' + LeanStrLit(AppName));
  Lines.Add('def callP2pName : String := ' + LeanStrLit(P2PName));
  Lines.Add('def clientAppName : String := "LF_TEST_CLIENT_SELF"');
  Lines.Add('');
  Lines.Add('initialize gReportDone : IO.Ref Bool ← IO.mkRef false');
  Lines.Add('initialize gReportUid : IO.Ref (Option String) ← IO.mkRef none');
  Lines.Add('');
  Lines.Add('structure TestState where');
  Lines.Add('  passed : IO.Ref Nat');
  Lines.Add('  failed : IO.Ref Nat');
  Lines.Add('  skipped : IO.Ref Nat');
  Lines.Add('  nextTag : IO.Ref Nat');
  Lines.Add('  uid : IO.Ref (Option String)');
  Lines.Add('');
  Lines.Add('def abiPass (st : TestState) (name : String) (cond : Bool) : IO Unit := do');
  Lines.Add('  if cond then');
  Lines.Add('    let p ← st.passed.get');
  Lines.Add('    st.passed.set (p + 1)');
  Lines.Add('    IO.println s!"[PASS] {name}"');
  Lines.Add('  else');
  Lines.Add('    let fl ← st.failed.get');
  Lines.Add('    st.failed.set (fl + 1)');
  Lines.Add('    IO.println s!"[FAIL] {name}"');
  Lines.Add('');
  Lines.Add('def abiSkip (st : TestState) (name : String) : IO Unit := do');
  Lines.Add('  let sk ← st.skipped.get');
  Lines.Add('  st.skipped.set (sk + 1)');
  Lines.Add('  IO.println s!"[SKIP] {name}"');
  Lines.Add('');
  Lines.Add('def abiNextTag (st : TestState) : IO Nat := do');
  Lines.Add('  let t ← st.nextTag.get');
  Lines.Add('  st.nextTag.set (t + 1)');
  Lines.Add('  pure t');
  Lines.Add('');
  Lines.Add('def abiAnyNonZero (s : String) : Bool := s.any (fun c => c != ''0'')');
  Lines.Add('');
  Lines.Add('def abiClientReportIdentity (inp : DataHandle) (outp : DataHandle) : IO Unit := do');
  Lines.Add('  let uid ← p2pUid inp');
  Lines.Add('  if abiAnyNonZero uid then gReportUid.set (some uid)');
  Lines.Add('  let _ ← setPos outp 0');
  Lines.Add('  let _ ← setSize outp 0');
  Lines.Add('  let _ ← writeU8 outp 0');
  Lines.Add('  let _ ← writeString outp "identity received"');
  Lines.Add('  gReportDone.set true');
  Lines.Add('');
  Lines.Add('partial def abiProbeServiceUid : IO Bool := do');
  Lines.Add('  let req ← newData "LF_TEST_WHOAMI"');
  Lines.Add('  let _ ← setPos req 0');
  Lines.Add('  let res ← call callAppName req 5000');
  Lines.Add('  destroy req');
  Lines.Add('  let ok ← abiCheckResponse res "LF_TEST_WHOAMI"');
  Lines.Add('  if !ok then');
  Lines.Add('    destroy res');
  Lines.Add('    pure false');
  Lines.Add('  else');
  Lines.Add('    for _ in [0:32] do');
  Lines.Add('      let _ ← readU8 res');
  Lines.Add('      pure ()');
  Lines.Add('    let _ ← readString res');
  Lines.Add('    destroy res');
  Lines.Add('    pure true');
  Lines.Add('');
  Lines.Add('partial def abiAskServiceCallMe (f : Framework) (st : TestState) : IO Bool := do');
  Lines.Add('  gReportDone.set false');
  Lines.Add('  gReportUid.set none');
  Lines.Add('  let req ← newData "LF_TEST_ASK_SERVICE_CALL_ME"');
  Lines.Add('  let _ ← writeString req "LF_TEST_REPORT_SERVICE_IDENTITY"');
  Lines.Add('  let _ ← setPos req 0');
  Lines.Add('  notify callAppName req');
  Lines.Add('  destroy req');
  Lines.Add('  let start ← nowMs');
  Lines.Add('  let mut running := true');
  Lines.Add('  while running do');
  Lines.Add('    let done ← gReportDone.get');
  Lines.Add('    if done then running := false');
  Lines.Add('    else');
  Lines.Add('      let t ← nowMs');
  Lines.Add('      if t >= start + 5000 then running := false');
  Lines.Add('      else');
  Lines.Add('        let _ ← pumpOnce f 10');
  Lines.Add('        pure ()');
  Lines.Add('  let done ← gReportDone.get');
  Lines.Add('  let ruid ← gReportUid.get');
  Lines.Add('  match ruid with');
  Lines.Add('  | some uid =>');
  Lines.Add('    if done && abiAnyNonZero uid then');
  Lines.Add('      st.uid.set (some uid)');
  Lines.Add('      pure true');
  Lines.Add('    else pure false');
  Lines.Add('  | none => pure false');
  Lines.Add('');

  for i := 0 to High(Funcs) do
  begin
    F := Funcs[i];
    ApiName := ApiNames[i];
    IsFunc := F.IsFunction;
    Args := SampleArgList(F);
    if Args <> '' then CallArgs := Args else CallArgs := '';
    Lines.Add('partial def abiTest' + ApiName + ' (f : Framework) (st : TestState) : IO Unit := do');
    if IsFunc then
    begin
      Lines.Add('  let (_, ok) ← abi' + ApiName + Args);
      Lines.Add('  abiPass st ' + LeanStrLit(ApiName + '.app.sync') + ' ok');
      EmitAsyncBlock(Lines, '  ', ApiName + '.app.async', 'abi' + ApiName + 'Async f' + Args);
      EmitAsyncBlock(Lines, '  ', ApiName + '.app.async_seq', 'abi' + ApiName + 'AsyncSequenced f' + Args);
      Lines.Add('  let maybeUid ← st.uid.get');
      Lines.Add('  match maybeUid with');
      Lines.Add('  | some uid =>');
      Lines.Add('    let (_, okUid) ← abi' + ApiName + 'Uid uid' + Args);
      Lines.Add('    abiPass st ' + LeanStrLit(ApiName + '.uid.sync') + ' okUid');
      EmitAsyncBlock(Lines, '    ', ApiName + '.uid.async', 'abi' + ApiName + 'UidAsync f uid' + Args);
      EmitAsyncBlock(Lines, '    ', ApiName + '.uid.async_seq', 'abi' + ApiName + 'UidAsyncSequenced f uid' + Args);
      Lines.Add('  | none =>');
      Lines.Add('    abiSkip st ' + LeanStrLit(ApiName + '.uid.sync'));
      Lines.Add('    abiSkip st ' + LeanStrLit(ApiName + '.uid.async'));
      Lines.Add('    abiSkip st ' + LeanStrLit(ApiName + '.uid.async_seq'));
      Lines.Add('  let (_, okP2p) ← abi' + ApiName + 'P2pname callP2pName' + Args);
      Lines.Add('  abiPass st ' + LeanStrLit(ApiName + '.p2pname.sync') + ' okP2p');
      EmitAsyncBlock(Lines, '  ', ApiName + '.p2pname.async', 'abi' + ApiName + 'P2pnameAsync f callP2pName' + Args);
      EmitAsyncBlock(Lines, '  ', ApiName + '.p2pname.async_seq', 'abi' + ApiName + 'P2pnameAsyncSequenced f callP2pName' + Args);
    end
    else
    begin
      Lines.Add('  let ok ← abi' + ApiName + Args);
      Lines.Add('  abiPass st ' + LeanStrLit(ApiName + '.app.notify') + ' ok');
      Lines.Add('  let okSeq ← abi' + ApiName + 'SeqNotify' + Args);
      Lines.Add('  abiPass st ' + LeanStrLit(ApiName + '.app.seq_notify') + ' okSeq');
      Lines.Add('  let maybeUid ← st.uid.get');
      Lines.Add('  match maybeUid with');
      Lines.Add('  | some uid =>');
      Lines.Add('    let okUid ← abi' + ApiName + 'UidNotify uid' + Args);
      Lines.Add('    abiPass st ' + LeanStrLit(ApiName + '.uid.notify') + ' okUid');
      Lines.Add('    let okUidSeq ← abi' + ApiName + 'UidSeqNotify uid' + Args);
      Lines.Add('    abiPass st ' + LeanStrLit(ApiName + '.uid.seq_notify') + ' okUidSeq');
      Lines.Add('  | none =>');
      Lines.Add('    abiSkip st ' + LeanStrLit(ApiName + '.uid.notify'));
      Lines.Add('    abiSkip st ' + LeanStrLit(ApiName + '.uid.seq_notify'));
      Lines.Add('  let okP2p ← abi' + ApiName + 'P2pnameNotify callP2pName' + Args);
      Lines.Add('  abiPass st ' + LeanStrLit(ApiName + '.p2pname.notify') + ' okP2p');
      Lines.Add('  let okP2pSeq ← abi' + ApiName + 'P2pnameSeqNotify callP2pName' + Args);
      Lines.Add('  abiPass st ' + LeanStrLit(ApiName + '.p2pname.seq_notify') + ' okP2pSeq');
    end;
    Lines.Add('');
  end;

  Lines.Add('partial def main : IO Unit := do');
  Lines.Add('  IO.println "=== ' + UnitName.Text + ' ABI call test (Lean 4) ==="');
  Lines.Add('  let rt := (← IO.getEnv "LF_RUNTIME").getD ""');
  Lines.Add('  let loaded ← loadRuntime rt');
  Lines.Add('  if !loaded then');
  Lines.Add('    let err ← lastError');
  Lines.Add('    IO.eprintln s!"[FATAL] cannot load LingoFuse runtime: {err}"');
  Lines.Add('    IO.Process.exit 2');
  Lines.Add('  setQuiet true');
  Lines.Add('  setOverlapConnection true');
  Lines.Add('  setWaitConnectionReadyOk false');
  Lines.Add('  setWaitConnectionTimeout 15000');
  Lines.Add('  resetPrepare');
  Lines.Add('  let f ← newFramework');
  Lines.Add('  let app ← newApp f clientAppName "client test app"');
  Lines.Add('  let _ ← registerCall f app "LF_TEST_REPORT_SERVICE_IDENTITY" "report identity" abiClientReportIdentity');
  Lines.Add('  let rc ← prepareClient callEndpoint app');
  Lines.Add('  if rc < 0 then');
  Lines.Add('    IO.eprintln "[FATAL] prepare_client failed"');
  Lines.Add('    shutdown');
  Lines.Add('    IO.Process.exit 1');
  Lines.Add('  let pd ← prepareDone');
  Lines.Add('  let mta ← mainThreadActive');
  Lines.Add('  if !pd && !mta then');
  Lines.Add('    IO.eprintln "[FATAL] prepare_done failed"');
  Lines.Add('    shutdown');
  Lines.Add('    IO.Process.exit 1');
  Lines.Add('  let wf ← waitForApi callAppName "Add" 20000');
  Lines.Add('  if !wf then IO.eprintln "[WARN] service not detected; proceeding anyway"');
  Lines.Add('  let pRef ← IO.mkRef (0 : Nat)');
  Lines.Add('  let fRef ← IO.mkRef (0 : Nat)');
  Lines.Add('  let sRef ← IO.mkRef (0 : Nat)');
  Lines.Add('  let tRef ← IO.mkRef (1000 : Nat)');
  Lines.Add('  let uRef ← IO.mkRef (none : Option String)');
  Lines.Add('  let st : TestState := { passed := pRef, failed := fRef, skipped := sRef, nextTag := tRef, uid := uRef }');
  Lines.Add('  let pOk ← abiProbeServiceUid');
  Lines.Add('  if pOk then IO.println "[OK] service reachable (whoami)"');
  Lines.Add('  else IO.eprintln "[WARN] whoami probe failed"');
  Lines.Add('  let aOk ← abiAskServiceCallMe f st');
  Lines.Add('  if aOk then IO.println "[OK] service callback probe; UID captured"');
  Lines.Add('  else IO.eprintln "[WARN] no service UID; UID tests will be skipped"');
  for i := 0 to High(Funcs) do
    Lines.Add('  abiTest' + ApiNames[i] + ' f st');
  Lines.Add('  let p ← pRef.get');
  Lines.Add('  let fl ← fRef.get');
  Lines.Add('  let sk ← sRef.get');
  Lines.Add('  IO.println s!"Passed: {p}, Failed: {fl}, Skipped: {sk}"');
  Lines.Add('  exitMainThread');
  Lines.Add('  closeApp app');
  Lines.Add('  shutdown');
  Lines.Add('  if fl == 0 then');
  Lines.Add('    IO.println "[OK] Client test complete"');
  Lines.Add('  else');
  Lines.Add('    IO.Process.exit 2');
  Lines.Add('');
end;

function GenerateABIServiceTestLeanCode(Model: TPascal_Func_Model): TPascalStringList;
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
  EmitServiceTest(Lines, UnitName, AppName, Endpoint, P2PName);
  Result := Lines;
end;

function GenerateABICallTestLeanCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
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
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    EmitClientTest(Lines, Funcs, ApiNames, UnitName, AppName, Endpoint, P2PName);
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('lean4', 'xxx_abi_service_test.lean', gkTest,
    'Lean 4 ABI service test program', @GenerateABIServiceTestLeanCode);
  RegisterGenerator('lean4', 'xxx_abi_call_test.lean', gkTest,
    'Lean 4 ABI call test program', @GenerateABICallTestLeanCode);
end.