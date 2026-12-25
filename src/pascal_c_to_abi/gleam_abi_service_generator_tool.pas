unit gleam_abi_service_generator_tool;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

interface

uses
  Z.Core, Z.PascalStrings, Z.UPascalStrings,
  Z.Status, Z.UnicodeMixedLib,
  Z.ListEngine, Z.Pascal_Func_Model,
  Z.Parsing, code_decl_to_abi_registry;

function GenerateABIServiceGleamCode(Model: TPascal_Func_Model): TPascalStringList;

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

procedure EmitReadLines(Lines: TPascalStringList; const F: TFunctionStructure);
var
  i: integer;
  P: string;
begin
  for i := 0 to High(F.Params) do
  begin
    P := 'p_' + LowerIdent(F.Params[i].Name);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('      let ' + P + ' = read_blob(inp)')
    else if IsStringABIType(F.Params[i].PascalType) then
      Lines.Add('      let ' + P + ' = read_string(inp)')
    else if GReadFn(F.Params[i].PascalType) = '' then
      Lines.Add('      let ' + P + ' = 0')
    else
      Lines.Add('      let ' + P + ' = ' + GReadFn(F.Params[i].PascalType) + '(inp)');
  end;
end;

procedure EmitResponseWrites(Lines: TPascalStringList; const F: TFunctionStructure);
begin
  if not F.IsFunction then Exit;
  Lines.Add('      let _ = write_u8(outp, 0)');
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
  begin
    Lines.Add('      let _ = write_i32(outp, 0)');
  end
  else if IsStringABIType(F.ReturnType) then
    Lines.Add('      let _ = write_string(outp, "")')
  else if F.ReturnType.Same('single') then
    Lines.Add('      let _ = write_f32(outp, 0.0)')
  else if GType(F.ReturnType) = 'Float' then
    Lines.Add('      let _ = write_f64(outp, 0.0)')
  else
    Lines.Add('      let _ = write_i32(outp, 0)');
end;

procedure EmitHandlerRegister(Lines: TPascalStringList; const F: TFunctionStructure; const ApiName, Desc, FwIn, FwOut: string; P2P: boolean);
var
  i: integer;
begin
  if P2P then
  begin
    if F.IsFunction then
      Lines.Add('  let #(_, ' + FwOut + ') = register_p2p_call(' + FwIn + ', ' + GStr(ApiName) + ', ' + GStr(Desc) + ', fn(inp, outp) {')
    else
      Lines.Add('  let #(_, ' + FwOut + ') = register_p2p_notify(' + FwIn + ', ' + GStr(ApiName) + ', ' + GStr(Desc) + ', fn(inp) {');
  end
  else
  begin
    if F.IsFunction then
      Lines.Add('  let #(_, ' + FwOut + ') = register_call(' + FwIn + ', app, ' + GStr(ApiName) + ', ' + GStr(Desc) + ', fn(inp, outp) {')
    else
      Lines.Add('  let #(_, ' + FwOut + ') = register_notify(' + FwIn + ', app, ' + GStr(ApiName) + ', ' + GStr(Desc) + ', fn(inp) {');
  end;
  EmitReadLines(Lines, F);
  if F.IsFunction then
  begin
    Lines.Add('      let _ = inp');
    EmitResponseWrites(Lines, F);
    for i := 0 to High(F.Params) do
      Lines.Add('      let _ = p_' + LowerIdent(F.Params[i].Name));
    Lines.Add('      Nil');
  end
  else
  begin
    for i := 0 to High(F.Params) do
      Lines.Add('      let _ = p_' + LowerIdent(F.Params[i].Name));
    if Length(F.Params) = 0 then Lines.Add('      let _ = inp');
    Lines.Add('      Nil');
  end;
  Lines.Add('    })');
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

function GenerateABIServiceGleamCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  i: integer;
  UnitName, Norm, FwIn, FwOut: string;
  Desc: string;
begin
  Result := nil;
  if Model = nil then Exit;
  if Model.UnitName.Len = 0 then Exit;
  UnitName := Model.UnitName.Text;
  Norm := NormalizeUnitName(Model.UnitName);
  Funcs := CollectSupported(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('import lingofuse.{type Data, type Framework, type App, read_string, register_call, register_notify, register_p2p_call, register_p2p_notify, write_u8, write_string, write_i32, write_f32, write_f64}');
    Lines.Add('');
    Lines.Add('pub fn app_name() -> String { ' + GStr(UnitName + '_abi') + ' }');
    Lines.Add('pub fn p2p_name() -> String { ' + GStr(UnitName + '_service_test_p2p') + ' }');
    Lines.Add('');
    Lines.Add('pub fn read_blob(h: Data) -> String {');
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
    Lines.Add('pub fn write_blob(h: Data, data: String) -> Nil {');
    Lines.Add('  let _ = lingofuse.write_i32(h, lingofuse.str_len(data))');
    Lines.Add('  let _ = lingofuse.data_write(h, data)');
    Lines.Add('  Nil');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('pub fn read_i8_v(h: Data) -> Int { case lingofuse.read_i8(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('pub fn read_u8_v(h: Data) -> Int { case lingofuse.read_u8(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('pub fn read_i16_v(h: Data) -> Int { case lingofuse.read_i16(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('pub fn read_u16_v(h: Data) -> Int { case lingofuse.read_u16(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('pub fn read_i32_v(h: Data) -> Int { case lingofuse.read_i32(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('pub fn read_u32_v(h: Data) -> Int { case lingofuse.read_u32(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('pub fn read_i64_v(h: Data) -> Int { case lingofuse.read_i64(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('pub fn read_u64_v(h: Data) -> Int { case lingofuse.read_u64(h) { Ok(v) -> v Error(_) -> 0 } }');
    Lines.Add('pub fn read_f32_v(h: Data) -> Float { case lingofuse.read_f32(h) { Ok(v) -> v Error(_) -> 0.0 } }');
    Lines.Add('pub fn read_f64_v(h: Data) -> Float { case lingofuse.read_f64(h) { Ok(v) -> v Error(_) -> 0.0 } }');
    Lines.Add('');
    Lines.Add('pub fn register_apis(fw0: Framework, app: App) -> Framework {');
    FwIn := 'fw0';
    for i := 0 to High(Funcs) do
    begin
      FwOut := 'fw_' + umlIntToStr(i + 1).Text;
      Desc := GetFullDescription(Funcs[i].Comment).Text;
      EmitHandlerRegister(Lines, Funcs[i], ApiNames[i].Text, Desc, FwIn, FwOut, False);
      FwIn := FwOut;
    end;
    Lines.Add('  ' + FwIn);
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('pub fn register_p2p_apis(fw0: Framework) -> Framework {');
    FwIn := 'fw0';
    for i := 0 to High(Funcs) do
    begin
      FwOut := 'pw_' + umlIntToStr(i + 1).Text;
      Desc := GetFullDescription(Funcs[i].Comment).Text;
      EmitHandlerRegister(Lines, Funcs[i], ApiNames[i].Text, Desc, FwIn, FwOut, True);
      FwIn := FwOut;
    end;
    Lines.Add('  ' + FwIn);
    Lines.Add('}');
    Lines.Add('');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('gleam', 'xxx_abi_service.gleam', gkService,
    'Gleam ABI service module', @GenerateABIServiceGleamCode);
end.


