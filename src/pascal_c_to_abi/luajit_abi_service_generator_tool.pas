unit luajit_abi_service_generator_tool;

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

function GenerateABIServiceLuaJitCode(Model: TPascal_Func_Model): TPascalStringList;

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

function IsInt64ABIType(const T: TP_String): boolean;
begin
  Result := T.Same('int64') or T.Same('uint64');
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
  if IsStringABIType(T) or ABI_Type_Is_LF_Binary_Data(T) then
    Result := '""'
  else if IsFloatABIType(T) then
    Result := '0.0'
  else
    Result := '0';
end;

procedure EmitInternalStub(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  ParamDecl, L: string;
begin
  ParamDecl := 'uid, p2p_name';
  for i := 0 to High(F.Params) do
    ParamDecl := ParamDecl + ', ' + MakeSafeParam(F.Params[i].Name, i).Text;
  L := 'local function internal_call_' + ApiName.Text + '(' + ParamDecl + ')';
  Lines.Add(L);
  Lines.Add('  local _ = uid');
  Lines.Add('  local _ = p2p_name');
  for i := 0 to High(F.Params) do
    Lines.Add('  local _ = ' + MakeSafeParam(F.Params[i].Name, i).Text);
  if F.IsFunction then
    Lines.Add('  return ' + DefaultReturnExpr(F.ReturnType).Text);
  Lines.Add('end');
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
    Lines.Add('local function callback_' + ApiName.Text + '(inp, outp)')
  else
    Lines.Add('local function callback_' + ApiName.Text + '(inp)');
  Lines.Add('  local ok, err = pcall(function()');
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeParam(F.Params[i].Name, i);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('    local ' + PName.Text + ' = read_blob_field(inp)')
    else
      Lines.Add('    local ' + PName.Text + ' = inp:' + ABI_Type_To_Lua_Read(F.Params[i].PascalType).Text + '()');
  end;
  if F.IsFunction then
  begin
    RType := F.ReturnType;
    Lines.Add('    local ret = internal_call_' + ApiName.Text + '(inp:p2p_uid(), inp:p2p_name()' +
      ParamCallArgs(F) + ')');
    if ABI_Type_Is_LF_Binary_Data(RType) then
      Lines.Add('    write_blob_response(outp, ret)')
    else
    begin
      Lines.Add('    outp:write_u8(0)');
      Lines.Add('    outp:' + ABI_Type_To_Lua_Write(RType).Text + '(ret)');
    end;
  end
  else
    Lines.Add('    internal_call_' + ApiName.Text + '(inp:p2p_uid(), inp:p2p_name()' +
      ParamCallArgs(F) + ')');
  Lines.Add('  end)');
  if F.IsFunction then
    Lines.Add('  if not ok then write_callback_error(outp, err) end');
  Lines.Add('end');
  Lines.Add('');
end;

procedure EmitRegisterAll(Lines: TPascalStringList;
  const Funcs: TArryFunctionStructure; const ApiNames: TPascalStringList);
var
  i: integer;
  Desc: TP_String;
  S: string;
begin
  Lines.Add('local function register_app_apis(fw, app)');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then S := '  fw:register_call(app, ' else S := '  fw:register_notify(app, ';
    S := S + LuaStrLit(ApiNames[i]).Text + ', ' + LuaStrLit(Desc).Text + ', callback_' + ApiNames[i].Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('end');
  Lines.Add('');
  Lines.Add('M.register_app_apis = register_app_apis');
  Lines.Add('');
  Lines.Add('local function register_p2p_apis(fw)');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then S := '  fw:register_p2p_call(' else S := '  fw:register_p2p_notify(';
    S := S + LuaStrLit(ApiNames[i]).Text + ', ' + LuaStrLit(Desc).Text + ', callback_' + ApiNames[i].Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('end');
  Lines.Add('');
  Lines.Add('M.register_p2p_apis = register_p2p_apis');
  Lines.Add('');
  Lines.Add('function M.create_and_register_app(fw)');
  Lines.Add('  local app = fw:new_app(M.DefaultAppName, M.DefaultAppDesc)');
  Lines.Add('  register_app_apis(fw, app)');
  Lines.Add('  return app');
  Lines.Add('end');
  Lines.Add('');
  Lines.Add('return M');
end;

function GenerateABIServiceLuaJitCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add('-- Generated by LingoFuse pascal_c_to_abi (LuaJIT). Do not edit by hand.');
    Lines.Add('local lf = require("lingofuse")');
    Lines.Add('');
    Lines.Add('local M = {}');
    Lines.Add('M.DefaultAppName = ' + LuaStrLit(AppName));
    Lines.Add('M.DefaultAppDesc = ' + LuaStrLit(AppDesc));
    Lines.Add('');
    Lines.Add('local function write_callback_error(outp, msg)');
    Lines.Add('  outp:write_u8(255)');
    Lines.Add('  outp:write_string(tostring(msg))');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function read_blob_field(inp)');
    Lines.Add('  local n = inp:read_i32()');
    Lines.Add('  if n < 0 then error("invalid blob length") end');
    Lines.Add('  if n == 0 then return "" end');
    Lines.Add('  local data = inp:read_buffer(n)');
    Lines.Add('  if #data ~= n then error("blob truncated") end');
    Lines.Add('  return data');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function write_blob_response(outp, data)');
    Lines.Add('  if #data > 2147483647 then');
    Lines.Add('    write_callback_error(outp, "blob too large")');
    Lines.Add('    return');
    Lines.Add('  end');
    Lines.Add('  outp:write_u8(0)');
    Lines.Add('  outp:write_i32(#data)');
    Lines.Add('  if #data > 0 then outp:write_buffer(data, #data) end');
    Lines.Add('end');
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
  RegisterGenerator('luajit', 'xxx_abi_service.lua', gkService,
    'LuaJIT ABI service implementation', @GenerateABIServiceLuaJitCode);
end.