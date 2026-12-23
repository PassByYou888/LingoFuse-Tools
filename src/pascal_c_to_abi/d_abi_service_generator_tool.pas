unit d_abi_service_generator_tool;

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

function GenerateABIServiceDCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_D_Read(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'readI32'
  else if T.Same('int64') then Result := 'readI64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'readU32'
  else if T.Same('word') then Result := 'readU16'
  else if T.Same('smallint') then Result := 'readI16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'readI8'
  else if T.Same('byte') then Result := 'readU8'
  else if T.Same('uint64') then Result := 'readU64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'readF64'
  else if T.Same('single') then Result := 'readF32'
  else if IsStringABIType(T) then Result := 'readString'
  else Result := '';
end;

function ABI_Type_To_D_Write(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'writeI32'
  else if T.Same('int64') then Result := 'writeI64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'writeU32'
  else if T.Same('word') then Result := 'writeU16'
  else if T.Same('smallint') then Result := 'writeI16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'writeI8'
  else if T.Same('byte') then Result := 'writeU8'
  else if T.Same('uint64') then Result := 'writeU64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'writeF64'
  else if T.Same('single') then Result := 'writeF32'
  else if IsStringABIType(T) then Result := 'writeString'
  else Result := '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeSafeParam(const Name: TP_String; Index: integer): TP_String;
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

function DefaultReturnExpr(const T: TP_String): TP_String;
begin
  if IsStringABIType(T) then Result := '""'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := '[]'
  else if IsFloatABIType(T) then Result := '0.0'
  else Result := '0';
end;

procedure EmitInternalStub(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  ParamDecl, L: string;
begin
  ParamDecl := 'const(ubyte)[] uid, string p2p_name';
  for i := 0 to High(F.Params) do
    ParamDecl := ParamDecl + ', ' + ABI_Type_To_D_Decl(F.Params[i].PascalType).Text + ' ' +
      MakeSafeParam(F.Params[i].Name, i).Text;
  if F.IsFunction then
    L := ABI_Type_To_D_Decl(F.ReturnType).Text + ' internal_call_' + ApiName.Text + '(' + ParamDecl + ')'
  else
    L := 'void internal_call_' + ApiName.Text + '(' + ParamDecl + ')';
  Lines.Add(L);
  Lines.Add('{');
  Lines.Add('    if (uid.length > 0) {}');
  Lines.Add('    if (p2p_name.length > 0) {}');
  if F.IsFunction then
    Lines.Add('    return ' + DefaultReturnExpr(F.ReturnType).Text + ';');
  Lines.Add('}');
  Lines.Add('');
end;

function ParamCallArgs(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
    Result := Result + ', ' + MakeSafeParam(F.Params[i].Name, i).Text;
end;

procedure EmitCallback(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  PName, RType: TP_String;
begin
  if F.IsFunction then
    Lines.Add('void callback_' + ApiName.Text + '(DataHandle inp, DataHandle outp)')
  else
    Lines.Add('void callback_' + ApiName.Text + '(DataHandle inp)');
  Lines.Add('{');
  Lines.Add('    try');
  Lines.Add('    {');
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeParam(F.Params[i].Name, i);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('        auto ' + PName.Text + ' = readBlobField(inp);')
    else
      Lines.Add('        auto ' + PName.Text + ' = inp.' + ABI_Type_To_D_Read(F.Params[i].PascalType).Text + '();');
  end;
  if F.IsFunction then
  begin
    RType := F.ReturnType;
    Lines.Add('        auto ret = internal_call_' + ApiName.Text + '(inp.p2pUid(), inp.p2pName()' +
      ParamCallArgs(F) + ');');
    if ABI_Type_Is_LF_Binary_Data(RType) then
      Lines.Add('        writeBlobResponse(outp, ret);')
    else
    begin
      Lines.Add('        outp.writeU8(0);');
      Lines.Add('        outp.' + ABI_Type_To_D_Write(RType).Text + '(ret);');
    end;
    Lines.Add('    }');
    Lines.Add('    catch (Exception e)');
    Lines.Add('    {');
    Lines.Add('        writeCallbackError(outp, e.msg);');
    Lines.Add('    }');
  end
  else
  begin
    Lines.Add('        internal_call_' + ApiName.Text + '(inp.p2pUid(), inp.p2pName()' +
      ParamCallArgs(F) + ');');
    Lines.Add('    }');
    Lines.Add('    catch (Exception e) {}');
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
  Lines.Add('void registerAppApis(Framework fw, AppHandle app)');
  Lines.Add('{');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then S := '    fw.registerCall(app, ' else S := '    fw.registerNotify(app, ';
    if Funcs[i].IsFunction then
      S := S + DStrLit(ApiNames[i]).Text + ', ' + DStrLit(Desc).Text + ', delegate(DataHandle a, DataHandle b) { callback_' + ApiNames[i].Text + '(a, b); });'
    else
      S := S + DStrLit(ApiNames[i]).Text + ', ' + DStrLit(Desc).Text + ', delegate(DataHandle a) { callback_' + ApiNames[i].Text + '(a); });';
    Lines.Add(S);
  end;
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('void registerP2pApis(Framework fw)');
  Lines.Add('{');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then S := '    fw.registerP2pCall(' else S := '    fw.registerP2pNotify(';
    if Funcs[i].IsFunction then
      S := S + DStrLit(ApiNames[i]).Text + ', ' + DStrLit(Desc).Text + ', delegate(DataHandle a, DataHandle b) { callback_' + ApiNames[i].Text + '(a, b); });'
    else
      S := S + DStrLit(ApiNames[i]).Text + ', ' + DStrLit(Desc).Text + ', delegate(DataHandle a) { callback_' + ApiNames[i].Text + '(a); });';
    Lines.Add(S);
  end;
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('AppHandle createAndRegisterApp(Framework fw)');
  Lines.Add('{');
  Lines.Add('    auto app = fw.newApp(DefaultAppName, DefaultAppDesc);');
  Lines.Add('    registerAppApis(fw, app);');
  Lines.Add('    return app;');
  Lines.Add('}');
end;

function GenerateABIServiceDCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi (D). Do not edit by hand.');
    Lines.Add('module ' + NormalizedUnit.Text + '_abi_service;');
    Lines.Add('import lingofuse;');
    Lines.Add('');
    Lines.Add('enum string DefaultAppName = ' + DStrLit(AppName) + ';');
    Lines.Add('enum string DefaultAppDesc = ' + DStrLit(AppDesc) + ';');
    Lines.Add('');
    Lines.Add('void writeCallbackError(DataHandle outp, string msg)');
    Lines.Add('{');
    Lines.Add('    outp.writeU8(0xFF);');
    Lines.Add('    outp.writeString(msg);');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('ubyte[] readBlobField(DataHandle inp)');
    Lines.Add('{');
    Lines.Add('    auto n = inp.readI32();');
    Lines.Add('    if (n < 0) throw new Exception("invalid blob length");');
    Lines.Add('    if (n == 0) return [];');
    Lines.Add('    auto data = inp.readBuffer(n);');
    Lines.Add('    if (data.length != cast(size_t) n) throw new Exception("blob truncated");');
    Lines.Add('    return data;');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('void writeBlobResponse(DataHandle outp, const(ubyte)[] data)');
    Lines.Add('{');
    Lines.Add('    if (data.length > 2147483647) { writeCallbackError(outp, "blob too large"); return; }');
    Lines.Add('    outp.writeU8(0);');
    Lines.Add('    outp.writeI32(cast(int) data.length);');
    Lines.Add('    if (data.length > 0) outp.writeBuffer(data);');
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
  RegisterGenerator('d', 'xxx_abi_service.d', gkService,
    'D ABI service implementation', @GenerateABIServiceDCode);
end.