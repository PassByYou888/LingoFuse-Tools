unit v_abi_call_generator_tool;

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

function GenerateABICallVCode(Model: TPascal_Func_Model): TPascalStringList;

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

function DefaultReturnExpr(const T: TP_String): string;
begin
  if ABI_Type_Is_LF_Binary_Data(T) then Result := '[]u8{}'
  else if IsStringABIType(T) then Result := ''''''
  else Result := '0';
end;

function ParamDeclForCall(const F: TFunctionStructure): string;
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

function ParamNamesForCall(const F: TFunctionStructure): string;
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

procedure EmitParamWriter(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  PDecl: string;
begin
  if Length(F.Params) = 0 then Exit;
  PDecl := ParamDeclForCall(F);
  Lines.Add('fn abi_write_params_' + VIdent(ApiName) + '(h lingofuse.DataHandle, ' + PDecl + ') {');
  for i := 0 to High(F.Params) do
  begin
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('	abi_write_blob_field(h, ' + MakeSafeVParam(F.Params[i].Name, i).Text + ')')
    else
      Lines.Add('	h.' + ABI_Type_To_V_Write_Func(F.Params[i].PascalType) + '(' +
        MakeSafeVParam(F.Params[i].Name, i).Text + ')');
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
  RetType := ABI_Type_To_V_Decl(F.ReturnType);
  Lines.Add('fn abi_read_result_' + VIdent(ApiName) + '(res lingofuse.DataHandle) (' + RetType + ', bool) {');
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
  begin
    Lines.Add('	v, ok := abi_read_blob_field(res)');
    Lines.Add('	return v, ok');
  end
  else if IsStringABIType(F.ReturnType) then
  begin
    Lines.Add('	v := res.read_string()');
    Lines.Add('	return v, true');
  end
  else
  begin
    Lines.Add('	v := res.' + ABI_Type_To_V_Read_Func(F.ReturnType) + '()');
    Lines.Add('	return v, true');
  end;
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitSyncVariants(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  PDecl, PNames, RetType: string;
  ArgPart, ParamsPart, DefaultVal, SigRet: string;
begin
  PDecl := ParamDeclForCall(F);
  PNames := ParamNamesForCall(F);
  if PDecl <> '' then ParamsPart := ', ' + PDecl else ParamsPart := '';
  if PDecl <> '' then ArgPart := PDecl + ', ' else ArgPart := '';
  if F.IsFunction then
  begin
    RetType := ABI_Type_To_V_Decl(F.ReturnType).Text;
    SigRet := ' (' + RetType + ', bool)';
    DefaultVal := DefaultReturnExpr(F.ReturnType) + ', false';
  end
  else
  begin
    RetType := '';
    SigRet := ' bool';
    DefaultVal := 'false';
  end;

  // app
  Lines.Add('fn abi_' + VIdent(ApiName) + '(' + PDecl + ')' + SigRet + ' {');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then
    Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	res := lingofuse.call(abi_target_app, param, abi_timeout_ms)');
  Lines.Add('	defer { res.close() }');
  Lines.Add('	if !abi_check_response(res, ' + VStrLit(ApiName) + ') {');
  Lines.Add('		return ' + DefaultVal);
  Lines.Add('	}');
  if F.IsFunction then
    Lines.Add('	return abi_read_result_' + VIdent(ApiName) + '(res)')
  else
    Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  // uid
  Lines.Add('fn abi_' + VIdent(ApiName) + '_uid(uid []u8' + ParamsPart + ')' + SigRet + ' {');
  Lines.Add('	if uid.len < 32 {');
  Lines.Add('		return ' + DefaultVal);
  Lines.Add('	}');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then
    Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	res := lingofuse.uid_call(uid, param, abi_timeout_ms)');
  Lines.Add('	defer { res.close() }');
  Lines.Add('	if !abi_check_response(res, ' + VStrLit(ApiName) + ') {');
  Lines.Add('		return ' + DefaultVal);
  Lines.Add('	}');
  if F.IsFunction then
    Lines.Add('	return abi_read_result_' + VIdent(ApiName) + '(res)')
  else
    Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  // p2p
  Lines.Add('fn abi_' + VIdent(ApiName) + '_p2pname(p2p_name string' + ParamsPart + ')' + SigRet + ' {');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then
    Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	res := lingofuse.p2pname_call(p2p_name, param, abi_timeout_ms)');
  Lines.Add('	defer { res.close() }');
  Lines.Add('	if !abi_check_response(res, ' + VStrLit(ApiName) + ') {');
  Lines.Add('		return ' + DefaultVal);
  Lines.Add('	}');
  if F.IsFunction then
    Lines.Add('	return abi_read_result_' + VIdent(ApiName) + '(res)')
  else
    Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitAsyncVariants(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  PDecl, PNames, ParamsPart: string;
begin
  PDecl := ParamDeclForCall(F);
  PNames := ParamNamesForCall(F);
  if PDecl <> '' then ParamsPart := PDecl + ', ' else ParamsPart := '';

  // app async
  Lines.Add('fn abi_' + VIdent(ApiName) + '_async(mut fw lingofuse.Framework, ' + ParamsPart +
    'tag int, handler lingofuse.AsyncHandler) bool {');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then
    Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	return fw.send_async(abi_target_app, param, tag, handler) == 1');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('fn abi_' + VIdent(ApiName) + '_async_sequenced(mut fw lingofuse.Framework, ' + ParamsPart +
    'tag int, handler lingofuse.AsyncHandler) bool {');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then
    Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	return fw.send_async_sequenced(abi_target_app, param, tag, handler) == 1');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('fn abi_' + VIdent(ApiName) + '_uid_async(mut fw lingofuse.Framework, uid []u8, ' + ParamsPart +
    'tag int, handler lingofuse.AsyncHandler) bool {');
  Lines.Add('	if uid.len < 32 {');
  Lines.Add('		return false');
  Lines.Add('	}');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then
    Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	return fw.send_uid_async(uid, param, tag, handler) == 1');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('fn abi_' + VIdent(ApiName) + '_uid_async_sequenced(mut fw lingofuse.Framework, uid []u8, ' + ParamsPart +
    'tag int, handler lingofuse.AsyncHandler) bool {');
  Lines.Add('	if uid.len < 32 {');
  Lines.Add('		return false');
  Lines.Add('	}');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then
    Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	return fw.send_uid_async_sequenced(uid, param, tag, handler) == 1');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('fn abi_' + VIdent(ApiName) + '_p2pname_async(mut fw lingofuse.Framework, p2p_name string, ' + ParamsPart +
    'tag int, handler lingofuse.AsyncHandler) bool {');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then
    Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	return fw.send_p2pname_async(p2p_name, param, tag, handler) == 1');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('fn abi_' + VIdent(ApiName) + '_p2pname_async_sequenced(mut fw lingofuse.Framework, p2p_name string, ' + ParamsPart +
    'tag int, handler lingofuse.AsyncHandler) bool {');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then
    Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	return fw.send_p2pname_async_sequenced(p2p_name, param, tag, handler) == 1');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitNotifyFunctions(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  PDecl, PNames, ParamsPart: string;
begin
  PDecl := ParamDeclForCall(F);
  PNames := ParamNamesForCall(F);
  if PDecl <> '' then ParamsPart := ', ' + PDecl else ParamsPart := '';

  Lines.Add('fn abi_' + VIdent(ApiName) + '(' + PDecl + ') bool {');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	lingofuse.notify(abi_target_app, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('fn abi_' + VIdent(ApiName) + '_seq_notify(' + PDecl + ') bool {');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	lingofuse.sequenced_notify(abi_target_app, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('fn abi_' + VIdent(ApiName) + '_uid_notify(uid []u8' + ParamsPart + ') bool {');
  Lines.Add('	if uid.len < 32 {');
  Lines.Add('		return false');
  Lines.Add('	}');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	lingofuse.uid_notify(uid, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('fn abi_' + VIdent(ApiName) + '_uid_seq_notify(uid []u8' + ParamsPart + ') bool {');
  Lines.Add('	if uid.len < 32 {');
  Lines.Add('		return false');
  Lines.Add('	}');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	lingofuse.uid_sequenced_notify(uid, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('fn abi_' + VIdent(ApiName) + '_p2pname_notify(p2p_name string' + ParamsPart + ') bool {');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	lingofuse.p2pname_notify(p2p_name, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');

  Lines.Add('fn abi_' + VIdent(ApiName) + '_p2pname_seq_notify(p2p_name string' + ParamsPart + ') bool {');
  Lines.Add('	param := lingofuse.new_data_handle(' + VStrLit(ApiName) + ')');
  Lines.Add('	defer { param.close() }');
  if PDecl <> '' then Lines.Add('	abi_write_params_' + VIdent(ApiName) + '(param, ' + PNames + ')');
  Lines.Add('	param.set_pos(0)');
  Lines.Add('	lingofuse.p2pname_sequenced_notify(p2p_name, param)');
  Lines.Add('	return true');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABICallVCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add('module main');
    Lines.Add('');
    Lines.Add('import lingofuse');
    Lines.Add('');
    Lines.Add('const abi_target_app = ' + VStrLit(AppName));
    Lines.Add('const abi_timeout_ms = u64(5000)');
    Lines.Add('const abi_blob_max = 64 * 1024 * 1024');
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
    Lines.Add('fn abi_check_response(res lingofuse.DataHandle, api_name string) bool {');
    Lines.Add('	if res.size() == 0 {');
    Lines.Add('		eprintln(''[ABI] empty response: ${api_name}'')');
    Lines.Add('		return false');
    Lines.Add('	}');
    Lines.Add('	res.set_pos(0)');
    Lines.Add('	status := res.read_u8()');
    Lines.Add('	if status != 0 {');
    Lines.Add('		detail := res.read_string()');
    Lines.Add('		eprintln(''[ABI] call failed: ${api_name} status=${status} ${detail}'')');
    Lines.Add('		return false');
    Lines.Add('	}');
    Lines.Add('	return true');
    Lines.Add('}');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      EmitParamWriter(Lines, ApiNames[i], Funcs[i]);
    for i := 0 to High(Funcs) do
      if Funcs[i].IsFunction then
        EmitResultReader(Lines, ApiNames[i], Funcs[i]);
    for i := 0 to High(Funcs) do
    begin
      if Funcs[i].IsFunction then
      begin
        EmitSyncVariants(Lines, ApiNames[i], Funcs[i]);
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
  RegisterGenerator('v', 'xxx_abi_call.v', gkCall,
    'V ABI client call library', @GenerateABICallVCode);
end.