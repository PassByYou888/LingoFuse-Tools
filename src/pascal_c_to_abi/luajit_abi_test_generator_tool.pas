unit luajit_abi_test_generator_tool;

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

function GenerateABIServiceTestLuaJitCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestLuaJitCode(Model: TPascal_Func_Model): TPascalStringList;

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

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := T.Same('integer') or T.Same('longint') or T.Same('int64') or
    T.Same('cardinal') or T.Same('dword') or T.Same('longword') or
    T.Same('word') or T.Same('smallint') or T.Same('shortint') or T.Same('int8') or
    T.Same('byte') or T.Same('uint64') or T.Same('double') or T.Same('extended') or
    T.Same('real') or T.Same('single') or IsStringABIType(T) or ABI_Type_Is_LF_Binary_Data(T);
end;

function IsFloatABIType(const T: TP_String): boolean;
begin
  Result := T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single');
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeLowerFirst(const S: TP_String): TP_String;
begin
  Result := S;
  if Result.Len > 0 then
  begin
    if (Result[1] >= 'A') and (Result[1] <= 'Z') then
      Result[1] := Chr(Ord(Result[1]) + 32);
  end;
end;

function LuaStrLit(const S: TP_String): TP_String;
var
  i: integer;
  c: TP_Char;
begin
  Result := '"';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if c = '"' then
    begin
      Result.Append('\');
      Result.Append('"');
    end
    else if c = '\' then
    begin
      Result.Append('\');
      Result.Append('\');
    end
    else if c = #10 then
    begin
      Result.Append('\');
      Result.Append('n');
    end
    else if c = #13 then
    begin
      Result.Append('\');
      Result.Append('r');
    end
    else if c = #9 then
    begin
      Result.Append('\');
      Result.Append('t');
    end
    else
      Result.Append(c);
  end;
  Result.Append('"');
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

function SampleArg(const T: TP_String; Index: integer): string;
begin
  if T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single') then
    Result := '1.5'
  else if IsStringABIType(T) then
    Result := '"test"'
  else if ABI_Type_Is_LF_Binary_Data(T) then
    Result := 'string.char(1, 2)'
  else
    Result := umlIntToStr(Index + 1).Text;
end;

function BuildArgList(const F: TFunctionStructure; const Prefix: string): string;
var
  i: integer;
begin
  Result := Prefix;
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + SampleArg(F.Params[i].PascalType, i);
  end;
end;

procedure EmitServiceTestHelpers(Lines: TPascalStringList);
begin
  Lines.Add('local function write_ok(outp) outp:write_u8(0) end');
  Lines.Add('');
  Lines.Add('local function write_err(outp, msg)');
  Lines.Add('  outp:write_u8(255)');
  Lines.Add('  outp:write_string(tostring(msg))');
  Lines.Add('end');
  Lines.Add('');
end;

function GenerateABIServiceTestLuaJitCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, AppName, Endpoint, P2PName: TP_String;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  AppName := NormalizedUnit + '_abi';
  Endpoint := 'ipc:' + AppName.Text;
  P2PName := NormalizedUnit + '_service_test_p2p';
  Lines := TPascalStringList.Create;
  try
    Lines.Add('-- Generated by LingoFuse pascal_c_to_abi (LuaJIT). Do not edit by hand.');
    Lines.Add('local lf = require("lingofuse")');
    Lines.Add('local svc = require(' + LuaStrLit(NormalizedUnit + '_abi_service') + ')');
    Lines.Add('');
    Lines.Add('local ServiceEndpoint = ' + LuaStrLit(Endpoint));
    Lines.Add('local ServiceAppName = ' + LuaStrLit(AppName));
    Lines.Add('local ServiceP2PName = ' + LuaStrLit(P2PName));
    Lines.Add('local g_fw = lf.new_framework()');
    Lines.Add('');
    EmitServiceTestHelpers(Lines);
    Lines.Add('local function cb_whoami(inp, outp)');
    Lines.Add('  local ok, err = pcall(function()');
    Lines.Add('    local uid = inp:p2p_uid()');
    Lines.Add('    outp:write_u8(0)');
    Lines.Add('    outp:write_uid(uid)');
    Lines.Add('    outp:write_string(inp:p2p_name())');
    Lines.Add('  end)');
    Lines.Add('  if not ok then write_err(outp, err) end');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function cb_ask_call_me(inp)');
    Lines.Add('  local ok, err = pcall(function()');
    Lines.Add('    local uid = inp:p2p_uid()');
    Lines.Add('    inp:read_string()');
    Lines.Add('    local req = lf.new_data_handle("LF_TEST_REPORT_SERVICE_IDENTITY")');
    Lines.Add('    req:write_string("service initiates call")');
    Lines.Add('    req:rewind()');
    Lines.Add('    g_fw:send_uid_async(uid, req, 900001, function(_, res)');
    Lines.Add('      if res ~= nil and not res:is_nil() then res:close() end');
    Lines.Add('    end)');
    Lines.Add('    req:close()');
    Lines.Add('  end)');
    Lines.Add('  if not ok then io.stderr:write("[SERVICE] ask_call_me: " .. tostring(err) .. "\\n") end');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function cb_report_identity(inp, outp)');
    Lines.Add('  write_ok(outp)');
    Lines.Add('  outp:write_string("identity received")');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function fail_exit(app, msg)');
    Lines.Add('  io.stderr:write("[FATAL] " .. msg .. "\\n")');
    Lines.Add('  if app ~= nil then app:close() end');
    Lines.Add('  lf.shutdown()');
    Lines.Add('  os.exit(1)');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function main()');
    Lines.Add('  print("=== ' + UnitName.Text + ' ABI service test (LuaJIT) ===")');
    Lines.Add('  if not lf.is_loaded() then');
    Lines.Add('    local rt = os.getenv("LF_RUNTIME")');
    Lines.Add('    if rt == nil or rt == "" then rt = "LingoFuse64.dll" end');
    Lines.Add('    if not lf.load_runtime(rt) then');
    Lines.Add('      io.stderr:write("[FATAL] LingoFuse64.dll not found: " .. tostring(lf.last_error()) .. "\\n")');
    Lines.Add('      os.exit(1)');
    Lines.Add('    end');
    Lines.Add('  end');
    Lines.Add('  lf.set_quiet(true)');
    Lines.Add('  lf.set_overlap_connection(true)');
    Lines.Add('  lf.set_wait_connection_ready_ok(false)');
    Lines.Add('  lf.reset_prepare()');
    Lines.Add('  if lf.prepare_service(ServiceEndpoint, ServiceEndpoint) < 0 then');
    Lines.Add('    io.stderr:write("[FATAL] prepare_service failed\\n")');
    Lines.Add('    os.exit(1)');
    Lines.Add('  end');
    Lines.Add('  local app = svc.create_and_register_app(g_fw)');
    Lines.Add('  if app == nil then fail_exit(nil, "create_and_register_app failed") end');
    Lines.Add('  g_fw:register_call(app, "LF_TEST_WHOAMI", "service-side whoami helper", cb_whoami)');
    Lines.Add('  g_fw:register_notify(app, "LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", cb_ask_call_me)');
    Lines.Add('  g_fw:register_call(app, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", cb_report_identity)');
    Lines.Add('  lf.set_p2p_name(ServiceP2PName)');
    Lines.Add('  svc.register_p2p_apis(g_fw)');
    Lines.Add('  g_fw:register_p2p_call("LF_TEST_WHOAMI", "service-side whoami helper", cb_whoami)');
    Lines.Add('  g_fw:register_p2p_notify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", cb_ask_call_me)');
    Lines.Add('  if lf.prepare_client(ServiceEndpoint, app) < 0 then fail_exit(app, "prepare_client failed") end');
    Lines.Add('  if not lf.prepare_done() then fail_exit(app, "prepare_done failed") end');
    Lines.Add('  print("[OK] Service ready on " .. ServiceEndpoint)');
    Lines.Add('  print("[OK] App name : " .. ServiceAppName)');
    Lines.Add('  print("[OK] P2P name : " .. ServiceP2PName)');
    Lines.Add('  local run_sec = tonumber(os.getenv("LF_TEST_SECONDS") or "")');
    Lines.Add('  if run_sec ~= nil and run_sec > 0 then');
    Lines.Add('    local end_at = lf.now_ms() + math.floor(run_sec * 1000)');
    Lines.Add('    while lf.now_ms() < end_at do g_fw:pump_once(50) end');
    Lines.Add('  else');
    Lines.Add('    print("[OK] Press Enter to shut down")');
    Lines.Add('    io.read()');
    Lines.Add('  end');
    Lines.Add('  app:close()');
    Lines.Add('  lf.shutdown()');
    Lines.Add('  print("[OK] Shutdown complete")');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('main()');
    Result := Lines;
  finally
  end;
end;

procedure EmitSyncTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, PrefixArgs: string);
var
  CallArgs, Lbl: string;
begin
  CallArgs := BuildArgList(F, PrefixArgs);
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add('  do');
  Lines.Add('    local ok, err = pcall(function()');
  Lines.Add('      abi.' + BaseName.Text + '(' + CallArgs + ')');
  Lines.Add('    end)');
  Lines.Add('    if ok then report_pass(' + LuaStrLit(Lbl).Text + ') else report_fail(' +
    LuaStrLit(Lbl).Text + ', tostring(err)) end');
  Lines.Add('  end');
end;

procedure EmitAsyncTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, PrefixArgs: string);
var
  CallArgs, Lbl: string;
begin
  CallArgs := BuildArgList(F, PrefixArgs);
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add('  do');
  Lines.Add('    local done = false');
  Lines.Add('    local aok = false');
  Lines.Add('    local amsg = ""');
  if CallArgs <> '' then
    Lines.Add('    local tag = abi.' + BaseName.Text + '(g_fw, ' + CallArgs +
      ', function(okv, v, em) done = true; aok = okv; amsg = em end)')
  else
    Lines.Add('    local tag = abi.' + BaseName.Text +
      '(g_fw, function(okv, v, em) done = true; aok = okv; amsg = em end)');
  Lines.Add('    if tag == nil then');
  Lines.Add('      report_fail(' + LuaStrLit(Lbl).Text + ', "dispatch rejected")');
  Lines.Add('    else');
  Lines.Add('      local end_at = lf.now_ms() + 5000');
  Lines.Add('      while not done and lf.now_ms() < end_at do g_fw:pump_once(20) end');
  Lines.Add('      if done and aok then');
  Lines.Add('        report_pass(' + LuaStrLit(Lbl).Text + ')');
  Lines.Add('      elseif done then');
  Lines.Add('        report_fail(' + LuaStrLit(Lbl).Text + ', amsg)');
  Lines.Add('      else');
  Lines.Add('        report_fail(' + LuaStrLit(Lbl).Text + ', "timeout")');
  Lines.Add('      end');
  Lines.Add('    end');
  Lines.Add('  end');
end;

procedure EmitNotifyTest(Lines: TPascalStringList;
  const F: TFunctionStructure; const BaseName: TP_String;
  const LabelSuffix, PrefixArgs: string);
var
  CallArgs, Lbl: string;
begin
  CallArgs := BuildArgList(F, PrefixArgs);
  Lbl := F.Name.Text + LabelSuffix;
  Lines.Add('  do');
  Lines.Add('    local ok, err = pcall(function()');
  Lines.Add('      abi.' + BaseName.Text + '(' + CallArgs + ')');
  Lines.Add('    end)');
  Lines.Add('    if ok then report_pass(' + LuaStrLit(Lbl).Text + ') else report_fail(' +
    LuaStrLit(Lbl).Text + ', tostring(err)) end');
  Lines.Add('  end');
end;

function GenerateABICallTestLuaJitCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, AppName, Endpoint, P2PName, BaseName, WaitApi: TP_String;
  i: integer;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  AppName := NormalizedUnit + '_abi';
  Endpoint := 'ipc:' + AppName.Text;
  P2PName := NormalizedUnit + '_service_test_p2p';
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  if Length(Funcs) > 0 then WaitApi := ApiNames[0] else WaitApi := 'Add';
  Lines := TPascalStringList.Create;
  try
    Lines.Add('-- Generated by LingoFuse pascal_c_to_abi (LuaJIT). Do not edit by hand.');
    Lines.Add('local lf = require("lingofuse")');
    Lines.Add('local abi = require(' + LuaStrLit(NormalizedUnit + '_abi_call') + ')');
    Lines.Add('');
    Lines.Add('local CallEndpoint = ' + LuaStrLit(Endpoint));
    Lines.Add('local CallAppName = ' + LuaStrLit(AppName));
    Lines.Add('local CallP2PName = ' + LuaStrLit(P2PName));
    Lines.Add('local ClientAppName = "LF_TEST_CLIENT_SELF"');
    Lines.Add('');
    Lines.Add('local g_pass = 0');
    Lines.Add('local g_fail = 0');
    Lines.Add('local g_skip = 0');
    Lines.Add('local g_has_uid = false');
    Lines.Add('local g_service_uid = nil');
    Lines.Add('local g_report_done = false');
    Lines.Add('local g_report_uid = nil');
    Lines.Add('local g_report_uid_valid = false');
    Lines.Add('local g_fw = lf.new_framework()');
    Lines.Add('');
    Lines.Add('local function report_pass(label)');
    Lines.Add('  g_pass = g_pass + 1');
    Lines.Add('  print("[PASS] " .. label)');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function report_fail(label, reason)');
    Lines.Add('  g_fail = g_fail + 1');
    Lines.Add('  io.stderr:write("[FAIL] " .. label .. " -- " .. tostring(reason) .. "\\n")');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function report_skip(label, reason)');
    Lines.Add('  g_skip = g_skip + 1');
    Lines.Add('  print("[SKIP] " .. label .. " -- " .. tostring(reason))');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function is_valid_uid(uid)');
    Lines.Add('  return uid ~= nil and #uid == 32 and uid ~= string.rep(string.char(0), 32)');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function cb_report_identity(inp, outp)');
    Lines.Add('  local ok, err = pcall(function()');
    Lines.Add('    local uid = inp:p2p_uid()');
    Lines.Add('    if is_valid_uid(uid) then');
    Lines.Add('      g_report_uid = uid');
    Lines.Add('      g_report_uid_valid = true');
    Lines.Add('    end');
    Lines.Add('    outp:write_u8(0)');
    Lines.Add('    outp:write_string("identity received")');
    Lines.Add('    g_report_done = true');
    Lines.Add('  end)');
    Lines.Add('  if not ok then');
    Lines.Add('    pcall(function() outp:write_u8(255); outp:write_string(tostring(err)) end)');
    Lines.Add('  end');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function probe_service_uid()');
    Lines.Add('  local req = lf.new_data_handle("LF_TEST_WHOAMI")');
    Lines.Add('  local ok, ret = pcall(function()');
    Lines.Add('    local res = lf.call(CallAppName, req, 5000)');
    Lines.Add('    local ok2, val = pcall(function()');
    Lines.Add('      if res == nil or res:is_nil() then return false end');
    Lines.Add('      if res:size() == 0 then return false end');
    Lines.Add('      res:rewind()');
    Lines.Add('      if res:read_u8() ~= 0 then return false end');
    Lines.Add('      local uid = res:read_uid()');
    Lines.Add('      res:read_string()');
    Lines.Add('      return is_valid_uid(uid)');
    Lines.Add('    end)');
    Lines.Add('    if res ~= nil and not res:is_nil() then res:close() end');
    Lines.Add('    if not ok2 then return false end');
    Lines.Add('    return val');
    Lines.Add('  end)');
    Lines.Add('  req:close()');
    Lines.Add('  if not ok then');
    Lines.Add('    io.stderr:write("[INFO] whoami probe: " .. tostring(ret) .. "\\n")');
    Lines.Add('    return false');
    Lines.Add('  end');
    Lines.Add('  return ret == true');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('local function ask_service_call_me()');
    Lines.Add('  g_report_done = false');
    Lines.Add('  g_report_uid_valid = false');
    Lines.Add('  local req = lf.new_data_handle("LF_TEST_ASK_SERVICE_CALL_ME")');
    Lines.Add('  local ok, err = pcall(function()');
    Lines.Add('    req:write_string("LF_TEST_REPORT_SERVICE_IDENTITY")');
    Lines.Add('    req:rewind()');
    Lines.Add('    lf.notify(CallAppName, req)');
    Lines.Add('  end)');
    Lines.Add('  req:close()');
    Lines.Add('  if not ok then');
    Lines.Add('    io.stderr:write("[INFO] ask_service_call_me: " .. tostring(err) .. "\\n")');
    Lines.Add('    return false');
    Lines.Add('  end');
    Lines.Add('  local end_at = lf.now_ms() + 5000');
    Lines.Add('  while not g_report_done and lf.now_ms() < end_at do g_fw:pump_once(50) end');
    Lines.Add('  if g_report_done and g_report_uid_valid then');
    Lines.Add('    g_service_uid = g_report_uid');
    Lines.Add('    g_has_uid = true');
    Lines.Add('    return true');
    Lines.Add('  end');
    Lines.Add('  return false');
    Lines.Add('end');
    Lines.Add('');

    for i := 0 to High(Funcs) do
    begin
      BaseName := MakeLowerFirst(ApiNames[i]);
      Lines.Add('local function test_' + ApiNames[i].Text + '()');
      if Funcs[i].IsFunction then
      begin
        EmitSyncTest(Lines, Funcs[i], BaseName, '(app)', '');
        EmitAsyncTest(Lines, Funcs[i], BaseName + '_async', '(app_async)', '');
        Lines.Add('  if not g_has_uid then');
        Lines.Add('    report_skip(' + LuaStrLit(Funcs[i].Name + '(uid)').Text + ', "no service UID")');
        Lines.Add('    report_skip(' + LuaStrLit(Funcs[i].Name + '(uid_async)').Text + ', "no service UID")');
        Lines.Add('  else');
        EmitSyncTest(Lines, Funcs[i], BaseName + '_uid', '(uid)', 'g_service_uid');
        EmitAsyncTest(Lines, Funcs[i], BaseName + '_uid_async', '(uid_async)', 'g_service_uid');
        Lines.Add('  end');
        EmitSyncTest(Lines, Funcs[i], BaseName + '_p2p', '(p2pname)', 'CallP2PName');
        EmitAsyncTest(Lines, Funcs[i], BaseName + '_p2p_async', '(p2pname_async)', 'CallP2PName');
      end
      else
      begin
        EmitNotifyTest(Lines, Funcs[i], BaseName, '(app)', '');
        EmitNotifyTest(Lines, Funcs[i], BaseName + '_seq', '(app_seqnotify)', '');
        Lines.Add('  if not g_has_uid then');
        Lines.Add('    report_skip(' + LuaStrLit(Funcs[i].Name + '(uid)').Text + ', "no service UID")');
        Lines.Add('  else');
        EmitNotifyTest(Lines, Funcs[i], BaseName + '_uid', '(uid)', 'g_service_uid');
        Lines.Add('  end');
        EmitNotifyTest(Lines, Funcs[i], BaseName + '_p2p', '(p2pname)', 'CallP2PName');
      end;
      Lines.Add('end');
      Lines.Add('');
    end;

    Lines.Add('local function main()');
    Lines.Add('  print("=== ' + UnitName.Text + ' ABI client test (LuaJIT) ===")');
    Lines.Add('  print("Endpoint: " .. CallEndpoint)');
    Lines.Add('  print("AppName : " .. CallAppName)');
    Lines.Add('  print("P2PName : " .. CallP2PName)');
    Lines.Add('  if not lf.is_loaded() then');
    Lines.Add('    local rt = os.getenv("LF_RUNTIME")');
    Lines.Add('    if rt == nil or rt == "" then rt = "LingoFuse64.dll" end');
    Lines.Add('    if not lf.load_runtime(rt) then');
    Lines.Add('      io.stderr:write("[FATAL] LingoFuse64.dll not found: " .. tostring(lf.last_error()) .. "\\n")');
    Lines.Add('      os.exit(1)');
    Lines.Add('    end');
    Lines.Add('  end');
    Lines.Add('  lf.set_quiet(true)');
    Lines.Add('  lf.set_overlap_connection(true)');
    Lines.Add('  lf.set_wait_connection_ready_ok(false)');
    Lines.Add('  lf.reset_prepare()');
    Lines.Add('  local client_app = g_fw:new_app(ClientAppName, "client test app")');
    Lines.Add('  g_fw:register_call(client_app, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", cb_report_identity)');
    Lines.Add('  if lf.prepare_client(CallEndpoint, client_app) < 0 then');
    Lines.Add('    io.stderr:write("[FATAL] prepare_client failed\\n")');
    Lines.Add('    client_app:close()');
    Lines.Add('    lf.shutdown()');
    Lines.Add('    os.exit(1)');
    Lines.Add('  end');
    Lines.Add('  if not lf.prepare_done() then');
    Lines.Add('    io.stderr:write("[FATAL] prepare_done failed\\n")');
    Lines.Add('    client_app:close()');
    Lines.Add('    lf.shutdown()');
    Lines.Add('    os.exit(1)');
    Lines.Add('  end');
    Lines.Add('  print("[READY] Client online")');
    Lines.Add('  if not lf.wait_for_api(CallAppName, ' + LuaStrLit(WaitApi).Text + ', 20000) then');
    Lines.Add('    io.stderr:write("[WARN] service not detected; proceeding anyway\\n")');
    Lines.Add('  else');
    Lines.Add('    print("[OK] service app visible")');
    Lines.Add('  end');
    Lines.Add('  if probe_service_uid() then');
    Lines.Add('    print("[OK] service reachable (whoami)")');
    Lines.Add('  else');
    Lines.Add('    print("[WARN] whoami probe failed")');
    Lines.Add('  end');
    Lines.Add('  if ask_service_call_me() then');
    Lines.Add('    print("[OK] service callback probe; UID captured")');
    Lines.Add('  else');
    Lines.Add('    print("[WARN] no service UID; UID tests will be skipped")');
    Lines.Add('  end');
    Lines.Add('  lf.sleep_ms(500)');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      Lines.Add('  test_' + ApiNames[i].Text + '()');
    Lines.Add('');
    Lines.Add('  print("Passed: " .. g_pass .. ", Failed: " .. g_fail .. ", Skipped: " .. g_skip)');
    Lines.Add('  client_app:close()');
    Lines.Add('  lf.shutdown()');
    Lines.Add('  if g_fail == 0 then');
    Lines.Add('    print("[OK] Client test complete")');
    Lines.Add('    os.exit(0)');
    Lines.Add('  else');
    Lines.Add('    os.exit(2)');
    Lines.Add('  end');
    Lines.Add('end');
    Lines.Add('');
    Lines.Add('main()');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('luajit', 'xxx_abi_service_test.lua', gkTest,
    'LuaJIT ABI service test program', @GenerateABIServiceTestLuaJitCode);
  RegisterGenerator('luajit', 'xxx_abi_call_test.lua', gkTest,
    'LuaJIT ABI call test program', @GenerateABICallTestLuaJitCode);
end.