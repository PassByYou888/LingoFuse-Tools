unit lean_abi_call_generator_tool;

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

function GenerateABICallLeanCode(Model: TPascal_Func_Model): TPascalStringList;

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
  if (T.Len >= 2) and (T[1] = '/') and (T[2] = '/') then
    T := T.GetString(3, T.Len + 1).TrimChar(#32#9);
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

function ParamDeclLean(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
    Result := Result + ' (' + MakeLeanParam(F.Params[i].Name, i).Text + ' : ' +
      ABI_Type_To_Lean_Decl(F.Params[i].PascalType).Text + ')';
end;

function ParamNamesLean(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ' ';
    Result := Result + MakeLeanParam(F.Params[i].Name, i).Text;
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
end;

function DefaultReturnText(const T: TP_String): string;
begin
  if ABI_Type_Is_LF_Binary_Data(T) then Result := '([] : List UInt8)'
  else if IsStringABIType(T) then Result := '""'
  else if T.Same('single') then Result := '(0.0 : Float32)'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := '(0.0 : Float)'
  else Result := '0';
end;

procedure EmitWriteParam(Lines: TPascalStringList; const H, ValName: TP_String; const T: TP_String);
begin
  if IsStringABIType(T) then
    Lines.Add('  let _ ← writeString ' + H + ' ' + ValName)
  else if ABI_Type_Is_LF_Binary_Data(T) then
    Lines.Add('  abiWriteBlobField ' + H + ' ' + ValName)
  else if T.Same('double') or T.Same('extended') or T.Same('real') then
    Lines.Add('  let _ ← writeF64Bits ' + H + ' ' + ValName + '.toBits')
  else if T.Same('single') then
    Lines.Add('  let _ ← writeF32Bits ' + H + ' (Int32.ofNat ' + ValName + '.toBits.toNat)')
  else if T.Same('integer') or T.Same('longint') then
    Lines.Add('  let _ ← writeI32 ' + H + ' ' + ValName)
  else if T.Same('int64') then
    Lines.Add('  let _ ← writeI64 ' + H + ' ' + ValName)
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then
    Lines.Add('  let _ ← writeU32 ' + H + ' ' + ValName)
  else if T.Same('word') then
    Lines.Add('  let _ ← writeU16 ' + H + ' ' + ValName)
  else if T.Same('smallint') then
    Lines.Add('  let _ ← writeI16 ' + H + ' ' + ValName)
  else if T.Same('shortint') or T.Same('int8') then
    Lines.Add('  let _ ← writeI8 ' + H + ' ' + ValName)
  else if T.Same('byte') then
    Lines.Add('  let _ ← writeU8 ' + H + ' ' + ValName)
  else if T.Same('uint64') then
    Lines.Add('  let _ ← writeU64 ' + H + ' ' + ValName);
end;

procedure EmitResultReader(Lines: TPascalStringList; const ApiName: TP_String; const F: TFunctionStructure);
var
  RetType: TP_String;
begin
  if not F.IsFunction then Exit;
  RetType := ABI_Type_To_Lean_Decl(F.ReturnType);
  Lines.Add('def abiReadResult' + ApiName + ' (res : DataHandle) : IO (' + RetType + ' × Bool) := do');
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
  begin
    Lines.Add('  let (v, ok) ← abiReadBlobField res');
    Lines.Add('  pure (v, ok)');
  end
  else if IsStringABIType(F.ReturnType) then
  begin
    Lines.Add('  match ← readString res with');
    Lines.Add('  | some v => pure (v, true)');
    Lines.Add('  | none => pure ("", false)');
  end
  else if F.ReturnType.Same('double') or F.ReturnType.Same('extended') or F.ReturnType.Same('real') then
  begin
    Lines.Add('  match ← readF64Bits res with');
    Lines.Add('  | some bits => pure (Float.ofBits bits, true)');
    Lines.Add('  | none => pure ((0.0 : Float), false)');
  end
  else if F.ReturnType.Same('single') then
  begin
    Lines.Add('  match ← readF32Bits res with');
    Lines.Add('  | some bits => pure (Float32.ofBits (UInt32.ofNat (Int.toNat bits.toInt)), true)');
    Lines.Add('  | none => pure ((0.0 : Float32), false)');
  end
  else if F.ReturnType.Same('integer') or F.ReturnType.Same('longint') then
  begin
    Lines.Add('  match ← readI32 res with');
    Lines.Add('  | some v => pure (v, true)');
    Lines.Add('  | none => pure (0, false)');
  end
  else if F.ReturnType.Same('int64') then
  begin
    Lines.Add('  match ← readI64 res with');
    Lines.Add('  | some v => pure (v, true)');
    Lines.Add('  | none => pure (0, false)');
  end
  else if F.ReturnType.Same('cardinal') or F.ReturnType.Same('dword') or F.ReturnType.Same('longword') then
  begin
    Lines.Add('  match ← readU32 res with');
    Lines.Add('  | some v => pure (v, true)');
    Lines.Add('  | none => pure (0, false)');
  end
  else if F.ReturnType.Same('word') then
  begin
    Lines.Add('  match ← readU16 res with');
    Lines.Add('  | some v => pure (v, true)');
    Lines.Add('  | none => pure (0, false)');
  end
  else if F.ReturnType.Same('smallint') then
  begin
    Lines.Add('  match ← readI16 res with');
    Lines.Add('  | some v => pure (v, true)');
    Lines.Add('  | none => pure (0, false)');
  end
  else if F.ReturnType.Same('shortint') or F.ReturnType.Same('int8') then
  begin
    Lines.Add('  match ← readI8 res with');
    Lines.Add('  | some v => pure (v, true)');
    Lines.Add('  | none => pure (0, false)');
  end
  else if F.ReturnType.Same('byte') then
  begin
    Lines.Add('  match ← readU8 res with');
    Lines.Add('  | some v => pure (v, true)');
    Lines.Add('  | none => pure (0, false)');
  end
  else
  begin
    Lines.Add('  match ← readU64 res with');
    Lines.Add('  | some v => pure (v, true)');
    Lines.Add('  | none => pure (0, false)');
  end;
  Lines.Add('');
end;

procedure EmitSyncFunction(Lines: TPascalStringList; const ApiName: TP_String; const F: TFunctionStructure);
var
  PDecl, PNames, RetType, DefaultVal: string;
  CallFn: string;
  ExtraParamDecl, ExtraArg: string;
begin
  PDecl := ParamDeclLean(F);
  PNames := ParamNamesLean(F);
  RetType := ABI_Type_To_Lean_Decl(F.ReturnType).Text;
  DefaultVal := DefaultReturnText(F.ReturnType);
  // app
  Lines.Add('def abi' + ApiName + PDecl + ' : IO (' + RetType + ' × Bool) := do');
  Lines.Add('  let param ← newData ' + LeanStrLit(ApiName));
  if PNames <> '' then
    Lines.Add('  abiWriteParams' + ApiName + ' param ' + PNames);
  Lines.Add('  let _ ← setPos param 0');
  Lines.Add('  let res ← call abiTargetApp param abiCallTimeout');
  Lines.Add('  destroy param');
  Lines.Add('  let ok ← abiCheckResponse res ' + LeanStrLit(ApiName));
  Lines.Add('  if !ok then');
  Lines.Add('    destroy res');
  Lines.Add('    pure (' + DefaultVal + ', false)');
  Lines.Add('  else');
  Lines.Add('    let r ← abiReadResult' + ApiName + ' res');
  Lines.Add('    destroy res');
  Lines.Add('    pure r');
  Lines.Add('');
  // uid
  Lines.Add('def abi' + ApiName + 'Uid (uid : String)' + PDecl + ' : IO (' + RetType + ' × Bool) := do');
  Lines.Add('  if !abiValidUid uid then pure (' + DefaultVal + ', false)');
  Lines.Add('  else');
  Lines.Add('    let param ← newData ' + LeanStrLit(ApiName));
  if PNames <> '' then
    Lines.Add('    abiWriteParams' + ApiName + ' param ' + PNames);
  Lines.Add('    let _ ← setPos param 0');
  Lines.Add('    let res ← uidCall uid param abiCallTimeout');
  Lines.Add('    destroy param');
  Lines.Add('    let ok ← abiCheckResponse res ' + LeanStrLit(ApiName));
  Lines.Add('    if !ok then');
  Lines.Add('      destroy res');
  Lines.Add('      pure (' + DefaultVal + ', false)');
  Lines.Add('    else');
  Lines.Add('      let r ← abiReadResult' + ApiName + ' res');
  Lines.Add('      destroy res');
  Lines.Add('      pure r');
  Lines.Add('');
  // p2pname
  Lines.Add('def abi' + ApiName + 'P2pname (p2pName : String)' + PDecl + ' : IO (' + RetType + ' × Bool) := do');
  Lines.Add('  let param ← newData ' + LeanStrLit(ApiName));
  if PNames <> '' then
    Lines.Add('  abiWriteParams' + ApiName + ' param ' + PNames);
  Lines.Add('  let _ ← setPos param 0');
  Lines.Add('  let res ← p2pnameCall p2pName param abiCallTimeout');
  Lines.Add('  destroy param');
  Lines.Add('  let ok ← abiCheckResponse res ' + LeanStrLit(ApiName));
  Lines.Add('  if !ok then');
  Lines.Add('    destroy res');
  Lines.Add('    pure (' + DefaultVal + ', false)');
  Lines.Add('  else');
  Lines.Add('    let r ← abiReadResult' + ApiName + ' res');
  Lines.Add('    destroy res');
  Lines.Add('    pure r');
  Lines.Add('');
end;

procedure EmitAsyncVariant(Lines: TPascalStringList; const ApiName: TP_String; const F: TFunctionStructure;
  const Suffix, ExtraDecl: string; UseUid: boolean; UseP2P: boolean; Sequenced: boolean);
var
  PDecl, PNames: string;
  Target, SendFn: string;
begin
  PDecl := ParamDeclLean(F);
  PNames := ParamNamesLean(F);
  if UseUid then
    Lines.Add('def abi' + ApiName + Suffix + ' (f : Framework) (uid : String)' + PDecl +
      ' (tag : Nat) (handler : AsyncHandler) : IO Bool := do')
  else if UseP2P then
    Lines.Add('def abi' + ApiName + Suffix + ' (f : Framework) (p2pName : String)' + PDecl +
      ' (tag : Nat) (handler : AsyncHandler) : IO Bool := do')
  else
    Lines.Add('def abi' + ApiName + Suffix + ' (f : Framework)' + PDecl +
      ' (tag : Nat) (handler : AsyncHandler) : IO Bool := do');
  if UseUid then
  begin
    Lines.Add('  if !abiValidUid uid then pure false');
    Lines.Add('  else');
    Lines.Add('    let param ← newData ' + LeanStrLit(ApiName));
    if PNames <> '' then
      Lines.Add('    abiWriteParams' + ApiName + ' param ' + PNames);
    Lines.Add('    let _ ← setPos param 0');
    if Sequenced then SendFn := 'uidAsyncSequencedCall' else SendFn := 'uidAsyncCall';
    Lines.Add('    let ok ← ' + SendFn + ' f uid param tag handler');
    Lines.Add('    destroy param');
    Lines.Add('    pure ok');
  end
  else
  begin
    Lines.Add('  let param ← newData ' + LeanStrLit(ApiName));
    if PNames <> '' then
      Lines.Add('  abiWriteParams' + ApiName + ' param ' + PNames);
    Lines.Add('  let _ ← setPos param 0');
    if UseP2P then
    begin
      if Sequenced then SendFn := 'p2pnameAsyncSequencedCall' else SendFn := 'p2pnameAsyncCall';
      Lines.Add('  let ok ← ' + SendFn + ' f p2pName param tag handler');
    end
    else
    begin
      if Sequenced then SendFn := 'asyncSequencedCall' else SendFn := 'asyncCall';
      Lines.Add('  let ok ← ' + SendFn + ' f abiTargetApp param tag handler');
    end;
    Lines.Add('  destroy param');
    Lines.Add('  pure ok');
  end;
  Lines.Add('');
end;

procedure EmitNotifyVariant(Lines: TPascalStringList; const ApiName: TP_String; const F: TFunctionStructure;
  const Suffix, ExtraDecl: string; Kind: integer);
var
  PDecl, PNames: string;
  HasExtra: boolean;
begin
  PDecl := ParamDeclLean(F);
  PNames := ParamNamesLean(F);
  HasExtra := Kind > 0;
  if Kind = 1 then
    Lines.Add('def abi' + ApiName + Suffix + ' (uid : String)' + PDecl + ' : IO Bool := do')
  else if Kind = 2 then
    Lines.Add('def abi' + ApiName + Suffix + ' (p2pName : String)' + PDecl + ' : IO Bool := do')
  else
    Lines.Add('def abi' + ApiName + Suffix + PDecl + ' : IO Bool := do');
  if Kind = 1 then
  begin
    Lines.Add('  if !abiValidUid uid then pure false');
    Lines.Add('  else');
    Lines.Add('    let param ← newData ' + LeanStrLit(ApiName));
    if PNames <> '' then
      Lines.Add('    abiWriteParams' + ApiName + ' param ' + PNames);
    Lines.Add('    let _ ← setPos param 0');
    if Suffix = 'UidNotify' then
      Lines.Add('    uidNotify uid param')
    else
      Lines.Add('    uidSequencedNotify uid param');
    Lines.Add('    destroy param');
    Lines.Add('    pure true');
  end
  else
  begin
    Lines.Add('  let param ← newData ' + LeanStrLit(ApiName));
    if PNames <> '' then
      Lines.Add('  abiWriteParams' + ApiName + ' param ' + PNames);
    Lines.Add('  let _ ← setPos param 0');
    if Kind = 2 then
    begin
      if Suffix = 'P2pnameNotify' then
        Lines.Add('  p2pnameNotify p2pName param')
      else
        Lines.Add('  p2pnameSequencedNotify p2pName param');
    end
    else
    begin
      if Suffix = 'SeqNotify' then
        Lines.Add('  sequencedNotify abiTargetApp param')
      else
        Lines.Add('  notify abiTargetApp param');
    end;
    Lines.Add('  destroy param');
    Lines.Add('  pure true');
  end;
  Lines.Add('');
end;

function GenerateABICallLeanCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  i, j: integer;
  F: TFunctionStructure;
  ApiName, UnitName, NormalizedUnit, AppName, PNames: TP_String;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  AppName := NormalizedUnit + '_abi';
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('-- Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('import LingoFuse.Binding');
    Lines.Add('open LingoFuse');
    Lines.Add('');
    Lines.Add('def abiTargetApp : String := ' + LeanStrLit(AppName));
    Lines.Add('def abiCallTimeout : UInt64 := 5000');
    Lines.Add('def abiBlobMax : Nat := 1048576');
    Lines.Add('');
    Lines.Add('def abiValidUid (uid : String) : Bool := uid.length == 64');
    Lines.Add('');
    Lines.Add('def abiWriteBlobField (h : DataHandle) (data : List UInt8) : IO Unit := do');
    Lines.Add('  let _ ← writeI32 h (Int32.ofNat data.length)');
    Lines.Add('  for b in data do');
    Lines.Add('    let _ ← writeU8 h b');
    Lines.Add('    pure ()');
    Lines.Add('');
    Lines.Add('partial def abiReadBlobFieldAux (h : DataHandle) (n : Nat) (acc : List UInt8) : IO (List UInt8) := do');
    Lines.Add('  if n == 0 then pure acc.reverse');
    Lines.Add('  else');
    Lines.Add('    match ← readU8 h with');
    Lines.Add('    | some b => abiReadBlobFieldAux h (n - 1) (b :: acc)');
    Lines.Add('    | none => pure acc.reverse');
    Lines.Add('');
    Lines.Add('def abiReadBlobField (h : DataHandle) : IO (List UInt8 × Bool) := do');
    Lines.Add('  match ← readI32 h with');
    Lines.Add('  | some n =>');
    Lines.Add('    if n < 0 then pure ([], false)');
    Lines.Add('    else');
    Lines.Add('      let xs ← abiReadBlobFieldAux h (Int.toNat n.toInt) []');
    Lines.Add('      pure (xs, true)');
    Lines.Add('  | none => pure ([], false)');
    Lines.Add('');
    Lines.Add('def abiCheckResponse (res : DataHandle) (api : String) : IO Bool := do');
    Lines.Add('  if res == 0 then');
    Lines.Add('    IO.eprintln s!"[ABI] null response: {api}"');
    Lines.Add('    pure false');
    Lines.Add('  else');
    Lines.Add('    let sz ← size res');
    Lines.Add('    if sz <= 0 then');
    Lines.Add('      IO.eprintln s!"[ABI] empty response: {api}"');
    Lines.Add('      pure false');
    Lines.Add('    else');
    Lines.Add('      let _ ← setPos res 0');
    Lines.Add('      match ← readU8 res with');
    Lines.Add('      | some b => pure (b == 0)');
    Lines.Add('      | none => pure false');
    Lines.Add('');

    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := ApiNames[i];
      PNames := ParamNamesLean(F);
      // parameter writer
      if Length(F.Params) > 0 then
      begin
        Lines.Add('def abiWriteParams' + ApiName + ' (h : DataHandle)' + ParamDeclLean(F) + ' : IO Unit := do');
        for j := 0 to High(F.Params) do
          EmitWriteParam(Lines, 'h', MakeLeanParam(F.Params[j].Name, j).Text, F.Params[j].PascalType);
        Lines.Add('  pure ()');
        Lines.Add('');
      end;
      if F.IsFunction then
      begin
        EmitResultReader(Lines, ApiName, F);
        EmitSyncFunction(Lines, ApiName, F);
        EmitAsyncVariant(Lines, ApiName, F, 'Async', '', False, False, False);
        EmitAsyncVariant(Lines, ApiName, F, 'AsyncSequenced', '', False, False, True);
        EmitAsyncVariant(Lines, ApiName, F, 'UidAsync', '', True, False, False);
        EmitAsyncVariant(Lines, ApiName, F, 'UidAsyncSequenced', '', True, False, True);
        EmitAsyncVariant(Lines, ApiName, F, 'P2pnameAsync', '', False, True, False);
        EmitAsyncVariant(Lines, ApiName, F, 'P2pnameAsyncSequenced', '', False, True, True);
      end
      else
      begin
        EmitNotifyVariant(Lines, ApiName, F, '', '', 0);
        EmitNotifyVariant(Lines, ApiName, F, 'SeqNotify', '', 0);
        EmitNotifyVariant(Lines, ApiName, F, 'UidNotify', '', 1);
        EmitNotifyVariant(Lines, ApiName, F, 'UidSeqNotify', '', 1);
        EmitNotifyVariant(Lines, ApiName, F, 'P2pnameNotify', '', 2);
        EmitNotifyVariant(Lines, ApiName, F, 'P2pnameSeqNotify', '', 2);
      end;
    end;
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('lean4', 'xxx_abi_call.lean', gkCall,
    'Lean 4 ABI call library', @GenerateABICallLeanCode);
end.