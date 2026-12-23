unit odin_abi_call_generator_tool;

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

function GenerateABICallOdinCode(Model: TPascal_Func_Model): TPascalStringList;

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

function DefaultReturnExpr(const T: TP_String): TP_String;
begin
  if ABI_Type_Is_LF_Binary_Data(T) then Result := 'nil'
  else if IsStringABIType(T) then Result := '""'
  else Result := '0';
end;

function ParamDeclForCall(const F: TFunctionStructure): TP_String;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result.Len > 0 then Result := Result + ', ';
    Result := Result + MakeSafeOdinParam(F.Params[i].Name, i) + ': ' +
      ABI_Type_To_Odin_Decl(F.Params[i].PascalType);
  end;
end;

function ParamNamesForCall(const F: TFunctionStructure): TP_String;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result.Len > 0 then Result := Result + ', ';
    Result := Result + MakeSafeOdinParam(F.Params[i].Name, i);
  end;
end;

procedure EmitParamWriter(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  PDecl: TP_String;
begin
  PDecl := ParamDeclForCall(F);
  if PDecl.Len > 0 then
    Lines.Add('abi_write_params_' + ApiName + ' :: proc(h: lf.DataHandle, ' + PDecl.Text + ') {')
  else
    Lines.Add('abi_write_params_' + ApiName + ' :: proc(h: lf.DataHandle) {');
  if Length(F.Params) = 0 then
    Lines.Add('	_ = h');
  for i := 0 to High(F.Params) do
  begin
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('	abi_write_blob_field(h, ' + MakeSafeOdinParam(F.Params[i].Name, i) + ')')
    else
      Lines.Add('	lf.' + ABI_Type_To_Odin_Write_Func(F.Params[i].PascalType) + '(h, ' +
        MakeSafeOdinParam(F.Params[i].Name, i) + ')');
  end;
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitResultReader(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  RetType: TP_String;
begin
  if not F.IsFunction then Exit;
  RetType := ABI_Type_To_Odin_Decl(F.ReturnType);
  Lines.Add('abi_read_result_' + ApiName + ' :: proc(res: lf.DataHandle) -> (' + RetType + ', bool) {');
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
  begin
    Lines.Add('	v, ok := abi_read_blob_field(res)');
    Lines.Add('	return v, ok');
  end
  else if IsStringABIType(F.ReturnType) then
  begin
    Lines.Add('	v := lf.read_string(res)');
    Lines.Add('	return v, true');
  end
  else
  begin
    Lines.Add('	v, ok := lf.' + ABI_Type_To_Odin_Read_Func(F.ReturnType) + '(res)');
    Lines.Add('	return v, ok');
  end;
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitSyncFunction(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  PDecl, PNames, RetType, Target, CallExpr, DefaultVal: TP_String;
  ParamsWithComma: string;
begin
  PDecl := ParamDeclForCall(F);
  PNames := ParamNamesForCall(F);
  if PNames.Len > 0 then
    ParamsWithComma := ', ' + PNames.Text
  else
    ParamsWithComma := '';

  RetType := '';
  if F.IsFunction then RetType := ABI_Type_To_Odin_Decl(F.ReturnType);
  if F.IsFunction then
  begin
    if PDecl.Len > 0 then
      Lines.Add('abi_' + ApiName + ' :: proc(' + PDecl.Text + ') -> (' + RetType + ', bool) {')
    else
      Lines.Add('abi_' + ApiName + ' :: proc() -> (' + RetType + ', bool) {');
    DefaultVal := DefaultReturnExpr(F.ReturnType);
  end
  else
  begin
    if PDecl.Len > 0 then
      Lines.Add('abi_' + ApiName + ' :: proc(' + PDecl.Text + ') -> bool {')
    else
      Lines.Add('abi_' + ApiName + ' :: proc() -> bool {');
    DefaultVal := 'false';
  end;

  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	res := lf.call(ABI_TARGET_APP, param, ABI_TIMEOUT_MS)');
  Lines.Add('	defer lf.destroy(res)');
  if F.IsFunction then
    Lines.Add('	if !abi_check_response(res, ' + OdinStrLit(ApiName) + ') { return ' + DefaultVal + ', false }')
  else
    Lines.Add('	if !abi_check_response(res, ' + OdinStrLit(ApiName) + ') { return false }');
  if F.IsFunction then
    Lines.Add('	return abi_read_result_' + ApiName + '(res)')
  else
    Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  if F.IsFunction then
  begin
    if PDecl.Len > 0 then
      Lines.Add('abi_' + ApiName + '_uid :: proc(uid: []u8, ' + PDecl.Text + ') -> (' + RetType + ', bool) {')
    else
      Lines.Add('abi_' + ApiName + '_uid :: proc(uid: []u8) -> (' + RetType + ', bool) {');
  end
  else
  begin
    if PDecl.Len > 0 then
      Lines.Add('abi_' + ApiName + '_uid :: proc(uid: []u8, ' + PDecl.Text + ') -> bool {')
    else
      Lines.Add('abi_' + ApiName + '_uid :: proc(uid: []u8) -> bool {');
  end;
  if F.IsFunction then
    Lines.Add('	if len(uid) < 32 { return ' + DefaultVal + ', false }')
  else
    Lines.Add('	if len(uid) < 32 { return false }');
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	res := lf.uid_call(uid, param, ABI_TIMEOUT_MS)');
  Lines.Add('	defer lf.destroy(res)');
  if F.IsFunction then
    Lines.Add('	if !abi_check_response(res, ' + OdinStrLit(ApiName) + ') { return ' + DefaultVal + ', false }')
  else
    Lines.Add('	if !abi_check_response(res, ' + OdinStrLit(ApiName) + ') { return false }');
  if F.IsFunction then
    Lines.Add('	return abi_read_result_' + ApiName + '(res)')
  else
    Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  if F.IsFunction then
  begin
    if PDecl.Len > 0 then
      Lines.Add('abi_' + ApiName + '_p2pname :: proc(p2p_name: string, ' + PDecl.Text + ') -> (' + RetType + ', bool) {')
    else
      Lines.Add('abi_' + ApiName + '_p2pname :: proc(p2p_name: string) -> (' + RetType + ', bool) {');
  end
  else
  begin
    if PDecl.Len > 0 then
      Lines.Add('abi_' + ApiName + '_p2pname :: proc(p2p_name: string, ' + PDecl.Text + ') -> bool {')
    else
      Lines.Add('abi_' + ApiName + '_p2pname :: proc(p2p_name: string) -> bool {');
  end;
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	res := lf.p2pname_call(p2p_name, param, ABI_TIMEOUT_MS)');
  Lines.Add('	defer lf.destroy(res)');
  if F.IsFunction then
    Lines.Add('	if !abi_check_response(res, ' + OdinStrLit(ApiName) + ') { return ' + DefaultVal + ', false }')
  else
    Lines.Add('	if !abi_check_response(res, ' + OdinStrLit(ApiName) + ') { return false }');
  if F.IsFunction then
    Lines.Add('	return abi_read_result_' + ApiName + '(res)')
  else
    Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitAsyncVariants(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  PDecl, PNames: TP_String;
  ParamsPart: string;
begin
  PDecl := ParamDeclForCall(F);
  PNames := ParamNamesForCall(F);
  if PDecl.Len > 0 then
    ParamsPart := PDecl.Text + ', '
  else
    ParamsPart := '';
  


  // app async
  Lines.Add('abi_' + ApiName + '_async :: proc(fw: ^lf.Framework, ' + ParamsPart +
    'tag: int, handler: lf.AsyncProc, user: rawptr = nil) -> bool {');
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	return lf.async_call(fw, ABI_TARGET_APP, param, tag, handler, user)');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('abi_' + ApiName + '_async_sequenced :: proc(fw: ^lf.Framework, ' + ParamsPart +
    'tag: int, handler: lf.AsyncProc, user: rawptr = nil) -> bool {');
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	return lf.async_sequenced_call(fw, ABI_TARGET_APP, param, tag, handler, user)');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('abi_' + ApiName + '_uid_async :: proc(fw: ^lf.Framework, uid: []u8, ' + ParamsPart +
    'tag: int, handler: lf.AsyncProc, user: rawptr = nil) -> bool {');
  Lines.Add('	if len(uid) < 32 { return false }');
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	return lf.uid_async_call(fw, uid, param, tag, handler, user)');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('abi_' + ApiName + '_uid_async_sequenced :: proc(fw: ^lf.Framework, uid: []u8, ' + ParamsPart +
    'tag: int, handler: lf.AsyncProc, user: rawptr = nil) -> bool {');
  Lines.Add('	if len(uid) < 32 { return false }');
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	return lf.uid_async_sequenced_call(fw, uid, param, tag, handler, user)');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('abi_' + ApiName + '_p2pname_async :: proc(fw: ^lf.Framework, p2p_name: string, ' + ParamsPart +
    'tag: int, handler: lf.AsyncProc, user: rawptr = nil) -> bool {');
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	return lf.p2pname_async_call(fw, p2p_name, param, tag, handler, user)');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('abi_' + ApiName + '_p2pname_async_sequenced :: proc(fw: ^lf.Framework, p2p_name: string, ' + ParamsPart +
    'tag: int, handler: lf.AsyncProc, user: rawptr = nil) -> bool {');
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	return lf.p2pname_async_sequenced_call(fw, p2p_name, param, tag, handler, user)');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitNotifyFunctions(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  PDecl, PNames, Sig: TP_String;
  CallArgs: string;
begin
  PDecl := ParamDeclForCall(F);
  PNames := ParamNamesForCall(F);
  if PNames.Len > 0 then
    CallArgs := ', ' + PNames.Text
  else
    CallArgs := '';

  // app notify
  Sig := 'abi_' + ApiName + ' :: proc(' + PDecl.Text + ') -> bool {';
  if PDecl.Len = 0 then Sig := 'abi_' + ApiName + ' :: proc() -> bool {';
  Lines.Add(Sig.Text);
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	lf.notify(ABI_TARGET_APP, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  Sig := 'abi_' + ApiName + '_seq_notify :: proc(' + PDecl.Text + ') -> bool {';
  if PDecl.Len = 0 then Sig := 'abi_' + ApiName + '_seq_notify :: proc() -> bool {';
  Lines.Add(Sig.Text);
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	lf.sequenced_notify(ABI_TARGET_APP, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  if PDecl.Len > 0 then
    Sig := 'abi_' + ApiName + '_uid_notify :: proc(uid: []u8, ' + PDecl.Text + ') -> bool {'
  else
    Sig := 'abi_' + ApiName + '_uid_notify :: proc(uid: []u8) -> bool {';
  Lines.Add(Sig.Text);
  Lines.Add('	if len(uid) < 32 { return false }');
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	lf.uid_notify(uid, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  if PDecl.Len > 0 then
    Sig := 'abi_' + ApiName + '_uid_seq_notify :: proc(uid: []u8, ' + PDecl.Text + ') -> bool {'
  else
    Sig := 'abi_' + ApiName + '_uid_seq_notify :: proc(uid: []u8) -> bool {';
  Lines.Add(Sig.Text);
  Lines.Add('	if len(uid) < 32 { return false }');
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	lf.uid_sequenced_notify(uid, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  if PDecl.Len > 0 then
    Sig := 'abi_' + ApiName + '_p2pname_notify :: proc(p2p_name: string, ' + PDecl.Text + ') -> bool {'
  else
    Sig := 'abi_' + ApiName + '_p2pname_notify :: proc(p2p_name: string) -> bool {';
  Lines.Add(Sig.Text);
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	lf.p2pname_notify(p2p_name, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  if PDecl.Len > 0 then
    Sig := 'abi_' + ApiName + '_p2pname_seq_notify :: proc(p2p_name: string, ' + PDecl.Text + ') -> bool {'
  else
    Sig := 'abi_' + ApiName + '_p2pname_seq_notify :: proc(p2p_name: string) -> bool {';
  Lines.Add(Sig.Text);
  Lines.Add('	param := lf.new_data(' + OdinStrLit(ApiName) + ')');
  Lines.Add('	defer lf.destroy(param)');
  if PDecl.Len > 0 then
    Lines.Add('	abi_write_params_' + ApiName + '(param, ' + PNames.Text + ')');
  Lines.Add('	lf.set_pos(param, 0)');
  Lines.Add('	lf.p2pname_sequenced_notify(p2p_name, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABICallOdinCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, AppName: TP_String;
  i: integer;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  AppName := NormalizedUnit + '_abi';

  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('package main');
    Lines.Add('');
    Lines.Add('import lf "../lingofuse"');
    Lines.Add('import "core:fmt"');
    Lines.Add('');
    Lines.Add('ABI_TARGET_APP :: ' + OdinStrLit(AppName));
    Lines.Add('ABI_TIMEOUT_MS :: 5000');
    Lines.Add('ABI_BLOB_MAX :: 64 * 1024 * 1024');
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
    Lines.Add('abi_check_response :: proc(res: lf.DataHandle, api_name: string) -> bool {');
    Lines.Add('	if lf.size(res) == 0 {');
    Lines.Add('		fmt.eprintln("[ABI] empty response:", api_name)');
    Lines.Add('		return false');
    Lines.Add('	}');
    Lines.Add('	lf.set_pos(res, 0)');
    Lines.Add('	status, ok := lf.read_u8(res)');
    Lines.Add('	if !ok || status != 0 {');
    Lines.Add('		detail := ""');
    Lines.Add('		if ok { detail = lf.read_string(res); defer delete(detail) }');
    Lines.Add('		fmt.eprintln("[ABI] call failed:", api_name, "status", status, detail)');
    Lines.Add('		return false');
    Lines.Add('	}');
    Lines.Add('	return true');
    Lines.Add('}');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      EmitParamWriter(Lines, ApiNames[i], Funcs[i]);
    for i := 0 to High(Funcs) do
    begin
      if Funcs[i].IsFunction then
      begin
        EmitResultReader(Lines, ApiNames[i], Funcs[i]);
        EmitSyncFunction(Lines, ApiNames[i], Funcs[i]);
        EmitAsyncVariants(Lines, ApiNames[i], Funcs[i]);
      end
      else
        EmitNotifyFunctions(Lines, ApiNames[i], Funcs[i]);
    end;
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('odin', 'xxx_abi_call.odin', gkCall,
    'Odin ABI client call library', @GenerateABICallOdinCode);
end.