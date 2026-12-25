unit luajit_abi_call_generator_tool;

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

function GenerateABICallLuaJitCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_Lua_Read(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'read_i32'
  else if T.Same('int64') then Result := 'read_i64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'read_u32'
  else if T.Same('word') then Result := 'read_u16'
  else if T.Same('smallint') then Result := 'read_i16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'read_i8'
  else if T.Same('byte') then Result := 'read_u8'
  else if T.Same('uint64') then Result := 'read_u64'
  else if IsFloatABIType(T) then
  begin
    if T.Same('single') then Result := 'read_f32' else Result := 'read_f64';
  end
  else if IsStringABIType(T) then Result := 'read_string'
  else Result := '';
end;

function ABI_Type_To_Lua_Write(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'write_i32'
  else if T.Same('int64') then Result := 'write_i64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'write_u32'
  else if T.Same('word') then Result := 'write_u16'
  else if T.Same('smallint') then Result := 'write_i16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'write_i8'
  else if T.Same('byte') then Result := 'write_u8'
  else if T.Same('uint64') then Result := 'write_u64'
  else if IsFloatABIType(T) then
  begin
    if T.Same('single') then Result := 'write_f32' else Result := 'write_f64';
  end
  else if IsStringABIType(T) then Result := 'write_string'
  else Result := '';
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

function LuaStrLit(const S: TP_String): TP_String;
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

function DefaultReturnExpr(const T: TP_String): TP_String;
begin
  if IsStringABIType(T) or ABI_Type_Is_LF_Binary_Data(T) then
    Result := '""'
  else if IsFloatABIType(T) then
    Result := '0.0'
  else
    Result := '0';
end;

function ParamListWithExtra(const F: TFunctionStructure; const Extra: string): string;
var
  i: integer;
begin
  Result := Extra;
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + MakeSafeParam(F.Params[i].Name, i).Text;
  end;
end;

procedure EmitParamWrites(Lines: TPascalStringList; const F: TFunctionStructure);
var
  i: integer;
  PName: TP_String;
begin
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeParam(F.Params[i].Name, i);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('    write_blob_field(param, ' + PName.Text + ')')
    else
      Lines.Add('    param:' + ABI_Type_To_Lua_Write(F.Params[i].PascalType).Text + '(' + PName.Text + ')');
  end;
end;

function ReturnReadExpr(const T: TP_String): TP_String;
begin
  if ABI_Type_Is_LF_Binary_Data(T) then
    Result := 'read_blob_field(res)'
  else
    Result := 'res:' + ABI_Type_To_Lua_Read(T).Text + '()';
end;

procedure EmitSyncFunction(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraParam: string; const CallExpr, TargetArg: TP_String);
var
  i: integer;
begin
  Lines.Add('function M.' + ProcName.Text + '(' + ParamListWithExtra(F, ExtraParam) + ')');
  Lines.Add('  local param = lf.new_data_handle(' + LuaStrLit(ApiName).Text + ')');
  Lines.Add('  local ok, ret = pcall(function()');
  EmitParamWrites(Lines, F);
  Lines.Add('    param:rewind()');
  Lines.Add('    local res = ' + CallExpr.Text + '(' + TargetArg.Text + ', param, M.ABI_TimeoutMs)');
  Lines.Add('    local ok2, val = pcall(function()');
  Lines.Add('      check_response(res, ' + LuaStrLit(ApiName).Text + ')');
  Lines.Add('      return ' + ReturnReadExpr(F.ReturnType).Text);
  Lines.Add('    end)');
  Lines.Add('    if res ~= nil and not res:is_nil() then res:close() end');
  Lines.Add('    if not ok2 then error(val) end');
  Lines.Add('    return val');
  Lines.Add('  end)');
  Lines.Add('  param:close()');
  Lines.Add('  if not ok then error(ret) end');
  Lines.Add('  return ret');
  Lines.Add('end');
  Lines.Add('');
end;

procedure EmitAsyncFunction(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraParam: string; const DispatchCall, TargetArg: TP_String);
var
  ParamDecl: string;
begin
  ParamDecl := 'fw';
  if ParamListWithExtra(F, ExtraParam) <> '' then
    ParamDecl := ParamDecl + ', ' + ParamListWithExtra(F, ExtraParam);
  ParamDecl := ParamDecl + ', on_result';
  Lines.Add('function M.' + ProcName.Text + '(' + ParamDecl + ')');
  Lines.Add('  local param = lf.new_data_handle(' + LuaStrLit(ApiName).Text + ')');
  Lines.Add('  local write_ok, write_err = pcall(function()');
  EmitParamWrites(Lines, F);
  Lines.Add('    param:rewind()');
  Lines.Add('  end)');
  Lines.Add('  if not write_ok then');
  Lines.Add('    param:close()');
  Lines.Add('    if on_result then on_result(false, ' + DefaultReturnExpr(F.ReturnType).Text + ', tostring(write_err)) end');
  Lines.Add('    return nil');
  Lines.Add('  end');
  Lines.Add('  local tag = M._alloc_tag()');
  Lines.Add('  local accepted = fw:' + DispatchCall.Text + '(' + TargetArg.Text + ', param, tag, function(_, res)');
  Lines.Add('    local ok2, val = pcall(function()');
  Lines.Add('      check_response(res, ' + LuaStrLit(ApiName).Text + ')');
  Lines.Add('      return ' + ReturnReadExpr(F.ReturnType).Text);
  Lines.Add('    end)');
  Lines.Add('    if res ~= nil and not res:is_nil() then res:close() end');
  Lines.Add('    if on_result then');
  Lines.Add('      if ok2 then on_result(true, val, "") else on_result(false, ' +
    DefaultReturnExpr(F.ReturnType).Text + ', tostring(val)) end');
  Lines.Add('    end');
  Lines.Add('  end)');
  Lines.Add('  param:close()');
  Lines.Add('  if accepted == 0 then return nil end');
  Lines.Add('  return tag');
  Lines.Add('end');
  Lines.Add('');
end;

procedure EmitNotifyProc(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraParam: string; const DispatchExpr, TargetArg: TP_String);
begin
  Lines.Add('function M.' + ProcName.Text + '(' + ParamListWithExtra(F, ExtraParam) + ')');
  Lines.Add('  local param = lf.new_data_handle(' + LuaStrLit(ApiName).Text + ')');
  Lines.Add('  local ok, err = pcall(function()');
  EmitParamWrites(Lines, F);
  Lines.Add('    param:rewind()');
  Lines.Add('    ' + DispatchExpr.Text + '(' + TargetArg.Text + ', param)');
  Lines.Add('  end)');
  Lines.Add('  param:close()');
  Lines.Add('  if not ok then error(err) end');
  Lines.Add('end');
  Lines.Add('');
end;

function GenerateABICallLuaJitCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, TargetApp, ApiName, BaseName: TP_String;
  i: integer;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  TargetApp := NormalizedUnit + '_abi';
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('-- Generated by LingoFuse pascal_c_to_abi (LuaJIT). Do not edit by hand.');
    Lines.Add('local lf = require("lingofuse")');
    Lines.Add('');
    Lines.Add('local M = {}');
    Lines.Add('M.ABI_TargetApp = ' + LuaStrLit(TargetApp));
    Lines.Add('M.ABI_TimeoutMs = 5000');
    Lines.Add('local AbiStatusOK = 0');
    Lines.Add('');
    Lines.Add('local next_tag = 1');
    Lines.Add('function M._alloc_tag() local t = next_tag; next_tag = next_tag + 1; return t end');
    Lines.Add('');
    Lines.Add('local function write_blob_field(h, data)');
    Lines.Add('  if #data > 2147483647 then error("blob too large") end');
    Lines.Add('  h:write_i32(#data)');
    Lines.Add('  if #data > 0 then h:write_buffer(data, #data) end');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function read_blob_field(h)');
    Lines.Add('  local n = h:read_i32()');
    Lines.Add('  if n < 0 then error("invalid blob length") end');
    Lines.Add('  if n == 0 then return "" end');
    Lines.Add('  local data = h:read_buffer(n)');
    Lines.Add('  if #data ~= n then error("blob truncated") end');
    Lines.Add('  return data');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function check_response(res, api_name)');
    Lines.Add('  if res == nil or res:is_nil() then');
    Lines.Add('    error("ABI call [" .. api_name .. "] returned nil handle")');
    Lines.Add('  end');
    Lines.Add('  if res:size() == 0 then');
    Lines.Add('    error("ABI call [" .. api_name .. "] returned empty (timeout or target not found)")');
    Lines.Add('  end');
    Lines.Add('  res:rewind()');
    Lines.Add('  local status = res:read_u8()');
    Lines.Add('  if status ~= AbiStatusOK then');
    Lines.Add('    local msg = res:read_string()');
    Lines.Add('    error("ABI call [" .. api_name .. "] failed: " .. msg)');
    Lines.Add('  end');
    Lines.Add('end');
    Lines.Add('');

    for i := 0 to High(Funcs) do
    begin
      ApiName := ApiNames[i];
      BaseName := MakeLowerFirst(ApiName);
      if Funcs[i].IsFunction then
      begin
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName, '',
          'lf.call', 'M.ABI_TargetApp');
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName + '_uid', 'uid',
          'lf.uid_call', 'uid');
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName + '_p2p', 'p2p_name',
          'lf.p2pname_call', 'p2p_name');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + '_async', '',
          'send_async', 'M.ABI_TargetApp');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + '_uid_async', 'uid',
          'send_uid_async', 'uid');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + '_p2p_async', 'p2p_name',
          'send_p2pname_async', 'p2p_name');
      end
      else
      begin
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName, '',
          'lf.notify', 'M.ABI_TargetApp');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + '_seq', '',
          'lf.sequenced_notify', 'M.ABI_TargetApp');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + '_uid', 'uid',
          'lf.uid_notify', 'uid');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + '_p2p', 'p2p_name',
          'lf.p2pname_notify', 'p2p_name');
      end;
    end;

    Lines.Add('return M');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('luajit', 'xxx_abi_call.lua', gkCall,
    'LuaJIT ABI call implementation', @GenerateABICallLuaJitCode);
end.