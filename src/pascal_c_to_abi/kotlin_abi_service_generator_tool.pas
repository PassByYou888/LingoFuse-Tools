unit kotlin_abi_service_generator_tool;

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

function GenerateABIServiceKotlinCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_Kotlin_Read_Func(const T: TP_String): TP_String;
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

function ABI_Type_To_Kotlin_Write_Func(const T: TP_String): TP_String;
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
  Result := ABI_Type_To_Kotlin_Decl(T) <> '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeSafeKotlinParam(const Name: TP_String; Index: integer): TP_String;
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

function DefaultValueForDecl(const Decl: TP_String): string;
begin
  if Decl = 'Int' then Result := '0'
  else if Decl = 'Long' then Result := '0L'
  else if Decl = 'Short' then Result := '0.toShort()'
  else if Decl = 'Byte' then Result := '0.toByte()'
  else if Decl = 'Double' then Result := '0.0'
  else if Decl = 'Float' then Result := '0.0f'
  else if Decl = 'String' then Result := '""'
  else if Decl = 'ByteArray' then Result := 'ByteArray(0)'
  else Result := '0';
end;

function ParamDeclsForKotlin(const F: TFunctionStructure; const Lead: string): TP_String;
var
  i: integer;
begin
  Result := Lead;
  for i := 0 to High(F.Params) do
  begin
    if Result.Len > 0 then Result.Append(', ');
    Result.Append(MakeSafeKotlinParam(F.Params[i].Name, i) + ': ' +
      ABI_Type_To_Kotlin_Decl(F.Params[i].PascalType));
  end;
end;

function ParamCallArgsForKotlin(const F: TFunctionStructure; const Lead: string): TP_String;
var
  i: integer;
begin
  Result := Lead;
  for i := 0 to High(F.Params) do
  begin
    if Result.Len > 0 then Result.Append(', ');
    Result.Append(MakeSafeKotlinParam(F.Params[i].Name, i));
  end;
end;

procedure EmitInternalStub(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  ParamDecl, RetDecl: TP_String;
begin
  ParamDecl := 'uid: ByteArray, p2pName: String';
  for i := 0 to High(F.Params) do
    ParamDecl := ParamDecl + ', ' + MakeSafeKotlinParam(F.Params[i].Name, i) + ': ' +
      ABI_Type_To_Kotlin_Decl(F.Params[i].PascalType);
  if F.IsFunction then
  begin
    RetDecl := ABI_Type_To_Kotlin_Decl(F.ReturnType);
    Lines.Add('fun internalCall' + ApiName + '(' + ParamDecl + '): ' + RetDecl + ' {');
    Lines.Add('    return ' + DefaultValueForDecl(RetDecl));
    Lines.Add('}');
  end
  else
  begin
    Lines.Add('fun internalCall' + ApiName + '(' + ParamDecl + ') {');
    Lines.Add('    return');
    Lines.Add('}');
  end;
  Lines.Add('');
end;

procedure EmitCallback(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  PName, CallArgs, RetDecl: TP_String;
begin
  if F.IsFunction then
    Lines.Add('fun callback' + ApiName + '(inp: DataHandle, outp: DataHandle) {')
  else
    Lines.Add('fun callback' + ApiName + '(inp: DataHandle) {');
  Lines.Add('    try {');
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeKotlinParam(F.Params[i].Name, i);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('        val ' + PName + ' = readBlobField(inp)')
    else
      Lines.Add('        val ' + PName + ' = inp.' + ABI_Type_To_Kotlin_Read_Func(F.Params[i].PascalType) + '()');
  end;
  if F.IsFunction then
  begin
    CallArgs := ParamCallArgsForKotlin(F, 'inp.p2pUid(), inp.p2pName()');
    RetDecl := ABI_Type_To_Kotlin_Decl(F.ReturnType);
    Lines.Add('        val ret = internalCall' + ApiName + '(' + CallArgs + ')');
    if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
    begin
      Lines.Add('        outp.writeUInt8(0)');
      Lines.Add('        writeBlobField(outp, ret)');
    end
    else
    begin
      Lines.Add('        outp.writeUInt8(0)');
      Lines.Add('        outp.' + ABI_Type_To_Kotlin_Write_Func(F.ReturnType) + '(ret)');
    end;
    Lines.Add('    } catch (e: Throwable) {');
    Lines.Add('        outp.position = 0L');
    Lines.Add('        outp.setSize(0L)');
    Lines.Add('        outp.writeUInt8(0xFF)');
    Lines.Add('        outp.writeString(e.message ?: e.toString())');
    Lines.Add('    }');
  end
  else
  begin
    CallArgs := ParamCallArgsForKotlin(F, 'inp.p2pUid(), inp.p2pName()');
    Lines.Add('        internalCall' + ApiName + '(' + CallArgs + ')');
    Lines.Add('    } catch (e: Throwable) {');
    Lines.Add('        // notify failures are intentionally swallowed on the service side');
    Lines.Add('    }');
  end;
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitRegisterAll(Lines: TPascalStringList;
  const Funcs: TArryFunctionStructure; const ApiNames: TPascalStringList);
var
  i: integer;
  Desc: TP_String;
  S: string;
begin
  Lines.Add('fun RegisterAllABIAPIs(app: AppHandle) {');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then
      S := '    app.registerCall(' + KotlinStrLit(ApiNames[i]).Text + ', ' + KotlinStrLit(Desc).Text + ', ::callback' + ApiNames[i].Text + ')'
    else
      S := '    app.registerNotify(' + KotlinStrLit(ApiNames[i]).Text + ', ' + KotlinStrLit(Desc).Text + ', ::callback' + ApiNames[i].Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fun RegisterAllP2PABIAPIs() {');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then
      S := '    P2PRegistry.registerCall(' + KotlinStrLit(ApiNames[i]).Text + ', ' + KotlinStrLit(Desc).Text + ', ::callback' + ApiNames[i].Text + ')'
    else
      S := '    P2PRegistry.registerNotify(' + KotlinStrLit(ApiNames[i]).Text + ', ' + KotlinStrLit(Desc).Text + ', ::callback' + ApiNames[i].Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fun CreateAndRegisterABIApp(): AppHandle {');
  Lines.Add('    val app = AppHandle(DEFAULT_APP_NAME, DEFAULT_APP_DESC)');
  Lines.Add('    RegisterAllABIAPIs(app)');
  Lines.Add('    return app');
  Lines.Add('}');
end;

function GenerateABIServiceKotlinCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('import lingofuse.DataHandle');
    Lines.Add('import lingofuse.AppHandle');
    Lines.Add('import lingofuse.P2PRegistry');
    Lines.Add('');
    Lines.Add('const val DEFAULT_APP_NAME: String = ' + KotlinStrLit(AppName));
    Lines.Add('const val DEFAULT_APP_DESC: String = ' + KotlinStrLit(AppDesc));
    Lines.Add('');
    Lines.Add('fun writeBlobField(h: DataHandle, data: ByteArray) {');
    Lines.Add('    h.writeInt32(data.size)');
    Lines.Add('    if (data.isNotEmpty()) h.writeBytes(data)');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fun readBlobField(h: DataHandle): ByteArray {');
    Lines.Add('    val n = h.readInt32()');
    Lines.Add('    if (n < 0) throw RuntimeException("invalid blob length")');
    Lines.Add('    return if (n == 0) ByteArray(0) else h.readBytesExact(n)');
    Lines.Add('}');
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
  RegisterGenerator('kotlin', 'xxx_abi_service.kt', gkService,
    'Kotlin ABI service implementation', @GenerateABIServiceKotlinCode);
end.

