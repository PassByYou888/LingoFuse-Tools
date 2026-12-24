unit cangjie_abi_generator_tool;

{$mode delphi}{$H+}

interface

uses
  SysUtils, Classes, Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Status, Z.UnicodeMixedLib,
  Z.ListEngine, Z.Pascal_Func_Model, Z.Parsing, code_decl_to_abi_registry;

function GenerateABIServiceCangjieCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallCangjieCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABIServiceTestCangjieCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestCangjieCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABITestSetupCangjie(Model: TPascal_Func_Model): TPascalStringList;

implementation

type TArryFunctionStructure = array of TFunctionStructure;

function IsStringType(const T: TP_String): boolean;
begin Result := T.Same('string') or T.Same('ansistring') or T.Same('unicodestring') or T.Same('tpascalstring') or T.Same('tupascalstring') or T.Same('tp_string') or T.Same('pchar') or T.Same('pansichar') or T.Same('pwidechar'); end;
function IsBlobType(const T: TP_String): boolean;
begin Result := T.Same('tbytes') or T.Same('array of byte') or T.Same('cbytes'); end;
function IsFloatType(const T: TP_String): boolean;
begin Result := T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single'); end;
function IsSupportedType(const T: TP_String): boolean;
begin Result := T.Same('integer') or T.Same('longint') or T.Same('int64') or T.Same('cardinal') or T.Same('dword') or T.Same('longword') or T.Same('word') or T.Same('smallint') or T.Same('shortint') or T.Same('int8') or T.Same('byte') or T.Same('uint64') or T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single') or IsStringType(T) or IsBlobType(T); end;

function CjType(const T: TP_String): string;
begin
  if T.Same('int64') or T.Same('integer') then Result := 'Int64'
  else if T.Same('uint64') then Result := 'UInt64'
  else if T.Same('single') then Result := 'Float32'
  else if IsFloatType(T) then Result := 'Float64'
  else if IsStringType(T) then Result := 'String'
  else if IsBlobType(T) then Result := 'Array<UInt8>'
  else Result := 'Int32';
end;
function CjCap(const T: TP_String): string;
begin
  if T.Same('int64') or T.Same('integer') then Result := 'i64'
  else if T.Same('uint64') then Result := 'u64'
  else if T.Same('uint32') or T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'u32'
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
begin T := S.Text; Result := ''; for i := 1 to length(T) do if T[i] in ['a'..'z','A'..'Z','0'..'9','_'] then Result := Result + T[i]; if Result.Len = 0 then Result := 'SampleModel'; end;
function LowerFirst(const S: TP_String): string;
begin Result := S.Text; if Result <> '' then Result[1] := LowerCase(Result[1]); end;
function CjLit(const S: TP_String): string;
var T: string;
begin T := StringReplace(S.Text, '\', '\\', [rfReplaceAll]); T := StringReplace(T, '"', '\"', [rfReplaceAll]); T := StringReplace(T, #13, '\r', [rfReplaceAll]); T := StringReplace(T, #10, '\n', [rfReplaceAll]); Result := '"' + T + '"'; end;
function FullDesc(const Comment: TP_String): TP_String;
var T: string; p: integer;
begin T := Comment.Text; p := Pos('//', T); if p > 0 then T := Copy(T,1,p-1); T := Trim(T); if T = '' then T := 'LingoFuse ABI API'; Result := T; end;
function CollectFuncs(Model: TPascal_Func_Model): TArryFunctionStructure;
var i, j: integer; f: TFunctionStructure; ok: boolean;
begin SetLength(Result, 0); if Model = nil then Exit; for i := 0 to Model.Funcs.Count - 1 do begin f := Model.Funcs[i]; ok := True; for j := 0 to High(f.Params) do if not IsSupportedType(f.Params[j].PascalType) then begin ok := False; Break; end; if ok and f.IsFunction and not IsSupportedType(f.ReturnType) then ok := False; if ok and (f.Name.Len = 0) then ok := False; if ok then begin SetLength(Result, Length(Result)+1); Result[High(Result)] := f; end; end; end;
function HasReturn(const F: TFunctionStructure): boolean;
begin Result := F.IsFunction and (F.ReturnType.Len > 0); end;
function ParamDecl(const F: TFunctionStructure): string;
var i: integer;
begin Result := 'fw: Framework'; for i := 0 to High(F.Params) do Result := Result + ', p' + IntToStr(i+1) + ': ' + CjType(F.Params[i].PascalType); end;
function ArgPass(const F: TFunctionStructure): string;
var i: integer;
begin Result := ''; for i := 0 to High(F.Params) do Result := Result + ', p' + IntToStr(i+1); end;
function SampleArgs(const F: TFunctionStructure): string;
var i: integer;
begin Result := ''; for i := 0 to High(F.Params) do begin if IsStringType(F.Params[i].PascalType) then Result := Result + ', "str' + IntToStr(i+1) + '"' else if IsFloatType(F.Params[i].PascalType) then Result := Result + ', 1.5' else Result := Result + ', ' + IntToStr(i+1); end; end;
procedure EmitWrites(L: TPascalStringList; const F: TFunctionStructure; const H: string);
var i: integer;
begin for i := 0 to High(F.Params) do L.Add('    ' + H + '.write_' + CjCap(F.Params[i].PascalType) + '(p' + IntToStr(i+1) + ')'); end;
procedure EmitReadsDiscard(L: TPascalStringList; const F: TFunctionStructure; const H: string);
var i: integer;
begin for i := 0 to High(F.Params) do L.Add('    let _v' + IntToStr(i+1) + ' = ' + H + '.read_' + CjCap(F.Params[i].PascalType) + '()'); end;

function GenerateABIServiceCangjieCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; Funcs: TArryFunctionStructure; i: integer; F: TFunctionStructure; N, Api: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model); N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('// Generated by LingoFuse pascal_c_to_abi (Cangjie).'); L.Add('let LF_APP_NAME = ' + CjLit(N + '_abi')); L.Add('let LF_APP_DESC = ' + CjLit('ABI service for ' + N)); L.Add('');
  for i := 0 to length(Funcs) - 1 do begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text;
    if HasReturn(F) then begin
      L.Add('func cb_' + string(Api) + '(inp: DataHandle, outp: DataHandle): Unit {'); EmitReadsDiscard(L, F, 'inp'); L.Add('    outp.write_u8(0u8)');
      if IsStringType(F.ReturnType) then L.Add('    outp.write_string("")') else if IsBlobType(F.ReturnType) then L.Add('    outp.write_u8(0u8)') else if IsFloatType(F.ReturnType) then L.Add('    outp.write_' + CjCap(F.ReturnType) + '(0.0)') else L.Add('    outp.write_' + CjCap(F.ReturnType) + '(0)'); L.Add('}'); L.Add('');
    end else begin
      L.Add('func cb_' + string(Api) + '(inp: DataHandle): Unit {'); EmitReadsDiscard(L, F, 'inp'); L.Add('}'); L.Add('');
    end;
  end;
  L.Add('func register_app_apis(fw: Framework, app: AppHandle): Unit {');
  for i := 0 to length(Funcs) - 1 do begin F := Funcs[i]; Api := MakeApiName(F.Name).Text;
    if HasReturn(F) then L.Add('    fw.register_call(app, ' + CjLit(Api) + ', ' + CjLit(FullDesc(F.Comment)) + ', {inp: DataHandle, outp: DataHandle => cb_' + string(Api) + '(inp, outp)})')
    else L.Add('    fw.register_notify(app, ' + CjLit(Api) + ', ' + CjLit(FullDesc(F.Comment)) + ', {inp: DataHandle => cb_' + string(Api) + '(inp)})');
  end;
  L.Add('}'); L.Add('');
  L.Add('func register_p2p_apis(fw: Framework): Unit {');
  for i := 0 to length(Funcs) - 1 do begin F := Funcs[i]; Api := MakeApiName(F.Name).Text;
    if HasReturn(F) then L.Add('    fw.register_p2p_call(' + CjLit(Api) + ', ' + CjLit(FullDesc(F.Comment)) + ', {inp: DataHandle, outp: DataHandle => cb_' + string(Api) + '(inp, outp)})')
    else L.Add('    fw.register_p2p_notify(' + CjLit(Api) + ', ' + CjLit(FullDesc(F.Comment)) + ', {inp: DataHandle => cb_' + string(Api) + '(inp)})');
  end;
  L.Add('}');
  Result := L;
end;

function GenerateABICallCangjieCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; Funcs: TArryFunctionStructure; i: integer; F: TFunctionStructure; N, Api, Low: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model); N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('// Generated by LingoFuse pascal_c_to_abi (Cangjie).'); L.Add('let LF_TARGET_APP = ' + CjLit(N + '_abi')); L.Add('let LF_P2P_NAME = ' + CjLit(N + '_service_test_p2p')); L.Add('');
  for i := 0 to length(Funcs) - 1 do begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text; Low := LowerFirst(Api);
    if HasReturn(F) then begin
      L.Add('func ' + Low + '(' + ParamDecl(F) + '): ' + CjType(F.ReturnType) + ' {'); L.Add('    let h = LingoFuse.new_data_handle(' + CjLit(Api) + ')'); EmitWrites(L, F, 'h'); L.Add('    h.set_pos(0)'); L.Add('    let r = fw.call(LF_TARGET_APP, h, 5000)'); L.Add('    h.close()'); L.Add('    r.set_pos(0)'); L.Add('    let st = r.read_u8()'); L.Add('    if (st != 0u8) { throw Exception("' + Api + ' failed") }'); L.Add('    let v = r.read_' + CjCap(F.ReturnType) + '()'); L.Add('    r.close()'); L.Add('    return v'); L.Add('}'); L.Add('');
      L.Add('func ' + Low + 'Uid(' + ParamDecl(F) + ', uid: Array<UInt8>): ' + CjType(F.ReturnType) + ' {'); L.Add('    let h = LingoFuse.new_data_handle(' + CjLit(Api) + ')'); EmitWrites(L, F, 'h'); L.Add('    h.set_pos(0)'); L.Add('    let r = fw.call_uid(uid, h, 5000)'); L.Add('    h.close()'); L.Add('    r.set_pos(0)'); L.Add('    let st = r.read_u8()'); L.Add('    if (st != 0u8) { throw Exception("' + Api + ' uid failed") }'); L.Add('    let v = r.read_' + CjCap(F.ReturnType) + '()'); L.Add('    r.close()'); L.Add('    return v'); L.Add('}'); L.Add('');
      L.Add('func ' + Low + 'P2p(' + ParamDecl(F) + ', name: String): ' + CjType(F.ReturnType) + ' {'); L.Add('    let h = LingoFuse.new_data_handle(' + CjLit(Api) + ')'); EmitWrites(L, F, 'h'); L.Add('    h.set_pos(0)'); L.Add('    let r = fw.call_p2p(name, h, 5000)'); L.Add('    h.close()'); L.Add('    r.set_pos(0)'); L.Add('    let st = r.read_u8()'); L.Add('    if (st != 0u8) { throw Exception("' + Api + ' p2p failed") }'); L.Add('    let v = r.read_' + CjCap(F.ReturnType) + '()'); L.Add('    r.close()'); L.Add('    return v'); L.Add('}'); L.Add('');
      L.Add('func ' + Low + 'Async(' + ParamDecl(F) + ', tag: Int32, done: (Bool) -> Unit): Bool {'); L.Add('    let h = LingoFuse.new_data_handle(' + CjLit(Api) + ')'); EmitWrites(L, F, 'h'); L.Add('    h.set_pos(0)'); L.Add('    fw.register_async(tag, {st: Int32, res: DataHandle => res.set_pos(0); let ok = if (st != 0) { res.read_u8() == 0u8 } else { false }; done(ok)})'); L.Add('    let ok = fw.async_call(LF_TARGET_APP, h, tag)'); L.Add('    h.close()'); L.Add('    return ok'); L.Add('}'); L.Add('');
      L.Add('func ' + Low + 'UidAsync(' + ParamDecl(F) + ', uid: Array<UInt8>, tag: Int32, done: (Bool) -> Unit): Bool {'); L.Add('    let h = LingoFuse.new_data_handle(' + CjLit(Api) + ')'); EmitWrites(L, F, 'h'); L.Add('    h.set_pos(0)'); L.Add('    fw.register_async(tag, {st: Int32, res: DataHandle => res.set_pos(0); let ok = if (st != 0) { res.read_u8() == 0u8 } else { false }; done(ok)})'); L.Add('    let ok = fw.async_call_uid(uid, h, tag)'); L.Add('    h.close()'); L.Add('    return ok'); L.Add('}'); L.Add('');
      L.Add('func ' + Low + 'P2pAsync(' + ParamDecl(F) + ', name: String, tag: Int32, done: (Bool) -> Unit): Bool {'); L.Add('    let h = LingoFuse.new_data_handle(' + CjLit(Api) + ')'); EmitWrites(L, F, 'h'); L.Add('    h.set_pos(0)'); L.Add('    fw.register_async(tag, {st: Int32, res: DataHandle => res.set_pos(0); let ok = if (st != 0) { res.read_u8() == 0u8 } else { false }; done(ok)})'); L.Add('    let ok = fw.async_call_p2p(name, h, tag)'); L.Add('    h.close()'); L.Add('    return ok'); L.Add('}'); L.Add('');
    end else begin
      L.Add('func ' + Low + '(' + ParamDecl(F) + '): Unit {'); L.Add('    let h = LingoFuse.new_data_handle(' + CjLit(Api) + ')'); EmitWrites(L, F, 'h'); L.Add('    h.set_pos(0)'); L.Add('    fw.notify(LF_TARGET_APP, h)'); L.Add('    h.close()'); L.Add('}'); L.Add('');
      L.Add('func ' + Low + 'Uid(' + ParamDecl(F) + ', uid: Array<UInt8>): Unit {'); L.Add('    let h = LingoFuse.new_data_handle(' + CjLit(Api) + ')'); EmitWrites(L, F, 'h'); L.Add('    h.set_pos(0)'); L.Add('    fw.notify_uid(uid, h)'); L.Add('    h.close()'); L.Add('}'); L.Add('');
      L.Add('func ' + Low + 'P2p(' + ParamDecl(F) + ', name: String): Unit {'); L.Add('    let h = LingoFuse.new_data_handle(' + CjLit(Api) + ')'); EmitWrites(L, F, 'h'); L.Add('    h.set_pos(0)'); L.Add('    fw.notify_p2p(name, h)'); L.Add('    h.close()'); L.Add('}'); L.Add('');
    end;
  end;
  Result := L;
end;

function GenerateABIServiceTestCangjieCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; N: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('// Generated service test (Cangjie)'); L.Add('let LF_EP = ' + CjLit('ipc:' + N + '_abi')); L.Add('let LF_P2P = ' + CjLit(N + '_service_test_p2p')); L.Add('var g_svc_uid: Array<UInt8> = Array<UInt8>(32, repeat: 0u8); var g_fw: Framework = Framework()'); L.Add('');
  L.Add('func svc_whoami(inp: DataHandle, outp: DataHandle): Unit {'); L.Add('    outp.write_u8(0u8); outp.write_uid(inp.p2p_uid()); outp.write_string(inp.p2p_name())'); L.Add('}');
  L.Add('func svc_ask(inp: DataHandle): Unit {'); L.Add('    let u = inp.p2p_uid()'); L.Add('    let _s = inp.read_string()'); L.Add('    let req = LingoFuse.new_data_handle("LF_TEST_REPORT_SERVICE_IDENTITY")'); L.Add('    req.write_string("service initiates call"); req.set_pos(0)'); L.Add('    let fw = g_fw'); L.Add('    fw.async_call_uid(u, req, 900001)'); L.Add('    req.close()'); L.Add('}');
  L.Add('func svc_report(inp: DataHandle, outp: DataHandle): Unit {'); L.Add('    g_svc_uid = inp.p2p_uid(); outp.write_u8(0u8); outp.write_string("identity received")'); L.Add('}'); L.Add('');
  L.Add('main(): Int64 {'); L.Add('    if (!LingoFuse.load_runtime("X:/LingoFuse/Binary/LingoFuse64.dll")) { println("[FATAL] load"); return 1 }'); L.Add('    LingoFuse.set_quiet(true)'); L.Add('    LingoFuse.set_overlap_connection(true)'); L.Add('    LingoFuse.set_option("Wait_Connection_ReadyOk", "0")'); L.Add('    LingoFuse.reset_prepare()'); L.Add('    if (LingoFuse.prepare_service(LF_EP, LF_EP) <= 0) { println("[FATAL] prepareService"); return 1 }'); L.Add('    let fw = g_fw'); L.Add('    let app = fw.new_app(LF_APP_NAME, LF_APP_DESC)'); L.Add('    register_app_apis(fw, app)'); L.Add('    fw.register_call(app, "LF_TEST_WHOAMI", "whoami", {inp: DataHandle, outp: DataHandle => svc_whoami(inp, outp)})'); L.Add('    fw.register_notify(app, "LF_TEST_ASK_SERVICE_CALL_ME", "ask", {inp: DataHandle => svc_ask(inp)})'); L.Add('    fw.register_call(app, "LF_TEST_REPORT_SERVICE_IDENTITY", "report", {inp: DataHandle, outp: DataHandle => svc_report(inp, outp)})'); L.Add('    register_p2p_apis(fw)'); L.Add('    fw.register_p2p_call("LF_TEST_WHOAMI", "whoami", {inp: DataHandle, outp: DataHandle => svc_whoami(inp, outp)})'); L.Add('    fw.register_p2p_notify("LF_TEST_ASK_SERVICE_CALL_ME", "ask", {inp: DataHandle => svc_ask(inp)})'); L.Add('    LingoFuse.set_p2p_name(LF_P2P)'); L.Add('    if (LingoFuse.prepare_client(LF_EP, app) <= 0) { println("[FATAL] prepareClient"); return 1 }'); L.Add('    if (LingoFuse.prepare_done() <= 0) { println("[FATAL] prepareDone"); return 1 }'); L.Add('    println("[OK] Service ready")'); L.Add('    var left = 1000; while (left > 0) { fw.pump_once(20); left = left - 1 }'); L.Add('    LingoFuse.shutdown(); println("[OK] Shutdown complete"); return 0'); L.Add('}');
  Result := L;
end;

function GenerateABICallTestCangjieCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; Funcs: TArryFunctionStructure; i, tag: integer; F: TFunctionStructure; N, Api, Low, Args: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model); N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('// Generated call test (Cangjie)'); L.Add('let LF_EP = ' + CjLit('ipc:' + N + '_abi')); L.Add('var g_pass = 0; var g_fail = 0; var g_done = false; var g_ok = false; var g_n = 300; var g_uid: Array<UInt8> = Array<UInt8>(32, repeat: 0u8); var g_fw2: Framework = Framework()'); L.Add('func ok(name: String): Unit { g_pass = g_pass + 1; println("[PASS] " + name) }'); L.Add('func bad(name: String): Unit { g_fail = g_fail + 1; println("[FAIL] " + name) }'); L.Add('func wait_async(fw: Framework): Unit { g_done = false; g_ok = false; var n = 300; while (!g_done && n > 0) { fw.pump_once(20); n = n - 1 } }'); L.Add('func mark(st: Int32, res: DataHandle, okFlag: Bool): Unit { g_ok = okFlag; g_done = true }'); L.Add('func uid_ok(u: Array<UInt8>): Bool { for (i in 0..32) { if (u[i] != 0u8) { return true } }; return false }'); L.Add('func wait_probe(fw: Framework): Array<UInt8> { g_uid = Array<UInt8>(32, repeat: 0u8); var n = 400; while (!uid_ok(g_uid) && n > 0) { if (n % 50 == 0) { let req = LingoFuse.new_data_handle("LF_TEST_ASK_SERVICE_CALL_ME"); req.write_string("please identify"); req.set_pos(0); fw.notify(LF_TARGET_APP, req); req.close() }; fw.pump_once(20); n = n - 1 }; return g_uid }'); L.Add('');
  L.Add('main(): Int64 {'); L.Add('    if (!LingoFuse.load_runtime("X:/LingoFuse/Binary/LingoFuse64.dll")) { println("[FATAL] load"); return 1 }'); L.Add('    LingoFuse.set_quiet(true); LingoFuse.set_overlap_connection(true); LingoFuse.set_option("Wait_Connection_ReadyOk", "0"); LingoFuse.reset_prepare()'); L.Add('    let fw = g_fw2; let client = fw.new_app("LF_TEST_CLIENT_SELF", "client test app")'); L.Add('    fw.register_call(client, "LF_TEST_REPORT_SERVICE_IDENTITY", "report", {inp: DataHandle, outp: DataHandle => g_uid = inp.p2p_uid(); outp.write_u8(0u8); outp.write_string("identity received")})'); L.Add('    if (LingoFuse.prepare_client(LF_EP, client) <= 0) { println("[FATAL] prepareClient"); return 1 }'); L.Add('    if (LingoFuse.prepare_done() <= 0) { println("[FATAL] prepareDone"); return 1 }');
  for i := 0 to length(Funcs) - 1 do begin F := Funcs[i]; Api := MakeApiName(F.Name).Text; Low := LowerFirst(Api); Args := SampleArgs(F);
    if HasReturn(F) then begin
      L.Add('    try { ' + Low + '(fw' + Args + '); ok("' + Api + '(app)") } catch (e: Exception) { bad("' + Api + '(app)") }'); L.Add('    g_uid = wait_probe(fw);'); L.Add('    if (uid_ok(g_uid)) { ok("' + Api + '(probe)") }');
      L.Add('    try { ' + Low + 'Uid(fw' + Args + ', g_uid); ok("' + Api + '(uid)") } catch (e: Exception) { bad("' + Api + '(uid)") }');
      L.Add('    try { ' + Low + 'P2p(fw' + Args + ', LF_P2P_NAME); ok("' + Api + '(p2p)") } catch (e: Exception) { bad("' + Api + '(p2p)") }');
      L.Add('    g_done = false; g_ok = false; ' + Low + 'Async(fw' + Args + ', 100, {v: Bool => g_done = true; g_ok = v}); g_n = 300; while (!g_done && g_n > 0) { fw.pump_once(20); g_n = g_n - 1 }; if (g_done && g_ok) { ok("' + Api + '(app_async)") } else { bad("' + Api + '(app_async)") }');
      L.Add('    g_done = false; g_ok = false; ' + Low + 'UidAsync(fw' + Args + ', g_uid, 110, {v: Bool => g_done = true; g_ok = v}); g_n = 300; while (!g_done && g_n > 0) { fw.pump_once(20); g_n = g_n - 1 }; if (g_done && g_ok) { ok("' + Api + '(uid_async)") } else { bad("' + Api + '(uid_async)") }');
      L.Add('    g_done = false; g_ok = false; ' + Low + 'P2pAsync(fw' + Args + ', LF_P2P_NAME, 120, {v: Bool => g_done = true; g_ok = v}); g_n = 300; while (!g_done && g_n > 0) { fw.pump_once(20); g_n = g_n - 1 }; if (g_done && g_ok) { ok("' + Api + '(p2p_async)") } else { bad("' + Api + '(p2p_async)") }');
    end else begin
      L.Add('    try { ' + Low + '(fw' + Args + ') } catch (e: Exception) { bad("' + Api + '(app)") }'); L.Add('    try { ' + Low + 'Uid(fw' + Args + ', g_uid) } catch (e: Exception) { bad("' + Api + '(uid)") }'); L.Add('    try { ' + Low + 'P2p(fw' + Args + ', LF_P2P_NAME) } catch (e: Exception) { bad("' + Api + '(p2p)") }');
    end;
  end;
  L.Add('    println("Passed: " + g_pass.toString() + ", Failed: " + g_fail.toString()); LingoFuse.shutdown(); if (g_fail == 0) { println("[OK] Client test complete"); return 0 } else { println("[FAIL] Client test failed"); return 1 }'); L.Add('}');
  Result := L;
end;

function GenerateABITestSetupCangjie(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; N: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('# setup_cangjie_tests.ps1 -- generated by LingoFuse pascal_c_to_abi (Cangjie)'); L.Add('$ErrorActionPreference = "Stop"'); L.Add('. "D:\\Temp\\lf\\toolchains\\cangjie\\envsetup.ps1"'); L.Add('$env:PATH = "D:\\Temp\\lf\\cangjie\\build;X:\\LingoFuse\\Binary;" + $env:PATH'); L.Add('cjc "X:\\LingoFuse\\cangjie\\lingofuse\\lingofuse.cj" "$PSScriptRoot\\' + N + '_abi_service.cj" -L "D:\\Temp\\lf\\cangjie\\build" -l lf_bridge -o "$PSScriptRoot\\service_test.exe"');
  Result := L;
end;

initialization
  RegisterGenerator('cangjie', 'xxx_abi_service.cj', gkService, 'Cangjie ABI service implementation', @GenerateABIServiceCangjieCode);
  RegisterGenerator('cangjie', 'xxx_abi_call.cj', gkCall, 'Cangjie ABI call implementation', @GenerateABICallCangjieCode);
  RegisterGenerator('cangjie', 'xxx_abi_service_test.cj', gkTest, 'Cangjie ABI service test', @GenerateABIServiceTestCangjieCode);
  RegisterGenerator('cangjie', 'xxx_abi_call_test.cj', gkTest, 'Cangjie ABI call test', @GenerateABICallTestCangjieCode);
  RegisterGenerator('cangjie', 'setup_cangjie_tests.ps1', gkScript, 'Cangjie ABI test setup', @GenerateABITestSetupCangjie);
end.


