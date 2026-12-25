unit odin_abi_service_generator_tool;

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

function GenerateABIServiceOdinCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_Odin_Decl(const T: TP_String): TP_String;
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

function ABI_Type_To_Odin_Read_Func(const T: TP_String): TP_String;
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

function ABI_Type_To_Odin_Write_Func(const T: TP_String): TP_String;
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
  Result := ABI_Type_To_Odin_Decl(T) <> '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeSafeOdinParam(const Name: TP_String; Index: integer): TP_String;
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

function OdinStrLit(const S: TP_String): string;
var
  i: integer;
  c: TP_Char;
begin
  Result := '"';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if c = '"' then
      Result := Result + '\"'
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
  Result := Result + '"';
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
  ParamDecl, RetType: TP_String;
begin
  ParamDecl := 'sender_uid: [32]u8, sender_name: string';
  for i := 0 to High(F.Params) do
    ParamDecl := ParamDecl + ', ' + MakeSafeOdinParam(F.Params[i].Name, i) + ': ' +
      ABI_Type_To_Odin_Decl(F.Params[i].PascalType);

  if F.IsFunction then
  begin
    RetType := ABI_Type_To_Odin_Decl(F.ReturnType);
    Lines.Add('abi_internal_call_' + ApiName + ' :: proc(' + ParamDecl + ') -> ' + RetType + ' {');
  end
  else
    Lines.Add('abi_internal_call_' + ApiName + ' :: proc(' + ParamDecl + ') {');

  Lines.Add('	_ = sender_uid');
  Lines.Add('	_ = sender_name');
  for i := 0 to High(F.Params) do
    Lines.Add('	_ = ' + MakeSafeOdinParam(F.Params[i].Name, i));
  if F.IsFunction then
  begin
    if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
      Lines.Add('	return nil')
    else if IsStringABIType(F.ReturnType) then
      Lines.Add('	return ""')
    else
      Lines.Add('	return 0');
  end;
  Lines.Add('}');
  Lines.Add('');
end;

function ParamCallArgsForService(const F: TFunctionStructure): TP_String;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
    Result := Result + ', ' + MakeSafeOdinParam(F.Params[i].Name, i);
end;

procedure EmitCallback(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  PName, PType: TP_String;
begin
  if F.IsFunction then
    Lines.Add('abi_callback_' + ApiName + ' :: proc(inp: lf.DataHandle, outp: lf.DataHandle, user: rawptr) {')
  else
    Lines.Add('abi_callback_' + ApiName + ' :: proc(inp: lf.DataHandle, user: rawptr) {');
  Lines.Add('	_ = user');

  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeOdinParam(F.Params[i].Name, i);
    PType := F.Params[i].PascalType;
    if ABI_Type_Is_LF_Binary_Data(PType) then
    begin
      Lines.Add('	' + PName + ', ok_' + PName + ' := abi_read_blob_field(inp)');
      if F.IsFunction then
      begin
        Lines.Add('	if !ok_' + PName + ' { abi_write_callback_error(outp, ' + OdinStrLit(ApiName + ': failed to read blob argument') + '); return }');
        Lines.Add('	defer delete(' + PName + ')');
      end
      else
        Lines.Add('	if !ok_' + PName + ' { return }');
    end
    else if IsStringABIType(PType) then
    begin
      Lines.Add('	' + PName + ' := lf.read_string(inp)');
      Lines.Add('	defer delete(' + PName + ')');
    end
    else
    begin
      Lines.Add('	' + PName + ', ok_' + PName + ' := lf.' + ABI_Type_To_Odin_Read_Func(PType) + '(inp)');
      if F.IsFunction then
      begin
        Lines.Add('	if !ok_' + PName + ' { abi_write_callback_error(outp, ' + OdinStrLit(ApiName + ': failed to read argument') + '); return }');
      end
      else
        Lines.Add('	if !ok_' + PName + ' { return }');
    end;
  end;

  Lines.Add('	sender_uid := lf.p2p_uid(inp)');
  Lines.Add('	sender_name := lf.p2p_name(inp)');
  Lines.Add('	defer delete(sender_name)');

  if F.IsFunction then
  begin
    Lines.Add('	ret := abi_internal_call_' + ApiName + '(sender_uid, sender_name' + ParamCallArgsForService(F) + ')');
    Lines.Add('	lf.set_pos(outp, 0)');
    Lines.Add('	lf.set_size(outp, 0)');
    Lines.Add('	lf.write_u8(outp, 0)');
    if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
      Lines.Add('	abi_write_blob_field(outp, ret)')
    else if IsStringABIType(F.ReturnType) then
      Lines.Add('	lf.write_string(outp, ret)')
    else
      Lines.Add('	lf.' + ABI_Type_To_Odin_Write_Func(F.ReturnType) + '(outp, ret)');
  end
  else
    Lines.Add('	abi_internal_call_' + ApiName + '(sender_uid, sender_name' + ParamCallArgsForService(F) + ')');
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
  Lines.Add('abi_register_all_apis :: proc(fw: ^lf.Framework, app: lf.AppHandle) {');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then
      S := '	lf.register_call(fw, app, '
    else
      S := '	lf.register_notify(fw, app, ';
    S := S + OdinStrLit(ApiNames[i]) + ', ' + OdinStrLit(Desc) + ', abi_callback_' + ApiNames[i].Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_register_all_p2p_apis :: proc(fw: ^lf.Framework) {');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then
      S := '	lf.register_p2p_call(fw, '
    else
      S := '	lf.register_p2p_notify(fw, ';
    S := S + OdinStrLit(ApiNames[i]) + ', ' + OdinStrLit(Desc) + ', abi_callback_' + ApiNames[i].Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_create_and_register_app :: proc(fw: ^lf.Framework) -> lf.AppHandle {');
  Lines.Add('	app := lf.new_app(fw, DEFAULT_APP_NAME, DEFAULT_APP_DESC)');
  Lines.Add('	abi_register_all_apis(fw, app)');
  Lines.Add('	return app');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABIServiceOdinCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add('package main');
    Lines.Add('');
    Lines.Add('import lf "../lingofuse"');
    Lines.Add('');
    Lines.Add('DEFAULT_APP_NAME :: ' + OdinStrLit(AppName));
    Lines.Add('DEFAULT_APP_DESC :: ' + OdinStrLit(AppDesc));
    Lines.Add('ABI_BLOB_MAX :: 64 * 1024 * 1024');
    Lines.Add('');
    Lines.Add('abi_write_callback_error :: proc(outp: lf.DataHandle, msg: string) {');
    Lines.Add('	lf.set_pos(outp, 0)');
    Lines.Add('	lf.set_size(outp, 0)');
    Lines.Add('	lf.write_u8(outp, 0xFF)');
    Lines.Add('	lf.write_string(outp, msg)');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('abi_write_blob_field :: proc(h: lf.DataHandle, data: []u8) {');
    Lines.Add('	lf.write_i32(h, i32(len(data)))');
    Lines.Add('	for i := 0; i < len(data); i += 1 {');
    Lines.Add('		lf.write_u8(h, data[i])');
    Lines.Add('	}');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('abi_read_blob_field :: proc(h: lf.DataHandle) -> ([]u8, bool) {');
    Lines.Add('	n, ok := lf.read_i32(h)');
    Lines.Add('	if !ok || n < 0 || n > ABI_BLOB_MAX { return nil, false }');
    Lines.Add('	if n == 0 { return make([]u8, 0), true }');
    Lines.Add('	data := make([]u8, int(n))');
    Lines.Add('	for i := 0; i < int(n); i += 1 {');
    Lines.Add('		b, rok := lf.read_u8(h)');
    Lines.Add('		if !rok { delete(data); return nil, false }');
    Lines.Add('		data[i] = b');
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
  RegisterGenerator('odin', 'xxx_abi_service.odin', gkService,
    'Odin ABI service implementation', @GenerateABIServiceOdinCode);
end.