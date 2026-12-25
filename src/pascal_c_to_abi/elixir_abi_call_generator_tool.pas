unit elixir_abi_call_generator_tool;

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

function GenerateABICallElixirCode(Model: TPascal_Func_Model): TPascalStringList;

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
    if (Result[i] >= 'A') and (Result[i] <= 'Z') then
    begin
      c := Result[i];
      Result[i] := Chr(Ord(c) + 32);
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

function ParamDecl(const F: TFunctionStructure): string;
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

function ParamUse(const F: TFunctionStructure): string;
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

function WithExtra(const Extra: string; const F: TFunctionStructure): string;
var
  P: string;
begin
  P := ParamDecl(F);
  if Extra = '' then Result := P
  else if P = '' then Result := Extra
  else Result := Extra + ', ' + P;
end;

function DecoderExpr(const F: TFunctionStructure; const ApiName: string): string;
begin
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
    Result := 'fn h -> {:ok, read_blob(h)} end'
  else if IsStringABIType(F.ReturnType) then
    Result := 'fn h -> {:ok, DataHandle.read_string(h)} end'
  else
    Result := 'fn h -> {:ok, DataHandle.' + ElixirReadFn(F.ReturnType) + '(h)} end';
end;

procedure EmitParamWrites(Lines: TPascalStringList; const F: TFunctionStructure);
var
  i: integer;
  P: string;
begin
  for i := 0 to High(F.Params) do
  begin
    P := 'p_' + LowerIdent(F.Params[i].Name);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('    write_blob(req, ' + P + ')')
    else
      Lines.Add('    DataHandle.' + ElixirWriteFn(F.Params[i].PascalType) + '(req, ' + P + ')');
  end;
end;

function ParamsForward(const F: TFunctionStructure): string; forward;

procedure EmitFunctionApi(Lines: TPascalStringList; const F: TFunctionStructure; const ApiName: string);
var
  ArgsNo, ArgsUid, ArgsP2p, Dec, Fn, Fwd, ImplParams: string;

  function ImplCall(const Kind, Target, Seq: string): string;
  begin
    if Fwd = '' then
      Result := Fn + '_async_impl(' + Kind + ', ' + Target + ', ' + Seq + ')'
    else
      Result := Fn + '_async_impl(' + Kind + ', ' + Target + ', ' + Fwd + ', ' + Seq + ')';
  end;

begin
  Fn := LowerIdent(F.Name);
  ArgsNo := ParamDecl(F);
  ArgsUid := WithExtra('uid', F);
  ArgsP2p := WithExtra('name', F);
  Fwd := ParamsForward(F);
  if ArgsNo = '' then ImplParams := 'kind, target, seq' else ImplParams := 'kind, target, ' + ArgsNo + ', seq';
  Dec := DecoderExpr(F, ApiName);
  Lines.Add('  def ' + Fn + '(' + ArgsNo + ') do');
  Lines.Add('    req = DataHandle.new(' + ElixirStrLit(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('    finish_call(' + ElixirStrLit(ApiName) + ', send_call(:app, nil, req), ' + Dec + ')');
  Lines.Add('  end');
  Lines.Add('  def ' + Fn + '_uid(' + ArgsUid + ') do');
  Lines.Add('    req = DataHandle.new(' + ElixirStrLit(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('    finish_call(' + ElixirStrLit(ApiName) + ', send_call(:uid, uid, req), ' + Dec + ')');
  Lines.Add('  end');
  Lines.Add('  def ' + Fn + '_p2pname(' + ArgsP2p + ') do');
  Lines.Add('    req = DataHandle.new(' + ElixirStrLit(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('    finish_call(' + ElixirStrLit(ApiName) + ', send_call(:p2p, name, req), ' + Dec + ')');
  Lines.Add('  end');
  Lines.Add('  def ' + Fn + '_async(' + ArgsNo + '), do: ' + ImplCall(':app', 'nil', 'false'));
  Lines.Add('  def ' + Fn + '_async_sequenced(' + ArgsNo + '), do: ' + ImplCall(':app', 'nil', 'true'));
  Lines.Add('  def ' + Fn + '_uid_async(' + ArgsUid + '), do: ' + ImplCall(':uid', 'uid', 'false'));
  Lines.Add('  def ' + Fn + '_uid_async_sequenced(' + ArgsUid + '), do: ' + ImplCall(':uid', 'uid', 'true'));
  Lines.Add('  def ' + Fn + '_p2pname_async(' + ArgsP2p + '), do: ' + ImplCall(':p2p', 'name', 'false'));
  Lines.Add('  def ' + Fn + '_p2pname_async_sequenced(' + ArgsP2p + '), do: ' + ImplCall(':p2p', 'name', 'true'));
  Lines.Add('  defp ' + Fn + '_async_impl(' + ImplParams + ') do');
  Lines.Add('    req = DataHandle.new(' + ElixirStrLit(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('    finish_async(' + ElixirStrLit(ApiName) + ', send_async(kind, target, req, seq), ' + Dec + ')');
  Lines.Add('  end');
  Lines.Add('');
end;

function ParamsForward(const F: TFunctionStructure): string;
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

procedure EmitProcedureApi(Lines: TPascalStringList; const F: TFunctionStructure; const ApiName: string);
var
  ArgsNo, ArgsUid, ArgsP2p: string;
  Fn: string;
begin
  Fn := LowerIdent(F.Name);
  ArgsNo := ParamDecl(F);
  ArgsUid := WithExtra('uid', F);
  ArgsP2p := WithExtra('name', F);
  Lines.Add('  def ' + Fn + '(' + ArgsNo + ') do');
  Lines.Add('    req = DataHandle.new(' + ElixirStrLit(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('    match?(:ok, Framework.notify(@abi_target_app, req))');
  Lines.Add('  end');
  Lines.Add('  def ' + Fn + '_seq_notify(' + ArgsNo + ') do');
  Lines.Add('    req = DataHandle.new(' + ElixirStrLit(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('    match?(:ok, Framework.notify_sequenced(@abi_target_app, req))');
  Lines.Add('  end');
  Lines.Add('  def ' + Fn + '_uid_notify(' + ArgsUid + ') do');
  Lines.Add('    req = DataHandle.new(' + ElixirStrLit(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('    match?(:ok, Framework.notify_uid(uid, req))');
  Lines.Add('  end');
  Lines.Add('  def ' + Fn + '_uid_seq_notify(' + ArgsUid + ') do');
  Lines.Add('    req = DataHandle.new(' + ElixirStrLit(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('    match?(:ok, Framework.notify_uid_sequenced(uid, req))');
  Lines.Add('  end');
  Lines.Add('  def ' + Fn + '_p2pname_notify(' + ArgsP2p + ') do');
  Lines.Add('    req = DataHandle.new(' + ElixirStrLit(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('    match?(:ok, Framework.notify_p2p(name, req))');
  Lines.Add('  end');
  Lines.Add('  def ' + Fn + '_p2pname_seq_notify(' + ArgsP2p + ') do');
  Lines.Add('    req = DataHandle.new(' + ElixirStrLit(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('    match?(:ok, Framework.notify_p2p_sequenced(name, req))');
  Lines.Add('  end');
  Lines.Add('');
end;

function GenerateABICallElixirCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  UnitName, NormalizedUnit, AppName, ModName: TP_String;
  i: integer;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  AppName := NormalizedUnit + '_abi';
  ModName := NormalizedUnit.Text + 'AbiCall';
  Funcs := CollectSupported(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('# Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('defmodule ' + ModName + ' do');
    Lines.Add('  alias LingoFuse.{DataHandle, Framework}');
    Lines.Add('  @abi_target_app ' + ElixirStrLit(AppName.Text));
    Lines.Add('  @abi_timeout_ms 5000');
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
    Lines.Add('  defp send_call(:app, _target, req) do');
    Lines.Add('    r = Framework.call(@abi_target_app, req, @abi_timeout_ms)');
    Lines.Add('    DataHandle.close(req)');
    Lines.Add('    r');
    Lines.Add('  end');
    Lines.Add('  defp send_call(:uid, uid, req) do');
    Lines.Add('    r = Framework.call_uid(uid, req, @abi_timeout_ms)');
    Lines.Add('    DataHandle.close(req)');
    Lines.Add('    r');
    Lines.Add('  end');
    Lines.Add('  defp send_call(:p2p, name, req) do');
    Lines.Add('    r = Framework.call_p2p(name, req, @abi_timeout_ms)');
    Lines.Add('    DataHandle.close(req)');
    Lines.Add('    r');
    Lines.Add('  end');
    Lines.Add('');
    Lines.Add('  defp send_async(:app, _target, req, seq) do');
    Lines.Add('    r = Framework.async_call(@abi_target_app, req, sequenced: seq)');
    Lines.Add('    DataHandle.close(req)');
    Lines.Add('    r');
    Lines.Add('  end');
    Lines.Add('  defp send_async(:uid, uid, req, seq) do');
    Lines.Add('    r = Framework.async_call_uid(uid, req, sequenced: seq)');
    Lines.Add('    DataHandle.close(req)');
    Lines.Add('    r');
    Lines.Add('  end');
    Lines.Add('  defp send_async(:p2p, name, req, seq) do');
    Lines.Add('    r = Framework.async_call_p2p(name, req, sequenced: seq)');
    Lines.Add('    DataHandle.close(req)');
    Lines.Add('    r');
    Lines.Add('  end');
    Lines.Add('');
    Lines.Add('  defp open_and_decode(api, payload, decoder) do');
    Lines.Add('    if not is_binary(payload) or byte_size(payload) == 0 do');
    Lines.Add('      IO.puts(:stderr, "[ABI] empty response: #{api}")');
    Lines.Add('      :error');
    Lines.Add('    else');
    Lines.Add('      h = DataHandle.new_filled("res", payload)');
    Lines.Add('      st = DataHandle.read_uint8(h)');
    Lines.Add('      if st != 0 do');
    Lines.Add('        detail = DataHandle.read_string(h)');
    Lines.Add('        DataHandle.close(h)');
    Lines.Add('        IO.puts(:stderr, "[ABI] call failed: #{api} status=#{st} #{detail}")');
    Lines.Add('        :error');
    Lines.Add('      else');
    Lines.Add('        try do');
    Lines.Add('          decoder.(h)');
    Lines.Add('        after');
    Lines.Add('          DataHandle.close(h)');
    Lines.Add('        end');
    Lines.Add('      end');
    Lines.Add('    end');
    Lines.Add('  end');
    Lines.Add('');
    Lines.Add('  defp finish_call(api, result, decoder) do');
    Lines.Add('    case result do');
    Lines.Add('      {:ok, res} ->');
    Lines.Add('        b = DataHandle.to_binary(res)');
    Lines.Add('        DataHandle.close(res)');
    Lines.Add('        open_and_decode(api, b, decoder)');
    Lines.Add('      {:error, reason} ->');
    Lines.Add('        IO.puts(:stderr, "[ABI] call timeout: #{api} #{inspect(reason)}")');
    Lines.Add('        :error');
    Lines.Add('      other ->');
    Lines.Add('        IO.puts(:stderr, "[ABI] call failed: #{api} #{inspect(other)}")');
    Lines.Add('        :error');
    Lines.Add('    end');
    Lines.Add('  end');
    Lines.Add('');
    Lines.Add('  defp finish_async(api, async_res, decoder) do');
    Lines.Add('    case async_res do');
    Lines.Add('      {:ok, ref} ->');
    Lines.Add('        case Framework.await_async(ref, @abi_timeout_ms) do');
    Lines.Add('          {:ok, payload} -> open_and_decode(api, payload, decoder)');
    Lines.Add('          {:error, reason} ->');
    Lines.Add('            IO.puts(:stderr, "[ABI] async failed: #{api} #{inspect(reason)}")');
    Lines.Add('            :error');
    Lines.Add('          other ->');
    Lines.Add('            IO.puts(:stderr, "[ABI] async bad result: #{api} #{inspect(other)}")');
    Lines.Add('            :error');
    Lines.Add('        end');
    Lines.Add('      other ->');
    Lines.Add('        IO.puts(:stderr, "[ABI] async submit failed: #{api} #{inspect(other)}")');
    Lines.Add('        :error');
    Lines.Add('    end');
    Lines.Add('  end');
    Lines.Add('');
    for i := 0 to High(Funcs) do
    begin
      if Funcs[i].IsFunction then
        EmitFunctionApi(Lines, Funcs[i], ApiNames[i].Text)
      else
        EmitProcedureApi(Lines, Funcs[i], ApiNames[i].Text);
    end;
    Lines.Add('end');
    Lines.Add('');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('elixir', 'xxx_abi_call.ex', gkCall,
    'Elixir ABI call module', @GenerateABICallElixirCode);
end.

