unit crystal_abi_generator_tool;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

interface

uses
  SysUtils, Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Status, Z.UnicodeMixedLib,
  Z.ListEngine, Z.Pascal_Func_Model, Z.Parsing, code_decl_to_abi_registry;

function GenerateABIServiceCrystalCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallCrystalCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABIServiceTestCrystalCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestCrystalCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABITestSetupCrystal(Model: TPascal_Func_Model): TPascalStringList;

implementation

type
  TArryFunctionStructure = array of TFunctionStructure;

function IsStringType(const T: TP_String): boolean;
begin
  Result := T.Same('string') or T.Same('ansistring') or T.Same('unicodestring') or
    T.Same('tpascalstring') or T.Same('tupascalstring') or T.Same('tp_string') or
    T.Same('pchar') or T.Same('pansichar') or T.Same('pwidechar');
end;

function IsBlobType(const T: TP_String): boolean;
begin
  Result := T.Same('tbytes') or T.Same('array of byte') or T.Same('cbytes');
end;

function IsFloatType(const T: TP_String): boolean;
begin
  Result := T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single');
end;

function IsSupportedType(const T: TP_String): boolean;
begin
  Result := T.Same('integer') or T.Same('longint') or T.Same('int64') or
    T.Same('cardinal') or T.Same('dword') or T.Same('longword') or T.Same('word') or
    T.Same('smallint') or T.Same('shortint') or T.Same('int8') or T.Same('byte') or
    T.Same('uint64') or T.Same('double') or T.Same('extended') or T.Same('real') or
    T.Same('single') or IsStringType(T) or IsBlobType(T);
end;

function CrType(const T: TP_String): string;
begin
  if T.Same('int64') or T.Same('integer') then Result := 'Int64'
  else if T.Same('uint64') then Result := 'UInt64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'UInt32'
  else if T.Same('word') then Result := 'UInt16'
  else if T.Same('smallint') then Result := 'Int16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'Int8'
  else if T.Same('byte') then Result := 'UInt8'
  else if T.Same('single') then Result := 'Float32'
  else if IsFloatType(T) then Result := 'Float64'
  else if IsStringType(T) then Result := 'String'
  else if IsBlobType(T) then Result := 'Bytes'
  else Result := 'Int32';
end;

function CrCap(const T: TP_String): string;
begin
  if T.Same('int64') or T.Same('integer') then Result := 'i64'
  else if T.Same('uint64') then Result := 'u64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'u32'
  else if T.Same('word') then Result := 'u16'
  else if T.Same('smallint') then Result := 'i16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'i8'
  else if T.Same('byte') then Result := 'u8'
  else if T.Same('single') then Result := 'f32'
  else if IsFloatType(T) then Result := 'f64'
  else if IsStringType(T) then Result := 'string'
  else Result := 'i32';
end;

function MakeApiName(const S: TP_String): TP_String;
var T: string; i: integer;
begin
  T := S.Text; Result := '';
  for i := 1 to length(T) do
    if T[i] in ['a'..'z', 'A'..'Z', '0'..'9', '_'] then Result := Result + T[i];
  if Result.Len = 0 then Result := 'SampleModel';
end;

function MakeParam(const Name: TP_String; Index: integer): TP_String;
var T: string;
begin
  T := Name.Text;
  if (length(T) > 2) and (Copy(T, 1, 2) = 'p_') then Result := T
  else Result := 'p_' + IntToStr(Index + 1);
end;

function LowerFirst(const S: TP_String): string;
begin
  Result := S.Text;
  if Result <> '' then Result[1] := LowerCase(Result[1]);
end;

function SnakeName(const S: TP_String): string;
var i: integer; c: char;
begin
  Result := '';
  for i := 1 to length(S.Text) do
  begin
    c := S.Text[i];
    if (c in ['A'..'Z']) and (i > 1) then Result := Result + '_' + LowerCase(c)
    else Result := Result + LowerCase(c);
  end;
end;

function CrLit(const S: TP_String): string;
var T: string;
begin
  T := StringReplace(S.Text, '\', '\\', [rfReplaceAll]);
  T := StringReplace(T, '"', '\"', [rfReplaceAll]);
  T := StringReplace(T, #13, '\r', [rfReplaceAll]);
  T := StringReplace(T, #10, '\n', [rfReplaceAll]);
  Result := '"' + T + '"';
end;

function StripComment(const Line: TP_String): TP_String;
var T: string; p: integer;
begin
  T := Line.Text;
  p := Pos('//', T);
  if p > 0 then T := Copy(T, 1, p - 1);
  Result := Trim(T);
end;

function FullDesc(const Comment: TP_String): TP_String;
var T: string;
begin
  T := Trim(StripComment(Comment).Text);
  if T = '' then T := 'LingoFuse ABI API';
  Result := T;
end;

function CollectFuncs(Model: TPascal_Func_Model): TArryFunctionStructure;
var i, j: integer; f: TFunctionStructure; ok: boolean;
begin
  SetLength(Result, 0);
  if Model = nil then Exit;
  for i := 0 to Model.Funcs.Count - 1 do
  begin
    f := Model.Funcs[i]; ok := True;
    for j := 0 to High(f.Params) do if not IsSupportedType(f.Params[j].PascalType) then begin ok := False; Break; end;
    if ok and f.IsFunction and not IsSupportedType(f.ReturnType) then ok := False;
    if ok and (f.Name.Len = 0) then ok := False;
    if ok then begin SetLength(Result, Length(Result) + 1); Result[High(Result)] := f; end;
  end;
end;

function DefaultVal(const T: TP_String): string;
begin
  if IsStringType(T) then Result := '""'
  else if IsBlobType(T) then Result := 'Bytes.empty'
  else if IsFloatType(T) then Result := '0.0'
  else if T.Same('uint64') then Result := '0_u64'
  else if T.Same('uint32') or T.Same('cardinal') or T.Same('dword') or T.Same('longword') or T.Same('word') or T.Same('byte') then Result := '0_u32'
  else Result := '0';
end;

function ParamList(const F: TFunctionStructure): string;
var i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    
    if Result <> '' then Result := Result + ', ';
    Result := Result + MakeParam(F.Params[i].Name, i).Text + ' : ' + CrType(F.Params[i].PascalType);
  end;
end;

function ArgNames(const F: TFunctionStructure; const Prefix: string): string;
var i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    
    if Result <> '' then Result := Result + ', ';
    Result := Result + Prefix + MakeParam(F.Params[i].Name, i).Text;
  end;
end;

function SampleArg(const T: TP_String; Idx: integer): string;
begin
  if IsStringType(T) then Result := '"str' + IntToStr(Idx) + '"'
  else if IsBlobType(T) then Result := 'Bytes.empty'
  else if IsFloatType(T) then Result := '1.5'
  else if T.Same('uint64') then Result := '1_u64'
  else if T.Same('uint32') or T.Same('cardinal') or T.Same('dword') or T.Same('longword') or T.Same('word') or T.Same('byte') then Result := '1_u32'
  else Result := IntToStr(Idx + 1);
end;

function SampleArgs(const F: TFunctionStructure): string;
var i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    
    if Result <> '' then Result := Result + ', ';
    Result := Result + SampleArg(F.Params[i].PascalType, i);
  end;
end;

procedure EmitReads(L: TPascalStringList; const F: TFunctionStructure; const Inp: string);
var i: integer; N, Suffix: string;
begin
  for i := 0 to High(F.Params) do
  begin
    
    N := MakeParam(F.Params[i].Name, i).Text;
    Suffix := CrCap(F.Params[i].PascalType);
    if IsStringType(F.Params[i].PascalType) then
      L.Add('    ' + N + ' = ' + Inp + '.read_string')
    else if IsBlobType(F.Params[i].PascalType) then
      L.Add('    ' + N + ' = ' + Inp + '.read_len_bytes(' + Inp + '.read_i64)')
    else
      L.Add('    ' + N + ' = ' + Inp + '.read_' + Suffix);
  end;
end;

procedure EmitWrites(L: TPascalStringList; const F: TFunctionStructure; const H, Indent: string);
var i: integer; N, Suffix: string;
begin
  for i := 0 to High(F.Params) do
  begin
    
    N := MakeParam(F.Params[i].Name, i).Text;
    Suffix := CrCap(F.Params[i].PascalType);
    if IsStringType(F.Params[i].PascalType) then
      L.Add(Indent + H + '.write_string(' + N + ')')
    else if IsBlobType(F.Params[i].PascalType) then
    begin
      L.Add(Indent + H + '.write_i64(' + N + '.size.to_i64)');
      L.Add(Indent + H + '.write_buffer(' + N + ')');
    end
    else
      L.Add(Indent + H + '.write_' + Suffix + '(' + N + ')');
  end;
end;

function HasReturn(const F: TFunctionStructure): boolean;
begin
  Result := F.IsFunction and (F.ReturnType.Len > 0);
end;

function RetTypeName(const F: TFunctionStructure): string;
begin
  if HasReturn(F) then Result := CrType(F.ReturnType) else Result := 'Nil';
end;

function GenerateABIServiceCrystalCode(Model: TPascal_Func_Model): TPascalStringList;
var
  L: TPascalStringList;
  Funcs: TArryFunctionStructure;
  i: integer; F: TFunctionStructure;
  N, Api, ApiName, AppDesc, RetT, RetExpr: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model);
  N := MakeApiName(Model.UnitName).Text;
  L := TPascalStringList.Create;
  L.Add('# Generated by LingoFuse pascal_c_to_abi (Crystal). Do not edit by hand.');
  L.Add('require "./lingofuse"');
  L.Add('');
  L.Add('module ' + N + 'AbiService');
  L.Add('  APP_NAME = ' + CrLit(N + '_abi'));
  L.Add('  APP_DESC = ' + CrLit('ABI service for ' + N));
  L.Add('');
  L.Add('  def self.write_error(outp : LingoFuse::DataHandle, msg : String) : Nil');
  L.Add('    outp.write_u8(255_u8)');
  L.Add('    outp.write_string(msg)');
  L.Add('  end');
  L.Add('  def self.write_blob_response(outp : LingoFuse::DataHandle, data : Bytes) : Nil');
  L.Add('    outp.write_u8(0_u8)');
  L.Add('    outp.write_i64(data.size.to_i64)');
  L.Add('    outp.write_buffer(data)');
  L.Add('  end');
  L.Add('');
  for i := 0 to length(Funcs) - 1 do
  begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text; ApiName := SnakeName(Api);
    if HasReturn(F) then
    begin
      if IsStringType(F.ReturnType) then RetExpr := 'outp.write_string("")'
      else if IsBlobType(F.ReturnType) then RetExpr := 'write_blob_response(outp, Bytes.empty)'
      else RetExpr := 'outp.write_' + CrCap(F.ReturnType) + '(' + DefaultVal(F.ReturnType) + ')';
      L.Add('  def self.callback_' + Api + '(inp : LingoFuse::DataHandle, outp : LingoFuse::DataHandle) : Nil');
      L.Add('    begin');
      EmitReads(L, F, 'inp');
      L.Add('      outp.write_u8(0_u8)');
      L.Add('      ' + RetExpr);
      L.Add('    rescue ex');
      L.Add('      write_error(outp, ex.message || "callback error")');
      L.Add('    end');
      L.Add('  end');
    end
    else
    begin
      L.Add('  def self.callback_' + Api + '(inp : LingoFuse::DataHandle) : Nil');
      L.Add('    begin');
      EmitReads(L, F, 'inp');
      L.Add('    rescue ex');
      L.Add('    end');
      L.Add('  end');
    end;
    L.Add('');
  end;
  L.Add('  def self.register_app_apis(fw : LingoFuse::Framework, app : LingoFuse::AppHandle) : Nil');
  for i := 0 to length(Funcs) - 1 do
  begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text;
    if HasReturn(F) then
      L.Add('    fw.register_call(app, ' + CrLit(Api) + ', ' + CrLit(FullDesc(F.Comment)) + ') do |inp, outp| callback_' + Api + '(inp, outp) end')
    else
      L.Add('    fw.register_notify(app, ' + CrLit(Api) + ', ' + CrLit(FullDesc(F.Comment)) + ') do |inp| callback_' + Api + '(inp) end');
  end;
  L.Add('  end');
  L.Add('');
  L.Add('  def self.register_p2p_apis(fw : LingoFuse::Framework) : Nil');
  for i := 0 to length(Funcs) - 1 do
  begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text;
    if HasReturn(F) then
      L.Add('    fw.register_p2p_call(' + CrLit(Api) + ', ' + CrLit(FullDesc(F.Comment)) + ') do |inp, outp| callback_' + Api + '(inp, outp) end')
    else
      L.Add('    fw.register_p2p_notify(' + CrLit(Api) + ', ' + CrLit(FullDesc(F.Comment)) + ') do |inp| callback_' + Api + '(inp) end');
  end;
  L.Add('  end');
  L.Add('');
  L.Add('  def self.create_and_register_app(fw : LingoFuse::Framework) : LingoFuse::AppHandle');
  L.Add('    app = fw.new_app(APP_NAME, APP_DESC)');
  L.Add('    register_app_apis(fw, app)');
  L.Add('    app');
  L.Add('  end');
  L.Add('end');
  Result := L;
  SetLength(Funcs, 0);
end;

procedure EmitCrAsyncCallback(L: TPascalStringList; const N: string; const ApiName: string; const HasRet: boolean);
begin
  L.Add('          fw.register_async(tag) do |status, res|');
  L.Add('            ok = false');
  L.Add('            if status != 0');
  L.Add('              begin');
  L.Add('                if res.read_u8 == 0_u8');
  if HasRet then
  begin
    L.Add('                  res.set_pos(res.pos + 1)');
  end;
  L.Add('                  ok = true');
  L.Add('                end');
  L.Add('              rescue');
  L.Add('              end');
  L.Add('            end');
  L.Add('            @@done = true');
  L.Add('            @@ok = ok');
  L.Add('            res.close');
  L.Add('          end');
end;

function GenerateABICallCrystalCode(Model: TPascal_Func_Model): TPascalStringList;
var
  L: TPascalStringList; Funcs: TArryFunctionStructure;
  i: integer; F: TFunctionStructure; N, Api, ApiName: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model); N := MakeApiName(Model.UnitName).Text;
  L := TPascalStringList.Create;
  L.Add('# Generated by LingoFuse pascal_c_to_abi (Crystal). Do not edit by hand.');
  L.Add('require "./lingofuse"');
  L.Add('module ' + N + 'AbiCall');
  L.Add('  APP_NAME = ' + CrLit(N + '_abi'));
  L.Add('  P2P_NAME = ' + CrLit(N + '_service_test_p2p'));
  L.Add('  @@next_tag = 5000');
  L.Add('  @@done = false');
  L.Add('  @@ok = false');
  L.Add('  def self.reset_async : Nil; @@done = false; @@ok = false; end');
  L.Add('  def self.async_done? : Bool; @@done; end');
  L.Add('  def self.async_ok? : Bool; @@ok; end');
  L.Add('  def self.next_tag : Int32; @@next_tag += 1; @@next_tag; end');
  L.Add('  def self.check_response(res : LingoFuse::DataHandle, api : String) : Nil');
  L.Add('    st = res.read_u8');
  L.Add('    raise "#{api} failed: status=#{st}" if st != 0_u8');
  L.Add('  end');
  L.Add('');
  for i := 0 to length(Funcs) - 1 do
  begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text; ApiName := SnakeName(Api);
    if HasReturn(F) then
    begin
      L.Add('  def self.' + ApiName + '(fw : LingoFuse::Framework, ' + ParamList(F) + ') : ' + RetTypeName(F));
      L.Add('    param = LingoFuse.new_data_handle(' + CrLit(Api) + ')');
      L.Add('    begin');
      EmitWrites(L, F, 'param', '      ');
      L.Add('      param.set_pos(0)');
      L.Add('      res = fw.call(APP_NAME, param, 5000_u64)');
      L.Add('      res.set_pos(0)');
      L.Add('      check_response(res, ' + CrLit(Api) + ')');
      if IsStringType(F.ReturnType) then L.Add('      res_val = res.read_string')
      else if IsBlobType(F.ReturnType) then L.Add('      res_val = res.read_len_bytes(res.read_i64)')
      else L.Add('      res_val = res.read_' + CrCap(F.ReturnType));
      L.Add('      res.close');
      L.Add('      res_val');
      L.Add('    ensure');
      L.Add('      param.close');
      L.Add('    end');
      L.Add('  end');
      L.Add('  def self.' + ApiName + '_uid(fw : LingoFuse::Framework, uid : Bytes, ' + ParamList(F) + ') : ' + RetTypeName(F));
      L.Add('    param = LingoFuse.new_data_handle(' + CrLit(Api) + ')');
      L.Add('    begin');
      EmitWrites(L, F, 'param', '      ');
      L.Add('      param.set_pos(0)');
      L.Add('      res = fw.call_uid(uid, param, 5000_u64)');
      L.Add('      res.set_pos(0)');
      L.Add('      check_response(res, ' + CrLit(Api) + ')');
      if IsStringType(F.ReturnType) then L.Add('      res_val = res.read_string')
      else if IsBlobType(F.ReturnType) then L.Add('      res_val = res.read_len_bytes(res.read_i64)')
      else L.Add('      res_val = res.read_' + CrCap(F.ReturnType));
      L.Add('      res.close; res_val');
      L.Add('    ensure');
      L.Add('      param.close');
      L.Add('    end');
      L.Add('  end');
      L.Add('  def self.' + ApiName + '_p2p(fw : LingoFuse::Framework, p2p_name : String, ' + ParamList(F) + ') : ' + RetTypeName(F));
      L.Add('    param = LingoFuse.new_data_handle(' + CrLit(Api) + ')');
      L.Add('    begin');
      EmitWrites(L, F, 'param', '      ');
      L.Add('      param.set_pos(0)');
      L.Add('      res = fw.call_p2p(p2p_name, param, 5000_u64)');
      L.Add('      res.set_pos(0)');
      L.Add('      check_response(res, ' + CrLit(Api) + ')');
      if IsStringType(F.ReturnType) then L.Add('      res_val = res.read_string')
      else if IsBlobType(F.ReturnType) then L.Add('      res_val = res.read_len_bytes(res.read_i64)')
      else L.Add('      res_val = res.read_' + CrCap(F.ReturnType));
      L.Add('      res.close; res_val');
      L.Add('    ensure');
      L.Add('      param.close');
      L.Add('    end');
      L.Add('  end');
      L.Add('  def self.' + ApiName + '_async(fw : LingoFuse::Framework, ' + ParamList(F) + ') : Int32');
      L.Add('    reset_async');
      L.Add('    param = LingoFuse.new_data_handle(' + CrLit(Api) + ')');
      EmitWrites(L, F, 'param', '    ');
      L.Add('    param.set_pos(0)');
      L.Add('    tag = next_tag');
      EmitCrAsyncCallback(L, N, ApiName, true);
      L.Add('    ok = fw.async_call(APP_NAME, param, tag)');
      L.Add('    param.close');
      L.Add('    ok ? tag : 0');
      L.Add('  end');
      L.Add('  def self.' + ApiName + '_uid_async(fw : LingoFuse::Framework, uid : Bytes, ' + ParamList(F) + ') : Int32');
      L.Add('    reset_async');
      L.Add('    param = LingoFuse.new_data_handle(' + CrLit(Api) + ')');
      EmitWrites(L, F, 'param', '    ');
      L.Add('    param.set_pos(0)');
      L.Add('    tag = next_tag');
      EmitCrAsyncCallback(L, N, ApiName, true);
      L.Add('    ok = fw.async_call_uid(uid, param, tag)');
      L.Add('    param.close');
      L.Add('    ok ? tag : 0');
      L.Add('  end');
      L.Add('  def self.' + ApiName + '_p2p_async(fw : LingoFuse::Framework, p2p_name : String, ' + ParamList(F) + ') : Int32');
      L.Add('    reset_async');
      L.Add('    param = LingoFuse.new_data_handle(' + CrLit(Api) + ')');
      EmitWrites(L, F, 'param', '    ');
      L.Add('    param.set_pos(0)');
      L.Add('    tag = next_tag');
      EmitCrAsyncCallback(L, N, ApiName, true);
      L.Add('    ok = fw.async_call_p2p(p2p_name, param, tag)');
      L.Add('    param.close');
      L.Add('    ok ? tag : 0');
      L.Add('  end');
    end
    else
    begin
      L.Add('  def self.' + ApiName + '(fw : LingoFuse::Framework, ' + ParamList(F) + ') : Nil');
      L.Add('    param = LingoFuse.new_data_handle(' + CrLit(Api) + ')');
      EmitWrites(L, F, 'param', '    ');
      L.Add('    param.set_pos(0); fw.notify(APP_NAME, param); param.close');
      L.Add('  end');
      L.Add('  def self.' + ApiName + '_seqnotify(fw : LingoFuse::Framework, ' + ParamList(F) + ') : Nil');
      L.Add('    param = LingoFuse.new_data_handle(' + CrLit(Api) + ')');
      EmitWrites(L, F, 'param', '    ');
      L.Add('    param.set_pos(0); LibLF.lfx_sequenced_notify(APP_NAME.to_unsafe, param.raw); param.close');
      L.Add('  end');
      L.Add('  def self.' + ApiName + '_uid(fw : LingoFuse::Framework, uid : Bytes, ' + ParamList(F) + ') : Nil');
      L.Add('    param = LingoFuse.new_data_handle(' + CrLit(Api) + ')');
      EmitWrites(L, F, 'param', '    ');
      L.Add('    param.set_pos(0); fw.notify_uid(uid, param); param.close');
      L.Add('  end');
      L.Add('  def self.' + ApiName + '_p2p(fw : LingoFuse::Framework, p2p_name : String, ' + ParamList(F) + ') : Nil');
      L.Add('    param = LingoFuse.new_data_handle(' + CrLit(Api) + ')');
      EmitWrites(L, F, 'param', '    ');
      L.Add('    param.set_pos(0); fw.notify_p2p(p2p_name, param); param.close');
      L.Add('  end');
    end;
    L.Add('');
  end;
  L.Add('end');
  Result := L;
end;

function GenerateABIServiceTestCrystalCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; N: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('# Generated by LingoFuse pascal_c_to_abi (Crystal). Do not edit by hand.');
  L.Add('require "./lingofuse"');
  L.Add('require "./' + N + '_abi_service"');
  L.Add('');
  L.Add('ENDPOINT = "ipc:' + N + '_abi"');
  L.Add('P2P_NAME = "' + N + '_service_test_p2p"');
  L.Add('LingoFuse.set_quiet(true)');
  L.Add('LingoFuse.set_overlap_connection(true)');
  L.Add('LingoFuse.set_option("Wait_Connection_ReadyOk", "0")');
  L.Add('rt = ENV["LF_RUNTIME"]? || "X:/LingoFuse/Binary/LingoFuse64.dll"');
  L.Add('abort("[FATAL] LingoFuse load failed: #{LingoFuse.last_error}") unless LingoFuse.load_runtime(rt)');
  L.Add('LingoFuse.reset_prepare');
  L.Add('abort("[FATAL] prepareService failed") unless LingoFuse.prepare_service(ENDPOINT, ENDPOINT)');
  L.Add('fw = LingoFuse.new_framework');
  L.Add('app = ' + N + 'AbiService.create_and_register_app(fw)');
  L.Add('fw.register_call(app, "LF_TEST_WHOAMI", "whoami helper") do |inp, outp|');
  L.Add('  begin');
  L.Add('    outp.write_u8(0_u8); outp.write_uid(inp.p2p_uid); outp.write_string(inp.p2p_name)');
  L.Add('  rescue ex');
  L.Add('    outp.write_u8(255_u8); outp.write_string(ex.message || "error")');
  L.Add('  end');
  L.Add('end');
  L.Add('fw.register_notify(app, "LF_TEST_ASK_SERVICE_CALL_ME", "ask service call back") do |inp|');
  L.Add('  begin');
  L.Add('    uid = inp.p2p_uid; inp.read_string');
  L.Add('    req = LingoFuse.new_data_handle("LF_TEST_REPORT_SERVICE_IDENTITY")');
  L.Add('    req.write_string("service initiates call"); req.set_pos(0)');
  L.Add('    fw.async_call_uid(uid, req, 900001); req.close');
  L.Add('  rescue ex');
  L.Add('    STDERR.puts "[SERVICE] ask_call_me: #{ex.message}"');
  L.Add('  end');
  L.Add('end');
  L.Add('fw.register_call(app, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity") do |inp, outp|');
  L.Add('  outp.write_u8(0_u8); outp.write_string("identity received")');
  L.Add('end');
  L.Add('LingoFuse.set_p2p_name(P2P_NAME)');
  L.Add(N + 'AbiService.register_p2p_apis(fw)');
  L.Add('fw.register_p2p_call("LF_TEST_WHOAMI", "whoami helper") do |inp, outp|');
  L.Add('  begin');
  L.Add('    outp.write_u8(0_u8); outp.write_uid(inp.p2p_uid); outp.write_string(inp.p2p_name)');
  L.Add('  rescue ex');
  L.Add('    outp.write_u8(255_u8); outp.write_string(ex.message || "error")');
  L.Add('  end');
  L.Add('end');
  L.Add('fw.register_p2p_notify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service call back") do |inp|');
  L.Add('  begin');
  L.Add('    uid = inp.p2p_uid; inp.read_string');
  L.Add('    req = LingoFuse.new_data_handle("LF_TEST_REPORT_SERVICE_IDENTITY")');
  L.Add('    req.write_string("service initiates call"); req.set_pos(0)');
  L.Add('    fw.async_call_uid(uid, req, 900001); req.close');
  L.Add('  rescue ex');
  L.Add('    STDERR.puts "[SERVICE] ask_call_me: #{ex.message}"');
  L.Add('  end');
  L.Add('end');
  L.Add('abort("[FATAL] prepareClient failed") unless LingoFuse.prepare_client(ENDPOINT, app)');
  L.Add('abort("[FATAL] prepareDone failed") unless LingoFuse.prepare_done');
  L.Add('puts "[OK] Service ready on #{ENDPOINT}"');
  L.Add('sec = (ENV["LF_TEST_SECONDS"]? || "20").to_i32');
  L.Add('end_ms = LingoFuse.now_ms + sec.to_i64 * 1000');
  L.Add('while LingoFuse.now_ms < end_ms');
  L.Add('  fw.pump_once(50)');
  L.Add('end');
  L.Add('app.close; LingoFuse.shutdown');
  L.Add('puts "[OK] Shutdown complete"');
  Result := L;
end;

function GenerateABICallTestCrystalCode(Model: TPascal_Func_Model): TPascalStringList;
var
  L: TPascalStringList; Funcs: TArryFunctionStructure;
  i: integer; F: TFunctionStructure; N, Api, ApiName, Args: string;
  HasRet: boolean;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model); N := MakeApiName(Model.UnitName).Text;
  L := TPascalStringList.Create;
  L.Add('# Generated by LingoFuse pascal_c_to_abi (Crystal). Do not edit by hand.');
  L.Add('require "./lingofuse"');
  L.Add('require "./' + N + '_abi_call"');
  L.Add('');
  L.Add('ENDPOINT = "ipc:' + N + '_abi"');
  L.Add('P2P_NAME = "' + N + '_service_test_p2p"');
  L.Add('class TestState');
  L.Add('  @@passed = 0');
  L.Add('  @@failed = 0');
  L.Add('  @@skipped = 0');
  L.Add('  def self.passed; @@passed; end');
  L.Add('  def self.passed=(v); @@passed = v; end');
  L.Add('  def self.failed; @@failed; end');
  L.Add('  def self.failed=(v); @@failed = v; end');
  L.Add('  @@service_uid = Bytes.empty');
  L.Add('  def self.service_uid; @@service_uid; end');
  L.Add('  def self.service_uid=(v); @@service_uid = v; end');
  L.Add('  def self.skipped; @@skipped; end');
  L.Add('  def self.skipped=(v); @@skipped = v; end');
  L.Add('end');
  L.Add('def report_pass(label : String); TestState.passed += 1; puts "[PASS] #{label}"; end');
  L.Add('def report_fail(label : String, msg : String); TestState.failed += 1; STDERR.puts "[FAIL] #{label} -- #{msg}"; end');
  L.Add('def report_skip(label : String, msg : String); TestState.skipped += 1; puts "[SKIP] #{label} -- #{msg}"; end');
  L.Add('def wait_async(fw : LingoFuse::Framework, label : String) : Nil');
  L.Add('  end_ms = LingoFuse.now_ms + 6000_i64');
  L.Add('  while !' + N + 'AbiCall.async_done? && LingoFuse.now_ms < end_ms');
  L.Add('    fw.pump_once(20)');
  L.Add('  end');
  L.Add('  if ' + N + 'AbiCall.async_done? && ' + N + 'AbiCall.async_ok?');
  L.Add('    report_pass(label)');
  L.Add('  elsif ' + N + 'AbiCall.async_done?');
  L.Add('    report_fail(label, "async callback not ok")');
  L.Add('  else');
  L.Add('    report_fail(label, "timeout")');
  L.Add('  end');
  L.Add('end');
  L.Add('LingoFuse.set_quiet(true)');
  L.Add('LingoFuse.set_overlap_connection(true)');
  L.Add('LingoFuse.set_option("Wait_Connection_ReadyOk", "0")');
  L.Add('rt = ENV["LF_RUNTIME"]? || "X:/LingoFuse/Binary/LingoFuse64.dll"');
  L.Add('abort("[FATAL] LingoFuse load failed: #{LingoFuse.last_error}") unless LingoFuse.load_runtime(rt)');
  L.Add('LingoFuse.reset_prepare');
  L.Add('abort("[FATAL] prepareService failed") unless LingoFuse.prepare_service(ENDPOINT, ENDPOINT)');
  L.Add('fw = LingoFuse.new_framework');
  L.Add('client = fw.new_app("LF_TEST_CLIENT_SELF", "client test app")');
  L.Add('fw.register_call(client, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity") do |inp, outp|');
  L.Add('  TestState.service_uid = inp.p2p_uid');
  L.Add('  inp.read_string; outp.write_u8(0_u8); outp.write_string("identity received")');
  L.Add('end');
  L.Add('abort("[FATAL] prepareClient failed") unless LingoFuse.prepare_client(ENDPOINT, client)');
  L.Add('abort("[FATAL] prepareDone failed") unless LingoFuse.prepare_done');
  L.Add('puts "[READY] Client online"');
  L.Add('begin');
  L.Add('  p = LingoFuse.new_data_handle("LF_TEST_WHOAMI")');
  L.Add('  r = fw.call("' + N + '_abi", p, 5000_u64); p.close; r.set_pos(0)');
  L.Add('  st = r.read_u8');
  L.Add('  if st == 0_u8');
  L.Add('    puts "[OK] service app visible; whoami reachable"');
  L.Add('  else');
  L.Add('    STDERR.puts "[WARN] whoami failed status=#{st}"');
  L.Add('  end');
  L.Add('  r.close');
  L.Add('rescue ex');
  L.Add('  STDERR.puts "[WARN] service probe failed: #{ex.message}"');
  L.Add('end');
  L.Add('begin');
  L.Add('  req = LingoFuse.new_data_handle("LF_TEST_ASK_SERVICE_CALL_ME")');
  L.Add('  req.write_string("please identify"); req.set_pos(0)');
  L.Add('  fw.notify("' + N + '_abi", req); req.close');
  L.Add('  end_ms = LingoFuse.now_ms + 5000_i64');
  L.Add('  while TestState.service_uid.size != 32 && LingoFuse.now_ms < end_ms');
  L.Add('    fw.pump_once(20)');
  L.Add('  end');
  L.Add('rescue ex');
  L.Add('  STDERR.puts "[WARN] uid probe failed: #{ex.message}"');
  L.Add('end');
  L.Add('uid = TestState.service_uid');
  L.Add('puts "[OK] service callback probe; UID captured" if uid.size == 32');
  L.Add('');
  for i := 0 to length(Funcs) - 1 do
  begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text; ApiName := SnakeName(Api);
    Args := SampleArgs(F); HasRet := HasReturn(F);
    L.Add('begin');
    if HasRet then
      L.Add('  v = ' + N + 'AbiCall.' + ApiName + '(fw, ' + Args + '); report_pass "' + Api + '(app)"')
    else
      L.Add('  ' + N + 'AbiCall.' + ApiName + '(fw, ' + Args + '); report_pass "' + Api + '(app)"');
    L.Add('rescue ex');
    L.Add('  report_fail("' + Api + '(app)", ex.message || "error")');
    L.Add('end');
    if not HasRet then
    begin
      L.Add('begin');
      L.Add('  ' + N + 'AbiCall.' + ApiName + '_seqnotify(fw, ' + Args + '); report_pass "' + Api + '(app_seqnotify)"');
      L.Add('rescue ex');
      L.Add('  report_fail("' + Api + '(app_seqnotify)", ex.message || "error")');
      L.Add('end');
    end;
    L.Add('if uid.size == 32');
    L.Add('  begin');
    if HasRet then L.Add('    v = ' + N + 'AbiCall.' + ApiName + '_uid(fw, uid, ' + Args + '); report_pass "' + Api + '(uid)"')
    else L.Add('    ' + N + 'AbiCall.' + ApiName + '_uid(fw, uid, ' + Args + '); report_pass "' + Api + '(uid)"');
    L.Add('  rescue ex');
    L.Add('    report_fail("' + Api + '(uid)", ex.message || "error")');
    L.Add('  end');
    L.Add('else');
    L.Add('  report_skip("' + Api + '(uid)", "no service UID")');
    L.Add('end');
    if HasRet then
      L.Add('begin; v = ' + N + 'AbiCall.' + ApiName + '_p2p(fw, P2P_NAME, ' + Args + '); report_pass "' + Api + '(p2pname)"; rescue ex; report_fail("' + Api + '(p2pname)", ex.message || "error"); end')
    else
      L.Add('begin; ' + N + 'AbiCall.' + ApiName + '_p2p(fw, P2P_NAME, ' + Args + '); report_pass "' + Api + '(p2pname)"; rescue ex; report_fail("' + Api + '(p2pname)", ex.message || "error"); end');
    if HasRet then
    begin
      L.Add('tag = ' + N + 'AbiCall.' + ApiName + '_async(fw, ' + Args + ')');
      L.Add('if tag > 0; wait_async(fw, "' + Api + '(app_async)"); else report_fail "' + Api + '(app_async)", "dispatch rejected"; end');
      L.Add('if uid.size == 32');
      L.Add('  tag = ' + N + 'AbiCall.' + ApiName + '_uid_async(fw, uid, ' + Args + ')');
      L.Add('  if tag > 0; wait_async(fw, "' + Api + '(uid_async)"); else report_fail "' + Api + '(uid_async)", "dispatch rejected"; end');
      L.Add('else');
      L.Add('  report_skip("' + Api + '(uid_async)", "no service UID")');
      L.Add('end');
      L.Add('tag = ' + N + 'AbiCall.' + ApiName + '_p2p_async(fw, P2P_NAME, ' + Args + ')');
      L.Add('if tag > 0; wait_async(fw, "' + Api + '(p2pname_async)"); else report_fail "' + Api + '(p2pname_async)", "dispatch rejected"; end');
    end;
    L.Add('');
  end;
  L.Add('LingoFuse.sleep_ms(300)');
  L.Add('puts "Passed: #{TestState.passed}, Failed: #{TestState.failed}, Skipped: #{TestState.skipped}"');
  L.Add('client.close; LingoFuse.shutdown');
  L.Add('if TestState.failed == 0; puts "[OK] Client test complete"; exit 0; else STDERR.puts "[FAIL] Client test failed"; exit 1; end');
  Result := L;
end;

function GenerateABITestSetupCrystal(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; N: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('# setup_crystal_tests.ps1 -- generated by LingoFuse pascal_c_to_abi (Crystal)');
  L.Add('$ErrorActionPreference = "Stop"');
  L.Add('$dir = Split-Path -Parent $MyInvocation.MyCommand.Path');
  L.Add('$crystal = if ($env:LF_CRYSTAL) { $env:LF_CRYSTAL } else { "D:\\Temp\\lf\\toolchains\\crystal\\crystal.exe" }');
  L.Add('$env:LF_RUNTIME = if ($env:LF_RUNTIME) { $env:LF_RUNTIME } else { "X:/LingoFuse/Binary/LingoFuse64.dll" }');
  L.Add('$env:CRYSTAL_LIBRARY_PATH = "D:\\Temp\\lf\\crystal\\build;$((Split-Path -Parent $crystal))\\lib"');
  L.Add('Write-Host "Build: $crystal build $dir\\' + N + '_abi_service_test.cr -o $dir\\' + N + '_abi_service_test.exe"');
  L.Add('Write-Host "Build: $crystal build $dir\\' + N + '_abi_call_test.cr -o $dir\\' + N + '_abi_call_test.exe"');
  Result := L;
end;

initialization
  RegisterGenerator('crystal', 'xxx_abi_service.cr', gkService, 'Crystal ABI service implementation', @GenerateABIServiceCrystalCode);
  RegisterGenerator('crystal', 'xxx_abi_call.cr', gkCall, 'Crystal ABI call implementation', @GenerateABICallCrystalCode);
  RegisterGenerator('crystal', 'xxx_abi_service_test.cr', gkTest, 'Crystal ABI service test', @GenerateABIServiceTestCrystalCode);
  RegisterGenerator('crystal', 'xxx_abi_call_test.cr', gkTest, 'Crystal ABI call test', @GenerateABICallTestCrystalCode);
  RegisterGenerator('crystal', 'setup_crystal_tests.ps1', gkScript, 'Crystal ABI test setup', @GenerateABITestSetupCrystal);
end.