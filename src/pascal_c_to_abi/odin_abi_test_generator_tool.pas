unit odin_abi_test_generator_tool;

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

function GenerateABIServiceTestOdinCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestOdinCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_Odin_Decl(const T: TP_String): TP_String;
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

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := ABI_Type_To_Odin_Decl(T) <> '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeSafeOdinParam(const Name: TP_String; Index: integer): TP_String;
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
    if (c = '_') or ((c >= 'a') and (c <= 'z')) or ((c >= 'A') and (c <= 'Z')) or
       ((i > 1) and (c >= '0') and (c <= '9')) then
      Result.Append(c)
    else
      Result.Append('_');
  end;
end;

function OdinStrLit(const S: TP_String): string;
var
  i: integer;
  c: TP_Char;
begin
  Result := '"';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if c = '"' then
      Result := Result + '\"'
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
  Result := Result + '"';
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

function SampleArg(const T: TP_String; Index: integer): TP_String;
begin
  if ABI_Type_Is_LF_Binary_Data(T) then
    Result := '[]u8{1, 2, 3}'
  else if IsStringABIType(T) then
    Result := OdinStrLit('test' + umlIntToStr(Index).Text)
  else if T.Same('single') or T.Same('double') or T.Same('extended') or T.Same('real') then
    Result := '2.5'
  else
    Result := umlIntToStr(1 + Index).Text;
end;

function SampleArgList(const F: TFunctionStructure): TP_String;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result.Len > 0 then Result := Result + ', ';
    Result := Result + SampleArg(F.Params[i].PascalType, i);
  end;
end;

procedure EmitServiceTest(Lines: TPascalStringList; const UnitName, NormalizedUnit,
  AppName, Endpoint, P2PName: TP_String);
begin
  Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
  Lines.Add('package main');
  Lines.Add('');
  Lines.Add('import lf "../lingofuse"');
  Lines.Add('import "core:fmt"');
  Lines.Add('import "core:os"');
  Lines.Add('import "core:thread"');
  Lines.Add('');
  Lines.Add('SERVICE_ENDPOINT :: ' + OdinStrLit(Endpoint));
  Lines.Add('SERVICE_APP_NAME :: ' + OdinStrLit(AppName));
  Lines.Add('SERVICE_P2P_NAME :: ' + OdinStrLit(P2PName));
  Lines.Add('');
  Lines.Add('@(private) g_svc_fw: ^lf.Framework');
  Lines.Add('@(private) g_stop: bool');
  Lines.Add('@(private) g_svc_client_uid: [32]u8');
  Lines.Add('@(private) g_svc_has_client_uid: bool');
  Lines.Add('');
  Lines.Add('abi_svc_whoami :: proc(inp: lf.DataHandle, outp: lf.DataHandle, user: rawptr) {');
  Lines.Add('	_ = user');
  Lines.Add('	uid := lf.p2p_uid(inp)');
  Lines.Add('	nz := false');
  Lines.Add('	for i := 0; i < 32; i += 1 { if uid[i] != 0 { nz = true } }');
  Lines.Add('	if nz { g_svc_client_uid = uid; g_svc_has_client_uid = true }');
  Lines.Add('	lf.set_pos(outp, 0)');
  Lines.Add('	lf.set_size(outp, 0)');
  Lines.Add('	lf.write_u8(outp, 0)');
  Lines.Add('	lf.write_uid(outp, uid[:])');
  Lines.Add('	lf.write_string(outp, "service")');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_svc_async_ignore :: proc(tag: int, res: lf.DataHandle, ok: bool, user: rawptr) {');
  Lines.Add('	_ = tag');
  Lines.Add('	_ = res');
  Lines.Add('	_ = ok');
  Lines.Add('	_ = user');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_svc_ask_call_me :: proc(inp: lf.DataHandle, user: rawptr) {');
  Lines.Add('	_ = user');
  Lines.Add('	uid := lf.p2p_uid(inp)');
  Lines.Add('	msg := lf.read_string(inp)');
  Lines.Add('	defer delete(msg)');
  Lines.Add('	zero := true');
  Lines.Add('	for i := 0; i < 32; i += 1 { if uid[i] != 0 { zero = false } }');
  Lines.Add('	if zero && g_svc_has_client_uid { uid = g_svc_client_uid; zero = false }');
  Lines.Add('	if zero { return }');
  Lines.Add('	req := lf.new_data("LF_TEST_REPORT_SERVICE_IDENTITY")');
  Lines.Add('	defer lf.destroy(req)');
  Lines.Add('	lf.write_string(req, "service initiates call")');
  Lines.Add('	lf.set_pos(req, 0)');
  Lines.Add('	_ = lf.uid_async_call(g_svc_fw, uid[:], req, 9001, abi_svc_async_ignore, nil)');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_svc_report_identity :: proc(inp: lf.DataHandle, outp: lf.DataHandle, user: rawptr) {');
  Lines.Add('	_ = inp');
  Lines.Add('	_ = user');
  Lines.Add('	lf.set_pos(outp, 0)');
  Lines.Add('	lf.set_size(outp, 0)');
  Lines.Add('	lf.write_u8(outp, 0)');
  Lines.Add('	lf.write_string(outp, "identity received")');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_stdin_wait :: proc() {');
  Lines.Add('	buf: [1]u8');
  Lines.Add('	_, _ = os.read(os.stdin, buf[:])');
  Lines.Add('	g_stop = true');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('main :: proc() {');
  Lines.Add('	fmt.println("=== ' + UnitName.Text + ' ABI service test (Odin) ===")');
  Lines.Add('	runtime := os.get_env_alloc("LF_RUNTIME", context.allocator)');
  Lines.Add('	if !lf.load_runtime(runtime) {');
  Lines.Add('		fmt.eprintln("[FATAL] cannot load LingoFuse runtime:", lf.last_error())');
  Lines.Add('		os.exit(2)');
  Lines.Add('	}');
  Lines.Add('	lf.set_quiet(true)');
  Lines.Add('	lf.set_overlap_connection(true)');
  Lines.Add('	lf.set_wait_connection_ready_ok(false)');
  Lines.Add('	lf.reset_prepare()');
  Lines.Add('	if lf.prepare_service(SERVICE_ENDPOINT, SERVICE_ENDPOINT) < 0 {');
  Lines.Add('		fmt.eprintln("[FATAL] prepare_service failed")');
  Lines.Add('		os.exit(1)');
  Lines.Add('	}');
  Lines.Add('	fw := lf.new_framework()');
  Lines.Add('	g_svc_fw = &fw');
  Lines.Add('	app := abi_create_and_register_app(&fw)');
  Lines.Add('	lf.register_call(&fw, app, "LF_TEST_WHOAMI", "service-side whoami helper", abi_svc_whoami)');
  Lines.Add('	lf.register_notify(&fw, app, "LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", abi_svc_ask_call_me)');
  Lines.Add('	lf.register_call(&fw, app, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", abi_svc_report_identity)');
  Lines.Add('	lf.set_p2p_name(SERVICE_P2P_NAME)');
  Lines.Add('	abi_register_all_p2p_apis(&fw)');
  Lines.Add('	lf.register_p2p_call(&fw, "LF_TEST_WHOAMI", "service-side whoami helper", abi_svc_whoami)');
  Lines.Add('	lf.register_p2p_notify(&fw, "LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", abi_svc_ask_call_me)');
  Lines.Add('	if lf.prepare_client(SERVICE_ENDPOINT, app) < 0 {');
  Lines.Add('		fmt.eprintln("[FATAL] prepare_client failed")');
  Lines.Add('		lf.shutdown()');
  Lines.Add('		os.exit(1)');
  Lines.Add('	}');
  Lines.Add('	if !lf.prepare_done() && !lf.main_thread_active() {');
  Lines.Add('		fmt.eprintln("[FATAL] prepare_done failed")');
  Lines.Add('		lf.shutdown()');
  Lines.Add('		os.exit(1)');
  Lines.Add('	}');
  Lines.Add('	fmt.println("[OK] Service ready on", SERVICE_ENDPOINT)');
  Lines.Add('	fmt.println("[OK] App name :", SERVICE_APP_NAME)');
  Lines.Add('	fmt.println("[OK] P2P name :", SERVICE_P2P_NAME)');
  Lines.Add('	fmt.println("[OK] Press Enter to shut down")');
  Lines.Add('	_ = thread.create_and_start(abi_stdin_wait)');
  Lines.Add('	for !g_stop {');
  Lines.Add('		_ = lf.pump_once(&fw, 50)');
  Lines.Add('	}');
  Lines.Add('	lf.exit_main_thread()');
  Lines.Add('	lf.shutdown()');
  Lines.Add('	fmt.println("[OK] Shutdown complete")');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitClientTest(Lines: TPascalStringList; const Funcs: TArryFunctionStructure;
  const ApiNames: TPascalStringList; const UnitName, AppName, Endpoint, P2PName: TP_String);
var
  i: integer;
  F: TFunctionStructure;
  ApiName, Args, CallArgs, NamePrefix, TargetExpr: TP_String;
  IsFunc: boolean;
begin
  Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
  Lines.Add('package main');
  Lines.Add('');
  Lines.Add('import lf "../lingofuse"');
  Lines.Add('import "core:fmt"');
  Lines.Add('import "core:os"');
  Lines.Add('');
  Lines.Add('CALL_ENDPOINT :: ' + OdinStrLit(Endpoint));
  Lines.Add('CALL_APP_NAME :: ' + OdinStrLit(AppName));
  Lines.Add('CALL_P2P_NAME :: ' + OdinStrLit(P2PName));
  Lines.Add('CLIENT_APP_NAME :: "LF_TEST_CLIENT_SELF"');
  Lines.Add('');
  Lines.Add('@(private) g_pass: int = 0');
  Lines.Add('@(private) g_fail: int = 0');
  Lines.Add('@(private) g_skip: int = 0');
  Lines.Add('@(private) g_tag: int = 1000');
  Lines.Add('@(private) g_fw: ^lf.Framework');
  Lines.Add('@(private) g_has_uid: bool = false');
  Lines.Add('@(private) g_service_uid: [32]u8');
  Lines.Add('@(private) g_report_done: bool = false');
  Lines.Add('@(private) g_report_uid: [32]u8');
  Lines.Add('');
  Lines.Add('Async_Check :: struct {');
  Lines.Add('	done: bool,');
  Lines.Add('	success: bool,');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_test_async_cb :: proc(tag: int, res: lf.DataHandle, ok: bool, user: rawptr) {');
  Lines.Add('	_ = tag');
  Lines.Add('	st := cast(^Async_Check)user');
  Lines.Add('	st.done = true');
  Lines.Add('	st.success = false');
  Lines.Add('	if ok && lf.size(res) > 0 {');
  Lines.Add('		lf.set_pos(res, 0)');
  Lines.Add('		status, sok := lf.read_u8(res)');
  Lines.Add('		st.success = sok && status == 0');
  Lines.Add('	}');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_wait_async :: proc(fw: ^lf.Framework, st: ^Async_Check, timeout_ms: i64) -> bool {');
  Lines.Add('	end := lf.now_ms() + timeout_ms');
  Lines.Add('	for !st.done && lf.now_ms() < end {');
  Lines.Add('		_ = lf.pump_once(fw, 20)');
  Lines.Add('	}');
  Lines.Add('	return st.done && st.success');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_pass :: proc(name: string, cond: bool) {');
  Lines.Add('	if cond {');
  Lines.Add('		g_pass += 1');
  Lines.Add('		fmt.println("[PASS]", name)');
  Lines.Add('	} else {');
  Lines.Add('		g_fail += 1');
  Lines.Add('		fmt.println("[FAIL]", name)');
  Lines.Add('	}');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_skip :: proc(name: string) {');
  Lines.Add('	g_skip += 1');
  Lines.Add('	fmt.println("[SKIP]", name)');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_client_report_identity :: proc(inp: lf.DataHandle, outp: lf.DataHandle, user: rawptr) {');
  Lines.Add('	_ = user');
  Lines.Add('	uid := lf.p2p_uid(inp)');
  Lines.Add('	nz := false');
  Lines.Add('	for i := 0; i < 32; i += 1 { if uid[i] != 0 { nz = true } }');
  Lines.Add('	if nz {');
  Lines.Add('		g_report_uid = uid');
  Lines.Add('		g_has_uid = true');
  Lines.Add('	}');
  Lines.Add('	lf.set_pos(outp, 0)');
  Lines.Add('	lf.set_size(outp, 0)');
  Lines.Add('	lf.write_u8(outp, 0)');
  Lines.Add('	lf.write_string(outp, "identity received")');
  Lines.Add('	g_report_done = true');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_probe_service_uid :: proc() -> bool {');
  Lines.Add('	req := lf.new_data("LF_TEST_WHOAMI")');
  Lines.Add('	defer lf.destroy(req)');
  Lines.Add('	res := lf.call(CALL_APP_NAME, req, 5000)');
  Lines.Add('	defer lf.destroy(res)');
  Lines.Add('	if lf.size(res) == 0 { return false }');
  Lines.Add('	lf.set_pos(res, 0)');
  Lines.Add('	status, ok := lf.read_u8(res)');
  Lines.Add('	if !ok || status != 0 { return false }');
  Lines.Add('	uid, uok := lf.read_uid(res)');
  Lines.Add('	if !uok { return false }');
  Lines.Add('	s := lf.read_string(res)');
  Lines.Add('	delete(s)');
  Lines.Add('	for i := 0; i < 32; i += 1 { if uid[i] != 0 { return true } }');
  Lines.Add('	return false');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('abi_ask_service_call_me :: proc() -> bool {');
  Lines.Add('	g_report_done = false');
  Lines.Add('	req := lf.new_data("LF_TEST_ASK_SERVICE_CALL_ME")');
  Lines.Add('	defer lf.destroy(req)');
  Lines.Add('	lf.write_string(req, "LF_TEST_REPORT_SERVICE_IDENTITY")');
  Lines.Add('	lf.set_pos(req, 0)');
  Lines.Add('	lf.notify(CALL_APP_NAME, req)');
  Lines.Add('	end := lf.now_ms() + 5000');
  Lines.Add('	for !g_report_done && lf.now_ms() < end {');
  Lines.Add('		_ = lf.pump_once(g_fw, 10)');
  Lines.Add('	}');
  Lines.Add('	if g_report_done && g_has_uid {');
  Lines.Add('		g_service_uid = g_report_uid');
  Lines.Add('		return true');
  Lines.Add('	}');
  Lines.Add('	return false');
  Lines.Add('}');
  Lines.Add('');

  for i := 0 to High(Funcs) do
  begin
    F := Funcs[i];
    ApiName := ApiNames[i];
    IsFunc := F.IsFunction;
    Args := SampleArgList(F);
    if Args.Len > 0 then CallArgs := ', ' + Args.Text else CallArgs := '';
    NamePrefix := '	test_' + ApiName + ' :: proc() {';
    Lines.Add(NamePrefix.Text);

    // app sync / notify
    if IsFunc then
    begin
      Lines.Add('	_, ok := abi_' + ApiName + '(' + Args + ')');
      Lines.Add('	abi_pass(' + OdinStrLit(ApiName + '.app.sync') + ', ok)');
      Lines.Add('	{');
      Lines.Add('		st := Async_Check{}');
      Lines.Add('		g_tag += 1');
      Lines.Add('		sub := abi_' + ApiName + '_async(g_fw' + CallArgs + ', g_tag, abi_test_async_cb, &st)');
      Lines.Add('		abi_pass(' + OdinStrLit(ApiName + '.app.async') + ', sub && abi_wait_async(g_fw, &st, 5000))');
      Lines.Add('	}');
      Lines.Add('	{');
      Lines.Add('		st := Async_Check{}');
      Lines.Add('		g_tag += 1');
      Lines.Add('		sub := abi_' + ApiName + '_async_sequenced(g_fw' + CallArgs + ', g_tag, abi_test_async_cb, &st)');
      Lines.Add('		abi_pass(' + OdinStrLit(ApiName + '.app.async_seq') + ', sub && abi_wait_async(g_fw, &st, 5000))');
      Lines.Add('	}');
    end
    else
    begin
      Lines.Add('	ok := abi_' + ApiName + '(' + Args + ')');
      Lines.Add('	abi_pass(' + OdinStrLit(ApiName + '.app.notify') + ', ok)');
      Lines.Add('	ok = abi_' + ApiName + '_seq_notify(' + Args + ')');
      Lines.Add('	abi_pass(' + OdinStrLit(ApiName + '.app.seq_notify') + ', ok)');
    end;

    // UID variants
    if IsFunc then
    begin
      Lines.Add('	if g_has_uid {');
      Lines.Add('		_, ok := abi_' + ApiName + '_uid(g_service_uid[:]' + CallArgs + ')');
      Lines.Add('		abi_pass(' + OdinStrLit(ApiName + '.uid.sync') + ', ok)');
      Lines.Add('		{');
      Lines.Add('			st := Async_Check{}');
      Lines.Add('			g_tag += 1');
      Lines.Add('			sub := abi_' + ApiName + '_uid_async(g_fw, g_service_uid[:]' + CallArgs + ', g_tag, abi_test_async_cb, &st)');
      Lines.Add('			abi_pass(' + OdinStrLit(ApiName + '.uid.async') + ', sub && abi_wait_async(g_fw, &st, 5000))');
      Lines.Add('		}');
      Lines.Add('		{');
      Lines.Add('			st := Async_Check{}');
      Lines.Add('			g_tag += 1');
      Lines.Add('			sub := abi_' + ApiName + '_uid_async_sequenced(g_fw, g_service_uid[:]' + CallArgs + ', g_tag, abi_test_async_cb, &st)');
      Lines.Add('			abi_pass(' + OdinStrLit(ApiName + '.uid.async_seq') + ', sub && abi_wait_async(g_fw, &st, 5000))');
      Lines.Add('		}');
      Lines.Add('	} else {');
      Lines.Add('		abi_skip(' + OdinStrLit(ApiName + '.uid.sync') + ')');
      Lines.Add('		abi_skip(' + OdinStrLit(ApiName + '.uid.async') + ')');
      Lines.Add('		abi_skip(' + OdinStrLit(ApiName + '.uid.async_seq') + ')');
      Lines.Add('	}');
    end
    else
    begin
      Lines.Add('	if g_has_uid {');
      Lines.Add('		ok := abi_' + ApiName + '_uid_notify(g_service_uid[:]' + CallArgs + ')');
      Lines.Add('		abi_pass(' + OdinStrLit(ApiName + '.uid.notify') + ', ok)');
      Lines.Add('		ok = abi_' + ApiName + '_uid_seq_notify(g_service_uid[:]' + CallArgs + ')');
      Lines.Add('		abi_pass(' + OdinStrLit(ApiName + '.uid.seq_notify') + ', ok)');
      Lines.Add('	} else {');
      Lines.Add('		abi_skip(' + OdinStrLit(ApiName + '.uid.notify') + ')');
      Lines.Add('		abi_skip(' + OdinStrLit(ApiName + '.uid.seq_notify') + ')');
      Lines.Add('	}');
    end;

    // P2P variants
    if IsFunc then
    begin
      Lines.Add('	{');
      Lines.Add('		_, ok := abi_' + ApiName + '_p2pname(CALL_P2P_NAME' + CallArgs + ')');
      Lines.Add('		abi_pass(' + OdinStrLit(ApiName + '.p2pname.sync') + ', ok)');
      Lines.Add('	}');
      Lines.Add('	{');
      Lines.Add('		st := Async_Check{}');
      Lines.Add('		g_tag += 1');
      Lines.Add('		sub := abi_' + ApiName + '_p2pname_async(g_fw, CALL_P2P_NAME' + CallArgs + ', g_tag, abi_test_async_cb, &st)');
      Lines.Add('		abi_pass(' + OdinStrLit(ApiName + '.p2pname.async') + ', sub && abi_wait_async(g_fw, &st, 5000))');
      Lines.Add('	}');
      Lines.Add('	{');
      Lines.Add('		st := Async_Check{}');
      Lines.Add('		g_tag += 1');
      Lines.Add('		sub := abi_' + ApiName + '_p2pname_async_sequenced(g_fw, CALL_P2P_NAME' + CallArgs + ', g_tag, abi_test_async_cb, &st)');
      Lines.Add('		abi_pass(' + OdinStrLit(ApiName + '.p2pname.async_seq') + ', sub && abi_wait_async(g_fw, &st, 5000))');
      Lines.Add('	}');
    end
    else
    begin
      Lines.Add('	ok = abi_' + ApiName + '_p2pname_notify(CALL_P2P_NAME' + CallArgs + ')');
      Lines.Add('	abi_pass(' + OdinStrLit(ApiName + '.p2pname.notify') + ', ok)');
      Lines.Add('	ok = abi_' + ApiName + '_p2pname_seq_notify(CALL_P2P_NAME' + CallArgs + ')');
      Lines.Add('	abi_pass(' + OdinStrLit(ApiName + '.p2pname.seq_notify') + ', ok)');
    end;
    Lines.Add('}');
    Lines.Add('');
  end;

  Lines.Add('main :: proc() {');
  Lines.Add('	fmt.println("=== ' + UnitName.Text + ' ABI call test (Odin) ===")');
  Lines.Add('	runtime := os.get_env_alloc("LF_RUNTIME", context.allocator)');
  Lines.Add('	if !lf.load_runtime(runtime) {');
  Lines.Add('		fmt.eprintln("[FATAL] cannot load LingoFuse runtime:", lf.last_error())');
  Lines.Add('		os.exit(2)');
  Lines.Add('	}');
  Lines.Add('	lf.set_quiet(true)');
  Lines.Add('	lf.set_overlap_connection(true)');
  Lines.Add('	lf.set_wait_connection_ready_ok(false)');
  Lines.Add('	lf.set_wait_connection_timeout(15000)');
  Lines.Add('	lf.reset_prepare()');
  Lines.Add('	fw := lf.new_framework()');
  Lines.Add('	g_fw = &fw');
  Lines.Add('	client_app := lf.new_app(&fw, CLIENT_APP_NAME, "client test app")');
  Lines.Add('	lf.register_call(&fw, client_app, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", abi_client_report_identity)');
  Lines.Add('	if lf.prepare_client(CALL_ENDPOINT, client_app) < 0 {');
  Lines.Add('		fmt.eprintln("[FATAL] prepare_client failed")');
  Lines.Add('		lf.shutdown()');
  Lines.Add('		os.exit(1)');
  Lines.Add('	}');
  Lines.Add('	if !lf.prepare_done() && !lf.main_thread_active() {');
  Lines.Add('		fmt.eprintln("[FATAL] prepare_done failed")');
  Lines.Add('		lf.shutdown()');
  Lines.Add('		os.exit(1)');
  Lines.Add('	}');
  Lines.Add('	if !lf.wait_for_api(CALL_APP_NAME, "Add", 20000) {');
  Lines.Add('		fmt.eprintln("[WARN] service not detected; proceeding anyway")');
  Lines.Add('	}');
  Lines.Add('	if abi_probe_service_uid() {');
  Lines.Add('		fmt.println("[OK] service reachable (whoami)")');
  Lines.Add('	} else {');
  Lines.Add('		fmt.eprintln("[WARN] whoami probe failed")');
  Lines.Add('	}');
  Lines.Add('	if abi_ask_service_call_me() {');
  Lines.Add('		fmt.println("[OK] service callback probe; UID captured")');
  Lines.Add('	} else {');
  Lines.Add('		fmt.eprintln("[WARN] no service UID; UID tests will be skipped")');
  Lines.Add('	}');
  for i := 0 to High(Funcs) do
    Lines.Add('	test_' + ApiNames[i] + '()');
  Lines.Add('	fmt.printf("Passed: %d, Failed: %d, Skipped: %d\\n", g_pass, g_fail, g_skip)');
  Lines.Add('	lf.exit_main_thread()');
  Lines.Add('	lf.shutdown()');
  Lines.Add('	if g_fail == 0 {');
  Lines.Add('		fmt.println("[OK] Client test complete")');
  Lines.Add('		os.exit(0)');
  Lines.Add('	}');
  Lines.Add('	os.exit(2)');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABIServiceTestOdinCode(Model: TPascal_Func_Model): TPascalStringList;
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
  EmitServiceTest(Lines, UnitName, NormalizedUnit, AppName, Endpoint, P2PName);
  Result := Lines;
end;

function GenerateABICallTestOdinCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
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
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    EmitClientTest(Lines, Funcs, ApiNames, UnitName, AppName, Endpoint, P2PName);
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('odin', 'xxx_abi_service_test.odin', gkTest,
    'Odin ABI service test program', @GenerateABIServiceTestOdinCode);
  RegisterGenerator('odin', 'xxx_abi_call_test.odin', gkTest,
    'Odin ABI call test program', @GenerateABICallTestOdinCode);
end.