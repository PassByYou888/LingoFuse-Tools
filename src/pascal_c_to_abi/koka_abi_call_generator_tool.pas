unit koka_abi_call_generator_tool;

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

function GenerateABICallKokaCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ParamDecl(const F: TFunctionStructure; Prefix: string): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + Prefix + MakeSafeParam(F.Params[i].Name, i).Text + ' : ' +
      ABI_Type_To_Koka_Decl(F.Params[i].PascalType).Text;
  end;
end;

function ParamNames(const F: TFunctionStructure; Prefix: string): string;
var
  i: integer;
  One: string;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    One := Prefix + MakeSafeParam(F.Params[i].Name, i).Text;
    if Result <> '' then Result := Result + ', ';
    Result := Result + One;
  end;
end;

procedure EmitRequestFunction(Lines: TPascalStringList; const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  Id, Decl: TP_String;
begin
  Id := MakeKokaId(ApiName);
  Decl := 'pub fun ' + Id + '_request(' + ParamDecl(F, '') + ') : lfhandle';
  Lines.Add(Decl);
  Lines.Add('  val h = data_create(' + KStrLit(ApiName) + ')');
  for i := 0 to High(F.Params) do
    Lines.Add('  val _ = ' + ABI_Type_To_Koka_Write(F.Params[i].PascalType) + '(h, ' +
      MakeSafeParam(F.Params[i].Name, i).Text + ')');
  Lines.Add('  val _ = data_setpos(h, 0)');
  Lines.Add('  h');
  Lines.Add('');
end;

procedure EmitSyncWrappers(Lines: TPascalStringList; const ApiName: TP_String; const F: TFunctionStructure);
var
  Id, Args, Decl: TP_String;
begin
  Id := MakeKokaId(ApiName);
  Args := ParamNames(F, '');
  Decl := ParamDecl(F, '');
  if Decl <> '' then Decl := Decl + ', ';
  Lines.Add('pub fun ' + Id + '_call_app(' + Decl + 'timeout_ms : int) : lfhandle');
  Lines.Add('  val req = ' + Id + '_request(' + Args + ')');
  Lines.Add('  val res = call(call_app_name, req, timeout_ms)');
  Lines.Add('  val _ = data_free(req)');
  Lines.Add('  res');
  Lines.Add('');
  Lines.Add('pub fun ' + Id + '_call_p2p(' + Decl + 'timeout_ms : int) : lfhandle');
  Lines.Add('  val req = ' + Id + '_request(' + Args + ')');
  Lines.Add('  val res = p2pname_call(call_p2p_name, req, timeout_ms)');
  Lines.Add('  val _ = data_free(req)');
  Lines.Add('  res');
  Lines.Add('');
  Lines.Add('pub fun ' + Id + '_call_uid(uid : string, ' + Decl + 'timeout_ms : int) : lfhandle');
  Lines.Add('  val req = ' + Id + '_request(' + Args + ')');
  Lines.Add('  val res = uid_call(uid, req, timeout_ms)');
  Lines.Add('  val _ = data_free(req)');
  Lines.Add('  res');
  Lines.Add('');
end;

procedure EmitAsyncWrappers(Lines: TPascalStringList; const ApiName: TP_String; const F: TFunctionStructure);
var
  Id, Args, Decl: TP_String;
begin
  Id := MakeKokaId(ApiName);
  Args := ParamNames(F, '');
  Decl := ParamDecl(F, '');
  if Decl <> '' then Decl := ', ' + Decl;
  if F.IsFunction then
  begin
    Lines.Add('pub fun ' + Id + '_async_app(tag : int' + Decl + ') : int');
    Lines.Add('  val req = ' + Id + '_request(' + Args + ')');
    Lines.Add('  val acc = async_call(call_app_name, req, tag)');
    Lines.Add('  val _ = data_free(req)');
    Lines.Add('  acc');
    Lines.Add('');
    Lines.Add('pub fun ' + Id + '_async_p2p(tag : int' + Decl + ') : int');
    Lines.Add('  val req = ' + Id + '_request(' + Args + ')');
    Lines.Add('  val acc = p2pname_async_call(call_p2p_name, req, tag)');
    Lines.Add('  val _ = data_free(req)');
    Lines.Add('  acc');
    Lines.Add('');
  end
  else
  begin
    Lines.Add('pub fun ' + Id + '_notify_app(' + ParamDecl(F, '') + ') : int');
    Lines.Add('  val req = ' + Id + '_request(' + Args + ')');
    Lines.Add('  val acc = notify(call_app_name, req)');
    Lines.Add('  val _ = data_free(req)');
    Lines.Add('  acc');
    Lines.Add('');
    Lines.Add('pub fun ' + Id + '_notify_p2p(' + ParamDecl(F, '') + ') : int');
    Lines.Add('  val req = ' + Id + '_request(' + Args + ')');
    Lines.Add('  val acc = p2pname_notify(call_p2p_name, req)');
    Lines.Add('  val _ = data_free(req)');
    Lines.Add('  acc');
    Lines.Add('');
  end;
end;

procedure EmitResultReaders(Lines: TPascalStringList; const ApiName: TP_String; const F: TFunctionStructure);
var
  Id: TP_String;
begin
  if not F.IsFunction then Exit;
  Id := MakeKokaId(ApiName);
  Lines.Add('pub fun ' + Id + '_read_result(h : lfhandle) : ' + ABI_Type_To_Koka_Decl(F.ReturnType));
  Lines.Add('  val _ = data_setpos(h, 1)');
  Lines.Add('  ' + ABI_Type_To_Koka_Read(F.ReturnType) + '(h)');
  Lines.Add('');
end;

function GenerateABICallKokaCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, ModuleName: TP_String;
  i: integer;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  ModuleName := MakeKokaId(UnitName) + 'abicall';
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi (Koka). Do not edit by hand.');
    Lines.Add('module ' + ModuleName);
    Lines.Add('');
    Lines.Add('import lingofuse');
    Lines.Add('');
    Lines.Add('pub val call_endpoint = "ipc:' + UnitName.Text + '_abi"');
    Lines.Add('pub val call_app_name = "' + UnitName.Text + '_abi"');
    Lines.Add('pub val call_p2p_name = "' + UnitName.Text + '_service_test_p2p"');
    Lines.Add('pub val client_app_name = "LF_TEST_CLIENT_KOKA"');
    Lines.Add('');
    Lines.Add('pub fun response_ok(h : lfhandle) : int');
    Lines.Add('  if is_null(h) != 0 then 0');
    Lines.Add('  elif data_size(h) < 1 then 0');
    Lines.Add('  else');
    Lines.Add('    val _ = data_setpos(h, 0)');
    Lines.Add('    if read_u8(h) == 0 then 1 else 0');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      EmitRequestFunction(Lines, ApiNames[i], Funcs[i]);
    for i := 0 to High(Funcs) do
      EmitSyncWrappers(Lines, ApiNames[i], Funcs[i]);
    for i := 0 to High(Funcs) do
      EmitAsyncWrappers(Lines, ApiNames[i], Funcs[i]);
    for i := 0 to High(Funcs) do
      EmitResultReaders(Lines, ApiNames[i], Funcs[i]);
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('koka', 'xxxabicall.kk', gkCall,
    'Koka ABI client wrappers', @GenerateABICallKokaCode);
end.