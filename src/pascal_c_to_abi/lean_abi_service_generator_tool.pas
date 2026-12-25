unit lean_abi_service_generator_tool;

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

function GenerateABIServiceLeanCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_Lean_ReadExpr(const T: TP_String): string;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'readI32 h'
  else if T.Same('int64') then Result := 'readI64 h'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'readU32 h'
  else if T.Same('word') then Result := 'readU16 h'
  else if T.Same('smallint') then Result := 'readI16 h'
  else if T.Same('shortint') or T.Same('int8') then Result := 'readI8 h'
  else if T.Same('byte') then Result := 'readU8 h'
  else if T.Same('uint64') then Result := 'readU64 h'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'readF64Bits h'
  else if T.Same('single') then Result := 'readF32Bits h'
  else if IsStringABIType(T) then Result := 'readString h'
  else Result := '';
end;

procedure EmitReadVar(Lines: TPascalStringList; const VarName, LeanType: TP_String; const T: TP_String);
begin
  if IsStringABIType(T) then
  begin
    Lines.Add('  let ' + VarName + ' := (← readString inp).getD ""');
  end
  else if ABI_Type_Is_LF_Binary_Data(T) then
  begin
    Lines.Add('  let (' + VarName + ', _ok_' + VarName + ') ← abiReadBlobField inp');
  end
  else if T.Same('double') or T.Same('extended') or T.Same('real') then
  begin
    Lines.Add('  let ' + VarName + ' := Float.ofBits ((← readF64Bits inp).getD 0)');
  end
  else if T.Same('single') then
  begin
    Lines.Add('  let ' + VarName + ' := Float32.ofBits (UInt32.ofNat (Int.toNat ((← readF32Bits inp).getD 0).toInt))');
  end
  else
  begin
    if LeanType = 'UInt32' then
    begin
      Lines.Add('  let ' + VarName + ' : UInt32 := (← readU32 inp).getD 0');
    end
    else if LeanType = 'UInt16' then
    begin
      Lines.Add('  let ' + VarName + ' : UInt16 := (← readU16 inp).getD 0');
    end
    else if LeanType = 'UInt8' then
    begin
      Lines.Add('  let ' + VarName + ' : UInt8 := (← readU8 inp).getD 0');
    end
    else if LeanType = 'UInt64' then
    begin
      Lines.Add('  let ' + VarName + ' : UInt64 := (← readU64 inp).getD 0');
    end
    else if LeanType = 'Int8' then
    begin
      Lines.Add('  let ' + VarName + ' : Int8 := (← readI8 inp).getD 0');
    end
    else if LeanType = 'Int16' then
    begin
      Lines.Add('  let ' + VarName + ' : Int16 := (← readI16 inp).getD 0');
    end
    else if LeanType = 'Int64' then
    begin
      Lines.Add('  let ' + VarName + ' : Int64 := (← readI64 inp).getD 0');
    end
    else
    begin
      Lines.Add('  let ' + VarName + ' : Int32 := (← readI32 inp).getD 0');
    end;
  end;
end;

procedure EmitWriteValue(Lines: TPascalStringList; const H, ValName: TP_String; const T: TP_String);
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

function DefaultReturnText(const T: TP_String): string;
begin
  if ABI_Type_Is_LF_Binary_Data(T) or (Pos('List ', ABI_Type_To_Lean_Decl(T).Text) = 1) then Result := '[]'
  else if IsStringABIType(T) then Result := '""'
  else if T.Same('single') then Result := '(0.0 : Float32)'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := '(0.0 : Float)'
  else Result := '0';
end;

function ParamDeclLean(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ' ';
    Result := Result + '(' + MakeLeanParam(F.Params[i].Name, i).Text + ' : ' +
      ABI_Type_To_Lean_Decl(F.Params[i].PascalType).Text + ')';
  end;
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

function ParamNamesLeanPrefix(const F: TFunctionStructure): string;
var
  N: string;
begin
  N := ParamNamesLean(F);
  if N <> '' then Result := ' ' + N else Result := '';
end;

function GenerateABIServiceLeanCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  i, j: integer;
  F: TFunctionStructure;
  ApiName, UnitName, NormalizedUnit, AppName, Desc, PDecl: TP_String;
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
    Lines.Add('def abiDefaultAppName : String := ' + LeanStrLit(AppName));
    Lines.Add('def abiDefaultAppDesc : String := "LingoFuse ABI service for ' + NormalizedUnit.Text + '"');
    Lines.Add('');
    Lines.Add('def abiWriteCallbackError (h : DataHandle) (msg : String) : IO Unit := do');
    Lines.Add('  let _ ← setPos h 0');
    Lines.Add('  let _ ← setSize h 0');
    Lines.Add('  let _ ← writeU8 h 1');
    Lines.Add('  let _ ← writeString h msg');
    Lines.Add('  pure ()');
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

    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := ApiNames[i];
      PDecl := ParamDeclLean(F);
      if PDecl <> '' then PDecl := ' ' + PDecl;
      // internal stub
      if F.IsFunction then
        Lines.Add('def abiInternalCall' + ApiName + ' (senderUid : String) (senderName : String)' + PDecl + ' : IO (' +
          ABI_Type_To_Lean_Decl(F.ReturnType).Text + ') := do')
      else
        Lines.Add('def abiInternalCall' + ApiName + ' (senderUid : String) (senderName : String)' + PDecl + ' : IO Unit := do');
      Lines.Add('  let _ := senderUid');
      Lines.Add('  let _ := senderName');
      for j := 0 to High(F.Params) do
        Lines.Add('  let _ := ' + MakeLeanParam(F.Params[j].Name, j).Text);
      if F.IsFunction then
        Lines.Add('  pure ' + DefaultReturnText(F.ReturnType))
      else
        Lines.Add('  pure ()');
      Lines.Add('');
      // callback
      if F.IsFunction then
        Lines.Add('def abiCallback' + ApiName + ' (inp : DataHandle) (outp : DataHandle) : IO Unit := do')
      else
        Lines.Add('def abiCallback' + ApiName + ' (inp : DataHandle) : IO Unit := do');
      for j := 0 to High(F.Params) do
        EmitReadVar(Lines, MakeLeanParam(F.Params[j].Name, j).Text,
          ABI_Type_To_Lean_Decl(F.Params[j].PascalType), F.Params[j].PascalType);
      Lines.Add('  let senderUid ← p2pUid inp');
      Lines.Add('  let senderName ← p2pName inp');
      if F.IsFunction then
      begin
        Lines.Add('  let ret ← abiInternalCall' + ApiName + ' senderUid senderName' + ParamNamesLeanPrefix(F));
        Lines.Add('  let _ ← setPos outp 0');
        Lines.Add('  let _ ← setSize outp 0');
        Lines.Add('  let _ ← writeU8 outp 0');
        EmitWriteValue(Lines, 'outp', 'ret', F.ReturnType);
        Lines.Add('  pure ()');
      end
      else
      begin
        Lines.Add('  abiInternalCall' + ApiName + ' senderUid senderName' + ParamNamesLeanPrefix(F));
        Lines.Add('  pure ()');
      end;
      Lines.Add('');
    end;

    Lines.Add('def abiRegisterAllApis (f : Framework) (app : Handle) : IO Unit := do');
    for i := 0 to High(Funcs) do
    begin
      Desc := GetFullDescription(Funcs[i].Comment);
      if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
      if Funcs[i].IsFunction then
        Lines.Add('  let _ ← registerCall f app ' + LeanStrLit(ApiNames[i]) + ' ' + LeanStrLit(Desc) +
          ' abiCallback' + ApiNames[i])
      else
        Lines.Add('  let _ ← registerNotify f app ' + LeanStrLit(ApiNames[i]) + ' ' + LeanStrLit(Desc) +
          ' abiCallback' + ApiNames[i]);
    end;
    Lines.Add('  pure ()');
    Lines.Add('');
    Lines.Add('def abiRegisterAllP2pApis (f : Framework) : IO Unit := do');
    for i := 0 to High(Funcs) do
    begin
      Desc := GetFullDescription(Funcs[i].Comment);
      if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
      if Funcs[i].IsFunction then
        Lines.Add('  let _ ← registerP2PCall f ' + LeanStrLit(ApiNames[i]) + ' ' + LeanStrLit(Desc) +
          ' abiCallback' + ApiNames[i])
      else
        Lines.Add('  let _ ← registerP2PNotify f ' + LeanStrLit(ApiNames[i]) + ' ' + LeanStrLit(Desc) +
          ' abiCallback' + ApiNames[i]);
    end;
    Lines.Add('  pure ()');
    Lines.Add('');
    Lines.Add('def abiCreateAndRegisterApp (f : Framework) : IO Handle := do');
    Lines.Add('  let app ← newApp f abiDefaultAppName abiDefaultAppDesc');
    Lines.Add('  abiRegisterAllApis f app');
    Lines.Add('  pure app');
    Lines.Add('');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('lean4', 'xxx_abi_service.lean', gkService,
    'Lean 4 ABI service library', @GenerateABIServiceLeanCode);
end.