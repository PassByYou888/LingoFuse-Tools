unit elixir_abi_service_generator_tool;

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

function GenerateABIServiceElixirCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_Ok(const T: TP_String): boolean;
begin
  Result := IsStringABIType(T) or ABI_Type_Is_LF_Binary_Data(T) or
    T.Same('integer') or T.Same('longint') or T.Same('int64') or
    T.Same('cardinal') or T.Same('dword') or T.Same('longword') or
    T.Same('word') or T.Same('smallint') or T.Same('shortint') or T.Same('int8') or
    T.Same('byte') or T.Same('uint64') or T.Same('double') or T.Same('extended') or
    T.Same('real') or T.Same('single');
end;

function ElixirReadFn(const T: TP_String): string;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'read_int32'
  else if T.Same('int64') then Result := 'read_int64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'read_uint32'
  else if T.Same('word') then Result := 'read_uint16'
  else if T.Same('smallint') then Result := 'read_int16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'read_int8'
  else if T.Same('byte') then Result := 'read_uint8'
  else if T.Same('uint64') then Result := 'read_uint64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'read_double'
  else if T.Same('single') then Result := 'read_single'
  else if IsStringABIType(T) then Result := 'read_string'
  else Result := '';
end;

function ElixirWriteFn(const T: TP_String): string;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'write_int32'
  else if T.Same('int64') then Result := 'write_int64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'write_uint32'
  else if T.Same('word') then Result := 'write_uint16'
  else if T.Same('smallint') then Result := 'write_int16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'write_int8'
  else if T.Same('byte') then Result := 'write_uint8'
  else if T.Same('uint64') then Result := 'write_uint64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'write_double'
  else if T.Same('single') then Result := 'write_single'
  else if IsStringABIType(T) then Result := 'write_string'
  else Result := '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function LowerIdent(const S: TP_String): string;
var
  i: integer;
  c: TP_Char;
begin
  Result := MakeApiName(S);
  for i := 1 to Length(Result) do
  begin
    if (Result[i] >= 'A') and (Result[i] <= 'Z') then
    begin
      c := Result[i];
      Result[i] := Chr(Ord(c) + 32);
    end;
  end;
end;

function ElixirStrLit(const S: string): string;
var
  i: integer;
  c: Char;
begin
  Result := '"';
  for i := 1 to Length(S) do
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

function EscapeElixir(const S: TP_String): string;
begin
  Result := ElixirStrLit(S.Text);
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
    else if (T.Len >= 2) and (T[1] = '(') and (T[2] = '*') then
      T := T.GetString(3, T.Len + 1).TrimChar(#32#9);
  end;
  if T.Len > 0 then
  begin
    if T[T.Len] = '}' then T := T.GetString(1, T.Len).TrimChar(#32#9)
    else if (T.Len >= 2) and (T[T.Len - 1] = '*') and (T[T.Len] = ')') then
      T := T.GetString(1, T.Len - 1).TrimChar(#32#9);
  end;
  Result := T;
end;

function GetFullDescription(const Comment: TP_String): string;
var
  i, j: integer;
  Line: TP_String;
  R: string;
begin
  R := '';
  if Comment.Len = 0 then begin Result := ''; Exit; end;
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
        if R <> '' then R := R + ' ';
        R := R + Line.Text;
      end;
    end;
    i := j;
    while (i <= Comment.Len) and ((Comment[i] = #10) or (Comment[i] = #13)) do Inc(i);
  end;
  if Length(R) > 400 then R := Copy(R, 1, 400);
  Result := R;
end;

function CollectSupported(Model: TPascal_Func_Model): TArryFunctionStructure;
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
      if not ABI_Type_Ok(f.Params[j].PascalType) then begin Supported := False; Break; end;
    if Supported and f.IsFunction and (not ABI_Type_Ok(f.ReturnType)) then Supported := False;
    if Supported and (f.Name.Len = 0) then Supported := False;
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

function ParamNames(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + 'p_' + LowerIdent(F.Params[i].Name);
  end;
end;

procedure EmitImpl(Lines: TPascalStringList; const F: TFunctionStructure);
var
  i: integer;
  P: string;
begin
  Lines.Add('  def abi_impl_' + LowerIdent(F.Name) + '(req) do');
  Lines.Add('    h = DataHandle.new_filled("req", req.payload)');
  for i := 0 to High(F.Params) do
  begin
    P := 'p_' + LowerIdent(F.Params[i].Name);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
    begin
      Lines.Add('    ' + P + ' = read_blob(h)');
    end
    else
      Lines.Add('    ' + P + ' = DataHandle.' + ElixirReadFn(F.Params[i].PascalType) + '(h)');
  end;
  Lines.Add('    DataHandle.close(h)');
  for i := 0 to High(F.Params) do
    Lines.Add('    _ = p_' + LowerIdent(F.Params[i].Name));
  if F.IsFunction then
  begin
    Lines.Add('    out = DataHandle.new("resp")');
    Lines.Add('    DataHandle.write_uint8(out, 0)');
    if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
      Lines.Add('    write_blob(out, <<>>)')
    else if IsStringABIType(F.ReturnType) then
      Lines.Add('    DataHandle.write_string(out, "")')
    else if F.ReturnType.Same('single') or F.ReturnType.Same('double') or
      F.ReturnType.Same('extended') or F.ReturnType.Same('real') then
      Lines.Add('    DataHandle.write_double(out, 0.0)')
    else
      Lines.Add('    DataHandle.' + ElixirWriteFn(F.ReturnType) + '(out, 0)');
    Lines.Add('    r = DataHandle.to_binary(out)');
    Lines.Add('    DataHandle.close(out)');
    Lines.Add('    r');
  end
  else
    Lines.Add('    nil');
  Lines.Add('  end');
  Lines.Add('');
end;

function GenerateABIServiceElixirCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  UnitName, NormalizedUnit, AppName, P2PName: TP_String;
  i: integer;
  F: TFunctionStructure;
  ApiName, Desc, CB, ArgSig: string;
  ModName: string;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  AppName := NormalizedUnit + '_abi';
  P2PName := NormalizedUnit + '_service_test_p2p';
  ModName := NormalizedUnit.Text + 'AbiService';
  Funcs := CollectSupported(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('# Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('defmodule ' + ModName + ' do');
    Lines.Add('  alias LingoFuse.{DataHandle, Dispatcher, Framework}');
    Lines.Add('  @app_name ' + ElixirStrLit(AppName.Text));
    Lines.Add('  @app_desc ' + ElixirStrLit('LingoFuse ABI service for ' + UnitName.Text));
    Lines.Add('  @p2p_name ' + ElixirStrLit(P2PName.Text));
    Lines.Add('  def app_name, do: @app_name');
    Lines.Add('  def app_desc, do: @app_desc');
    Lines.Add('  def p2p_name, do: @p2p_name');
    Lines.Add('');
    Lines.Add('  defp write_blob(h, data) do');
    Lines.Add('    DataHandle.write_int32(h, byte_size(data))');
    Lines.Add('    DataHandle.write(h, data)');
    Lines.Add('  end');
    Lines.Add('');
    Lines.Add('  defp read_blob(h) do');
    Lines.Add('    n = DataHandle.read_int32(h)');
    Lines.Add('    DataHandle.read(h, n)');
    Lines.Add('  end');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      EmitImpl(Lines, Funcs[i]);

    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := ApiNames[i].Text;
      Lines.Add('  def abi_cb_' + LowerIdent(F.Name) + '(req), do: abi_impl_' + LowerIdent(F.Name) + '(req)');
    end;
    Lines.Add('');
    Lines.Add('  def abi_register_all_apis(app) do');
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := ApiNames[i].Text;
      Desc := EscapeElixir(GetFullDescription(F.Comment));
      CB := '&abi_cb_' + LowerIdent(F.Name) + '/1';
      if F.IsFunction then
        Lines.Add('    :ok = LingoFuse.AppHandle.register_call(app, ' + ElixirStrLit(ApiName) + ', ' + CB + ', identity: true, description: ' + Desc + ')')
      else
        Lines.Add('    :ok = LingoFuse.AppHandle.register_notify(app, ' + ElixirStrLit(ApiName) + ', ' + CB + ', identity: true, description: ' + Desc + ')');
    end;
    Lines.Add('    :ok');
    Lines.Add('  end');
    Lines.Add('');
    Lines.Add('  def abi_register_all_p2p_apis do');
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := ApiNames[i].Text;
      Desc := EscapeElixir(GetFullDescription(F.Comment));
      CB := '&abi_cb_' + LowerIdent(F.Name) + '/1';
      if F.IsFunction then
        Lines.Add('    :ok = Dispatcher.register_p2p_call(' + ElixirStrLit(ApiName) + ', ' + CB + ', identity: true, description: ' + Desc + ')')
      else
        Lines.Add('    :ok = Dispatcher.register_p2p_notify(' + ElixirStrLit(ApiName) + ', ' + CB + ', identity: true, description: ' + Desc + ')');
    end;
    Lines.Add('    :ok');
    Lines.Add('  end');
    Lines.Add('');
    Lines.Add('  def abi_create_and_register_app do');
    Lines.Add('    app = LingoFuse.new_app(@app_name, @app_desc)');
    Lines.Add('    abi_register_all_apis(app)');
    Lines.Add('    app');
    Lines.Add('  end');
    Lines.Add('end');
    Lines.Add('');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('elixir', 'xxx_abi_service.ex', gkService,
    'Elixir ABI service module', @GenerateABIServiceElixirCode);
end.