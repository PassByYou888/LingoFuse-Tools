unit c3_abi_generator_tool;

{$mode delphi}{$H+}

interface

uses
  SysUtils, Classes, Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Status, Z.UnicodeMixedLib,
  Z.ListEngine, Z.Pascal_Func_Model, Z.Parsing, code_decl_to_abi_registry;

function GenerateABIServiceC3Code(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallC3Code(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABIServiceTestC3Code(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestC3Code(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABITestSetupC3(Model: TPascal_Func_Model): TPascalStringList;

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

function C3Type(const T: TP_String): string;
begin
  if T.Same('int64') or T.Same('integer') or T.Same('longint') then Result := 'long'
  else if T.Same('uint64') then Result := 'ulong'
  else if T.Same('single') then Result := 'float'
  else if IsFloatType(T) then Result := 'double'
  else if IsStringType(T) then Result := 'String'
  else if IsBlobType(T) then Result := 'void*'
  else Result := 'int';
end;
function C3Cap(const T: TP_String): string;
begin
  if T.Same('int64') or T.Same('integer') or T.Same('longint') then Result := 'i64'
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
function NullLit(const F: TFunctionStructure): string;
begin if IsStringType(F.ReturnType) or IsBlobType(F.ReturnType) then Result := 'null' else Result := '0'; end;
function LowerFirst(const S: TP_String): string;
begin Result := S.Text; if Result <> '' then Result[1] := LowerCase(Result[1]); end;
function C3Lit(const S: TP_String): string;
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
function ArgPass(const F: TFunctionStructure): string;
var i: integer;
begin Result := ''; for i := 0 to High(F.Params) do begin if i > 0 then Result := Result + ', '; Result := Result + 'p' + IntToStr(i+1); end; end;
function SampleArgs(const F: TFunctionStructure): string;
var i: integer;
begin Result := ''; for i := 0 to High(F.Params) do begin if i > 0 then Result := Result + ', '; if IsStringType(F.Params[i].PascalType) then Result := Result + '"str' + IntToStr(i+1) + '"' else if IsFloatType(F.Params[i].PascalType) then Result := Result + '1.5' else Result := Result + IntToStr(i+1); end; end;
function SigParams(const F: TFunctionStructure; const Extra: string): string;
var i: integer;
begin Result := ''; for i := 0 to High(F.Params) do begin if Result <> '' then Result := Result + ', '; Result := Result + C3Type(F.Params[i].PascalType) + ' p' + IntToStr(i+1); end; if Extra <> '' then begin if Result <> '' then Result := Result + ', '; Result := Result + Extra; end; end;
procedure EmitWrites(L: TPascalStringList; const F: TFunctionStructure; const H: string);
var i: integer; T: string;
begin for i := 0 to High(F.Params) do begin T := C3Cap(F.Params[i].PascalType); if T = 'string' then L.Add('    lfx_write_string(' + H + ', p' + IntToStr(i+1) + '.ptr);') else L.Add('    lfx_write_' + T + '(' + H + ', p' + IntToStr(i+1) + ');'); end; end;
procedure EmitReadsDiscard(L: TPascalStringList; const F: TFunctionStructure; const H: string; const Prefix: string);
var i: integer; T: string;
begin for i := 0 to High(F.Params) do begin T := C3Cap(F.Params[i].PascalType); if T = 'string' then L.Add('    char* ' + Prefix + IntToStr(i+1) + ' = lfx_read_string_alloc(' + H + '); lfx_free(' + Prefix + IntToStr(i+1) + ');')
else if T = 'f32' then L.Add('    float ' + Prefix + IntToStr(i+1) + ' = 0; lfx_read_f32(' + H + ', &' + Prefix + IntToStr(i+1) + ');')
else if T = 'f64' then L.Add('    double ' + Prefix + IntToStr(i+1) + ' = 0; lfx_read_f64(' + H + ', &' + Prefix + IntToStr(i+1) + ');')
else if (T = 'u16') or (T = 'u32') or (T = 'u64') then L.Add('    ulong ' + Prefix + IntToStr(i+1) + ' = 0; lfx_read_' + T + '(' + H + ', &' + Prefix + IntToStr(i+1) + ');')
else L.Add('    long ' + Prefix + IntToStr(i+1) + ' = 0; lfx_read_' + T + '(' + H + ', &' + Prefix + IntToStr(i+1) + ');'); end; end;

function GenerateABIServiceC3Code(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; Funcs: TArryFunctionStructure; i: integer; F: TFunctionStructure; N, Mod_, Api: string; firstCall, firstNotify: boolean;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model); N := MakeApiName(Model.UnitName).Text; Mod_ := LowerCase(N) + '_abi_service'; L := TPascalStringList.Create;
  L.Add('// Generated by LingoFuse pascal_c_to_abi (C3).'); L.Add('module ' + Mod_ + ';'); L.Add('import std::io;');
  L.Add('extern fn void* lfx_data_create(char* m);'); L.Add('extern fn void* lfx_data_create_permanent(char* m);'); L.Add('extern fn void lfx_data_free(void* h);');
  L.Add('extern fn long lfx_data_pos(void* h);'); L.Add('extern fn void lfx_data_setpos(void* h, long p);'); L.Add('extern fn long lfx_data_size(void* h);'); L.Add('extern fn void lfx_data_setsize(void* h, long n);');
  L.Add('extern fn int lfx_data_p2p_uid(void* h, char* out32);'); L.Add('extern fn int lfx_data_p2p_name(void* h, char* buf, int cap);');
  L.Add('extern fn int lfx_write_i8(void* h, int v);'); L.Add('extern fn int lfx_write_u8(void* h, uint v);'); L.Add('extern fn int lfx_write_i16(void* h, int v);'); L.Add('extern fn int lfx_write_u16(void* h, uint v);'); L.Add('extern fn int lfx_write_i32(void* h, int v);'); L.Add('extern fn int lfx_write_u32(void* h, uint v);'); L.Add('extern fn int lfx_write_i64(void* h, long v);'); L.Add('extern fn int lfx_write_u64(void* h, ulong v);'); L.Add('extern fn int lfx_write_f32(void* h, float v);'); L.Add('extern fn int lfx_write_f64(void* h, double v);'); L.Add('extern fn int lfx_write_string(void* h, char* v);'); L.Add('extern fn int lfx_write_uid(void* h, char* u);');
  L.Add('extern fn int lfx_read_i8(void* h, int* v);'); L.Add('extern fn int lfx_read_u8(void* h, uint* v);'); L.Add('extern fn int lfx_read_i16(void* h, int* v);'); L.Add('extern fn int lfx_read_u16(void* h, uint* v);'); L.Add('extern fn int lfx_read_i32(void* h, int* v);'); L.Add('extern fn int lfx_read_u32(void* h, uint* v);'); L.Add('extern fn int lfx_read_i64(void* h, long* v);'); L.Add('extern fn int lfx_read_u64(void* h, ulong* v);'); L.Add('extern fn int lfx_read_f32(void* h, float* v);'); L.Add('extern fn int lfx_read_f64(void* h, double* v);');
  L.Add('extern fn char* lfx_read_string_alloc(void* h);'); L.Add('extern fn void lfx_free(void* p);');
  L.Add('extern fn int lfx_load(char* p);'); L.Add('extern fn void lfx_shutdown();'); L.Add('extern fn char* lfx_last_error();');
  L.Add('extern fn void* lfx_app_create(char* n, char* d);'); L.Add('extern fn void lfx_set_option(char* n, char* v);');
  L.Add('extern fn int lfx_register_call(void* app, int id, char* m, char* d);'); L.Add('extern fn int lfx_register_notify(void* app, int id, char* m, char* d);'); L.Add('extern fn int lfx_register_p2p_call(int id, char* m, char* d);'); L.Add('extern fn int lfx_register_p2p_notify(int id, char* m, char* d);');
  L.Add('extern fn int lfx_poll(void* ev, int t);'); L.Add('extern fn int lfx_event_reply(int id);'); L.Add('extern fn int lfx_event_release(int id);'); L.Add('extern fn int lfx_event_p2p_uid(int id, char* out32);');
  L.Add('extern fn void lfx_reset_prepare();'); L.Add('extern fn int lfx_prepare_service(char* a, char* b);'); L.Add('extern fn int lfx_prepare_client(char* p, void* a);'); L.Add('extern fn int lfx_prepare_done();');
  L.Add('extern fn void* lfx_call(char* a, void* p, ulong t);'); L.Add('extern fn void* lfx_uid_call(char* u, void* p, ulong t);'); L.Add('extern fn void* lfx_p2pname_call(char* n, void* p, ulong t);');
  L.Add('extern fn int lfx_async_call(char* a, void* p, int tag);'); L.Add('extern fn int lfx_uid_async_call(char* u, void* p, int tag);'); L.Add('extern fn int lfx_p2pname_async_call(char* n, void* p, int tag);');
  L.Add('extern fn void lfx_notify(char* a, void* p);'); L.Add('extern fn void lfx_uid_notify(char* u, void* p);'); L.Add('extern fn void lfx_p2pname_notify(char* n, void* p);');
  L.Add('extern fn void* memcpy(void* d, void* s, usz n);'); L.Add('extern fn void* memset(void* d, int c, usz n);'); L.Add('');
  L.Add('const char* LF_APP_NAME = ' + C3Lit(N + '_abi') + ';'); L.Add('const char* LF_APP_DESC = ' + C3Lit('ABI service for ' + N) + ';'); L.Add('const char* LF_EP = ' + C3Lit('ipc:' + N + '_abi') + ';'); L.Add('const char* LF_P2P = ' + C3Lit(N + '_service_test_p2p') + ';'); L.Add('');
  L.Add('char[32] g_ev_uid;'); L.Add('bool g_ev_uid_ok = false;'); L.Add('char[32] g_svc_uid;'); L.Add('char[32] g_zero_uid;'); L.Add('');
  L.Add('fn void asm_set_uid(int event_id) { if (lfx_event_p2p_uid(event_id, (char*)&g_ev_uid) == 1) { g_ev_uid_ok = true; } else { g_ev_uid_ok = false; } }');
  L.Add('fn void asm_get_uid(void* inp, char* out)');
  L.Add('{');
  L.Add('    memcpy(out, (char*)&g_zero_uid, 32);');
  L.Add('    if (g_ev_uid_ok) { memcpy(out, (char*)&g_ev_uid, 32); return; }');
  L.Add('    lfx_data_p2p_uid(inp, out);');
  L.Add('}');
  L.Add('');
  L.Add('struct LfxEvent'); L.Add('{'); L.Add('    int kind;'); L.Add('    int handler;'); L.Add('    int event_id;'); L.Add('    int status;'); L.Add('    void* input;'); L.Add('    void* output;'); L.Add('    long payload_size;'); L.Add('    char[256] addr;'); L.Add('}'); L.Add('');
  // test helper callbacks
  L.Add('fn void svc_whoami(void* inp, void* outp)');
  L.Add('{');
  L.Add('    char[32] u; asm_get_uid(inp, (char*)&u);');
  L.Add('    char[256] nm; memset((char*)&nm, 0, 256); lfx_data_p2p_name(inp, (char*)&nm, 256);');
  L.Add('    lfx_write_u8(outp, 0); lfx_write_uid(outp, (char*)&u); lfx_write_string(outp, (char*)&nm);');
  L.Add('}');
  L.Add('fn void svc_ask(void* inp)');
  L.Add('{');
  L.Add('    char[32] u; asm_get_uid(inp, (char*)&u);');
  L.Add('    char* s = lfx_read_string_alloc(inp); if (s != null) lfx_free(s);');
  L.Add('    void* req = lfx_data_create("LF_TEST_REPORT_SERVICE_IDENTITY");');
  L.Add('    lfx_write_string(req, "service initiates call"); lfx_data_setpos(req, 0);');
  L.Add('    lfx_uid_async_call((char*)&u, req, 900001);');
  L.Add('    lfx_data_free(req);');
  L.Add('}');
  L.Add('fn void svc_report(void* inp, void* outp)');
  L.Add('{');
  L.Add('    asm_get_uid(inp, (char*)&g_svc_uid);');
  L.Add('    lfx_write_u8(outp, 0); lfx_write_string(outp, "identity received");');
  L.Add('}');
  L.Add('');
  // generated callbacks
  for i := 0 to length(Funcs) - 1 do begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text;
    if HasReturn(F) then begin
      L.Add('fn void cb_' + Api + '(void* inp, void* outp)');
      L.Add('{'); EmitReadsDiscard(L, F, 'inp', 'v');
      L.Add('    lfx_write_u8(outp, 0);');
      if IsStringType(F.ReturnType) then L.Add('    lfx_write_string(outp, "");')
      else if IsBlobType(F.ReturnType) then L.Add('    lfx_write_u8(outp, 0);')
      else if IsFloatType(F.ReturnType) then L.Add('    lfx_write_' + C3Cap(F.ReturnType) + '(outp, 0.0);')
      else L.Add('    lfx_write_' + C3Cap(F.ReturnType) + '(outp, 0);');
      L.Add('}'); L.Add('');
    end else begin
      L.Add('fn void cb_' + Api + '(void* inp)'); L.Add('{'); EmitReadsDiscard(L, F, 'inp', 'v'); L.Add('}'); L.Add('');
    end;
  end;
  L.Add('fn int register_app_apis(void* app)');
  L.Add('{');
  L.Add('    int ok = 1;');
  for i := 0 to length(Funcs) - 1 do begin F := Funcs[i]; Api := MakeApiName(F.Name).Text;
    if HasReturn(F) then L.Add('    if (lfx_register_call(app, ' + IntToStr(100+i) + ', ' + C3Lit(Api) + ', ' + C3Lit(FullDesc(F.Comment)) + ') == 0) ok = 0;')
    else L.Add('    if (lfx_register_notify(app, ' + IntToStr(100+i) + ', ' + C3Lit(Api) + ', ' + C3Lit(FullDesc(F.Comment)) + ') == 0) ok = 0;');
  end;
  L.Add('    if (lfx_register_call(app, 901, "LF_TEST_WHOAMI", "whoami") == 0) ok = 0;');
  L.Add('    if (lfx_register_notify(app, 902, "LF_TEST_ASK_SERVICE_CALL_ME", "ask") == 0) ok = 0;');
  L.Add('    if (lfx_register_call(app, 903, "LF_TEST_REPORT_SERVICE_IDENTITY", "report") == 0) ok = 0;');
  L.Add('    return ok;'); L.Add('}'); L.Add('');
  L.Add('fn int register_p2p_apis()');
  L.Add('{');
  L.Add('    int ok = 1;');
  for i := 0 to length(Funcs) - 1 do begin F := Funcs[i]; Api := MakeApiName(F.Name).Text;
    if HasReturn(F) then L.Add('    if (lfx_register_p2p_call(' + IntToStr(100+i) + ', ' + C3Lit(Api) + ', ' + C3Lit(FullDesc(F.Comment)) + ') == 0) ok = 0;')
    else L.Add('    if (lfx_register_p2p_notify(' + IntToStr(100+i) + ', ' + C3Lit(Api) + ', ' + C3Lit(FullDesc(F.Comment)) + ') == 0) ok = 0;');
  end;
  L.Add('    if (lfx_register_p2p_call(901, "LF_TEST_WHOAMI", "whoami") == 0) ok = 0;');
  L.Add('    if (lfx_register_p2p_notify(902, "LF_TEST_ASK_SERVICE_CALL_ME", "ask") == 0) ok = 0;');
  L.Add('    return ok;'); L.Add('}'); L.Add('');
  firstCall := True; L.Add('fn void dispatch_call(int hid, void* inp, void* outp)');
  L.Add('{');
  for i := 0 to length(Funcs) - 1 do begin F := Funcs[i]; if not HasReturn(F) then Continue; Api := MakeApiName(F.Name).Text;
    if firstCall then begin L.Add('    if (hid == ' + IntToStr(100+i) + ') { cb_' + Api + '(inp, outp); return; }'); firstCall := False; end else L.Add('    else if (hid == ' + IntToStr(100+i) + ') { cb_' + Api + '(inp, outp); return; }');
  end;
  L.Add('    if (hid == 901) { svc_whoami(inp, outp); return; }');
  L.Add('    else if (hid == 903) { svc_report(inp, outp); return; }');
  L.Add('}'); L.Add('');
  firstNotify := True; L.Add('fn void dispatch_notify(int hid, void* inp)');
  L.Add('{');
  for i := 0 to length(Funcs) - 1 do begin F := Funcs[i]; if HasReturn(F) then Continue; Api := MakeApiName(F.Name).Text;
    if firstNotify then begin L.Add('    if (hid == ' + IntToStr(100+i) + ') { cb_' + Api + '(inp); return; }'); firstNotify := False; end else L.Add('    else if (hid == ' + IntToStr(100+i) + ') { cb_' + Api + '(inp); return; }');
  end;
  L.Add('    if (hid == 902) { svc_ask(inp); return; }');
  L.Add('}'); L.Add('');
  L.Add('fn void poll_one(int timeout_ms)');
  L.Add('{');
  L.Add('    LfxEvent ev;');
  L.Add('    if (lfx_poll((LfxEvent*)&ev, timeout_ms) != 1) return;');
  L.Add('    if (ev.kind == 1) { asm_set_uid(ev.event_id); dispatch_call(ev.handler, ev.input, ev.output); lfx_event_reply(ev.event_id); }');
  L.Add('    else if (ev.kind == 2) { asm_set_uid(ev.event_id); dispatch_notify(ev.handler, ev.input); lfx_event_release(ev.event_id); }');
  L.Add('    else { lfx_event_release(ev.event_id); }');
  L.Add('}');
  Result := L;
end;

function GenerateABICallC3Code(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; Funcs: TArryFunctionStructure; i: integer; F: TFunctionStructure; N, Mod_, Api, Low, Rt: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model); N := MakeApiName(Model.UnitName).Text; Mod_ := LowerCase(N) + '_abi_call'; L := TPascalStringList.Create;
  L.Add('// Generated by LingoFuse pascal_c_to_abi (C3).'); L.Add('module ' + Mod_ + ';');
  L.Add('import std::io;');
  L.Add('extern fn void* lfx_data_create(char* m);'); L.Add('extern fn void* lfx_data_create_permanent(char* m);'); L.Add('extern fn void lfx_data_free(void* h);');
  L.Add('extern fn long lfx_data_pos(void* h);'); L.Add('extern fn void lfx_data_setpos(void* h, long p);'); L.Add('extern fn long lfx_data_size(void* h);'); L.Add('extern fn void lfx_data_setsize(void* h, long n);');
  L.Add('extern fn int lfx_data_p2p_uid(void* h, char* out32);'); L.Add('extern fn int lfx_data_p2p_name(void* h, char* buf, int cap);');
  L.Add('extern fn int lfx_write_i8(void* h, int v);'); L.Add('extern fn int lfx_write_u8(void* h, uint v);'); L.Add('extern fn int lfx_write_i16(void* h, int v);'); L.Add('extern fn int lfx_write_u16(void* h, uint v);'); L.Add('extern fn int lfx_write_i32(void* h, int v);'); L.Add('extern fn int lfx_write_u32(void* h, uint v);'); L.Add('extern fn int lfx_write_i64(void* h, long v);'); L.Add('extern fn int lfx_write_u64(void* h, ulong v);'); L.Add('extern fn int lfx_write_f32(void* h, float v);'); L.Add('extern fn int lfx_write_f64(void* h, double v);'); L.Add('extern fn int lfx_write_string(void* h, char* v);'); L.Add('extern fn int lfx_write_uid(void* h, char* u);');
  L.Add('extern fn int lfx_read_i8(void* h, int* v);'); L.Add('extern fn int lfx_read_u8(void* h, uint* v);'); L.Add('extern fn int lfx_read_i16(void* h, int* v);'); L.Add('extern fn int lfx_read_u16(void* h, uint* v);'); L.Add('extern fn int lfx_read_i32(void* h, int* v);'); L.Add('extern fn int lfx_read_u32(void* h, uint* v);'); L.Add('extern fn int lfx_read_i64(void* h, long* v);'); L.Add('extern fn int lfx_read_u64(void* h, ulong* v);'); L.Add('extern fn int lfx_read_f32(void* h, float* v);'); L.Add('extern fn int lfx_read_f64(void* h, double* v);');
  L.Add('extern fn char* lfx_read_string_alloc(void* h);'); L.Add('extern fn void lfx_free(void* p);'); L.Add('extern fn void lfx_shutdown();'); L.Add('extern fn void lfx_set_option(char* n, char* v);'); L.Add('extern fn void* lfx_app_create(char* n, char* d);'); L.Add('extern fn int lfx_register_call(void* app, int id, char* m, char* d);');
  L.Add('extern fn int lfx_poll(void* ev, int t);'); L.Add('extern fn int lfx_event_reply(int id);'); L.Add('extern fn int lfx_event_release(int id);'); L.Add('extern fn int lfx_event_p2p_uid(int id, char* out32);'); L.Add('extern fn int lfx_prepare_client(char* p, void* a);'); L.Add('extern fn int lfx_prepare_done();'); L.Add('extern fn void lfx_reset_prepare();');
  L.Add('extern fn void* lfx_call(char* a, void* p, ulong t);'); L.Add('extern fn void* lfx_uid_call(char* u, void* p, ulong t);'); L.Add('extern fn void* lfx_p2pname_call(char* n, void* p, ulong t);');
  L.Add('extern fn int lfx_async_call(char* a, void* p, int tag);'); L.Add('extern fn int lfx_uid_async_call(char* u, void* p, int tag);'); L.Add('extern fn int lfx_p2pname_async_call(char* n, void* p, int tag);');
  L.Add('extern fn void lfx_notify(char* a, void* p);'); L.Add('extern fn void lfx_uid_notify(char* u, void* p);'); L.Add('extern fn void lfx_p2pname_notify(char* n, void* p);');
  L.Add('extern fn void* memcpy(void* d, void* s, usz n);'); L.Add('int g_last_ok = 0;');
  L.Add('');
  L.Add('const char* LF_TARGET_APP = ' + C3Lit(N + '_abi') + ';'); L.Add('const char* LF_P2P_NAME = ' + C3Lit(N + '_service_test_p2p') + ';');
  for i := 0 to length(Funcs) - 1 do begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text; Low := LowerFirst(Api);
    if HasReturn(F) then begin
      if IsStringType(F.ReturnType) then Rt := 'char*' else if IsFloatType(F.ReturnType) then Rt := C3Type(F.ReturnType) else if IsBlobType(F.ReturnType) then Rt := 'void*' else Rt := C3Type(F.ReturnType);
      // sync app
      L.Add('fn ' + Rt + ' ' + Low + '(' + SigParams(F, '') + ')'); L.Add('{');
      L.Add('    void* h = lfx_data_create(' + C3Lit(Api) + ');'); EmitWrites(L, F, 'h'); L.Add('    lfx_data_setpos(h, 0);');
      L.Add('    void* r = lfx_call(LF_TARGET_APP, h, 5000); lfx_data_free(h); g_last_ok = 0; if (r == null) return ' + NullLit(F) + ';');
      L.Add('    lfx_data_setpos(r, 0); uint st = 0; lfx_read_u8(r, &st); if (st != 0) { lfx_data_free(r); return ' + NullLit(F) + '; }');
      if IsStringType(F.ReturnType) then L.Add('    char* v = lfx_read_string_alloc(r); lfx_data_free(r); g_last_ok = 1; return v;')
      else if IsBlobType(F.ReturnType) then L.Add('    void* v = null; lfx_data_free(r); g_last_ok = 1; return v;')
      else if IsFloatType(F.ReturnType) then L.Add('    ' + Rt + ' v = 0; lfx_read_' + C3Cap(F.ReturnType) + '(r, &v); lfx_data_free(r); g_last_ok = 1; return v;')
      else L.Add('    ' + Rt + ' v = 0; lfx_read_' + C3Cap(F.ReturnType) + '(r, &v); lfx_data_free(r); g_last_ok = 1; return v;');
      L.Add('}'); L.Add('');
      // sync uid
      L.Add('fn ' + Rt + ' ' + Low + 'Uid(' + SigParams(F, 'char* uid') + ')'); L.Add('{');
      L.Add('    void* h = lfx_data_create(' + C3Lit(Api) + ');'); EmitWrites(L, F, 'h'); L.Add('    lfx_data_setpos(h, 0);');
      L.Add('    void* r = lfx_uid_call(uid, h, 5000); lfx_data_free(h); g_last_ok = 0; if (r == null) return ' + NullLit(F) + ';');
      L.Add('    lfx_data_setpos(r, 0); uint st = 0; lfx_read_u8(r, &st); if (st != 0) { lfx_data_free(r); return ' + NullLit(F) + '; }');
      if IsStringType(F.ReturnType) then L.Add('    char* v = lfx_read_string_alloc(r); lfx_data_free(r); g_last_ok = 1; return v;')
      else if IsBlobType(F.ReturnType) then L.Add('    void* v = null; lfx_data_free(r); g_last_ok = 1; return v;')
      else if IsFloatType(F.ReturnType) then L.Add('    ' + Rt + ' v = 0; lfx_read_' + C3Cap(F.ReturnType) + '(r, &v); lfx_data_free(r); g_last_ok = 1; return v;')
      else L.Add('    ' + Rt + ' v = 0; lfx_read_' + C3Cap(F.ReturnType) + '(r, &v); lfx_data_free(r); g_last_ok = 1; return v;');
      L.Add('}'); L.Add('');
      // sync p2p
      L.Add('fn ' + Rt + ' ' + Low + 'P2p(' + SigParams(F, 'String name') + ')'); L.Add('{');
      L.Add('    void* h = lfx_data_create(' + C3Lit(Api) + ');'); EmitWrites(L, F, 'h'); L.Add('    lfx_data_setpos(h, 0);');
      L.Add('    void* r = lfx_p2pname_call(name.ptr, h, 5000); lfx_data_free(h); g_last_ok = 0; if (r == null) return ' + NullLit(F) + ';');
      L.Add('    lfx_data_setpos(r, 0); uint st = 0; lfx_read_u8(r, &st); if (st != 0) { lfx_data_free(r); return ' + NullLit(F) + '; }');
      if IsStringType(F.ReturnType) then L.Add('    char* v = lfx_read_string_alloc(r); lfx_data_free(r); g_last_ok = 1; return v;')
      else if IsBlobType(F.ReturnType) then L.Add('    void* v = null; lfx_data_free(r); g_last_ok = 1; return v;')
      else if IsFloatType(F.ReturnType) then L.Add('    ' + Rt + ' v = 0; lfx_read_' + C3Cap(F.ReturnType) + '(r, &v); lfx_data_free(r); g_last_ok = 1; return v;')
      else L.Add('    ' + Rt + ' v = 0; lfx_read_' + C3Cap(F.ReturnType) + '(r, &v); lfx_data_free(r); g_last_ok = 1; return v;');
      L.Add('}'); L.Add('');
      // async app
      L.Add('fn bool ' + Low + 'Async(' + SigParams(F, 'int tag') + ')'); L.Add('{');
      L.Add('    void* h = lfx_data_create(' + C3Lit(Api) + ');'); EmitWrites(L, F, 'h'); L.Add('    lfx_data_setpos(h, 0);');
      L.Add('    bool ok = lfx_async_call(LF_TARGET_APP, h, tag) != 0; lfx_data_free(h); return ok;'); L.Add('}'); L.Add('');
      L.Add('fn bool ' + Low + 'UidAsync(' + SigParams(F, 'char* uid, int tag') + ')'); L.Add('{');
      L.Add('    void* h = lfx_data_create(' + C3Lit(Api) + ');'); EmitWrites(L, F, 'h'); L.Add('    lfx_data_setpos(h, 0);');
      L.Add('    bool ok = lfx_uid_async_call(uid, h, tag) != 0; lfx_data_free(h); return ok;'); L.Add('}'); L.Add('');
      L.Add('fn bool ' + Low + 'P2pAsync(' + SigParams(F, 'String name, int tag') + ')'); L.Add('{');
      L.Add('    void* h = lfx_data_create(' + C3Lit(Api) + ');'); EmitWrites(L, F, 'h'); L.Add('    lfx_data_setpos(h, 0);');
      L.Add('    bool ok = lfx_p2pname_async_call(name.ptr, h, tag) != 0; lfx_data_free(h); return ok;'); L.Add('}'); L.Add('');
    end else begin
      L.Add('fn void ' + Low + '(' + SigParams(F, '') + ')'); L.Add('{'); L.Add('    void* h = lfx_data_create(' + C3Lit(Api) + ');'); EmitWrites(L, F, 'h'); L.Add('    lfx_data_setpos(h, 0); lfx_notify(LF_TARGET_APP, h); lfx_data_free(h); g_last_ok = 1;'); L.Add('}'); L.Add('');
      L.Add('fn void ' + Low + 'Uid(' + SigParams(F, 'char* uid') + ')'); L.Add('{'); L.Add('    void* h = lfx_data_create(' + C3Lit(Api) + ');'); EmitWrites(L, F, 'h'); L.Add('    lfx_data_setpos(h, 0); lfx_uid_notify(uid, h); lfx_data_free(h); g_last_ok = 1;'); L.Add('}'); L.Add('');
      L.Add('fn void ' + Low + 'P2p(' + SigParams(F, 'String name') + ')'); L.Add('{'); L.Add('    void* h = lfx_data_create(' + C3Lit(Api) + ');'); EmitWrites(L, F, 'h'); L.Add('    lfx_data_setpos(h, 0); lfx_p2pname_notify(name.ptr, h); lfx_data_free(h); g_last_ok = 1;'); L.Add('}'); L.Add('');
    end;
  end;
  Result := L;
end;

function GenerateABIServiceTestC3Code(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; N, Mod_, Import_: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  N := MakeApiName(Model.UnitName).Text; Mod_ := LowerCase(N) + '_abi_service'; Import_ := Mod_; L := TPascalStringList.Create;
  L.Add('// Generated service test (C3)'); L.Add('module ' + Mod_ + '_test;'); L.Add('import std::io;');
  L.Add('extern fn void* lfx_data_create(char* m);'); L.Add('extern fn void* lfx_data_create_permanent(char* m);'); L.Add('extern fn void lfx_data_free(void* h);');
  L.Add('extern fn long lfx_data_pos(void* h);'); L.Add('extern fn void lfx_data_setpos(void* h, long p);'); L.Add('extern fn long lfx_data_size(void* h);'); L.Add('extern fn void lfx_data_setsize(void* h, long n);');
  L.Add('extern fn int lfx_data_p2p_uid(void* h, char* out32);'); L.Add('extern fn int lfx_data_p2p_name(void* h, char* buf, int cap);');
  L.Add('extern fn int lfx_write_i8(void* h, int v);'); L.Add('extern fn int lfx_write_u8(void* h, uint v);'); L.Add('extern fn int lfx_write_i16(void* h, int v);'); L.Add('extern fn int lfx_write_u16(void* h, uint v);'); L.Add('extern fn int lfx_write_i32(void* h, int v);'); L.Add('extern fn int lfx_write_u32(void* h, uint v);'); L.Add('extern fn int lfx_write_i64(void* h, long v);'); L.Add('extern fn int lfx_write_u64(void* h, ulong v);'); L.Add('extern fn int lfx_write_f32(void* h, float v);'); L.Add('extern fn int lfx_write_f64(void* h, double v);'); L.Add('extern fn int lfx_write_string(void* h, char* v);'); L.Add('extern fn int lfx_write_uid(void* h, char* u);');
  L.Add('extern fn int lfx_read_i8(void* h, int* v);'); L.Add('extern fn int lfx_read_u8(void* h, uint* v);'); L.Add('extern fn int lfx_read_i16(void* h, int* v);'); L.Add('extern fn int lfx_read_u16(void* h, uint* v);'); L.Add('extern fn int lfx_read_i32(void* h, int* v);'); L.Add('extern fn int lfx_read_u32(void* h, uint* v);'); L.Add('extern fn int lfx_read_i64(void* h, long* v);'); L.Add('extern fn int lfx_read_u64(void* h, ulong* v);'); L.Add('extern fn int lfx_read_f32(void* h, float* v);'); L.Add('extern fn int lfx_read_f64(void* h, double* v);');
  L.Add('extern fn char* lfx_read_string_alloc(void* h);'); L.Add('extern fn void lfx_free(void* p);');
  L.Add('extern fn int lfx_load(char* p);'); L.Add('extern fn void lfx_shutdown();'); L.Add('extern fn char* lfx_last_error();');
  L.Add('extern fn void* lfx_app_create(char* n, char* d);'); L.Add('extern fn void lfx_set_option(char* n, char* v);');
  L.Add('extern fn int lfx_register_call(void* app, int id, char* m, char* d);'); L.Add('extern fn int lfx_register_notify(void* app, int id, char* m, char* d);'); L.Add('extern fn int lfx_register_p2p_call(int id, char* m, char* d);'); L.Add('extern fn int lfx_register_p2p_notify(int id, char* m, char* d);');
  L.Add('extern fn int lfx_poll(void* ev, int t);'); L.Add('extern fn int lfx_event_reply(int id);'); L.Add('extern fn int lfx_event_release(int id);'); L.Add('extern fn int lfx_event_p2p_uid(int id, char* out32);');
  L.Add('extern fn void lfx_reset_prepare();'); L.Add('extern fn int lfx_prepare_service(char* a, char* b);'); L.Add('extern fn int lfx_prepare_client(char* p, void* a);'); L.Add('extern fn int lfx_prepare_done();');
  L.Add('extern fn void* lfx_call(char* a, void* p, ulong t);'); L.Add('extern fn void* lfx_uid_call(char* u, void* p, ulong t);'); L.Add('extern fn void* lfx_p2pname_call(char* n, void* p, ulong t);');
  L.Add('extern fn int lfx_async_call(char* a, void* p, int tag);'); L.Add('extern fn int lfx_uid_async_call(char* u, void* p, int tag);'); L.Add('extern fn int lfx_p2pname_async_call(char* n, void* p, int tag);');
  L.Add('extern fn void lfx_notify(char* a, void* p);'); L.Add('extern fn void lfx_uid_notify(char* u, void* p);'); L.Add('extern fn void lfx_p2pname_notify(char* n, void* p);');
  L.Add('extern fn void* memcpy(void* d, void* s, usz n);'); L.Add('extern fn void* memset(void* d, int c, usz n);'); L.Add('import ' + Import_ + ';'); L.Add('');
  L.Add('fn int main()'); L.Add('{');
  L.Add('    if (lfx_load("X:/LingoFuse/Binary/LingoFuse64.dll") == 0) { io::printfn("[FATAL] load: %s", lfx_last_error()); return 1; }');
  L.Add('    lfx_set_option("Quiet", "true"); lfx_set_option("Overlap_Connection", "true"); lfx_set_option("Wait_Connection_ReadyOk", "0"); lfx_reset_prepare();');
  L.Add('    if (lfx_prepare_service((char*)' + C3Lit('ipc:' + N + '_abi') + ', (char*)' + C3Lit('ipc:' + N + '_abi') + ') <= 0) { io::printfn("[FATAL] prepareService"); return 1; }');
  L.Add('    void* app = lfx_app_create((char*)' + C3Lit(N + '_abi') + ', (char*)' + C3Lit('ABI service for ' + N) + ');');
  L.Add('    if (' + Import_ + '::register_app_apis(app) == 0) { io::printfn("[FATAL] registerApp"); return 1; }');
  L.Add('    if (' + Import_ + '::register_p2p_apis() == 0) { io::printfn("[FATAL] registerP2P"); return 1; }');
  L.Add('    lfx_set_option("LF_P2P_name", (char*)' + C3Lit(N + '_service_test_p2p') + ');');
  L.Add('    if (lfx_prepare_client((char*)' + C3Lit('ipc:' + N + '_abi') + ', app) <= 0) { io::printfn("[FATAL] prepareClient"); return 1; }');
  L.Add('    if (lfx_prepare_done() <= 0) { io::printfn("[FATAL] prepareDone"); return 1; }');
  L.Add('    io::printfn("[OK] Service ready");');
  L.Add('    int left = 2000; while (left > 0) { ' + Import_ + '::poll_one(20); left = left - 1; }');
  L.Add('    lfx_shutdown(); io::printfn("[OK] Shutdown complete"); return 0;');
  L.Add('}'); L.Add('');
  Result := L;
end;

function GenerateABICallTestC3Code(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; Funcs: TArryFunctionStructure; i: integer; F: TFunctionStructure; N, Mod_, Api, Low, Args, CallMod: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  Funcs := CollectFuncs(Model); N := MakeApiName(Model.UnitName).Text; CallMod := LowerCase(N) + '_abi_call'; L := TPascalStringList.Create;
  L.Add('// Generated call test (C3)'); L.Add('module ' + LowerCase(N) + '_abi_call_test;'); L.Add('import std::io;');
  L.Add('extern fn void* lfx_data_create(char* m);'); L.Add('extern fn void* lfx_data_create_permanent(char* m);'); L.Add('extern fn void lfx_data_free(void* h);');
  L.Add('extern fn long lfx_data_pos(void* h);'); L.Add('extern fn void lfx_data_setpos(void* h, long p);'); L.Add('extern fn long lfx_data_size(void* h);'); L.Add('extern fn void lfx_data_setsize(void* h, long n);');
  L.Add('extern fn int lfx_data_p2p_uid(void* h, char* out32);'); L.Add('extern fn int lfx_data_p2p_name(void* h, char* buf, int cap);');
  L.Add('extern fn int lfx_write_i8(void* h, int v);'); L.Add('extern fn int lfx_write_u8(void* h, uint v);'); L.Add('extern fn int lfx_write_i16(void* h, int v);'); L.Add('extern fn int lfx_write_u16(void* h, uint v);'); L.Add('extern fn int lfx_write_i32(void* h, int v);'); L.Add('extern fn int lfx_write_u32(void* h, uint v);'); L.Add('extern fn int lfx_write_i64(void* h, long v);'); L.Add('extern fn int lfx_write_u64(void* h, ulong v);'); L.Add('extern fn int lfx_write_f32(void* h, float v);'); L.Add('extern fn int lfx_write_f64(void* h, double v);'); L.Add('extern fn int lfx_write_string(void* h, char* v);'); L.Add('extern fn int lfx_write_uid(void* h, char* u);');
  L.Add('extern fn int lfx_read_i8(void* h, int* v);'); L.Add('extern fn int lfx_read_u8(void* h, uint* v);'); L.Add('extern fn int lfx_read_i16(void* h, int* v);'); L.Add('extern fn int lfx_read_u16(void* h, uint* v);'); L.Add('extern fn int lfx_read_i32(void* h, int* v);'); L.Add('extern fn int lfx_read_u32(void* h, uint* v);'); L.Add('extern fn int lfx_read_i64(void* h, long* v);'); L.Add('extern fn int lfx_read_u64(void* h, ulong* v);'); L.Add('extern fn int lfx_read_f32(void* h, float* v);'); L.Add('extern fn int lfx_read_f64(void* h, double* v);');
  L.Add('extern fn char* lfx_read_string_alloc(void* h);'); L.Add('extern fn void lfx_free(void* p);');
  L.Add('extern fn int lfx_load(char* p);'); L.Add('extern fn void lfx_shutdown();'); L.Add('extern fn char* lfx_last_error();');
  L.Add('extern fn void* lfx_app_create(char* n, char* d);'); L.Add('extern fn void lfx_set_option(char* n, char* v);');
  L.Add('extern fn int lfx_register_call(void* app, int id, char* m, char* d);'); L.Add('extern fn int lfx_register_notify(void* app, int id, char* m, char* d);'); L.Add('extern fn int lfx_register_p2p_call(int id, char* m, char* d);'); L.Add('extern fn int lfx_register_p2p_notify(int id, char* m, char* d);');
  L.Add('extern fn int lfx_poll(void* ev, int t);'); L.Add('extern fn int lfx_event_reply(int id);'); L.Add('extern fn int lfx_event_release(int id);'); L.Add('extern fn int lfx_event_p2p_uid(int id, char* out32);');
  L.Add('extern fn void lfx_reset_prepare();'); L.Add('extern fn int lfx_prepare_service(char* a, char* b);'); L.Add('extern fn int lfx_prepare_client(char* p, void* a);'); L.Add('extern fn int lfx_prepare_done();');
  L.Add('extern fn void* lfx_call(char* a, void* p, ulong t);'); L.Add('extern fn void* lfx_uid_call(char* u, void* p, ulong t);'); L.Add('extern fn void* lfx_p2pname_call(char* n, void* p, ulong t);');
  L.Add('extern fn int lfx_async_call(char* a, void* p, int tag);'); L.Add('extern fn int lfx_uid_async_call(char* u, void* p, int tag);'); L.Add('extern fn int lfx_p2pname_async_call(char* n, void* p, int tag);');
  L.Add('extern fn void lfx_notify(char* a, void* p);'); L.Add('extern fn void lfx_uid_notify(char* u, void* p);'); L.Add('extern fn void lfx_p2pname_notify(char* n, void* p);');
  L.Add('extern fn void* memcpy(void* d, void* s, usz n);'); L.Add('extern fn void* memset(void* d, int c, usz n);'); L.Add('import ' + CallMod + ';'); L.Add('');
  L.Add('const char* LF_EP = ' + C3Lit('ipc:' + N + '_abi') + ';'); L.Add('const char* LF_TARGET_APP = ' + C3Lit(N + '_abi') + ';'); L.Add('const char* LF_P2P_NAME = ' + C3Lit(N + '_service_test_p2p') + ';');
  L.Add('int g_pass = 0; int g_fail = 0; char[32] g_uid; char[32] g_zero_uid; bool g_async_done = false; bool g_async_ok = false; int g_wait_tag = -1;'); L.Add('');
  L.Add('struct LfxEvent'); L.Add('{'); L.Add('    int kind;'); L.Add('    int handler;'); L.Add('    int event_id;'); L.Add('    int status;'); L.Add('    void* input;'); L.Add('    void* output;'); L.Add('    long payload_size;'); L.Add('    char[256] addr;'); L.Add('}'); L.Add('');
  L.Add('fn void ok(String name) { g_pass = g_pass + 1; io::printfn("[PASS] %s", name); }');
  L.Add('fn void bad(String name) { g_fail = g_fail + 1; io::printfn("[FAIL] %s", name); }');
  L.Add('fn bool uid_ok(char* u) { for (int i = 0; i < 32; i++) { if (u[i] != 0) return true; } return false; }');
  L.Add('fn void client_poll(int timeout_ms)');
  L.Add('{');
  L.Add('    LfxEvent ev;');
  L.Add('    if (lfx_poll((LfxEvent*)&ev, timeout_ms) != 1) return;');
  L.Add('    if (ev.kind == 1) {');
  L.Add('        if (ev.handler == 903) {');
  L.Add('            if (lfx_event_p2p_uid(ev.event_id, (char*)&g_uid) != 1) { lfx_data_p2p_uid(ev.input, (char*)&g_uid); }');
  L.Add('            uint st = 0; lfx_write_u8(ev.output, 0); lfx_write_string(ev.output, "identity received");');
  L.Add('        }');
  L.Add('        lfx_event_reply(ev.event_id);');
  L.Add('    }');
  L.Add('    else if (ev.kind == 3) {');
  L.Add('        if (ev.handler == g_wait_tag) {');
  L.Add('            g_async_done = true; g_async_ok = false;');
  L.Add('            if (ev.status == 1) { uint st = 0; lfx_read_u8(ev.input, &st); if (st == 0) g_async_ok = true; }');
  L.Add('            g_wait_tag = -1;');
  L.Add('        }');
  L.Add('        lfx_event_release(ev.event_id);');
  L.Add('    }');
  L.Add('    else { lfx_event_release(ev.event_id); }');
  L.Add('}');
  L.Add('fn void probe_once()');
  L.Add('{');
  L.Add('    void* req = lfx_data_create("LF_TEST_ASK_SERVICE_CALL_ME");');
  L.Add('    lfx_write_string(req, "please identify"); lfx_data_setpos(req, 0);');
  L.Add('    lfx_notify((char*)LF_TARGET_APP, req); lfx_data_free(req);');
  L.Add('}');
  L.Add('fn bool wait_probe()');
  L.Add('{');
  L.Add('    memcpy((char*)&g_uid, (char*)&g_zero_uid, 32);');
  L.Add('    int n = 400;');
  L.Add('    while (!uid_ok((char*)&g_uid) && n > 0) { if ((n % 50) == 0) probe_once(); client_poll(20); n = n - 1; }');
  L.Add('    return uid_ok((char*)&g_uid);');
  L.Add('}');
  L.Add('fn bool wait_async(int tag)');
  L.Add('{');
  L.Add('    g_async_done = false; g_async_ok = false; g_wait_tag = tag;');
  L.Add('    int n = 300; while (!g_async_done && n > 0) { client_poll(20); n = n - 1; }');
  L.Add('    return g_async_done && g_async_ok;');
  L.Add('}');
  L.Add(''); L.Add('fn int main()'); L.Add('{');
  L.Add('    if (lfx_load("X:/LingoFuse/Binary/LingoFuse64.dll") == 0) { io::printfn("[FATAL] load"); return 1; }');
  L.Add('    lfx_set_option("Quiet", "true"); lfx_set_option("Overlap_Connection", "true"); lfx_set_option("Wait_Connection_ReadyOk", "0"); lfx_reset_prepare();');
  L.Add('    void* app = lfx_app_create("LF_TEST_CLIENT_SELF", "client test app");');
  L.Add('    if (lfx_register_call(app, 903, "LF_TEST_REPORT_SERVICE_IDENTITY", "report") == 0) { io::printfn("[FATAL] reg report"); return 1; }');
  L.Add('    if (lfx_prepare_client((char*)LF_EP, app) <= 0) { io::printfn("[FATAL] prepareClient"); return 1; }');
  L.Add('    if (lfx_prepare_done() <= 0) { io::printfn("[FATAL] prepareDone"); return 1; }');
  for i := 0 to length(Funcs) - 1 do begin
    F := Funcs[i]; Api := MakeApiName(F.Name).Text; Low := LowerFirst(Api); Args := SampleArgs(F);
    if HasReturn(F) then begin
      if IsStringType(F.ReturnType) then L.Add('    { char* v = ' + CallMod + '::' + Low + '(' + Args + '); if (' + CallMod + '::g_last_ok) { ok("' + Api + '(app)"); } else { bad("' + Api + '(app)"); } if (v != null) lfx_free(v); }')
      else L.Add('    { ' + C3Type(F.ReturnType) + ' v = ' + CallMod + '::' + Low + '(' + Args + '); if (' + CallMod + '::g_last_ok) { ok("' + Api + '(app)"); } else { bad("' + Api + '(app)"); } }');
      L.Add('    if (wait_probe()) { ok("' + Api + '(probe)"); } else { bad("' + Api + '(probe)"); }');
      if IsStringType(F.ReturnType) then L.Add('    { char* v = ' + CallMod + '::' + Low + 'Uid(' + Args + ', (char*)&g_uid); if (' + CallMod + '::g_last_ok) { ok("' + Api + '(uid)"); } else { bad("' + Api + '(uid)"); } if (v != null) lfx_free(v); }')
      else L.Add('    { ' + C3Type(F.ReturnType) + ' v = ' + CallMod + '::' + Low + 'Uid(' + Args + ', (char*)&g_uid); if (' + CallMod + '::g_last_ok) { ok("' + Api + '(uid)"); } else { bad("' + Api + '(uid)"); } }');
      if IsStringType(F.ReturnType) then L.Add('    { char* v = ' + CallMod + '::' + Low + 'P2p(' + Args + ', "SampleModel_service_test_p2p"); if (' + CallMod + '::g_last_ok) { ok("' + Api + '(p2p)"); } else { bad("' + Api + '(p2p)"); } if (v != null) lfx_free(v); }')
      else L.Add('    { ' + C3Type(F.ReturnType) + ' v = ' + CallMod + '::' + Low + 'P2p(' + Args + ', "SampleModel_service_test_p2p"); if (' + CallMod + '::g_last_ok) { ok("' + Api + '(p2p)"); } else { bad("' + Api + '(p2p)"); } }');
      L.Add('    if (' + CallMod + '::' + Low + 'Async(' + Args + ', 100) && wait_async(100)) { ok("' + Api + '(app_async)"); } else { bad("' + Api + '(app_async)"); }');
      L.Add('    if (' + CallMod + '::' + Low + 'UidAsync(' + Args + ', (char*)&g_uid, 110) && wait_async(110)) { ok("' + Api + '(uid_async)"); } else { bad("' + Api + '(uid_async)"); }');
      L.Add('    if (' + CallMod + '::' + Low + 'P2pAsync(' + Args + ', "SampleModel_service_test_p2p", 120) && wait_async(120)) { ok("' + Api + '(p2p_async)"); } else { bad("' + Api + '(p2p_async)"); }');
    end else begin
      L.Add('    ' + CallMod + '::' + Low + '(' + Args + '); if (' + CallMod + '::g_last_ok) { ok("' + Api + '(app)"); } else { bad("' + Api + '(app)"); }');
      L.Add('    ' + CallMod + '::' + Low + 'Uid(' + Args + ', (char*)&g_uid); if (' + CallMod + '::g_last_ok) { ok("' + Api + '(uid)"); } else { bad("' + Api + '(uid)"); }');
      L.Add('    ' + CallMod + '::' + Low + 'P2p(' + Args + ', "SampleModel_service_test_p2p"); if (' + CallMod + '::g_last_ok) { ok("' + Api + '(p2p)"); } else { bad("' + Api + '(p2p)"); }');
    end;
  end;
  L.Add('    io::printfn("Passed: %d, Failed: %d", g_pass, g_fail);');
  L.Add('    lfx_shutdown();');
  L.Add('    if (g_fail == 0) { io::printfn("[OK] Client test complete"); return 0; }');
  L.Add('    io::printfn("[FAIL] Client test failed"); return 1;');
  L.Add('}'); L.Add('');
  Result := L;
end;

function GenerateABITestSetupC3(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; N: string;
begin
  Result := nil; if (Model = nil) or (Model.UnitName.Len = 0) then Exit;
  N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  L.Add('# setup_c3_tests.ps1 -- generated by LingoFuse pascal_c_to_abi (C3)');
  L.Add('$ErrorActionPreference = "Stop"');
  L.Add('$c3c = "D:\Temp\lf\toolchains\c3\c3\c3c.exe"');
  L.Add('$lib = "D:\Temp\lf\c3\build"');
  L.Add('& $c3c compile "X:\LingoFuse\c3\lingofuse\lingofuse.c3" "$PSScriptRoot\' + N + '_abi_service.c3" "$PSScriptRoot\' + N + '_abi_service_test.c3" -L $lib -l lf_bridge -o "$PSScriptRoot\service_test.exe"');
  L.Add('& $c3c compile "X:\LingoFuse\c3\lingofuse\lingofuse.c3" "$PSScriptRoot\' + N + '_abi_call.c3" "$PSScriptRoot\' + N + '_abi_call_test.c3" -L $lib -l lf_bridge -o "$PSScriptRoot\call_test.exe"');
  Result := L;
end;

initialization
  RegisterGenerator('c3', 'xxx_abi_service.c3', gkService, 'C3 ABI service implementation', @GenerateABIServiceC3Code);
  RegisterGenerator('c3', 'xxx_abi_call.c3', gkCall, 'C3 ABI call implementation', @GenerateABICallC3Code);
  RegisterGenerator('c3', 'xxx_abi_service_test.c3', gkTest, 'C3 ABI service test', @GenerateABIServiceTestC3Code);
  RegisterGenerator('c3', 'xxx_abi_call_test.c3', gkTest, 'C3 ABI call test', @GenerateABICallTestC3Code);
  RegisterGenerator('c3', 'setup_c3_tests.ps1', gkScript, 'C3 ABI test setup', @GenerateABITestSetupC3);
end.









