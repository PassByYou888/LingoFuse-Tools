unit moonbit_abi_call_generator_tool;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

interface

uses
  Z.Core, Z.PascalStrings, Z.UPascalStrings,
  Z.Status, Z.UnicodeMixedLib,
  Z.ListEngine, Z.Pascal_Func_Model,
  Z.Parsing, code_decl_to_abi_registry;

function GenerateABICallMoonBitCode(Model: TPascal_Func_Model): TPascalStringList;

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
  if ABI_Type_Is_LF_Binary_Data(T) then Result := 'Bytes'
  else if IsStringABIType(T) then Result := 'String'
  else if T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single') then Result := 'Double'
  else if T.Same('int64') or T.Same('uint64') then Result := 'Int64'
  else Result := 'Int32';
end;

function GReadFn(const T: TP_String): string;
begin
  if ABI_Type_Is_LF_Binary_Data(T) then Result := 'read_blob'
  else if IsStringABIType(T) then Result := 'read_string'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'read_f64_v'
  else if T.Same('single') then Result := 'read_f32_v'
  else if T.Same('int64') then Result := 'read_i64_v'
  else if T.Same('uint64') then Result := 'read_u64_v'
  else if T.Same('integer') or T.Same('longint') then Result := 'read_i32_v'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'read_u32_v'
  else if T.Same('word') then Result := 'read_u16_v'
  else if T.Same('smallint') then Result := 'read_i16_v'
  else if T.Same('shortint') or T.Same('int8') then Result := 'read_i8_v'
  else if T.Same('byte') then Result := 'read_u8_v'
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

function TypeParams(const F: TFunctionStructure; const First: string): string;
var
  i: integer;
begin
  Result := First;
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + 'p_' + LowerIdent(F.Params[i].Name) + ' : ' + GType(F.Params[i].PascalType);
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
  P: string;
begin
  for i := 0 to High(F.Params) do
  begin
    P := 'p_' + LowerIdent(F.Params[i].Name);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('  write_blob(p, ' + P + ')')
    else if IsStringABIType(F.Params[i].PascalType) then
      Lines.Add('  let _ = p.write_string(' + P + ')')
    else
      Lines.Add('  let _ = p.' + GWriteFn(F.Params[i].PascalType) + '(' + P + ')');
  end;
end;

function RetTypeStr(const F: TFunctionStructure): string;
begin
  Result := GType(F.ReturnType);
end;

procedure EmitDecoder(Lines: TPascalStringList; const F: TFunctionStructure; const Fn: string);
var
  Rt, Expr: string;
begin
  Rt := RetTypeStr(F);
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then Expr := 'read_blob(r)'
  else if IsStringABIType(F.ReturnType) then Expr := 'r.read_string()'
  else Expr := GReadFn(F.ReturnType) + '(r)';
  Lines.Add('fn decode_' + Fn + '(r : @lingofuse.DataHandle) -> Option[' + Rt + '] {');
  Lines.Add('  if r.size() <= 0 {');
  Lines.Add('    None');
  Lines.Add('  } else {');
  Lines.Add('    let st = r.read_u8()');
  Lines.Add('    if st != 0 {');
  Lines.Add('      let _ = r.read_string()');
  Lines.Add('      None');
  Lines.Add('    } else {');
  Lines.Add('      Some(' + Expr + ')');
  Lines.Add('    }');
  Lines.Add('  }');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitSyncFn(Lines: TPascalStringList; const F: TFunctionStructure; const ApiName, Fn: string; Mode: integer);
var
  Rt, Params, Prefix: string;
begin
  Rt := RetTypeStr(F);
  if Mode = 0 then
  begin
    Prefix := 'pub fn ' + Fn + '(ctx : CallContext';
    Params := TypeParams(F, '');
  end
  else if Mode = 1 then
  begin
    Prefix := 'pub fn ' + Fn + '_uid(ctx : CallContext, uid : Bytes';
    Params := TypeParams(F, '');
  end
  else
  begin
    Prefix := 'pub fn ' + Fn + '_p2pname(ctx : CallContext, name : String';
    Params := TypeParams(F, '');
  end;
  if Params <> '' then Prefix := Prefix + ', ' + Params;
  Lines.Add(Prefix + ') -> Option[' + Rt + '] {');
  Lines.Add('  let p = @lingofuse.new_data_handle(' + GStr(ApiName) + ')');
  EmitParamWrites(Lines, F);
  if Mode = 0 then
    Lines.Add('  let r = @lingofuse.call(ctx.target, p, 5000)')
  else if Mode = 1 then
    Lines.Add('  let r = @lingofuse.uid_call(uid, p, 5000)')
  else
    Lines.Add('  let r = @lingofuse.p2pname_call(name, p, 5000)');
  Lines.Add('  p.close()');
  Lines.Add('  let d = decode_' + Fn + '(r)');
  Lines.Add('  r.close()');
  Lines.Add('  d');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitAsyncVariant(Lines: TPascalStringList; const F: TFunctionStructure; const ApiName, Fn: string; Mode: integer; Seq: boolean);
var
  Rt, Name, ExtraDecl, Params, SendExpr: string;
begin
  Rt := RetTypeStr(F);
  Name := Fn;
  if Mode = 1 then Name := Name + '_uid_async' else if Mode = 2 then Name := Name + '_p2pname_async' else Name := Name + '_async';
  if Seq then Name := Name + '_sequenced';
  if Mode = 0 then ExtraDecl := ''
  else if Mode = 1 then ExtraDecl := ', uid : Bytes'
  else ExtraDecl := ', name : String';
  Params := TypeParams(F, '');
  if Params <> '' then Params := ', ' + Params;
  Lines.Add('pub fn ' + Name + '(ctx : CallContext' + ExtraDecl + Params + ') -> Option[' + Rt + '] {');
  Lines.Add('  let p = @lingofuse.new_data_handle(' + GStr(ApiName) + ')');
  EmitParamWrites(Lines, F);
  Lines.Add('  let tag = ctx.tags[0]');
  Lines.Add('  ctx.tags[0] = tag + 1');
  Lines.Add('  let result : Array[Option[' + Rt + ']] = [None]');
  Lines.Add('  let done : Array[Bool] = [false]');
  if Seq then
  begin
    if Mode = 0 then SendExpr := 'ctx.fw.send_async_sequenced(ctx.target, p, tag,'
    else if Mode = 1 then SendExpr := 'ctx.fw.send_uid_async_sequenced(uid, p, tag,'
    else SendExpr := 'ctx.fw.send_p2pname_async_sequenced(name, p, tag,';
  end
  else
  begin
    if Mode = 0 then SendExpr := 'ctx.fw.send_async(ctx.target, p, tag,'
    else if Mode = 1 then SendExpr := 'ctx.fw.send_uid_async(uid, p, tag,'
    else SendExpr := 'ctx.fw.send_p2pname_async(name, p, tag,';
  end;
  Lines.Add('  let rc = ' + SendExpr + ' (t, res) => {');
  Lines.Add('    if t == tag {');
  Lines.Add('      result[0] = decode_' + Fn + '(res)');
  Lines.Add('    }');
  Lines.Add('    done[0] = true');
  Lines.Add('  })');
  Lines.Add('  p.close()');
  Lines.Add('  if rc != 1 {');
  Lines.Add('    None');
  Lines.Add('  } else {');
  Lines.Add('    let _ = ctx.fw.pump_until(5000, () => done[0])');
  Lines.Add('    result[0]');
  Lines.Add('  }');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitNotifyFn(Lines: TPascalStringList; const F: TFunctionStructure; const ApiName, Fn: string; Mode: integer; Seq: boolean);
var
  Name, ExtraDecl, Params, CallExpr: string;
begin
  Name := Fn;
  if Mode = 1 then Name := Name + '_uid_notify' else if Mode = 2 then Name := Name + '_p2pname_notify';
  if Seq then
  begin
    if Mode = 0 then Name := Fn + '_seq_notify'
    else Name := Name + '_seq';
  end;
  if Mode = 0 then ExtraDecl := ''
  else if Mode = 1 then ExtraDecl := ', uid : Bytes'
  else ExtraDecl := ', name : String';
  Params := TypeParams(F, '');
  if Params <> '' then Params := ', ' + Params;
  Lines.Add('pub fn ' + Name + '(ctx : CallContext' + ExtraDecl + Params + ') -> Bool {');
  Lines.Add('  let p = @lingofuse.new_data_handle(' + GStr(ApiName) + ')');
  EmitParamWrites(Lines, F);
  if Seq then
  begin
    if Mode = 0 then CallExpr := '@lingofuse.sequenced_notify(ctx.target, p)'
    else if Mode = 1 then CallExpr := '@lingofuse.uid_sequenced_notify(uid, p)'
    else CallExpr := '@lingofuse.p2pname_sequenced_notify(name, p)';
  end
  else
  begin
    if Mode = 0 then CallExpr := '@lingofuse.notify(ctx.target, p)'
    else if Mode = 1 then CallExpr := '@lingofuse.uid_notify(uid, p)'
    else CallExpr := '@lingofuse.p2pname_notify(name, p)';
  end;
  Lines.Add('  ' + CallExpr);
  Lines.Add('  p.close()');
  Lines.Add('  true');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABICallMoonBitCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  i: integer;
  Fn: string;
begin
  Result := nil;
  if Model = nil then Exit;
  if Model.UnitName.Len = 0 then Exit;
  Funcs := CollectSupported(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('');
    Lines.Add('pub struct CallContext {');
    Lines.Add('  fw : @lingofuse.Framework');
    Lines.Add('  target : String');
    Lines.Add('  tags : Array[Int32]');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('pub fn new_context(app_name : String) -> CallContext {');
    Lines.Add('  { fw: @lingofuse.new_framework(), target: app_name, tags: [1] }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fn write_blob(h : @lingofuse.DataHandle, data : Bytes) -> Unit {');
    Lines.Add('  let _ = h.write_i32(data.length())');
    Lines.Add('  let _ = h.write_bytes(data)');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fn read_blob(h : @lingofuse.DataHandle) -> Bytes {');
    Lines.Add('  let n = h.read_i32()');
    Lines.Add('  if n <= 0 { b"" } else { h.read_bytes(n) }');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fn read_i8_v(h : @lingofuse.DataHandle) -> Int32 { h.read_i8() }');
    Lines.Add('fn read_u8_v(h : @lingofuse.DataHandle) -> Int32 { h.read_u8() }');
    Lines.Add('fn read_i16_v(h : @lingofuse.DataHandle) -> Int32 { h.read_i16() }');
    Lines.Add('fn read_u16_v(h : @lingofuse.DataHandle) -> Int32 { h.read_u16() }');
    Lines.Add('fn read_i32_v(h : @lingofuse.DataHandle) -> Int32 { h.read_i32() }');
    Lines.Add('fn read_u32_v(h : @lingofuse.DataHandle) -> Int32 { h.read_u32() }');
    Lines.Add('fn read_i64_v(h : @lingofuse.DataHandle) -> Int64 { h.read_i64() }');
    Lines.Add('fn read_u64_v(h : @lingofuse.DataHandle) -> Int64 { h.read_u64() }');
    Lines.Add('fn read_f32_v(h : @lingofuse.DataHandle) -> Double { h.read_f32() }');
    Lines.Add('fn read_f64_v(h : @lingofuse.DataHandle) -> Double { h.read_f64() }');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      if Funcs[i].IsFunction then
        EmitDecoder(Lines, Funcs[i], LowerIdent(Funcs[i].Name));
    for i := 0 to High(Funcs) do
      if Funcs[i].IsFunction then
      begin
        Fn := LowerIdent(Funcs[i].Name);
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
    for i := 0 to High(Funcs) do
      if not Funcs[i].IsFunction then
      begin
        Fn := LowerIdent(Funcs[i].Name);
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 0, False);
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 0, True);
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 1, False);
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 1, True);
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 2, False);
        EmitNotifyFn(Lines, Funcs[i], ApiNames[i].Text, Fn, 2, True);
      end;
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('moonbit', 'xxx_abi_call.mbt', gkCall,
    'MoonBit ABI call module', @GenerateABICallMoonBitCode);
end.