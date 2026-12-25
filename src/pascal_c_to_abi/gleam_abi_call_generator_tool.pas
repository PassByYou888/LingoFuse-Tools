unit gleam_abi_call_generator_tool;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

interface

uses
  Z.Core, Z.PascalStrings, Z.UPascalStrings,
  Z.Status, Z.UnicodeMixedLib,
  Z.ListEngine, Z.Pascal_Func_Model,
  Z.Parsing, code_decl_to_abi_registry;

function GenerateABICallGleamCode(Model: TPascal_Func_Model): TPascalStringList;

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

function GStr(const S: string): string;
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

function GType(const T: TP_String): string;
begin
  if ABI_Type_Is_LF_Binary_Data(T) or IsStringABIType(T) then Result := 'String'
  else if T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single') then Result := 'Float'
  else Result := 'Int';
end;

function GReadFn(const T: TP_String): string;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'read_i32_v'
  else if T.Same('int64') then Result := 'read_i64_v'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'read_u32_v'
  else if T.Same('word') then Result := 'read_u16_v'
  else if T.Same('smallint') then Result := 'read_i16_v'
  else if T.Same('shortint') or T.Same('int8') then Result := 'read_i8_v'
  else if T.Same('byte') then Result := 'read_u8_v'
  else if T.Same('uint64') then Result := 'read_u64_v'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'read_f64_v'
  else if T.Same('single') then Result := 'read_f32_v'
  else Result := '';
end;

function GWriteFn(const T: TP_String): string;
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

function StripCommentMarkers(const Line: TP_String): TP_String;
var
  T: TP_String;
begin
  T := Line.TrimChar(#32#9);
  if (T.Len >= 2) and (T[1] = '/') and (T[2] = '/') then
    T := T.GetString(3, T.Len + 1).TrimChar(#32#9);
  if (T.Len > 0) and (T[1] = '{') then
    T := T.GetString(2, T.Len + 1).TrimChar(#32#9);
  if (T.Len > 0) and (T[T.Len] = '}') then
    T := T.GetString(1, T.Len).TrimChar(#32#9);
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

function IIFStr(const Cond: boolean; const A, B: string): string;
begin
  if Cond then Result := A else Result := B;
end;

function TypeParams(const F: TFunctionStructure; const First: string): string;
var
  i: integer;
begin
  Result := '';
  if First <> '' then Result := First;
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + 'p_' + LowerIdent(F.Params[i].Name) + ': ' + GType(F.Params[i].PascalType);
  end;
end;

function ArgNames(const F: TFunctionStructure): string;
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

procedure EmitParamWrites(Lines: TPascalStringList; const F: TFunctionStructure);
var
  i: integer;
  P, T: string;
begin
  for i := 0 to High(F.Params) do
  begin
    P := 'p_' + LowerIdent(F.Params[i].Name);
    T := F.Params[i].PascalType;
    if ABI_Type_Is_LF_Binary_Data(T) then
      Lines.Add('  let _ = write_blob(p, ' + P + ')')
    else if IsStringABIType(T) then
      Lines.Add('  let _ = lingofuse.write_string(p, ' + P + ')')
    else
      Lines.Add('  let _ = lingofuse.' + GWriteFn(T) + '(p, ' + P + ')');
  end;
end;

function RetTypeStr(const F: TFunctionStructure): string;
begin
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) or IsStringABIType(F.ReturnType) then
    Result := 'String'
  else if GType(F.ReturnType) = 'Float' then Result := 'Float'
  else Result := 'Int';
end;

procedure EmitDecoder(Lines: TPascalStringList; const F: TFunctionStructure; const Fn: string);
var
  Rt, Expr: string;
begin
  Rt := RetTypeStr(F);
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then Expr := 'read_blob(r)'
  else if IsStringABIType(F.ReturnType) then Expr := 'lingofuse.read_string(r)'
  else if Rt = 'Float' then Expr := GReadFn(F.ReturnType) + '(r)'
  else Expr := GReadFn(F.ReturnType) + '(r)';
  Lines.Add('fn decode_' + Fn + '(r: lingofuse.Data) -> Result(' + Rt + ', Nil) {');
  Lines.Add('  case lingofuse.data_size(r) > 0 {');
  Lines.Add('    False -> Error(Nil)');
  Lines.Add('    True -> {');
  Lines.Add('      let st = case lingofuse.read_u8(r) {');
  Lines.Add('        Ok(v) -> v');
  Lines.Add('        Error(_) -> 255');
  Lines.Add('      }');
  Lines.Add('      case st == 0 {');
  Lines.Add('        False -> {');
  Lines.Add('          let _ = lingofuse.read_string(r)');
  Lines.Add('          Error(Nil)');
  Lines.Add('        }');
  Lines.Add('        True -> Ok(' + Expr + ')');
  Lines.Add('      }');
  Lines.Add('    }');
  Lines.Add('  }');
  Lines.Add('}');
  Lines.Add('');
end;

function NormalizeUnitName(const UnitName: TP_String): string;
var
  i: integer;
  S: string;
begin
  S := LowerIdent(UnitName);
  Result := '';
  for i := 1 to Length(S) do
    if S[i] <> '_' then Result := Result + S[i];
end;

procedure EmitSyncFn(Lines: TPascalStringList; const F: TFunctionStructure; const ApiName, Fn: string; Mode: integer);
var
  Rt, Sig, Extra: string;
begin
  Rt := RetTypeStr(F);
  if Mode = 0 then Extra := ''
  else if Mode = 1 then Extra := 'uid: String'
  else Extra := 'name: String';
  Sig := 'pub fn ' + Fn;
  if Mode = 0 then Sig := Sig + '(ctx: CallContext'
  else if Mode = 1 then Sig := Sig + '_uid(ctx: CallContext, uid: String'
  else Sig := Sig + '_p2pname(ctx: CallContext, name: String';
  if Length(F.Params) > 0 then Sig := Sig + ', ' + TypeParams(F, '');
  Sig := Sig + ') -> Result(' + Rt + ', Nil) {';
  Lines.Add(Sig);
  Lines.Add('  let p = lingofuse.new_data(' + GStr(ApiName) + ')');
  EmitParamWrites(Lines, F);
  if Mode = 0 then
    Lines.Add('  let r = lingofuse.call(ctx.target, p, 5000)')
  else if Mode = 1 then
    Lines.Add('  let r = lingofuse.uid_call(uid, p, 5000)')
  else
    Lines.Add('  let r = lingofuse.p2pname_call(name, p, 5000)');
  Lines.Add('  lingofuse.close_data(p)');
  Lines.Add('  let d = decode_' + Fn + '(r)');
  Lines.Add('  lingofuse.close_data(r)');
  Lines.Add('  d');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitAsyncVariant(Lines: TPascalStringList; const F: TFunctionStructure; const ApiName, Fn: string; Mode: integer; Seq: boolean);
var
  Rt, ExtraDecl, ExtraParam, SendFn, Name: string;
  Args: string;
begin
  Rt := RetTypeStr(F);
  if Mode = 0 then begin ExtraDecl := ''; ExtraParam := ''; end
  else if Mode = 1 then begin ExtraDecl := 'uid: String'; ExtraParam := 'uid, '; end
  else begin ExtraDecl := 'name: String'; ExtraParam := 'name, '; end;
  if Seq then
  begin
    if Mode = 0 then SendFn := 'send_async_sequenced'
    else if Mode = 1 then SendFn := 'send_uid_async_sequenced'
    else SendFn := 'send_p2pname_async_sequenced';
  end
  else
  begin
    if Mode = 0 then SendFn := 'send_async'
    else if Mode = 1 then SendFn := 'send_uid_async'
    else SendFn := 'send_p2pname_async';
  end;
  if Mode = 0 then Name := Fn + '_async'
  else if Mode = 1 then Name := Fn + '_uid_async'
  else Name := Fn + '_p2pname_async';
  if Seq then Name := Name + '_sequenced';
  Args := ArgNames(F);
  if Mode = 0 then
    Lines.Add('pub fn ' + Name + '(ctx: CallContext' + IIFStr(TypeParams(F, '') <> '', ', ' + TypeParams(F, ''), '') + ') -> Result(' + Rt + ', Nil) {')
  else
    Lines.Add('pub fn ' + Name + '(ctx: CallContext, ' + ExtraDecl + IIFStr(TypeParams(F, '') <> '', ', ' + TypeParams(F, ''), '') + ') -> Result(' + Rt + ', Nil) {');
  Lines.Add('  let p = lingofuse.new_data(' + GStr(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('  let res_cell: Cell(Result(' + Rt + ', Nil)) = lingofuse.cell_new(Error(Nil))');
  Lines.Add('  let done = lingofuse.cell_new(False)');
  Lines.Add('  let tag = lingofuse.cell_get(ctx.tag)');
  Lines.Add('  lingofuse.cell_set(ctx.tag, tag + 1)');
  if Mode = 0 then
    Lines.Add('  let #(ok, fw1) = lingofuse.' + SendFn + '(lingofuse.cell_get(ctx.fw), ctx.target, p, tag, fn(t, res) {')
  else if Mode = 1 then
    Lines.Add('  let #(ok, fw1) = lingofuse.' + SendFn + '(lingofuse.cell_get(ctx.fw), uid, p, tag, fn(t, res) {')
  else
    Lines.Add('  let #(ok, fw1) = lingofuse.' + SendFn + '(lingofuse.cell_get(ctx.fw), name, p, tag, fn(t, res) {');
  Lines.Add('    case t == tag {');
  Lines.Add('      True -> lingofuse.cell_set(res_cell, decode_' + Fn + '(res))');
  Lines.Add('      False -> Nil');
  Lines.Add('    }');
  Lines.Add('    lingofuse.cell_set(done, True)');
  Lines.Add('  })');
  Lines.Add('  lingofuse.cell_set(ctx.fw, fw1)');
  Lines.Add('  lingofuse.close_data(p)');
  Lines.Add('  case ok {');
  Lines.Add('    False -> Error(Nil)');
  Lines.Add('    True -> {');
  Lines.Add('      let _ = lingofuse.pump_until(lingofuse.cell_get(ctx.fw), 5000, fn() { lingofuse.cell_get(done) })');
  Lines.Add('      lingofuse.cell_get(res_cell)');
  Lines.Add('    }');
  Lines.Add('  }');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitNotifyFn(Lines: TPascalStringList; const F: TFunctionStructure; const ApiName, Fn: string; Mode: integer; Seq: boolean);
var
  Name, ExtraDecl, SendFn: string;
begin
  if Mode = 0 then begin ExtraDecl := ''; end
  else if Mode = 1 then begin ExtraDecl := 'uid: String'; end
  else begin ExtraDecl := 'name: String'; end;
  if Seq then
  begin
    if Mode = 0 then SendFn := 'sequenced_notify'
    else if Mode = 1 then SendFn := 'uid_sequenced_notify'
    else SendFn := 'p2pname_sequenced_notify';
  end
  else
  begin
    if Mode = 0 then SendFn := 'notify'
    else if Mode = 1 then SendFn := 'uid_notify'
    else SendFn := 'p2pname_notify';
  end;
  Name := Fn;
  if Mode = 1 then Name := Name + '_uid_notify'
  else if Mode = 2 then Name := Name + '_p2pname_notify';
  if Seq and (Mode = 0) then Name := Fn + '_seq_notify'
  else if Seq then Name := Name + '_seq';
  if Mode = 0 then
    Lines.Add('pub fn ' + Name + '(ctx: CallContext' + IIFStr(TypeParams(F, '') <> '', ', ' + TypeParams(F, ''), '') + ') -> Bool {')
  else
    Lines.Add('pub fn ' + Name + '(ctx: CallContext, ' + ExtraDecl + IIFStr(TypeParams(F, '') <> '', ', ' + TypeParams(F, ''), '') + ') -> Bool {');
  Lines.Add('  let p = lingofuse.new_data(' + GStr(ApiName) + ')');
  EmitParamWrites(Lines, F);
  if Mode = 0 then
    Lines.Add('  lingofuse.' + SendFn + '(ctx.target, p)')
  else if Mode = 1 then
    Lines.Add('  lingofuse.' + SendFn + '(uid, p)')
  else
    Lines.Add('  lingofuse.' + SendFn + '(name, p)');
  Lines.Add('  lingofuse.close_data(p)');
  Lines.Add('  True');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABICallGleamCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  i: integer;
  Fn, N: string;
begin
  Result := nil;
  if Model = nil then Exit;
  if Model.UnitName.Len = 0 then Exit;
  N := NormalizeUnitName(Model.UnitName);
  Funcs := CollectSupported(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('import lingofuse.{type Cell}');
    Lines.Add('');
    Lines.Add('pub type CallContext {');
    Lines.Add('  CallContext(fw: Cell(lingofuse.Framework), tag: Cell(Int), target: String)');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('pub fn new_context(app_name: String) -> CallContext {');
    Lines.Add('  CallContext(lingofuse.cell_new(lingofuse.new_framework()), lingofuse.cell_new(1), app_name)');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fn write_blob(h: lingofuse.Data, data: String) -> Bool {');
    Lines.Add('  let _ = lingofuse.write_i32(h, lingofuse.str_len(data))');
    Lines.Add('  lingofuse.data_write(h, data) > 0');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fn read_blob(h: lingofuse.Data) -> String {');
    Lines.Add('  let n = case lingofuse.read_i32(h) {');
    Lines.Add('    Ok(v) -> v');
    Lines.Add('    Error(_) -> 0');
    Lines.Add('  }');
    Lines.Add('  case n <= 0 {');
    Lines.Add('    True -> ""');
    Lines.Add('    False -> lingofuse.data_read(h, n)');
    Lines.Add('  }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fn read_i8_v(h: lingofuse.Data) -> Int { case lingofuse.read_i8(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('fn read_u8_v(h: lingofuse.Data) -> Int { case lingofuse.read_u8(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('fn read_i16_v(h: lingofuse.Data) -> Int { case lingofuse.read_i16(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('fn read_u16_v(h: lingofuse.Data) -> Int { case lingofuse.read_u16(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('fn read_i32_v(h: lingofuse.Data) -> Int { case lingofuse.read_i32(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('fn read_u32_v(h: lingofuse.Data) -> Int { case lingofuse.read_u32(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('fn read_i64_v(h: lingofuse.Data) -> Int { case lingofuse.read_i64(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('fn read_u64_v(h: lingofuse.Data) -> Int { case lingofuse.read_u64(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('fn read_f32_v(h: lingofuse.Data) -> Float { case lingofuse.read_f32(h) { Ok(v) -> v Error(_) -> 0.0 } }');
    Lines.Add('fn read_f64_v(h: lingofuse.Data) -> Float { case lingofuse.read_f64(h) { Ok(v) -> v Error(_) -> 0.0 } }');
    Lines.Add('');
    for i := 0 to High(Funcs) do
    begin
      Fn := LowerIdent(Funcs[i].Name);
      if Funcs[i].IsFunction then EmitDecoder(Lines, Funcs[i], Fn);
    end;
    for i := 0 to High(Funcs) do
    begin
      Fn := LowerIdent(Funcs[i].Name);
      if Funcs[i].IsFunction then
      begin
        EmitSyncFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 0);
        EmitSyncFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 1);
        EmitSyncFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 2);
        EmitAsyncVariant(Lines, Funcs[i], ApiNames[i].Text, Fn, 0, False);
        EmitAsyncVariant(Lines, Funcs[i], ApiNames[i].Text, Fn, 0, True);
        EmitAsyncVariant(Lines, Funcs[i], ApiNames[i].Text, Fn, 1, False);
        EmitAsyncVariant(Lines, Funcs[i], ApiNames[i].Text, Fn, 1, True);
        EmitAsyncVariant(Lines, Funcs[i], ApiNames[i].Text, Fn, 2, False);
        EmitAsyncVariant(Lines, Funcs[i], ApiNames[i].Text, Fn, 2, True);
      end;
    end;
    for i := 0 to High(Funcs) do
    begin
      Fn := LowerIdent(Funcs[i].Name);
      if not Funcs[i].IsFunction then
      begin
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 0, False);
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 0, True);
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 1, False);
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 1, True);
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 2, False);
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 2, True);
      end;
    end;
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('gleam', 'xxx_abi_call.gleam', gkCall,
    'Gleam ABI call module', @GenerateABICallGleamCode);
end.




