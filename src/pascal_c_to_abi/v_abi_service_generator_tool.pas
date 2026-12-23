unit v_abi_service_generator_tool;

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

function GenerateABIServiceVCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_V_Decl(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'i32'
  else if T.Same('int64') then Result := 'i64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'u32'
  else if T.Same('word') then Result := 'u16'
  else if T.Same('smallint') then Result := 'i16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'i8'
  else if T.Same('byte') then Result := 'u8'
  else if T.Same('uint64') then Result := 'u64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'f64'
  else if T.Same('single') then Result := 'f32'
  else if IsStringABIType(T) then Result := 'string'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := '[]u8'
  else Result := '';
end;

function ABI_Type_To_V_Read_Func(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'read_i32'
  else if T.Same('int64') then Result := 'read_i64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'read_u32'
  else if T.Same('word') then Result := 'read_u16'
  else if T.Same('smallint') then Result := 'read_i16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'read_i8'
  else if T.Same('byte') then Result := 'read_u8'
  else if T.Same('uint64') then Result := 'read_u64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'read_f64'
  else if T.Same('single') then Result := 'read_f32'
  else if IsStringABIType(T) then Result := 'read_string'
  else Result := '';
end;

function ABI_Type_To_V_Write_Func(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'write_i32'
  else if T.Same('int64') then Result := 'write_i64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'write_u32'
  else if T.Same('word') then Result := 'write_u16'
  else if T.Same('smallint') then Result := 'write_i16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'write_i8'
  else if T.Same('byte') then Result := 'write_u8'
  else if T.Same('uint64') then Result := 'write_u64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'write_f64'
  else if T.Same('single') then Result := 'write_f32'
  else if IsStringABIType(T) then Result := 'write_string'
  else Result := '';
end;

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := ABI_Type_To_V_Decl(T) <> '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeSafeVParam(const Name: TP_String; Index: integer): TP_String;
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
      c := Chr(Ord(c) + 32);
    if (c = '_') or ((c >= 'a') and (c <= 'z')) or
       ((i > 1) and (c >= '0') and (c <= '9')) then
      Result.Append(c)
    else
      Result.Append('_');
  end;
end;


function VIdent(const S: TP_String): TP_String;
var
  i: integer;
  c: TP_Char;
begin
  Result := MakeApiName(S);
  for i := 1 to Result.Len do
  begin
    c := Result[i];
    if (c >= 'A') and (c <= 'Z') then
      Result[i] := Chr(Ord(c) + 32);
  end;
end;

function VStrLit(const S: TP_String): string;
var
  i: integer;
  c: TP_Char;
begin
  Result := '''';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if c = '''' then
      Result := Result + '\'''
    else if c = '\' then
      Result := Result + '\\'
    else if c = #10 then
      Result := Result + '\n'
    else if c = #13 then
      Result := Result + '\r'
    else if c = #9 then
      Result := Result + '\t'
    else
      Result := Result + c;
  end;
  Result := Result + '''';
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
  ParamDecl := '_sender_uid []u8, _sender_name string';
  for i := 0 to High(F.Params) do
    ParamDecl := ParamDecl + ', _' + MakeSafeVParam(F.Params[i].Name, i) + ' ' +
      ABI_Type_To_V_Decl(F.Params[i].PascalType);

  if F.IsFunction then
    Lines.Add('fn abi_internal_call_' + VIdent(ApiName) + '(' + ParamDecl + ') ' +
      ABI_Type_To_V_Decl(F.ReturnType) + ' {')
  else
    Lines.Add('fn abi_internal_call_' + VIdent(ApiName) + '(' + ParamDecl + ') {');

  if F.IsFunction then
  begin
    if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
      Lines.Add('	return []u8{}')
    else if IsStringABIType(F.ReturnType) then
      Lines.Add('	return ''''')
    else
      Lines.Add('	return 0');
  end;
  Lines.Add('}');
  Lines.Add('');
end;

function ParamDeclForService(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + MakeSafeVParam(F.Params[i].Name, i).Text + ' ' +
      ABI_Type_To_V_Decl(F.Params[i].PascalType).Text;
  end;
end;

function ParamNamesForService(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + MakeSafeVParam(F.Params[i].Name, i).Text;
  end;
end;

procedure EmitCallback(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  PName, PType: TP_String;
  CallArgs: string;
begin
  if F.IsFunction then
    Lines.Add('fn abi_callback_' + VIdent(ApiName) + '(inp lingofuse.DataHandle, outp lingofuse.DataHandle) {')
  else
    Lines.Add('fn abi_callback_' + VIdent(ApiName) + '(inp lingofuse.DataHandle) {');

  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeVParam(F.Params[i].Name, i);
    PType := F.Params[i].PascalType;
    if ABI_Type_Is_LF_Binary_Data(PType) then
    begin
      Lines.Add('	' + PName + ', ok_' + PName + ' := abi_read_blob_field(inp)');
      if F.IsFunction then
        Lines.Add('	if !ok_' + PName + ' { abi_write_callback_error(outp, ' + VStrLit(ApiName + ': failed to read blob argument') + '); return }')
      else
        Lines.Add('	if !ok_' + PName + ' { return }');
    end
    else if IsStringABIType(PType) then
      Lines.Add('	' + PName + ' := inp.read_string()')
    else
      Lines.Add('	' + PName + ' := inp.' + ABI_Type_To_V_Read_Func(PType) + '()');
  end;

  CallArgs := ParamNamesForService(F);
  if CallArgs <> '' then
    CallArgs := ', ' + CallArgs;

  Lines.Add('	sender_uid := inp.p2p_uid()');
  Lines.Add('	sender_name := inp.p2p_name()');

  if F.IsFunction then
  begin
    Lines.Add('	ret := abi_internal_call_' + VIdent(ApiName) + '(sender_uid, sender_name' + CallArgs + ')');
    Lines.Add('	outp.set_pos(0)');
    Lines.Add('	outp.set_size(0)');
    Lines.Add('	outp.write_u8(0)');
    if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
      Lines.Add('	abi_write_blob_field(outp, ret)')
    else if IsStringABIType(F.ReturnType) then
      Lines.Add('	outp.write_string(ret)')
    else
      Lines.Add('	outp.' + ABI_Type_To_V_Write_Func(F.ReturnType) + '(ret)');
  end
  else
    Lines.Add('	abi_internal_call_' + VIdent(ApiName) + '(sender_uid, sender_name' + CallArgs + ')');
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
  Lines.Add('fn abi_register_all_apis(mut fw lingofuse.Framework, app lingofuse.AppHandle) {');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then
      S := '	fw.register_call(app, '
    else
      S := '	fw.register_notify(app, ';
    S := S + VStrLit(ApiNames[i]) + ', ' + VStrLit(Desc) + ', abi_callback_' + VIdent(ApiNames[i]).Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fn abi_register_all_p2p_apis(mut fw lingofuse.Framework) {');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then
      S := '	fw.register_p2p_call('
    else
      S := '	fw.register_p2p_notify(';
    S := S + VStrLit(ApiNames[i]) + ', ' + VStrLit(Desc) + ', abi_callback_' + VIdent(ApiNames[i]).Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fn abi_create_and_register_app(mut fw lingofuse.Framework) lingofuse.AppHandle {');
  Lines.Add('	app := fw.new_app(abi_default_app_name, abi_default_app_desc)');
  Lines.Add('	abi_register_all_apis(mut fw, app)');
  Lines.Add('	return app');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABIServiceVCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add('module main');
    Lines.Add('');
    Lines.Add('import lingofuse');
    Lines.Add('');
    Lines.Add('const abi_default_app_name = ' + VStrLit(AppName));
    Lines.Add('const abi_default_app_desc = ' + VStrLit(AppDesc));
    Lines.Add('const abi_blob_max = 64 * 1024 * 1024');
    Lines.Add('');
    Lines.Add('fn abi_write_callback_error(outp lingofuse.DataHandle, msg string) {');
    Lines.Add('	outp.set_pos(0)');
    Lines.Add('	outp.set_size(0)');
    Lines.Add('	outp.write_u8(0xFF)');
    Lines.Add('	outp.write_string(msg)');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fn abi_write_blob_field(h lingofuse.DataHandle, data []u8) {');
    Lines.Add('	h.write_i32(i32(data.len))');
    Lines.Add('	for b in data {');
    Lines.Add('		h.write_u8(b)');
    Lines.Add('	}');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fn abi_read_blob_field(h lingofuse.DataHandle) ([]u8, bool) {');
    Lines.Add('	n := h.read_i32()');
    Lines.Add('	if n < 0 || n > abi_blob_max {');
    Lines.Add('		return []u8{}, false');
    Lines.Add('	}');
    Lines.Add('	mut data := []u8{len: int(n)}');
    Lines.Add('	for i in 0 .. int(n) {');
    Lines.Add('		data[i] = h.read_u8()');
    Lines.Add('	}');
    Lines.Add('	return data, true');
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
  RegisterGenerator('v', 'xxx_abi_service.v', gkService,
    'V ABI service implementation', @GenerateABIServiceVCode);
end.