unit luajit_mcp_generator_tool;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

{$IFDEF FPC}
  {$CODEPAGE UTF8}
{$ENDIF FPC}

interface

uses
  SysUtils,
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Status, Z.ListEngine, Z.Pascal_Func_Model,
  mcp_generator_common_tool;

function GenerateLuaJitMCPCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateLuaJitMCPReadme(Model: TPascal_Func_Model): TPascalStringList;

implementation

function LuaLiteral(const S: string): string;
begin
  Result := '"' + StringReplace(StringReplace(StringReplace(StringReplace(S, '\', '\\', [rfReplaceAll]), '"', '\"', [rfReplaceAll]), #13, '\r', [rfReplaceAll]), #10, '\n', [rfReplaceAll]) + '"';
end;

procedure AddJsonRuntime(L: TPascalStringList);
begin
  L.Add('-- ---- minimal self-contained JSON (LuaJIT ships no cjson) ----');
  L.Add('local JsonObj = {}');
  L.Add('local Json = {}');
  L.Add('local function json_escape(s)');
  L.Add('  s = s:gsub("\\", "\\\\"):gsub(''"'', ''\\"'')');
  L.Add('  s = s:gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t")');
  L.Add('  return s');
  L.Add('end');
  L.Add('function Json.encode(v)');
  L.Add('  local t = type(v)');
  L.Add('  if v == nil then return "null"');
  L.Add('  elseif t == "boolean" then return v and "true" or "false"');
  L.Add('  elseif t == "number" then');
  L.Add('    if v ~= v or v == math.huge or v == -math.huge then return "null" end');
  L.Add('    if math.floor(v) == v and math.abs(v) < 9007199254740992 then return string.format("%d", v) end');
  L.Add('    return string.format("%.17g", v)');
  L.Add('  elseif t == "string" then return ''"'' .. json_escape(v) .. ''"''');
  L.Add('  elseif t == "table" then');
  L.Add('    local is_arr = #v > 0');
  L.Add('    local parts = {}');
  L.Add('    if is_arr then');
  L.Add('      for i = 1, #v do parts[i] = Json.encode(v[i]) end');
  L.Add('      return "[" .. table.concat(parts, ",") .. "]"');
  L.Add('    end');
  L.Add('    for k, val in pairs(v) do parts[#parts + 1] = ''"'' .. json_escape(tostring(k)) .. ''":'' .. Json.encode(val) end');
  L.Add('    return "{" .. table.concat(parts, ",") .. "}"');
  L.Add('  end');
  L.Add('  return "null"');
  L.Add('end');
  L.Add('local function js_skip(s, i)');
  L.Add('  while i <= #s do');
  L.Add('    local c = s:sub(i, i)');
  L.Add('    if c == " " or c == "\t" or c == "\r" or c == "\n" then i = i + 1 else break end');
  L.Add('  end');
  L.Add('  return i');
  L.Add('end');
  L.Add('local js_parse');
  L.Add('local function js_string(s, i)');
  L.Add('  i = i + 1');
  L.Add('  local buf = {}');
  L.Add('  while i <= #s do');
  L.Add('    local c = s:sub(i, i)');
  L.Add('    if c == ''"'' then return table.concat(buf), i + 1 end');
  L.Add('    if c == "\\" then');
  L.Add('      local n = s:sub(i + 1, i + 1)');
  L.Add('      if n == "n" then buf[#buf + 1] = "\n"');
  L.Add('      elseif n == "r" then buf[#buf + 1] = "\r"');
  L.Add('      elseif n == "t" then buf[#buf + 1] = "\t"');
  L.Add('      elseif n == "b" then buf[#buf + 1] = "\b"');
  L.Add('      elseif n == "f" then buf[#buf + 1] = "\f"');
  L.Add('      elseif n == "u" then');
  L.Add('        local code = tonumber(s:sub(i + 2, i + 5), 16) or 0');
  L.Add('        if code < 128 then buf[#buf + 1] = string.char(code)');
  L.Add('        elseif code < 2048 then buf[#buf + 1] = string.char(192 + math.floor(code / 64), 128 + code % 64)');
  L.Add('        else buf[#buf + 1] = string.char(224 + math.floor(code / 4096), 128 + math.floor(code / 64) % 64, 128 + code % 64) end');
  L.Add('        i = i + 4');
  L.Add('      else buf[#buf + 1] = n end');
  L.Add('      i = i + 2');
  L.Add('    else buf[#buf + 1] = c; i = i + 1 end');
  L.Add('  end');
  L.Add('  error("unterminated string")');
  L.Add('end');
  L.Add('js_parse = function(s, i)');
  L.Add('  i = js_skip(s, i)');
  L.Add('  local c = s:sub(i, i)');
  L.Add('  if c == "{" then');
  L.Add('    local obj = setmetatable({}, JsonObj)');
  L.Add('    i = js_skip(s, i + 1)');
  L.Add('    if s:sub(i, i) == "}" then return obj, i + 1 end');
  L.Add('    while true do');
  L.Add('      i = js_skip(s, i)');
  L.Add('      if s:sub(i, i) ~= ''"'' then error("expected string key") end');
  L.Add('      local k; k, i = js_string(s, i)');
  L.Add('      i = js_skip(s, i)');
  L.Add('      if s:sub(i, i) ~= ":" then error("expected colon") end');
  L.Add('      local v; v, i = js_parse(s, i + 1)');
  L.Add('      obj[k] = v');
  L.Add('      i = js_skip(s, i)');
  L.Add('      local d = s:sub(i, i)');
  L.Add('      if d == "}" then return obj, i + 1 end');
  L.Add('      if d ~= "," then error("expected comma") end');
  L.Add('      i = i + 1');
  L.Add('    end');
  L.Add('  elseif c == "[" then');
  L.Add('    local arr = {}');
  L.Add('    i = js_skip(s, i + 1)');
  L.Add('    if s:sub(i, i) == "]" then return arr, i + 1 end');
  L.Add('    while true do');
  L.Add('      local v; v, i = js_parse(s, i)');
  L.Add('      arr[#arr + 1] = v');
  L.Add('      i = js_skip(s, i)');
  L.Add('      local d = s:sub(i, i)');
  L.Add('      if d == "]" then return arr, i + 1 end');
  L.Add('      if d ~= "," then error("expected comma") end');
  L.Add('      i = i + 1');
  L.Add('    end');
  L.Add('  elseif c == ''"'' then');
  L.Add('    return js_string(s, i)');
  L.Add('  elseif s:sub(i, i + 3) == "true" then return true, i + 4');
  L.Add('  elseif s:sub(i, i + 4) == "false" then return false, i + 5');
  L.Add('  elseif s:sub(i, i + 3) == "null" then return nil, i + 4');
  L.Add('  else');
  L.Add('    local num = s:match("^-?%d+%.?%d*[eE]?[+-]?%d*", i)');
  L.Add('    if not num or num == "" then error("unexpected token") end');
  L.Add('    return tonumber(num), i + #num');
  L.Add('  end');
  L.Add('end');
  L.Add('function Json.decode(text)');
  L.Add('  local ok, v = pcall(function() local val = js_parse(text, 1); return val end)');
  L.Add('  if not ok then return nil end');
  L.Add('  return v');
  L.Add('end');
  L.Add('local function is_json_object(v) return type(v) == "table" and getmetatable(v) == JsonObj end');
end;

function GenerateLuaJitMCPCode(Model: TPascal_Func_Model): TPascalStringList;
var
  L: TPascalStringList;
  Funcs: TMcpValidFuncArray;
  i, j: integer;
  F: TFunctionStructure;
  AppName, ApiName, Suffix, Params, ArgList, RetInit: string;
  Used: TPascalStringList;
  VarNames: array of string;
begin
  Result := nil;
  if Model = nil then Exit;
  L := TPascalStringList.Create;
  Funcs := McpCollectValidFunctions(Model);
  AppName := McpUnitToAppName(Model.UnitName.Text);

  L.Add('-- Auto-generated by code_decl_to_mcp (LuaJIT provider).');
  L.Add('-- Source model: ' + Model.UnitName.Text);
  L.Add('if os.getenv("LF_LUA_BINDING") then package.path = os.getenv("LF_LUA_BINDING") .. "/?.lua;" .. package.path end');
  L.Add('local lf = require("lingofuse")');
  L.Add('');
  L.Add('local APP_NAME = ' + LuaLiteral(AppName));
  L.Add('local APP_DESC = ' + LuaLiteral('MCP tool provider for unit ' + Model.UnitName.Text));
  L.Add('local IPC_ENDPOINT = "ipc:agent"');
  L.Add('local BEACON_APP = "agent_main_app"');
  L.Add('local REGISTER_API = "register_agent"');
  L.Add('local AGENT_LOG_API = "agent_log"');
  L.Add('');
  L.Add('local TOOL_PAYLOADS = {');
  Used := TPascalStringList.Create;
  try
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := McpUniqueApiName(F.Name.Text, Used);
      L.Add('  ' + LuaLiteral(McpToolPayloadJson(F, AppName, ApiName)) + ',');
    end;
  finally
    Used.Free;
  end;
  L.Add('}');
  L.Add('');
  AddJsonRuntime(L);
  L.Add('');
  L.Add('local function req_i64(req, key) local v = req[key]; if type(v) == "number" then return math.floor(v) end return 0 end');
  L.Add('local function req_f64(req, key) local v = req[key]; if type(v) == "number" then return v end return 0.0 end');
  L.Add('local function req_str(req, key) local v = req[key]; if type(v) == "string" then return v end return "" end');
  L.Add('');

  L.Add('-- ---- User-editable stubs: implement real logic here ----');
  Used := TPascalStringList.Create;
  try
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := McpUniqueApiName(F.Name.Text, Used);
      Suffix := LowerCase(ApiName);
      Params := '';
      for j := 0 to High(F.Params) do
      begin
        if Params <> '' then Params := Params + ', ';
        Params := Params + McpParamVarName(F.Params[j].Name.Text, j);
      end;
      if F.ReturnType.Text = 'int64' then RetInit := '0'
      else if F.ReturnType.Text = 'double' then RetInit := '0.0'
      else RetInit := '""';
      L.Add('function internal_call_' + Suffix + '(' + Params + ')');
      L.Add('  -- TODO: replace with real implementation.');
      L.Add('  return ' + RetInit);
      L.Add('end');
      L.Add('');
    end;
  finally
    Used.Free;
  end;

  Used := TPascalStringList.Create;
  try
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := McpUniqueApiName(F.Name.Text, Used);
      Suffix := LowerCase(ApiName);
      SetLength(VarNames, Length(F.Params));
      for j := 0 to High(F.Params) do
        VarNames[j] := McpParamVarName(F.Params[j].Name.Text, j);
      ArgList := '';
      for j := 0 to High(VarNames) do
      begin
        if ArgList <> '' then ArgList := ArgList + ', ';
        ArgList := ArgList + VarNames[j];
      end;
      L.Add('function handle_' + Suffix + '(inp, out)');
      L.Add('  local req = Json.decode(inp:read_string())');
      L.Add('  if not is_json_object(req) then');
      L.Add('    out:write_string(Json.encode({ error = "Request must be a JSON object" }))');
      L.Add('    return');
      L.Add('  end');
      L.Add('  local ok, reply = pcall(function()');
      for j := 0 to High(F.Params) do
      begin
        if F.Params[j].PascalType.Text = 'int64' then
          L.Add('    local ' + VarNames[j] + ' = req_i64(req, ' + LuaLiteral(F.Params[j].Name.Text) + ')')
        else if F.Params[j].PascalType.Text = 'double' then
          L.Add('    local ' + VarNames[j] + ' = req_f64(req, ' + LuaLiteral(F.Params[j].Name.Text) + ')')
        else
          L.Add('    local ' + VarNames[j] + ' = req_str(req, ' + LuaLiteral(F.Params[j].Name.Text) + ')');
      end;
      if F.IsFunction then
      begin
        L.Add('    local result = internal_call_' + Suffix + '(' + ArgList + ')');
        L.Add('    return Json.encode({ result = result })');
      end
      else
      begin
        L.Add('    internal_call_' + Suffix + '(' + ArgList + ')');
        L.Add('    return Json.encode({ status = "ok" })');
      end;
      L.Add('  end)');
      L.Add('  if not ok then reply = Json.encode({ error = tostring(reply) }) end');
      L.Add('  out:write_string(reply)');
      L.Add('end');
      L.Add('');
    end;
  finally
    Used.Free;
  end;

  L.Add('local function register_apis(fw, app)');
  Used := TPascalStringList.Create;
  try
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := McpUniqueApiName(F.Name.Text, Used);
      Suffix := LowerCase(ApiName);
      L.Add('  fw:register_call(app, ' + LuaLiteral(ApiName) + ', ' + LuaLiteral(McpDescription(F)) +
            ', function(inp, out) handle_' + Suffix + '(inp, out) end)');
    end;
  finally
    Used.Free;
  end;
  L.Add('end');
  L.Add('');
  L.Add('local function register_tools()');
  L.Add('  local ok = 0');
  L.Add('  for _, payload in ipairs(TOOL_PAYLOADS) do');
  L.Add('    local req = lf.new_data_handle(REGISTER_API)');
  L.Add('    req:write_string(payload)');
  L.Add('    req:set_pos(0)');
  L.Add('    local resp = lf.call(BEACON_APP, req, 5000)');
  L.Add('    local text = resp:read_string()');
  L.Add('    local j = Json.decode(text)');
  L.Add('    if is_json_object(j) and j.status == "ok" then ok = ok + 1');
  L.Add('    else io.stderr:write("[registerTools] rejected: " .. tostring(text) .. "\n") end');
  L.Add('    resp:close(); req:close()');
  L.Add('  end');
  L.Add('  print(string.format("[registerTools] registered %d/%d tools", ok, #TOOL_PAYLOADS))');
  L.Add('  return ok == #TOOL_PAYLOADS');
  L.Add('end');
  L.Add('');
  L.Add('local function run_main()');
  L.Add('  local rt = os.getenv("LF_RUNTIME") or ""');
  L.Add('  if not lf.is_loaded() then');
  L.Add('    assert(lf.load_runtime(rt), "failed to load LingoFuse runtime: " .. lf.last_error())');
  L.Add('  end');
  L.Add('  lf.set_option("Quiet", "True")');
  L.Add('  lf.set_option("Wait_Connection_ReadyOk", "True")');
  L.Add('  lf.set_option("Overlap_Connection", "True")');
  L.Add('  lf.reset_prepare()');
  L.Add('  local fw = lf.new_framework()');
  L.Add('  local app = fw:new_app(APP_NAME, APP_DESC)');
  L.Add('  register_apis(fw, app)');
  L.Add('  assert(lf.prepare_client(IPC_ENDPOINT, app), "prepare_client failed")');
  L.Add('  lf.prepare_done()');
  L.Add('  assert(register_tools(), "tool registration failed")');
  L.Add('  print(string.format("[ready] %s provider is running. Press Enter to stop.", APP_NAME))');
  L.Add('  io.read("*l")');
  L.Add('  lf.exit_main_thread()');
  L.Add('  app:close()');
  L.Add('  lf.shutdown()');
  L.Add('end');
  L.Add('');
  L.Add('if os.getenv("LF_MCP_NO_AUTORUN") ~= "1" then run_main() end');
  L.Add('');
  L.Add('return { run_main = run_main, register_apis = register_apis }');
  Result := L;
end;

function GenerateLuaJitMCPReadme(Model: TPascal_Func_Model): TPascalStringList;
var
  L: TPascalStringList;
  Funcs: TMcpValidFuncArray;
  BaseName: string;
begin
  BaseName := McpUnitToAppName(Model.UnitName.Text) + '_tool_provider.lua';
  L := TPascalStringList.Create;
  Funcs := McpCollectValidFunctions(Model);
  McpAddGenericReadmeStart(L, Model, 'LuaJIT', BaseName,
    '- LuaJIT 2.1 (Windows x64).' + #13#10 +
    '- LingoFuse LuaJIT binding (`<LingoFuse>\lua\lingofuse\lingofuse.lua`).' + #13#10 +
    '- `LingoFuse64.dll` reachable via `LF_RUNTIME`, bridge via `LF_BRIDGE`.',
    'Set `LF_LUA_BINDING` to the LingoFuse lua binding directory, `LF_BRIDGE` to lf_bridge.dll, `LF_RUNTIME` to the runtime dir:',
    'luajit ' + BaseName);
  McpAddReadmeToolSection(L, Funcs, BaseName);
  Result := L;
end;

end.