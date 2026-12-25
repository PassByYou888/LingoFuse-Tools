unit v_abi_test_generator_tool;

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

function GenerateABIServiceTestVCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestVCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_V_Decl(const T: TP_String): TP_String;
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
  Result := ABI_Type_To_V_Decl(T) <> '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeSafeVParam(const Name: TP_String; Index: integer): TP_String;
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
    if (c >= 'A') and (c <= 'Z') then
      c := Chr(Ord(c) + 32);
    if (c = '_') or ((c >= 'a') and (c <= 'z')) or
       ((i > 1) and (c >= '0') and (c <= '9')) then
      Result.Append(c)
    else
      Result.Append('_');
  end;
end;


function VIdent(const S: TP_String): TP_String;
var
  i: integer;
  c: TP_Char;
begin
  Result := MakeApiName(S);
  for i := 1 to Result.Len do
  begin
    c := Result[i];
    if (c >= 'A') and (c <= 'Z') then
      Result[i] := Chr(Ord(c) + 32);
  end;
end;

function VStrLit(const S: TP_String): string;
var
  i: integer;
  c: TP_Char;
begin
  Result := '''';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if c = '''' then
      Result := Result + '\'''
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
  Result := Result + '''';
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

function SampleArg(const T: TP_String; Index: integer): string;
begin
  if ABI_Type_Is_LF_Binary_Data(T) then
    Result := '[u8(1), u8(2), u8(3)]'
  else if IsStringABIType(T) then
    Result := VStrLit('test' + umlIntToStr(Index).Text)
  else if T.Same('single') or T.Same('double') or T.Same('extended') or T.Same('real') then
    Result := '2.5'
  else
    Result := umlIntToStr(1 + Index).Text;
end;

function SampleArgList(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + SampleArg(F.Params[i].PascalType, i);
  end;
end;

procedure EmitServiceTest(Lines: TPascalStringList; const UnitName, AppName, Endpoint, P2PName: TP_String);
begin
  Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
  Lines.Add('module main');
  Lines.Add('');
  Lines.Add('import lingofuse');
  Lines.Add('import os');
  Lines.Add('');
  Lines.Add('const service_endpoint = ' + VStrLit(Endpoint));
  Lines.Add('const service_app_name = ' + VStrLit(AppName));
  Lines.Add('const service_p2p_name = ' + VStrLit(P2PName));
  Lines.Add('');
  Lines.Add('__global (');
  Lines.Add('	g_svc_fw_ptr voidptr');
  Lines.Add('	g_svc_has_client_uid bool');
  Lines.Add('	g_svc_client_uid []u8');
  Lines.Add(')');
  Lines.Add('');
  Lines.Add('fn abi_svc_whoami(inp lingofuse.DataHandle, outp lingofuse.DataHandle) {');
  Lines.Add('	uid := inp.p2p_uid()');
  Lines.Add('	mut nz := false');
  Lines.Add('	if uid.len >= 32 {');
  Lines.Add('		for b in uid {');
  Lines.Add('			if b != 0 { nz = true }');
  Lines.Add('		}');
  Lines.Add('	}');
  Lines.Add('	if nz {');
  Lines.Add('		g_svc_client_uid = uid.clone()');
  Lines.Add('		g_svc_has_client_uid = true');
  Lines.Add('	}');
  Lines.Add('	outp.set_pos(0)');
  Lines.Add('	outp.set_size(0)');
  Lines.Add('	outp.write_u8(0)');
  Lines.Add('	outp.write_uid(uid)');
  Lines.Add('	outp.write_string(''service'')');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fn abi_svc_async_ignore(_tag int, _res lingofuse.DataHandle) {}');
  Lines.Add('');
  Lines.Add('fn abi_svc_ask_call_me(inp lingofuse.DataHandle) {');
  Lines.Add('	uid := inp.p2p_uid()');
  Lines.Add('	_ := inp.read_string()');
  Lines.Add('	mut zero := true');
  Lines.Add('	if uid.len >= 32 {');
  Lines.Add('		for b in uid {');
  Lines.Add('			if b != 0 { zero = false }');
  Lines.Add('		}');
  Lines.Add('	}');
  Lines.Add('	mut target := uid');
  Lines.Add('	if zero && g_svc_has_client_uid {');
  Lines.Add('		target = g_svc_client_uid.clone()');
  Lines.Add('		zero = false');
  Lines.Add('	}');
  Lines.Add('	if zero || target.len < 32 {');
  Lines.Add('		return');
  Lines.Add('	}');
  Lines.Add('	req := lingofuse.new_data_handle(''LF_TEST_REPORT_SERVICE_IDENTITY'')');
  Lines.Add('	defer { req.close() }');
  Lines.Add('	req.write_string(''service initiates call'')');
  Lines.Add('	req.set_pos(0)');
  Lines.Add('	if g_svc_fw_ptr != voidptr(0) {');
  Lines.Add('		mut fwp := unsafe { &lingofuse.Framework(g_svc_fw_ptr) }');
  Lines.Add('		fwp.send_uid_async(target, req, 9001, abi_svc_async_ignore)');
  Lines.Add('	}');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fn abi_svc_report_identity(inp lingofuse.DataHandle, outp lingofuse.DataHandle) {');
  Lines.Add('	_ := inp');
  Lines.Add('	outp.set_pos(0)');
  Lines.Add('	outp.set_size(0)');
  Lines.Add('	outp.write_u8(0)');
  Lines.Add('	outp.write_string(''identity received'')');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fn main() {');
  Lines.Add('	println(''=== ' + UnitName.Text + ' ABI service test (V) ==='')');
  Lines.Add('	if !lingofuse.load_runtime(os.getenv(''LF_RUNTIME'')) {');
  Lines.Add('		eprintln(''[FATAL] cannot load LingoFuse runtime: ${lingofuse.last_error()}'')');
  Lines.Add('		exit(2)');
  Lines.Add('	}');
  Lines.Add('	lingofuse.set_quiet(true)');
  Lines.Add('	lingofuse.set_overlap_connection(true)');
  Lines.Add('	lingofuse.set_wait_connection_ready_ok(false)');
  Lines.Add('	lingofuse.reset_prepare()');
  Lines.Add('	if lingofuse.prepare_service(service_endpoint, service_endpoint) < 0 {');
  Lines.Add('		eprintln(''[FATAL] prepare_service failed'')');
  Lines.Add('		exit(1)');
  Lines.Add('	}');
  Lines.Add('	mut fw := lingofuse.new_framework()');
  Lines.Add('	g_svc_fw_ptr = voidptr(&fw)');
  Lines.Add('	app := abi_create_and_register_app(mut fw)');
  Lines.Add('	fw.register_call(app, ''LF_TEST_WHOAMI'', ''service-side whoami helper'', abi_svc_whoami)');
  Lines.Add('	fw.register_notify(app, ''LF_TEST_ASK_SERVICE_CALL_ME'', ''ask service to call back client'', abi_svc_ask_call_me)');
  Lines.Add('	fw.register_call(app, ''LF_TEST_REPORT_SERVICE_IDENTITY'', ''report identity'', abi_svc_report_identity)');
  Lines.Add('	lingofuse.set_p2p_name(service_p2p_name)');
  Lines.Add('	abi_register_all_p2p_apis(mut fw)');
  Lines.Add('	fw.register_p2p_call(''LF_TEST_WHOAMI'', ''service-side whoami helper'', abi_svc_whoami)');
  Lines.Add('	fw.register_p2p_notify(''LF_TEST_ASK_SERVICE_CALL_ME'', ''ask service to call back client'', abi_svc_ask_call_me)');
  Lines.Add('	if lingofuse.prepare_client(service_endpoint, app) < 0 {');
  Lines.Add('		eprintln(''[FATAL] prepare_client failed'')');
  Lines.Add('		lingofuse.shutdown()');
  Lines.Add('		exit(1)');
  Lines.Add('	}');
  Lines.Add('	if !lingofuse.prepare_done() && !lingofuse.main_thread_active() {');
  Lines.Add('		eprintln(''[FATAL] prepare_done failed'')');
  Lines.Add('		lingofuse.shutdown()');
  Lines.Add('		exit(1)');
  Lines.Add('	}');
  Lines.Add('	println(''[OK] Service ready on ${service_endpoint}'')');
  Lines.Add('	println(''[OK] App name : ${service_app_name}'')');
  Lines.Add('	println(''[OK] P2P name : ${service_p2p_name}'')');
  Lines.Add('	fw.pump_for(300.0)');
  Lines.Add('	lingofuse.exit_main_thread()');
  Lines.Add('	app.close()');
  Lines.Add('	lingofuse.shutdown()');
  Lines.Add('	println(''[OK] Shutdown complete'')');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitAsyncTestBlock(Lines: TPascalStringList; const TestName, CallPrefix, CallSuffix: string);
begin
  Lines.Add('	{');
  Lines.Add('		mut check := &AsyncCheck{}');
  Lines.Add('		st.tag += 1');
  Lines.Add('		tag := st.tag');
  Lines.Add('		sub := ' + CallPrefix + 'mut fw, ' + CallSuffix + 'tag, fn [mut check] (_tag int, res lingofuse.DataHandle) {');
  Lines.Add('			check.done = true');
  Lines.Add('			if res.size() > 0 {');
  Lines.Add('				res.set_pos(0)');
  Lines.Add('				if res.read_u8() == 0 { check.success = true }');
  Lines.Add('			}');
  Lines.Add('		})');
  Lines.Add('		if sub {');
  Lines.Add('			end := lingofuse.now_ms() + 5000');
  Lines.Add('			for !check.done && lingofuse.now_ms() < end {');
  Lines.Add('				_ = fw.pump_once(20)');
  Lines.Add('			}');
  Lines.Add('		}');
  Lines.Add('		abi_pass(mut st, ' + VStrLit(TestName) + ', sub && check.done && check.success)');
  Lines.Add('	}');
end;

procedure EmitClientTest(Lines: TPascalStringList; const Funcs: TArryFunctionStructure;
  const ApiNames: TPascalStringList; const UnitName, AppName, Endpoint, P2PName: TP_String);
var
  i: integer;
  F: TFunctionStructure;
  ApiName: TP_String;
  Args, CallArgs, ArgSuffix: string;
  IsFunc: boolean;
begin
  Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
  Lines.Add('module main');
  Lines.Add('');
  Lines.Add('import lingofuse');
  Lines.Add('import os');
  Lines.Add('');
  Lines.Add('const call_endpoint = ' + VStrLit(Endpoint));
  Lines.Add('const call_app_name = ' + VStrLit(AppName));
  Lines.Add('const call_p2p_name = ' + VStrLit(P2PName));
  Lines.Add('const client_app_name = ''LF_TEST_CLIENT_SELF''');
  Lines.Add('');
  Lines.Add('__global (');
  Lines.Add('	g_report_done bool');
  Lines.Add('	g_report_uid []u8');
  Lines.Add(')');
  Lines.Add('');
  Lines.Add('struct TestState {');
  Lines.Add('mut:');
  Lines.Add('	pass int');
  Lines.Add('	fail int');
  Lines.Add('	skip int');
  Lines.Add('	tag int = 1000');
  Lines.Add('	uid []u8');
  Lines.Add('	has_uid bool');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('struct AsyncCheck {');
  Lines.Add('mut:');
  Lines.Add('	done bool');
  Lines.Add('	success bool');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fn abi_pass(mut st TestState, name string, cond bool) {');
  Lines.Add('	if cond {');
  Lines.Add('		st.pass++');
  Lines.Add('		println(''[PASS] ${name}'')');
  Lines.Add('	} else {');
  Lines.Add('		st.fail++');
  Lines.Add('		println(''[FAIL] ${name}'')');
  Lines.Add('	}');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fn abi_skip(mut st TestState, name string) {');
  Lines.Add('	st.skip++');
  Lines.Add('	println(''[SKIP] ${name}'')');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fn abi_client_report_identity(inp lingofuse.DataHandle, outp lingofuse.DataHandle) {');
  Lines.Add('	uid := inp.p2p_uid()');
  Lines.Add('	mut nz := false');
  Lines.Add('	if uid.len >= 32 {');
  Lines.Add('		for b in uid {');
  Lines.Add('			if b != 0 { nz = true }');
  Lines.Add('		}');
  Lines.Add('	}');
  Lines.Add('	if nz {');
  Lines.Add('		g_report_uid = uid.clone()');
  Lines.Add('	}');
  Lines.Add('	outp.set_pos(0)');
  Lines.Add('	outp.set_size(0)');
  Lines.Add('	outp.write_u8(0)');
  Lines.Add('	outp.write_string(''identity received'')');
  Lines.Add('	g_report_done = true');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fn abi_probe_service_uid() bool {');
  Lines.Add('	req := lingofuse.new_data_handle(''LF_TEST_WHOAMI'')');
  Lines.Add('	defer { req.close() }');
  Lines.Add('	res := lingofuse.call(call_app_name, req, u64(5000))');
  Lines.Add('	defer { res.close() }');
  Lines.Add('	if res.size() == 0 {');
  Lines.Add('		return false');
  Lines.Add('	}');
  Lines.Add('	res.set_pos(0)');
  Lines.Add('	if res.read_u8() != 0 {');
  Lines.Add('		return false');
  Lines.Add('	}');
  Lines.Add('	uid := res.read_uid()');
  Lines.Add('	_ := res.read_string()');
  Lines.Add('	if uid.len >= 32 {');
  Lines.Add('		for b in uid {');
  Lines.Add('			if b != 0 { return true }');
  Lines.Add('		}');
  Lines.Add('	}');
  Lines.Add('	return false');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fn abi_ask_service_call_me(mut fw lingofuse.Framework, mut st TestState) bool {');
  Lines.Add('	g_report_done = false');
  Lines.Add('	g_report_uid = []u8{}');
  Lines.Add('	req := lingofuse.new_data_handle(''LF_TEST_ASK_SERVICE_CALL_ME'')');
  Lines.Add('	defer { req.close() }');
  Lines.Add('	req.write_string(''LF_TEST_REPORT_SERVICE_IDENTITY'')');
  Lines.Add('	req.set_pos(0)');
  Lines.Add('	lingofuse.notify(call_app_name, req)');
  Lines.Add('	end := lingofuse.now_ms() + 5000');
  Lines.Add('	for !g_report_done && lingofuse.now_ms() < end {');
  Lines.Add('		_ = fw.pump_once(10)');
  Lines.Add('	}');
  Lines.Add('	if g_report_done && g_report_uid.len >= 32 {');
  Lines.Add('		mut nz := false');
  Lines.Add('		for b in g_report_uid {');
  Lines.Add('			if b != 0 { nz = true }');
  Lines.Add('		}');
  Lines.Add('		if nz {');
  Lines.Add('			st.uid = g_report_uid.clone()');
  Lines.Add('			st.has_uid = true');
  Lines.Add('			return true');
  Lines.Add('		}');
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
    if Args <> '' then CallArgs := ', ' + Args else CallArgs := '';
    if Args <> '' then ArgSuffix := Args + ', ' else ArgSuffix := '';
    Lines.Add('fn abi_test_' + VIdent(ApiName) + '(mut fw lingofuse.Framework, mut st TestState) {');
    if IsFunc then
    begin
      Lines.Add('	_, ok := abi_' + VIdent(ApiName) + '(' + Args + ')');
      Lines.Add('	abi_pass(mut st, ' + VStrLit(ApiName + '.app.sync') + ', ok)');
      EmitAsyncTestBlock(Lines, ApiName + '.app.async', 'abi_' + VIdent(ApiName) + '_async(', ArgSuffix);
      EmitAsyncTestBlock(Lines, ApiName + '.app.async_seq', 'abi_' + VIdent(ApiName) + '_async_sequenced(', ArgSuffix);
      Lines.Add('	if st.has_uid {');
      Lines.Add('		_, ok_uid := abi_' + VIdent(ApiName) + '_uid(st.uid' + CallArgs + ')');
      Lines.Add('		abi_pass(mut st, ' + VStrLit(ApiName + '.uid.sync') + ', ok_uid)');
      EmitAsyncTestBlock(Lines, ApiName + '.uid.async', 'abi_' + VIdent(ApiName) + '_uid_async(', 'st.uid' + CallArgs + ', ');
      EmitAsyncTestBlock(Lines, ApiName + '.uid.async_seq', 'abi_' + VIdent(ApiName) + '_uid_async_sequenced(', 'st.uid' + CallArgs + ', ');
      Lines.Add('	} else {');
      Lines.Add('		abi_skip(mut st, ' + VStrLit(ApiName + '.uid.sync') + ')');
      Lines.Add('		abi_skip(mut st, ' + VStrLit(ApiName + '.uid.async') + ')');
      Lines.Add('		abi_skip(mut st, ' + VStrLit(ApiName + '.uid.async_seq') + ')');
      Lines.Add('	}');
      Lines.Add('	{');
      Lines.Add('		_, ok_p2p := abi_' + VIdent(ApiName) + '_p2pname(call_p2p_name' + CallArgs + ')');
      Lines.Add('		abi_pass(mut st, ' + VStrLit(ApiName + '.p2pname.sync') + ', ok_p2p)');
      Lines.Add('	}');
      EmitAsyncTestBlock(Lines, ApiName + '.p2pname.async', 'abi_' + VIdent(ApiName) + '_p2pname_async(', 'call_p2p_name' + CallArgs + ', ');
      EmitAsyncTestBlock(Lines, ApiName + '.p2pname.async_seq', 'abi_' + VIdent(ApiName) + '_p2pname_async_sequenced(', 'call_p2p_name' + CallArgs + ', ');
    end
    else
    begin
      Lines.Add('	ok := abi_' + VIdent(ApiName) + '(' + Args + ')');
      Lines.Add('	abi_pass(mut st, ' + VStrLit(ApiName + '.app.notify') + ', ok)');
      Lines.Add('	abi_pass(mut st, ' + VStrLit(ApiName + '.app.seq_notify') + ', abi_' + VIdent(ApiName) + '_seq_notify(' + Args + '))');
      Lines.Add('	if st.has_uid {');
      Lines.Add('		abi_pass(mut st, ' + VStrLit(ApiName + '.uid.notify') + ', abi_' + VIdent(ApiName) + '_uid_notify(st.uid' + CallArgs + '))');
      Lines.Add('		abi_pass(mut st, ' + VStrLit(ApiName + '.uid.seq_notify') + ', abi_' + VIdent(ApiName) + '_uid_seq_notify(st.uid' + CallArgs + '))');
      Lines.Add('	} else {');
      Lines.Add('		abi_skip(mut st, ' + VStrLit(ApiName + '.uid.notify') + ')');
      Lines.Add('		abi_skip(mut st, ' + VStrLit(ApiName + '.uid.seq_notify') + ')');
      Lines.Add('	}');
      Lines.Add('	abi_pass(mut st, ' + VStrLit(ApiName + '.p2pname.notify') + ', abi_' + VIdent(ApiName) + '_p2pname_notify(call_p2p_name' + CallArgs + '))');
      Lines.Add('	abi_pass(mut st, ' + VStrLit(ApiName + '.p2pname.seq_notify') + ', abi_' + VIdent(ApiName) + '_p2pname_seq_notify(call_p2p_name' + CallArgs + '))');
    end;
    Lines.Add('}');
    Lines.Add('');
  end;

  Lines.Add('fn main() {');
  Lines.Add('	println(''=== ' + UnitName.Text + ' ABI call test (V) ==='')');
  Lines.Add('	if !lingofuse.load_runtime(os.getenv(''LF_RUNTIME'')) {');
  Lines.Add('		eprintln(''[FATAL] cannot load LingoFuse runtime: ${lingofuse.last_error()}'')');
  Lines.Add('		exit(2)');
  Lines.Add('	}');
  Lines.Add('	lingofuse.set_quiet(true)');
  Lines.Add('	lingofuse.set_overlap_connection(true)');
  Lines.Add('	lingofuse.set_wait_connection_ready_ok(false)');
  Lines.Add('	lingofuse.set_wait_connection_timeout(15000)');
  Lines.Add('	lingofuse.reset_prepare()');
  Lines.Add('	mut fw := lingofuse.new_framework()');
  Lines.Add('	client_app := fw.new_app(client_app_name, ''client test app'')');
  Lines.Add('	fw.register_call(client_app, ''LF_TEST_REPORT_SERVICE_IDENTITY'', ''report identity'', abi_client_report_identity)');
  Lines.Add('	if lingofuse.prepare_client(call_endpoint, client_app) < 0 {');
  Lines.Add('		eprintln(''[FATAL] prepare_client failed'')');
  Lines.Add('		lingofuse.shutdown()');
  Lines.Add('		exit(1)');
  Lines.Add('	}');
  Lines.Add('	if !lingofuse.prepare_done() && !lingofuse.main_thread_active() {');
  Lines.Add('		eprintln(''[FATAL] prepare_done failed'')');
  Lines.Add('		lingofuse.shutdown()');
  Lines.Add('		exit(1)');
  Lines.Add('	}');
  Lines.Add('	if !lingofuse.wait_for_api(call_app_name, ''Add'', 20000) {');
  Lines.Add('		eprintln(''[WARN] service not detected; proceeding anyway'')');
  Lines.Add('	}');
  Lines.Add('	mut st := TestState{}');
  Lines.Add('	if abi_probe_service_uid() {');
  Lines.Add('		println(''[OK] service reachable (whoami)'')');
  Lines.Add('	} else {');
  Lines.Add('		eprintln(''[WARN] whoami probe failed'')');
  Lines.Add('	}');
  Lines.Add('	if abi_ask_service_call_me(mut fw, mut st) {');
  Lines.Add('		println(''[OK] service callback probe; UID captured'')');
  Lines.Add('	} else {');
  Lines.Add('		eprintln(''[WARN] no service UID; UID tests will be skipped'')');
  Lines.Add('	}');
  for i := 0 to High(Funcs) do
    Lines.Add('	abi_test_' + VIdent(ApiNames[i]) + '(mut fw, mut st)');
  Lines.Add('	println(''Passed: ${st.pass}, Failed: ${st.fail}, Skipped: ${st.skip}'')');
  Lines.Add('	lingofuse.exit_main_thread()');
  Lines.Add('	client_app.close()');
  Lines.Add('	lingofuse.shutdown()');
  Lines.Add('	if st.fail == 0 {');
  Lines.Add('		println(''[OK] Client test complete'')');
  Lines.Add('		exit(0)');
  Lines.Add('	}');
  Lines.Add('	exit(2)');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABIServiceTestVCode(Model: TPascal_Func_Model): TPascalStringList;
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
  EmitServiceTest(Lines, UnitName, AppName, Endpoint, P2PName);
  Result := Lines;
end;

function GenerateABICallTestVCode(Model: TPascal_Func_Model): TPascalStringList;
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
  RegisterGenerator('v', 'xxx_abi_service_test.v', gkTest,
    'V ABI service test program', @GenerateABIServiceTestVCode);
  RegisterGenerator('v', 'xxx_abi_call_test.v', gkTest,
    'V ABI call test program', @GenerateABICallTestVCode);
end.