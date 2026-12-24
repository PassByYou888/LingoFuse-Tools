unit koka_abi_service_generator_tool;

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

function GenerateABIServiceKokaCode(Model: TPascal_Func_Model): TPascalStringList;

implementation

type
  TArryFunctionStructure = array of TFunctionStructure;

function IsStringABIType(const T: TP_String): boolean;
begin
  Result := T.Same('string') or T.Same('ansistring') or T.Same('unicodestring') or
    T.Same('tpascalstring') or T.Same('tupascalstring') or T.Same('tp_string') or
    T.Same('pchar') or T.Same('pansichar') or T.Same('pwidechar');
end;

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := T.Same('integer') or T.Same('longint') or T.Same('int64') or
    T.Same('cardinal') or T.Same('dword') or T.Same('longword') or
    T.Same('word') or T.Same('smallint') or T.Same('shortint') or T.Same('int8') or
    T.Same('byte') or T.Same('uint64') or T.Same('double') or T.Same('extended') or
    T.Same('real') or T.Same('single') or IsStringABIType(T);
end;

function IsFloatABIType(const T: TP_String): boolean;
begin
  Result := T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single');
end;

function ABI_Type_To_Koka_Decl(const T: TP_String): TP_String;
begin
  if IsFloatABIType(T) then Result := 'float64'
  else if IsStringABIType(T) then Result := 'string'
  else Result := 'int';
end;

function ABI_Type_To_Koka_Read(const T: TP_String): TP_String;
begin
  if IsFloatABIType(T) then Result := 'read_f64'
  else if IsStringABIType(T) then Result := 'read_string'
  else Result := 'read_i64';
end;

function ABI_Type_To_Koka_Write(const T: TP_String): TP_String;
begin
  if IsFloatABIType(T) then Result := 'write_f64'
  else if IsStringABIType(T) then Result := 'write_string'
  else Result := 'write_i64';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeKokaId(const S: TP_String): TP_String;
var
  i: integer;
  c: TP_Char;
begin
  Result := '';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if (c >= 'A') and (c <= 'Z') then
      Result.Append(Char(Ord(c) - Ord('A') + Ord('a')))
    else if ((c >= 'a') and (c <= 'z')) or ((i > 1) and (c >= '0') and (c <= '9')) then
      Result.Append(c)
    else if c <> '_' then
      Result.Append('_');
  end;
  if Result.Len = 0 then Result := 'api';
  if (Result[1] >= '0') and (Result[1] <= '9') then Result := 'a' + Result;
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
    if (c >= 'A') and (c <= 'Z') then
      Result.Append(Char(Ord(c) - Ord('A') + Ord('a')))
    else if (c = '_') or ((c >= 'a') and (c <= 'z')) or ((i > 1) and (c >= '0') and (c <= '9')) then
      Result.Append(c)
    else
      Result.Append('_');
  end;
end;

function KStrLit(const S: TP_String): TP_String;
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
  else if IsFloatABIType(T) then Result := '0.0'
  else Result := '0';
end;

procedure EmitInternalStub(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  Id, ParamDecl, L: TP_String;
begin
  Id := MakeKokaId(ApiName);
  ParamDecl := 'uid : string, p2p_name : string';
  for i := 0 to High(F.Params) do
    ParamDecl := ParamDecl + ', ' + MakeSafeParam(F.Params[i].Name, i) + ' : ' +
      ABI_Type_To_Koka_Decl(F.Params[i].PascalType);
  if F.IsFunction then
    L := 'fun internal_call_' + Id + '(' + ParamDecl + ') : ' + ABI_Type_To_Koka_Decl(F.ReturnType)
  else
    L := 'fun internal_call_' + Id + '(' + ParamDecl + ') : int';
  Lines.Add(L);
  Lines.Add('  val _ = uid');
  Lines.Add('  val _ = p2p_name');
  for i := 0 to High(F.Params) do
    Lines.Add('  val _ = ' + MakeSafeParam(F.Params[i].Name, i));
  if F.IsFunction then
    Lines.Add('  ' + DefaultReturnExpr(F.ReturnType).Text)
  else
    Lines.Add('  0');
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
  Id, PName: TP_String;
begin
  Id := MakeKokaId(ApiName);
  if F.IsFunction then
    Lines.Add('fun callback_' + Id + '(inp : lfhandle, outp : lfhandle) : int')
  else
    Lines.Add('fun callback_' + Id + '(inp : lfhandle) : int');
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeParam(F.Params[i].Name, i);
    Lines.Add('  val ' + PName + ' = ' + ABI_Type_To_Koka_Read(F.Params[i].PascalType) + '(inp)');
  end;
  if F.IsFunction then
  begin
    Lines.Add('  val ret = internal_call_' + Id + '(p2p_uid(inp), p2p_name(inp)' + ParamCallArgs(F) + ')');
    Lines.Add('  val _ = write_u8(outp, 0)');
    Lines.Add('  ' + ABI_Type_To_Koka_Write(F.ReturnType) + '(outp, ret)');
  end
  else
  begin
    Lines.Add('  val _ = internal_call_' + Id + '(p2p_uid(inp), p2p_name(inp)' + ParamCallArgs(F) + ')');
    Lines.Add('  0');
  end;
  Lines.Add('');
end;

function BuildAndCondition(Count: integer): string;
var
  i: integer;
begin
  if Count <= 0 then
  begin
    Result := '1';
    Exit;
  end;
  Result := 'r1 != 0';
  for i := 2 to Count do
    Result := Result + ' && r' + umlIntToStr(i).Text + ' != 0';
end;

procedure EmitRegisterAll(Lines: TPascalStringList;
  const Funcs: TArryFunctionStructure; const ApiNames: TPascalStringList);
var
  i: integer;
  Desc, S: TP_String;
begin
  Lines.Add('pub fun abi_register_all_apis(app : lfhandle) : int');
  if Length(Funcs) = 0 then
  begin
    Lines.Add('  val _ = app');
    Lines.Add('  1');
  end
  else
  begin
    for i := 0 to High(Funcs) do
    begin
      Desc := GetFullDescription(Funcs[i].Comment);
      if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
      if Funcs[i].IsFunction then
        S := '  val r' + umlIntToStr(i + 1).Text + ' = register_call(app, ' + umlIntToStr(i + 1).Text + ', ' +
          KStrLit(ApiNames[i]) + ', ' + KStrLit(Desc) + ')'
      else
        S := '  val r' + umlIntToStr(i + 1).Text + ' = register_notify(app, ' + umlIntToStr(i + 1).Text + ', ' +
          KStrLit(ApiNames[i]) + ', ' + KStrLit(Desc) + ')';
      Lines.Add(S);
    end;
    Lines.Add('  if ' + BuildAndCondition(Length(Funcs)) + ' then 1 else 0');
  end;
  Lines.Add('');
  Lines.Add('pub fun abi_register_all_p2p_apis() : int');
  if Length(Funcs) = 0 then
    Lines.Add('  1')
  else
  begin
    for i := 0 to High(Funcs) do
    begin
      Desc := GetFullDescription(Funcs[i].Comment);
      if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
      if Funcs[i].IsFunction then
        S := '  val r' + umlIntToStr(i + 1).Text + ' = register_p2p_call(' + umlIntToStr(i + 1).Text + ', ' +
          KStrLit(ApiNames[i]) + ', ' + KStrLit(Desc) + ')'
      else
        S := '  val r' + umlIntToStr(i + 1).Text + ' = register_p2p_notify(' + umlIntToStr(i + 1).Text + ', ' +
          KStrLit(ApiNames[i]) + ', ' + KStrLit(Desc) + ')';
      Lines.Add(S);
    end;
    Lines.Add('  if ' + BuildAndCondition(Length(Funcs)) + ' then 1 else 0');
  end;
  Lines.Add('');
  Lines.Add('pub fun abi_create_and_register_app() : lfhandle');
  Lines.Add('  val app = app_create(abi_default_app_name, abi_default_app_desc)');
  Lines.Add('  val _ = abi_register_all_apis(app)');
  Lines.Add('  app');
  Lines.Add('');
end;

procedure EmitDispatch(Lines: TPascalStringList;
  const Funcs: TArryFunctionStructure; const ApiNames: TPascalStringList);
var
  i: integer;
  Id: TP_String;
  First: boolean;
begin
  First := True;
  Lines.Add('pub fun abi_dispatch_call(hid : int, inp : lfhandle, outp : lfhandle) : int');
  for i := 0 to High(Funcs) do
    if Funcs[i].IsFunction then
    begin
      Id := MakeKokaId(ApiNames[i]);
      if First then
        Lines.Add('  if hid == ' + umlIntToStr(i + 1).Text + ' then callback_' + Id + '(inp, outp)')
      else
        Lines.Add('  elif hid == ' + umlIntToStr(i + 1).Text + ' then callback_' + Id + '(inp, outp)');
      First := False;
    end;
  if First then
    Lines.Add('  0')
  else
  begin
    Lines.Add('  else');
    Lines.Add('    val _ = hid');
    Lines.Add('    0');
  end;
  Lines.Add('');
  First := True;
  Lines.Add('pub fun abi_dispatch_notify(hid : int, inp : lfhandle) : int');
  for i := 0 to High(Funcs) do
    if not Funcs[i].IsFunction then
    begin
      Id := MakeKokaId(ApiNames[i]);
      if First then
        Lines.Add('  if hid == ' + umlIntToStr(i + 1).Text + ' then callback_' + Id + '(inp)')
      else
        Lines.Add('  elif hid == ' + umlIntToStr(i + 1).Text + ' then callback_' + Id + '(inp)');
      First := False;
    end;
  if First then
    Lines.Add('  0')
  else
  begin
    Lines.Add('  else');
    Lines.Add('    val _ = hid');
    Lines.Add('    0');
  end;
  Lines.Add('');
end;

function GenerateABIServiceKokaCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, ModuleName, AppName, AppDesc: TP_String;
  i: integer;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  ModuleName := MakeKokaId(UnitName) + 'abiservice';
  AppName := NormalizedUnit + '_abi';
  AppDesc := 'ABI service for ' + UnitName;

  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi (Koka). Do not edit by hand.');
    Lines.Add('module ' + ModuleName);
    Lines.Add('');
    Lines.Add('import lingofuse');
    Lines.Add('');
    Lines.Add('pub val abi_default_app_name = ' + KStrLit(AppName));
    Lines.Add('pub val abi_default_app_desc = ' + KStrLit(AppDesc));
    Lines.Add('');
    for i := 0 to High(Funcs) do
      EmitInternalStub(Lines, ApiNames[i], Funcs[i]);
    for i := 0 to High(Funcs) do
      EmitCallback(Lines, ApiNames[i], Funcs[i]);
    EmitRegisterAll(Lines, Funcs, ApiNames);
    EmitDispatch(Lines, Funcs, ApiNames);
    Result := Lines;
  finally
    Funcs := nil;
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('koka', 'xxxabiservice.kk', gkService,
    'Koka ABI service implementation', @GenerateABIServiceKokaCode);
end.
