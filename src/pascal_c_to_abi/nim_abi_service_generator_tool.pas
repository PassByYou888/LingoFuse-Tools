unit nim_abi_service_generator_tool;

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

function GenerateABIServiceNimCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_Nim_Read_Func(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'readInt32'
  else if T.Same('int64') then Result := 'readInt64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'readUInt32'
  else if T.Same('word') then Result := 'readUInt16'
  else if T.Same('smallint') then Result := 'readInt16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'readInt8'
  else if T.Same('byte') then Result := 'readUInt8'
  else if T.Same('uint64') then Result := 'readUInt64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'readDouble'
  else if T.Same('single') then Result := 'readSingle'
  else if IsStringABIType(T) then Result := 'readString'
  else Result := '';
end;

function ABI_Type_To_Nim_Write_Func(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'writeInt32'
  else if T.Same('int64') then Result := 'writeInt64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'writeUInt32'
  else if T.Same('word') then Result := 'writeUInt16'
  else if T.Same('smallint') then Result := 'writeInt16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'writeInt8'
  else if T.Same('byte') then Result := 'writeUInt8'
  else if T.Same('uint64') then Result := 'writeUInt64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'writeDouble'
  else if T.Same('single') then Result := 'writeSingle'
  else if IsStringABIType(T) then Result := 'writeString'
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

function MakeLowerFirst(const S: TP_String): TP_String;
begin
  Result := S;
  if Result.Len > 0 then
  begin
    if (Result[1] >= 'A') and (Result[1] <= 'Z') then
      Result[1] := Chr(Ord(Result[1]) + 32);
  end;
end;

function MakeSafeNimParam(const Name: TP_String; Index: integer): TP_String;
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

function StripCommentMarkers(const Line: TP_String): TP_String;
var
  T: TP_String;
begin
  T := Line.TrimChar(#32#9);
  if (T.Len >= 2) and (T[1] = '/') and (T[2] = '/') then
    T := T.GetString(3, T.Len + 1).TrimChar(#32#9);
  if T.Len > 0 then
  begin
    if T[1] = '{' then
      T := T.GetString(2, T.Len + 1).TrimChar(#32#9)
    else if (T.Len >= 2) and (T[1] = '(') and (T[2] = '*') then
      T := T.GetString(3, T.Len + 1).TrimChar(#32#9);
  end;
  if T.Len > 0 then
  begin
    if T[T.Len] = '}' then
      T := T.GetString(1, T.Len).TrimChar(#32#9)
    else if (T.Len >= 2) and (T[T.Len - 1] = '*') and (T[T.Len] = ')') then
      T := T.GetString(1, T.Len - 1).TrimChar(#32#9);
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
  if Result.Len > 400 then
    Result := Result.GetString(1, 401);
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

procedure EmitInternalStub(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  ParamDecl: TP_String;
begin
  ParamDecl := 'uid: TP2P_UID, p2pName: string';
  for i := 0 to High(F.Params) do
    ParamDecl := ParamDecl + ', ' + MakeSafeNimParam(F.Params[i].Name, i) + ': ' +
      ABI_Type_To_Nim_Decl(F.Params[i].PascalType);

  if F.IsFunction then
    Lines.Add('proc internalCall' + ApiName + '(' + ParamDecl + '): ' +
      ABI_Type_To_Nim_Decl(F.ReturnType) + ' =')
  else
    Lines.Add('proc internalCall' + ApiName + '(' + ParamDecl + ') =');

  Lines.Add('  discard uid');
  Lines.Add('  discard p2pName');
  for i := 0 to High(F.Params) do
    Lines.Add('  discard ' + MakeSafeNimParam(F.Params[i].Name, i));
  if F.IsFunction then
    Lines.Add('  result = default(' + ABI_Type_To_Nim_Decl(F.ReturnType) + ')');
  Lines.Add('');
end;

function ParamCallArgsForService(const F: TFunctionStructure; WithLeadComma: boolean): TP_String;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
    Result := Result + ', ' + MakeSafeNimParam(F.Params[i].Name, i);
end;

procedure EmitCallback(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  PName: TP_String;
begin
  if F.IsFunction then
    Lines.Add('proc callback' + ApiName + '(inp, outp: DataHandle) =')
  else
    Lines.Add('proc callback' + ApiName + '(inp: DataHandle) =');

  Lines.Add('  try:');
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeNimParam(F.Params[i].Name, i);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('    let ' + PName + ' = readBlobField(inp)')
    else
      Lines.Add('    let ' + PName + ' = inp.' + ABI_Type_To_Nim_Read_Func(F.Params[i].PascalType));
  end;

  if F.IsFunction then
  begin
    Lines.Add('    let ret = internalCall' + ApiName + '(inp.callerUid, inp.callerName' +
      ParamCallArgsForService(F, True) + ')');
    if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
      Lines.Add('    writeBlobResponse(outp, ret)')
    else
    begin
      Lines.Add('    writeCallbackOK(outp)');
      Lines.Add('    outp.' + ABI_Type_To_Nim_Write_Func(F.ReturnType) + '(ret)');
    end;
    Lines.Add('  except CatchableError as e:');
    Lines.Add('    writeCallbackError(outp, e.msg)');
  end
  else
  begin
    Lines.Add('    internalCall' + ApiName + '(inp.callerUid, inp.callerName' +
      ParamCallArgsForService(F, False) + ')');
    Lines.Add('  except CatchableError:');
    Lines.Add('    discard');
  end;
  Lines.Add('');
end;

procedure EmitRegisterAll(Lines: TPascalStringList;
  const Funcs: TArryFunctionStructure; const ApiNames: TPascalStringList);
var
  i: integer;
  Desc, L: TP_String;
  S: string;
begin
  Lines.Add('proc RegisterAllABIAPIs*(app: AppHandle) =');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then
      S := '  app.registerCall('
    else
      S := '  app.registerNotify(';
    S := S + NimStrLit(ApiNames[i]).Text + ', ' + NimStrLit(Desc).Text + ', callback' + ApiNames[i].Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('');
  Lines.Add('proc RegisterAllP2PABIAPIs*() =');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then
      S := '  registerP2PCall('
    else
      S := '  registerP2PNotify(';
    S := S + NimStrLit(ApiNames[i]).Text + ', ' + NimStrLit(Desc).Text + ', callback' + ApiNames[i].Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('');
  Lines.Add('proc CreateAndRegisterABIApp*(): AppHandle =');
  Lines.Add('  result = newAppHandle(DefaultAppName, DefaultAppDesc)');
  Lines.Add('  RegisterAllABIAPIs(result)');
  Lines.Add('');
end;

function GenerateABIServiceNimCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, AppName, AppDesc: TP_String;
  i: integer;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  AppName := NormalizedUnit + '_abi';
  AppDesc := 'ABI service for ' + UnitName;

  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('# Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('import lingofuse');
    Lines.Add('');
    Lines.Add('const');
    Lines.Add('  DefaultAppName* = ' + NimStrLit(AppName));
    Lines.Add('  DefaultAppDesc* = ' + NimStrLit(AppDesc));
    Lines.Add('');
    Lines.Add('proc writeCallbackOK(outp: DataHandle) =');
    Lines.Add('  outp.writeUInt8(0''u8)');
    Lines.Add('');
    Lines.Add('proc writeCallbackError(outp: DataHandle; msg: string) =');
    Lines.Add('  outp.writeUInt8(0xFF''u8)');
    Lines.Add('  outp.writeString(msg)');
    Lines.Add('');
    Lines.Add('proc readBlobField(inp: DataHandle): seq[byte] =');
    Lines.Add('  let n = int(inp.readInt32)');
    Lines.Add('  if n < 0:');
    Lines.Add('    raise newException(LfIoError, "invalid blob length")');
    Lines.Add('  result = newSeq[byte](n)');
    Lines.Add('  if n > 0:');
    Lines.Add('    let got = inp.readBuffer(addr result[0], n)');
    Lines.Add('    if got != n:');
    Lines.Add('      raise newException(LfIoError, "blob truncated")');
    Lines.Add('');
    Lines.Add('proc writeBlobResponse(outp: DataHandle; data: seq[byte]) =');
    Lines.Add('  if data.len > 2147483647:');
    Lines.Add('    writeCallbackError(outp, "blob too large")');
    Lines.Add('    return');
    Lines.Add('  outp.writeUInt8(0''u8)');
    Lines.Add('  outp.writeInt32(int32(data.len))');
    Lines.Add('  if data.len > 0:');
    Lines.Add('    outp.writeBuffer(addr data[0], data.len)');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      EmitInternalStub(Lines, ApiNames[i], Funcs[i]);
    for i := 0 to High(Funcs) do
      EmitCallback(Lines, ApiNames[i], Funcs[i]);
    EmitRegisterAll(Lines, Funcs, ApiNames);
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('nim', 'xxx_abi_service.nim', gkService,
    'Nim ABI service implementation', @GenerateABIServiceNimCode);
end.