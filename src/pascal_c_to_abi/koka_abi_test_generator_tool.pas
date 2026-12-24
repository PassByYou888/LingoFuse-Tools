unit koka_abi_test_generator_tool;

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

function GenerateABIServiceTestKokaCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestKokaCode(Model: TPascal_Func_Model): TPascalStringList;

implementation

type
  TArryFunctionStructure = array of TFunctionStructure;

function IsStringABIType(const T: TP_String): boolean;
begin
  Result := T.Same('string') or T.Same('ansistring') or T.Same('unicodestring') or
    T.Same('tpascalstring') or T.Same('tupascalstring') or T.Same('tp_string') or
    T.Same('pchar') or T.Same('pansichar') or T.Same('pwidechar');
end;

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := T.Same('integer') or T.Same('longint') or T.Same('int64') or
    T.Same('cardinal') or T.Same('dword') or T.Same('longword') or
    T.Same('word') or T.Same('smallint') or T.Same('shortint') or T.Same('int8') or
    T.Same('byte') or T.Same('uint64') or T.Same('double') or T.Same('extended') or
    T.Same('real') or T.Same('single') or IsStringABIType(T);
end;

function IsFloatABIType(const T: TP_String): boolean;
begin
  Result := T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single');
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeKokaId(const S: TP_String): TP_String;
var
  i: integer;
  c: TP_Char;
begin
  Result := '';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if (c >= 'A') and (c <= 'Z') then
      Result.Append(Char(Ord(c) - Ord('A') + Ord('a')))
    else if ((c >= 'a') and (c <= 'z')) or ((i > 1) and (c >= '0') and (c <= '9')) then
      Result.Append(c)
    else if c <> '_' then
      Result.Append('_');
  end;
  if Result.Len = 0 then Result := 'api';
  if (Result[1] >= '0') and (Result[1] <= '9') then Result := 'a' + Result;
end;

function KStrLit(const S: TP_String): TP_String;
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
      Result.Append('\'); Result.Append('"');
    end
    else if c = '\' then
    begin
      Result.Append('\'); Result.Append('\');
    end
    else if c = #10 then
    begin
      Result.Append('\'); Result.Append('n');
    end
    else if c = #13 then
    begin
      Result.Append('\'); Result.Append('r');
    end
    else if c = #9 then
    begin
      Result.Append('\'); Result.Append('t');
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

function SampleArg(const T: TP_String): string;
begin
  if IsStringABIType(T) then Result := '"test"'
  else if IsFloatABIType(T) then Result := '1.5'
  else Result := '1';
end;

function SampleArgList(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + SampleArg(F.Params[i].PascalType);
  end;
end;

function GenerateABIServiceTestKokaCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  UnitName, UnitId, AppName, P2PName, ModuleName: TP_String;
  N, IdWho, IdAsk, IdReport: integer;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  UnitId := MakeKokaId(UnitName);
  AppName := MakeApiName(UnitName) + '_abi';
  P2PName := MakeApiName(UnitName) + '_service_test_p2p';
  ModuleName := UnitId + 'abiservicetest';
  N := Length(CollectSupportedFunctions(Model));
  IdWho := N + 1;
  IdAsk := N + 2;
  IdReport := N + 3;
  Lines := TPascalStringList.Create;
  try
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi (Koka). Do not edit by hand.');
    Lines.Add('module ' + ModuleName);
    Lines.Add('');
    Lines.Add('import lingofuse');
    Lines.Add('import ' + UnitId + 'abiservice');
    Lines.Add('');
    Lines.Add('val service_endpoint = ' + KStrLit('ipc:' + AppName));
    Lines.Add('val service_app_name = ' + KStrLit(AppName));
    Lines.Add('val service_p2p_name = ' + KStrLit(P2PName));
    Lines.Add('val host_id_whoami = ' + umlIntToStr(IdWho).Text);
    Lines.Add('val host_id_ask = ' + umlIntToStr(IdAsk).Text);
    Lines.Add('val host_id_report = ' + umlIntToStr(IdReport).Text);
    Lines.Add('');
    Lines.Add('fun service_whoami(inp : lfhandle, outp : lfhandle) : int');
    Lines.Add('  val uid = p2p_uid(inp)');
    Lines.Add('  val name = p2p_name(inp)');
    Lines.Add('  val _ = write_u8(outp, 0)');
    Lines.Add('  val _ = write_uid_hex(outp, uid)');
    Lines.Add('  write_string(outp, name)');
    Lines.Add('');
    Lines.Add('fun service_report_identity(inp : lfhandle, outp : lfhandle) : int');
    Lines.Add('  val _ = inp');
    Lines.Add('  val _ = write_u8(outp, 0)');
    Lines.Add('  write_string(outp, "identity received")');
    Lines.Add('');
    Lines.Add('fun service_ask_call_me(inp : lfhandle) : int');
    Lines.Add('  val uid = p2p_uid(inp)');
    Lines.Add('  val _ = read_string(inp)');
    Lines.Add('  if uid.count < 64 then 0 else');
    Lines.Add('    val req = data_create("LF_TEST_REPORT_SERVICE_IDENTITY")');
    Lines.Add('    val _ = write_string(req, "service initiates call")');
    Lines.Add('    val _ = data_setpos(req, 0)');
    Lines.Add('    val acc = uid_async_call(uid, req, 900001)');
    Lines.Add('    val _ = data_free(req)');
    Lines.Add('    acc');
    Lines.Add('');
    Lines.Add('fun dispatch_call_event(hid : int, inp : lfhandle, outp : lfhandle) : int');
    Lines.Add('  if hid == host_id_whoami then service_whoami(inp, outp)');
    Lines.Add('  elif hid == host_id_report then service_report_identity(inp, outp)');
    Lines.Add('  else abi_dispatch_call(hid, inp, outp)');
    Lines.Add('');
    Lines.Add('fun dispatch_notify_event(hid : int, inp : lfhandle) : int');
    Lines.Add('  if hid == host_id_ask then service_ask_call_me(inp)');
    Lines.Add('  else abi_dispatch_notify(hid, inp)');
    Lines.Add('');
    Lines.Add('pub fun main()');
    Lines.Add('  println("=== ' + UnitName.Text + ' ABI service test (Koka) ===")');
    Lines.Add('  val rt = getenv("LF_RUNTIME")');
    Lines.Add('  if load(rt) == 0 then');
    Lines.Add('    println("[FATAL] LingoFuse64.dll not found: " ++ last_error())');
    Lines.Add('    flush()');
    Lines.Add('  else');
    Lines.Add('    val _ = set_option("Quiet", "True")');
    Lines.Add('    val _ = set_option("Overlap_Connection", "True")');
    Lines.Add('    val _ = set_option("Wait_Connection_ReadyOk", "False")');
    Lines.Add('    val _ = reset_prepare()');
    Lines.Add('    val ps = prepare_service(service_endpoint, service_endpoint)');
    Lines.Add('    if ps < 0 then');
    Lines.Add('      println("[FATAL] prepareService failed")');
    Lines.Add('      flush()');
    Lines.Add('    else');
    Lines.Add('      val app = abi_create_and_register_app()');
    Lines.Add('      val r0 = register_call(app, host_id_whoami, "LF_TEST_WHOAMI", "service-side whoami helper")');
    Lines.Add('      val r1 = register_notify(app, host_id_ask, "LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client")');
    Lines.Add('      val r2 = register_call(app, host_id_report, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity")');
    Lines.Add('      val _ = set_option("LF_P2P_name", service_p2p_name)');
    Lines.Add('      val r3 = abi_register_all_p2p_apis()');
    Lines.Add('      val r4 = register_p2p_call(host_id_whoami, "LF_TEST_WHOAMI", "service-side whoami helper")');
    Lines.Add('      val r5 = register_p2p_notify(host_id_ask, "LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client")');
    Lines.Add('      val pc = prepare_client(service_endpoint, app)');
    Lines.Add('      val pd = prepare_done()');
    Lines.Add('      if pc < 0 || pd == 0 || r0 == 0 || r1 == 0 || r2 == 0 || r3 == 0 || r4 == 0 || r5 == 0 then');
    Lines.Add('        println("[FATAL] prepareClient/prepareDone failed")');
    Lines.Add('        val _ = app_free(app)');
    Lines.Add('        val _ = shutdown()');
    Lines.Add('        flush()');
    Lines.Add('      else');
    Lines.Add('        println("[OK] Service ready on " ++ service_endpoint)');
    Lines.Add('        println("[OK] App name : " ++ service_app_name)');
    Lines.Add('        println("[OK] P2P name : " ++ service_p2p_name)');
    Lines.Add('        flush()');
    Lines.Add('        val secs = getenv_int("LF_TEST_SECONDS", 25)');
    Lines.Add('        val end_at = now_ms() + secs * 1000');
    Lines.Add('        fun run_loop()');
    Lines.Add('          if now_ms() < end_at then');
    Lines.Add('            val n = poll(50)');
    Lines.Add('            if n > 0 then');
    Lines.Add('              val kind = ev_kind()');
    Lines.Add('              val eid = ev_event_id()');
    Lines.Add('              val hid = ev_handler()');
    Lines.Add('              if kind == 1 then');
    Lines.Add('                val _ = dispatch_call_event(hid, ev_input(), ev_output())');
    Lines.Add('                val _ = ev_reply(eid)');
    Lines.Add('                ()');
    Lines.Add('              elif kind == 2 then');
    Lines.Add('                val _ = dispatch_notify_event(hid, ev_input())');
    Lines.Add('                val _ = ev_release(eid)');
    Lines.Add('                ()');
    Lines.Add('              else');
    Lines.Add('                val _ = ev_release(eid)');
    Lines.Add('                ()');
    Lines.Add('            run_loop()');
    Lines.Add('          else');
    Lines.Add('            0');
    Lines.Add('        val _ = run_loop()');
    Lines.Add('        val _ = app_free(app)');
    Lines.Add('        val _ = shutdown()');
    Lines.Add('        println("[OK] Shutdown complete")');
    Lines.Add('        flush()');
    Result := Lines;
  finally
  end;
end;

procedure EmitCallCheck(Lines: TPascalStringList; const CallMod: TP_String;
  const ApiName: TP_String; const F: TFunctionStructure; var CheckNo: integer);
var
  Id, ParamArgs, CallArgs, AsyncArgs, LabelBase: TP_String;
begin
  Id := MakeKokaId(ApiName);
  ParamArgs := SampleArgList(F);
  if ParamArgs <> '' then
  begin
    CallArgs := ParamArgs + ', ';
    AsyncArgs := ', ' + ParamArgs;
  end
  else
  begin
    CallArgs := '';
    AsyncArgs := '';
  end;
  LabelBase := ApiName;
  if F.IsFunction then
  begin
    Lines.Add('      val h' + umlIntToStr(CheckNo + 1).Text + ' = ' + Id + '_call_app(' + CallArgs + '5000)');
    Lines.Add('      val t' + umlIntToStr(CheckNo + 1).Text + ' = report("' + LabelBase + ' app", response_ok(h' + umlIntToStr(CheckNo + 1).Text + '))');
    Lines.Add('      val _ = free_response(h' + umlIntToStr(CheckNo + 1).Text + ')');
    Inc(CheckNo, 1);
    Lines.Add('      val h' + umlIntToStr(CheckNo + 1).Text + ' = ' + Id + '_call_p2p(' + CallArgs + '5000)');
    Lines.Add('      val t' + umlIntToStr(CheckNo + 1).Text + ' = report("' + LabelBase + ' p2p", response_ok(h' + umlIntToStr(CheckNo + 1).Text + '))');
    Lines.Add('      val _ = free_response(h' + umlIntToStr(CheckNo + 1).Text + ')');
    Inc(CheckNo, 1);
    Lines.Add('      val t' + umlIntToStr(CheckNo + 1).Text + ' = if uid.count < 64 then report("' + LabelBase + ' uid", 0) else');
    Lines.Add('        val h' + umlIntToStr(CheckNo + 1).Text + ' = ' + Id + '_call_uid(uid, ' + CallArgs + '5000)');
    Lines.Add('        val ok' + umlIntToStr(CheckNo + 1).Text + ' = report("' + LabelBase + ' uid", response_ok(h' + umlIntToStr(CheckNo + 1).Text + '))');
    Lines.Add('        val _ = free_response(h' + umlIntToStr(CheckNo + 1).Text + ')');
    Lines.Add('        ok' + umlIntToStr(CheckNo + 1).Text);
    Inc(CheckNo, 1);
    Lines.Add('      val taga' + umlIntToStr(CheckNo + 1).Text + ' = ' + umlIntToStr(700000 + CheckNo).Text + ' + 1');
    Lines.Add('      val _ = ' + Id + '_async_app(taga' + umlIntToStr(CheckNo + 1).Text + AsyncArgs + ')');
    Lines.Add('      val t' + umlIntToStr(CheckNo + 1).Text + ' = report("' + LabelBase + ' async app", wait_async(taga' + umlIntToStr(CheckNo + 1).Text + '))');
    Inc(CheckNo, 1);
    Lines.Add('      val tagb' + umlIntToStr(CheckNo + 1).Text + ' = ' + umlIntToStr(710000 + CheckNo).Text + ' + 1');
    Lines.Add('      val _ = ' + Id + '_async_p2p(tagb' + umlIntToStr(CheckNo + 1).Text + AsyncArgs + ')');
    Lines.Add('      val t' + umlIntToStr(CheckNo + 1).Text + ' = report("' + LabelBase + ' async p2p", wait_async(tagb' + umlIntToStr(CheckNo + 1).Text + '))');
    Inc(CheckNo, 1);
  end
  else
  begin
    Lines.Add('      val t' + umlIntToStr(CheckNo + 1).Text + ' = report("' + LabelBase + ' notify app", ' + Id + '_notify_app(' + ParamArgs + '))');
    Inc(CheckNo, 1);
    Lines.Add('      val t' + umlIntToStr(CheckNo + 1).Text + ' = report("' + LabelBase + ' notify p2p", ' + Id + '_notify_p2p(' + ParamArgs + '))');
    Inc(CheckNo, 1);
  end;
end;

function GenerateABICallTestKokaCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  UnitName, UnitId, AppName, P2PName, ModuleName, SumExpr: TP_String;
  N, IdReport, CheckNo, i: integer;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  UnitId := MakeKokaId(UnitName);
  AppName := MakeApiName(UnitName) + '_abi';
  P2PName := MakeApiName(UnitName) + '_service_test_p2p';
  ModuleName := UnitId + 'abicalltest';
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  N := Length(Funcs);
  IdReport := N + 3;
  CheckNo := 0;
  Lines := TPascalStringList.Create;
  try
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi (Koka). Do not edit by hand.');
    Lines.Add('module ' + ModuleName);
    Lines.Add('');
    Lines.Add('import lingofuse');
    Lines.Add('import ' + UnitId + 'abicall');
    Lines.Add('import std/core/show');
    Lines.Add('');
    Lines.Add('val host_id_report = ' + umlIntToStr(IdReport).Text);
    Lines.Add('');
    Lines.Add('fun report(name : string, ok : int) : <console> int');
    Lines.Add('  val _ = if ok != 0 then println("[PASS] " ++ name) else println("[FAIL] " ++ name)');
    Lines.Add('  ok');
    Lines.Add('');
    Lines.Add('fun free_response(h : lfhandle) : int');
    Lines.Add('  if is_null(h) == 0 then data_free(h) else 0');
    Lines.Add('');
    Lines.Add('fun wait_async(tag : int) : <div> int');
    Lines.Add('  fun loop(deadline : int) : <div> int');
    Lines.Add('    if now_ms() > deadline then 0 else');
    Lines.Add('      val n = poll(50)');
    Lines.Add('      if n > 0 then');
    Lines.Add('        val k = ev_kind()');
    Lines.Add('        val eid = ev_event_id()');
    Lines.Add('        if k == 3 && ev_handler() == tag then');
    Lines.Add('          val ok = response_ok(ev_input())');
    Lines.Add('          val _ = ev_release(eid)');
    Lines.Add('          ok');
    Lines.Add('        else');
    Lines.Add('          val _ = ev_release(eid)');
    Lines.Add('          loop(deadline)');
    Lines.Add('      else loop(deadline)');
    Lines.Add('  loop(now_ms() + 5000)');
    Lines.Add('');
    Lines.Add('fun wait_service_uid(deadline : int) : <div> string');
    Lines.Add('  if now_ms() > deadline then "" else');
    Lines.Add('    val n = poll(50)');
    Lines.Add('    if n > 0 then');
    Lines.Add('      val k = ev_kind()');
    Lines.Add('      val eid = ev_event_id()');
    Lines.Add('      val hid = ev_handler()');
    Lines.Add('      if k == 1 && hid == host_id_report then');
    Lines.Add('        val inp = ev_input()');
    Lines.Add('        val outp = ev_output()');
    Lines.Add('        val u = p2p_uid(inp)');
    Lines.Add('        val _ = write_u8(outp, 0)');
    Lines.Add('        val _ = write_string(outp, "identity received")');
    Lines.Add('        val _ = ev_reply(eid)');
    Lines.Add('        u');
    Lines.Add('      else');
    Lines.Add('        val _ = ev_release(eid)');
    Lines.Add('        wait_service_uid(deadline)');
    Lines.Add('    else wait_service_uid(deadline)');
    Lines.Add('');
    Lines.Add('fun ask_once() : <div> string');
    Lines.Add('  val req = data_create("LF_TEST_ASK_SERVICE_CALL_ME")');
    Lines.Add('  val _ = write_string(req, "LF_TEST_REPORT_SERVICE_IDENTITY")');
    Lines.Add('  val _ = data_setpos(req, 0)');
    Lines.Add('  val acc = notify(call_app_name, req)');
    Lines.Add('  val _ = data_free(req)');
    Lines.Add('  if acc == 0 then "" else wait_service_uid(now_ms() + 2000)');
    Lines.Add('');
    Lines.Add('fun ask_service_uid() : <div> string');
    Lines.Add('  fun loop(n : int) : <div> string');
    Lines.Add('    if n <= 0 then "" else');
    Lines.Add('      val u = ask_once()');
    Lines.Add('      if u.count >= 64 then u else');
    Lines.Add('        val _ = sleep_ms(300)');
    Lines.Add('        loop(n - 1)');
    Lines.Add('  loop(5)');
    Lines.Add('');
    Lines.Add('fun wait_ready(deadline : int) : <div> int');
    if N > 0 then
      Lines.Add('  if check_api(call_app_name, "' + ApiNames[0].Text + '") != 0 then 1')
    else
      Lines.Add('  if check_app(call_app_name) != 0 then 1');
    Lines.Add('  elif now_ms() > deadline then 0');
    Lines.Add('  else');
    Lines.Add('    val _ = sleep_ms(100)');
    Lines.Add('    wait_ready(deadline)');
    Lines.Add('');
    Lines.Add('pub fun main()');
    Lines.Add('  println("=== ' + UnitName.Text + ' ABI client test (Koka) ===")');
    Lines.Add('  val rt = getenv("LF_RUNTIME")');
    Lines.Add('  if load(rt) == 0 then');
    Lines.Add('    println("[FATAL] LingoFuse64.dll not found: " ++ last_error())');
    Lines.Add('    flush()');
    Lines.Add('  else');
    Lines.Add('    val _ = set_option("Quiet", "True")');
    Lines.Add('    val _ = set_option("Overlap_Connection", "True")');
    Lines.Add('    val _ = set_option("Wait_Connection_ReadyOk", "False")');
    Lines.Add('    val _ = reset_prepare()');
    Lines.Add('    val app = app_create(client_app_name, "Koka ABI client")');
    Lines.Add('    val _ = register_call(app, host_id_report, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity")');
    Lines.Add('    val pc = prepare_client(call_endpoint, app)');
    Lines.Add('    val pd = prepare_done()');
    Lines.Add('    if pc < 0 || pd == 0 then');
    Lines.Add('      println("[FATAL] prepareClient/prepareDone failed")');
    Lines.Add('      val _ = app_free(app)');
    Lines.Add('      val _ = shutdown()');
    Lines.Add('      flush()');
    Lines.Add('    else');
    Lines.Add('      val _ = sleep_ms(4000)');
    Lines.Add('      val _ = wait_ready(now_ms() + 20000)');
    Lines.Add('      val uid = ask_service_uid()');
    Lines.Add('      println(if uid.count >= 64 then "[INFO] service uid captured" else "[WARN] no service uid")');
    for i := 0 to High(Funcs) do
      EmitCallCheck(Lines, UnitId + 'abicall', ApiNames[i], Funcs[i], CheckNo);
    SumExpr := '';
    for i := 1 to CheckNo do
    begin
      if SumExpr = '' then SumExpr := 't' + umlIntToStr(i).Text
      else SumExpr := '(' + SumExpr + ' + t' + umlIntToStr(i).Text + ')';
    end;
    if SumExpr = '' then SumExpr := '0';
    Lines.Add('      println("[SUMMARY] Passed: " ++ show(' + SumExpr + ') ++ " / ' + umlIntToStr(CheckNo).Text + '")');
    Lines.Add('      val _ = app_free(app)');
    Lines.Add('      val _ = shutdown()');
    Lines.Add('      println("[OK] Client test complete")');
    Lines.Add('      flush()');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('koka', 'xxxabiservicetest.kk', gkTest,
    'Koka ABI service test host', @GenerateABIServiceTestKokaCode);
  RegisterGenerator('koka', 'xxxabicalltest.kk', gkTest,
    'Koka ABI call test program', @GenerateABICallTestKokaCode);
end.