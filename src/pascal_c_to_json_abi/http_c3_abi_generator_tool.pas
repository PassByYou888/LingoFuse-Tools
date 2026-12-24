unit http_c3_abi_generator_tool;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

interface

uses
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Status, Z.ListEngine,
  Z.Pascal_Func_Model, code_decl_to_json_abi_registry;

function GenerateC3JsonServiceCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateC3JsonCallCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateC3JsonServiceTestCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateC3JsonCallTestCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateC3JsonSetupScript(Model: TPascal_Func_Model): TPascalStringList;

implementation

uses SysUtils;

function IsStr(const T: TP_String): Boolean;
begin
  Result := T.Same('string') or T.Same('ansistring') or T.Same('unicodestring') or
    T.Same('tpascalstring') or T.Same('tupascalstring') or T.Same('tp_string') or
    T.Same('pchar') or T.Same('pansichar') or T.Same('pwidechar');
end;

function IsFloat(const T: TP_String): Boolean;
begin
  Result := T.Same('double') or T.Same('single') or T.Same('extended') or T.Same('real');
end;

function IsInt(const T: TP_String): Boolean;
begin
  Result := T.Same('integer') or T.Same('int64') or T.Same('cardinal') or
    T.Same('longint') or T.Same('dword') or T.Same('word') or
    T.Same('smallint') or T.Same('byte') or T.Same('uint64') or T.Same('longword');
end;

function IsSupported(const T: TP_String): Boolean;
begin
  Result := IsStr(T) or IsFloat(T) or IsInt(T);
end;

function SafeIdent(const S: TP_String): string;
var i: Integer; c: Char;
begin
  Result := '';
  for i := 1 to S.Len do begin
    c := S[i];
    if c in ['A'..'Z','a'..'z','0'..'9','_'] then Result := Result + c else Result := Result + '_';
  end;
  if Result = '' then Result := 'x';
  if Result[1] in ['0'..'9'] then Result := '_' + Result;
end;

function C3Base(const UN: string): string;
begin
  Result := LowerCase(UN);
  if Length(Result) > 12 then Result := Copy(Result, 1, 12);
end;

function EscapeText(const S: TP_String): string;
var i: Integer; c: Char;
begin
  Result := '';
  for i := 1 to S.Len do begin
    c := S[i];
    if c = '\' then Result := Result + '\\'
    else if c = '"' then Result := Result + '\"'
    else if c in [#13,#10,#9] then Result := Result + ' '
    else Result := Result + c;
  end;
end;

function C3Type(const T: TP_String): string;
begin
  if IsStr(T) then Result := 'char*'
  else if IsFloat(T) then Result := 'double'
  else Result := 'long';
end;

function DefaultVal(const T: TP_String): string;
begin
  if IsStr(T) then Result := '""'
  else if IsFloat(T) then Result := '0.0'
  else Result := '0';
end;

function JsonArgVal(const T: TP_String): string;
begin
  if IsStr(T) then Result := '""'
  else if IsFloat(T) then Result := '0.0'
  else Result := '0';
end;

function JsonResult(const F: TFunctionStructure): string;
begin
  if not F.IsFunction then Result := 'null'
  else if IsStr(F.ReturnType) then Result := '""'
  else if IsFloat(F.ReturnType) then Result := '0.0'
  else Result := '0';
end;

function C3Str(const S: string): string;
begin
  Result := '"' + StringReplace(StringReplace(S, '\', '\\', [rfReplaceAll]), '"', '\"', [rfReplaceAll]) + '"';
end;

type TArryFunctionStructure = array of TFunctionStructure;

function Collect(const Model: TPascal_Func_Model): TArryFunctionStructure;
var i, j: Integer; F: TFunctionStructure; ok: Boolean;
begin
  SetLength(Result, 0);
  if Model = nil then Exit;
  for i := 0 to Model.Funcs.Count - 1 do begin
    F := Model.Funcs[i];
    ok := F.Name.Len > 0;
    for j := 0 to High(F.Params) do
      if not IsSupported(F.Params[j].PascalType) then ok := False;
    if ok and F.IsFunction and not IsSupported(F.ReturnType) then ok := False;
    if ok then begin SetLength(Result, Length(Result)+1); Result[High(Result)] := F; end;
  end;
end;

const
  C3_EXTERNS =
    'extern fn void* lfx_data_create(char* m);' + #13#10 +
    'extern fn void lfx_data_free(void* h);' + #13#10 +
    'extern fn void lfx_data_setpos(void* h, long p);' + #13#10 +
    'extern fn int lfx_write_string(void* h, char* v);' + #13#10 +
    'extern fn char* lfx_read_string_alloc(void* h);' + #13#10 +
    'extern fn void lfx_free(void* p);' + #13#10 +
    'extern fn int lfx_load(char* p);' + #13#10 +
    'extern fn void lfx_shutdown();' + #13#10 +
    'extern fn void* lfx_app_create(char* n, char* d);' + #13#10 +
    'extern fn void lfx_set_option(char* n, char* v);' + #13#10 +
    'extern fn int lfx_register_call(void* app, int id, char* m, char* d);' + #13#10 +
    'extern fn int lfx_poll(void* ev, int t);' + #13#10 +
    'extern fn int lfx_event_reply(int id);' + #13#10 +
    'extern fn int lfx_event_release(int id);' + #13#10 +
    'extern fn void lfx_reset_prepare();' + #13#10 +
    'extern fn int lfx_prepare_service(char* a, char* b);' + #13#10 +
    'extern fn int lfx_prepare_client(char* p, void* a);' + #13#10 +
    'extern fn int lfx_prepare_done();' + #13#10 +
    'extern fn void* lfx_call(char* a, void* p, ulong t);';

function GenerateC3JsonServiceCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; FL: TArryFunctionStructure; i, j: Integer; F: TFunctionStructure;
    UN, id, ps, desc: string;
begin
  L := TPascalStringList.Create; FL := Collect(Model); UN := SafeIdent(Model.UnitName);
  try
    L.Add('// Generated by LingoFuse pascal_c_to_json_abi (C3).');
    L.Add('module ' + C3Base(UN) + '_jsvc;');
    L.Add('import std::io;');
    L.Add(C3_EXTERNS);
    L.Add('const char* LF_APP_NAME = ' + C3Str(UN) + ';');
    L.Add('const char* LF_APP_DESC = ' + C3Str('JSON ABI service for ' + UN) + ';');
    L.Add('const char* LF_ENDPOINT = ' + C3Str('ipc:' + UN + '_http_json') + ';');
    L.Add('');
    for i := 0 to High(FL) do begin
      F := FL[i]; id := SafeIdent(F.Name);
      L.Add('fn void cb_' + id + '(void* inp, void* outp)');
      L.Add('{');
      L.Add('    lfx_write_string(outp, ' + C3Str('{"code":0,"result":' + JsonResult(F) + '}') + ');');
      L.Add('}');
      L.Add('');
    end;
    L.Add('fn int register_json_apis(void* app)');
    L.Add('{');
    L.Add('    int ok = 1;');
    for i := 0 to High(FL) do begin
      F := FL[i]; id := SafeIdent(F.Name);
      desc := EscapeText(F.Comment);
      if Trim(desc) = '' then desc := 'JSON ABI api for ' + F.Name.Text;
      L.Add('    if (lfx_register_call(app, ' + IntToStr(100 + i) + ', ' + C3Str(F.Name.Text) + ', ' + C3Str(desc) + ') == 0) ok = 0;');
    end;
    L.Add('    return ok;');
    L.Add('}');
    L.Add('');
    L.Add('fn void dispatch_call(int hid, void* inp, void* outp)');
    L.Add('{');
    for i := 0 to High(FL) do begin
      F := FL[i]; id := SafeIdent(F.Name);
      if i = 0 then L.Add('    if (hid == ' + IntToStr(100 + i) + ') { cb_' + id + '(inp, outp); return; }')
      else L.Add('    else if (hid == ' + IntToStr(100 + i) + ') { cb_' + id + '(inp, outp); return; }');
    end;
    L.Add('}');
    L.Add('struct LfxEvent');
    L.Add('{');
    L.Add('    int kind; int handler; int event_id; int status;');
    L.Add('    void* input; void* output; long payload_size; char[256] addr;');
    L.Add('}');
    L.Add('fn void poll_one(int timeout_ms)');
    L.Add('{');
    L.Add('    LfxEvent ev;');
    L.Add('    if (lfx_poll((LfxEvent*)&ev, timeout_ms) != 1) return;');
    L.Add('    if (ev.kind == 1) { dispatch_call(ev.handler, ev.input, ev.output); lfx_event_reply(ev.event_id); }');
    L.Add('    else { lfx_event_release(ev.event_id); }');
    L.Add('}');
    L.Add('');
    Result := L;
  finally end;
end;

function GenerateC3JsonCallCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; FL: TArryFunctionStructure; i, j: Integer; F: TFunctionStructure;
    UN, id, ps, args, body, payload, url: string;
begin
  L := TPascalStringList.Create; FL := Collect(Model); UN := SafeIdent(Model.UnitName);
  try
    L.Add('// Generated by LingoFuse pascal_c_to_json_abi (C3).');
    L.Add('module ' + C3Base(UN) + '_jcall;');
    L.Add('import std::io;');
    L.Add(C3_EXTERNS);
    L.Add('const char* LF_BRIDGE_APP = "__lf_http_bridge__";');
    L.Add('const char* LF_BRIDGE_API = "__lf_outbound_post__";');
    L.Add('int g_last_ok = 0;');
    L.Add('');
    for i := 0 to High(FL) do begin
      F := FL[i]; id := SafeIdent(F.Name); ps := ''; args := '';
      for j := 0 to High(F.Params) do begin
        if j > 0 then begin ps := ps + ', '; args := args + ','; end;
        ps := ps + C3Type(F.Params[j].PascalType) + ' p' + IntToStr(j+1);
        args := args + JsonArgVal(F.Params[j].PascalType);
      end;
      if F.IsFunction then L.Add('fn ' + C3Type(F.ReturnType) + ' call_' + id + '(' + ps + ')')
      else L.Add('fn void call_' + id + '(' + ps + ')');
      L.Add('{');
      L.Add('    g_last_ok = 0;');
      url := 'http://127.0.0.1:8081/' + UN + '/' + F.Name.Text;
      body := '{"args":[' + args + ']}';
      payload := '{"url":"' + url + '","method":"POST","headers":{"Content-Type":"application/json"},"body":' + body + ',"timeout":25.0}';
      L.Add('    char* payload = ' + C3Str(payload) + ';');
      L.Add('    void* req = lfx_data_create(LF_BRIDGE_API);');
      L.Add('    lfx_write_string(req, payload); lfx_data_setpos(req, 0);');
      L.Add('    void* r = lfx_call(LF_BRIDGE_APP, req, 30000); lfx_data_free(req);');
      if F.IsFunction then L.Add('    if (r == null) { return ' + DefaultVal(F.ReturnType) + '; }')
      else L.Add('    if (r == null) { return; }');
      L.Add('    lfx_data_setpos(r, 0); char* resp = lfx_read_string_alloc(r); lfx_data_free(r);');
      if F.IsFunction then L.Add('    if (resp == null) { return ' + DefaultVal(F.ReturnType) + '; }')
      else L.Add('    if (resp == null) { return; }');
      L.Add('    lfx_free(resp); g_last_ok = 1;');
      if F.IsFunction then L.Add('    return ' + DefaultVal(F.ReturnType) + ';');
      L.Add('}');
      L.Add('');
    end;
    Result := L;
  finally end;
end;

function GenerateC3JsonServiceTestCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; UN: string;
begin
  L := TPascalStringList.Create; UN := SafeIdent(Model.UnitName);
  try
    L.Add('// Generated service test (C3 JSON ABI).');
    L.Add('module ' + C3Base(UN) + '_jsvc_t;');
    L.Add('import std::io;');
    L.Add('import ' + C3Base(UN) + '_jsvc;');
    L.Add('extern fn void* lfx_app_create(char* n, char* d);');
    L.Add('extern fn int lfx_load(char* p);');
    L.Add('extern fn void lfx_set_option(char* n, char* v);');
    L.Add('extern fn void lfx_reset_prepare();');
    L.Add('extern fn int lfx_prepare_service(char* a, char* b);');
    L.Add('extern fn int lfx_prepare_client(char* p, void* a);');
    L.Add('extern fn int lfx_prepare_done();');
    L.Add('extern fn void lfx_shutdown();');
    L.Add('');
    L.Add('fn int main()');
    L.Add('{');
    L.Add('    if (lfx_load("X:/LingoFuse/Binary/LingoFuse64.dll") == 0) { io::printfn("[FATAL] load"); return 1; }');
    L.Add('    lfx_set_option("Quiet", "true"); lfx_set_option("Overlap_Connection", "true"); lfx_set_option("Wait_Connection_ReadyOk", "0"); lfx_reset_prepare();');
    L.Add('    if (lfx_prepare_service("ipc:' + UN + '_http_json", "ipc:' + UN + '_http_json") <= 0) { io::printfn("[FATAL] prepareService"); return 1; }');
    L.Add('    void* app = lfx_app_create("' + UN + '", "JSON ABI service for ' + UN + '");');
    L.Add('    if (' + C3Base(UN) + '_jsvc::register_json_apis(app) == 0) { io::printfn("[FATAL] registerJson"); return 1; }');
    L.Add('    if (lfx_prepare_client("ipc:' + UN + '_http_json", app) <= 0) { io::printfn("[FATAL] prepareClient"); return 1; }');
    L.Add('    if (lfx_prepare_done() <= 0) { io::printfn("[FATAL] prepareDone"); return 1; }');
    L.Add('    io::printfn("[OK] JSON ABI service ready on ipc:' + UN + '_http_json");');
    L.Add('    int left = 5000; while (left > 0) { ' + C3Base(UN) + '_jsvc::poll_one(20); left = left - 1; }');
    L.Add('    lfx_shutdown(); return 0;');
    L.Add('}');
    Result := L;
  finally end;
end;

function GenerateC3JsonCallTestCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; FL: TArryFunctionStructure; i, j: Integer; F: TFunctionStructure;
    UN, id, callArgs: string;
begin
  L := TPascalStringList.Create; FL := Collect(Model); UN := SafeIdent(Model.UnitName);
  try
    L.Add('// Generated call test (C3 JSON ABI).');
    L.Add('module ' + C3Base(UN) + '_jcall_t;');
    L.Add('import std::io;');
    L.Add('import ' + C3Base(UN) + '_jcall;');
    L.Add('extern fn int lfx_load(char* p);');
    L.Add('extern fn void lfx_set_option(char* n, char* v);');
    L.Add('extern fn void lfx_reset_prepare();');
    L.Add('extern fn void* lfx_app_create(char* n, char* d);');
    L.Add('extern fn int lfx_prepare_client(char* p, void* a);');
    L.Add('extern fn int lfx_prepare_done();');
    L.Add('extern fn void lfx_shutdown();');
    L.Add('int g_pass = 0; int g_fail = 0;');
    L.Add('fn void ok(String name) { g_pass = g_pass + 1; io::printfn("[PASS] %s", name); }');
    L.Add('fn void bad(String name) { g_fail = g_fail + 1; io::printfn("[FAIL] %s", name); }');
    L.Add('');
    L.Add('fn int main()');
    L.Add('{');
    L.Add('    if (lfx_load("X:/LingoFuse/Binary/LingoFuse64.dll") == 0) { io::printfn("[FATAL] load"); return 1; }');
    L.Add('    lfx_set_option("Quiet", "true"); lfx_set_option("Overlap_Connection", "true"); lfx_set_option("Wait_Connection_ReadyOk", "0"); lfx_reset_prepare();');
    L.Add('    void* app = lfx_app_create("' + UN + '_json_call_test", "json call test");');
    L.Add('    if (lfx_prepare_client("ipc:' + UN + '_http_json", app) <= 0) { io::printfn("[FATAL] prepareClient"); return 1; }');
    L.Add('    if (lfx_prepare_done() <= 0) { io::printfn("[FATAL] prepareDone"); return 1; }');
    for i := 0 to High(FL) do begin
      F := FL[i]; id := SafeIdent(F.Name); callArgs := '';
      for j := 0 to High(F.Params) do begin
        if j > 0 then callArgs := callArgs + ', ';
        if IsStr(F.Params[j].PascalType) then callArgs := callArgs + '"x"'
        else if IsFloat(F.Params[j].PascalType) then callArgs := callArgs + '1.5'
        else callArgs := callArgs + IntToStr(j+1);
      end;
      if F.IsFunction then
        L.Add('    { ' + C3Type(F.ReturnType) + ' _v = ' + C3Base(UN) + '_jcall::call_' + id + '(' + callArgs + '); if (' + C3Base(UN) + '_jcall::g_last_ok) { ok("' + EscapeText(F.Name) + '"); } else { bad("' + EscapeText(F.Name) + '"); } }')
      else
        L.Add('    ' + C3Base(UN) + '_jcall::call_' + id + '(' + callArgs + '); if (' + C3Base(UN) + '_jcall::g_last_ok) { ok("' + EscapeText(F.Name) + '"); } else { bad("' + EscapeText(F.Name) + '"); }');
    end;
    L.Add('    io::printfn("Passed: %d, Failed: %d", g_pass, g_fail);');
    L.Add('    lfx_shutdown();');
    L.Add('    if (g_fail == 0) { io::printfn("[OK] JSON ABI call test complete"); return 0; }');
    L.Add('    io::printfn("[FAIL] JSON ABI call test failed"); return 1;');
    L.Add('}');
    Result := L;
  finally end;
end;

function GenerateC3JsonSetupScript(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; UN: string;
begin
  L := TPascalStringList.Create; UN := SafeIdent(Model.UnitName);
  L.Add('# setup_c3_json_tests.ps1 - generated by LingoFuse pascal_c_to_json_abi');
  L.Add('$ErrorActionPreference = "Stop"');
  L.Add('$c3c = "D:\Temp\lf\toolchains\c3\c3\c3c.exe"');
  L.Add('$lib = "D:\Temp\lf\c3\build"');
  L.Add('& $c3c compile "X:\LingoFuse\c3\lingofuse\lingofuse.c3" "$PSScriptRoot\' + UN + '_http_json_service.c3" "$PSScriptRoot\' + UN + '_http_json_service_test.c3" -L $lib -l lf_bridge -o "$PSScriptRoot\json_service_test.exe"');
  L.Add('& $c3c compile "X:\LingoFuse\c3\lingofuse\lingofuse.c3" "$PSScriptRoot\' + UN + '_http_json_call.c3" "$PSScriptRoot\' + UN + '_http_json_call_test.c3" -L $lib -l lf_bridge -o "$PSScriptRoot\json_call_test.exe"');
  Result := L;
end;

initialization
  RegisterCodeGenEntry('c3', 'C3 JSON ABI service code', asService, akServiceCode, '_http_json_service.c3', False, @GenerateC3JsonServiceCode);
  RegisterCodeGenEntry('c3', 'C3 JSON ABI call code', asCall, akCallCode, '_http_json_call.c3', False, @GenerateC3JsonCallCode);
  RegisterCodeGenEntry('c3', 'C3 JSON ABI service test program', asBoth, akTestCode, '_http_json_service_test.c3', False, @GenerateC3JsonServiceTestCode);
  RegisterCodeGenEntry('c3', 'C3 JSON ABI call test program', asBoth, akTestCode, '_http_json_call_test.c3', False, @GenerateC3JsonCallTestCode);
  RegisterCodeGenEntry('c3', 'C3 JSON ABI test setup script', asBoth, akBuildScript, 'setup_c3_json_tests.ps1', True, @GenerateC3JsonSetupScript);
end.


