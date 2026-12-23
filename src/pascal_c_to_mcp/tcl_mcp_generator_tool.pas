unit tcl_mcp_generator_tool;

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

function GenerateTclMCPCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateTclMCPReadme(Model: TPascal_Func_Model): TPascalStringList;

implementation

function TclLiteral(const S: string): string;
var
  T: string;
begin
  T := StringReplace(S, '\', '\\', [rfReplaceAll]);
  T := StringReplace(T, '"', '\"', [rfReplaceAll]);
  T := StringReplace(T, '[', '\[', [rfReplaceAll]);
  T := StringReplace(T, ']', '\]', [rfReplaceAll]);
  T := StringReplace(T, '$', '\$', [rfReplaceAll]);
  T := StringReplace(T, #13, '\r', [rfReplaceAll]);
  T := StringReplace(T, #10, '\n', [rfReplaceAll]);
  Result := '"' + T + '"';
end;

procedure AddJsonHelpers(L: TPascalStringList);
begin
  L.Add('proc mcp_json_escape {s} {');
  L.Add('    return [string map [list "\\" "\\\\" "\"" "\\\"" "\n" "\\n" "\r" "\\r" "\t" "\\t"] $s]');
  L.Add('}');
  L.Add('proc mcp_json_str {s} { return "\"[mcp_json_escape $s]\"" }');
  L.Add('proc mcp_reply_error {msg} { return "\{\"error\":[mcp_json_str $msg]\}" }');
  L.Add('proc mcp_reply_ok {} { return "\{\"status\":\"ok\"\}" }');
  L.Add('proc mcp_reply_result {val} { return "\{\"result\":$val\}" }');
  L.Add('proc mcp_parse_string {text start} {');
  L.Add('    set i [expr {$start + 1}]');
  L.Add('    set n [string length $text]');
  L.Add('    set out ""');
  L.Add('    while {$i < $n} {');
  L.Add('        set c [string index $text $i]');
  L.Add('        if {$c eq "\""} { return [list $out [expr {$i + 1}]] }');
  L.Add('        if {$c eq "\\"} {');
  L.Add('            incr i');
  L.Add('            set e [string index $text $i]');
  L.Add('            switch -- $e {');
  L.Add('                "n" { append out "\n" }');
  L.Add('                "r" { append out "\r" }');
  L.Add('                "t" { append out "\t" }');
  L.Add('                "b" { append out "\b" }');
  L.Add('                "f" { append out "\f" }');
  L.Add('                "u" {');
  L.Add('                    set hex [string range $text [expr {$i + 1}] [expr {$i + 4}]]');
  L.Add('                    if {[scan $hex %x] >= 0} { append out [format %c [scan $hex %x]] }');
  L.Add('                    incr i 4');
  L.Add('                }');
  L.Add('                default { append out $e }');
  L.Add('            }');
  L.Add('            incr i');
  L.Add('        } else {');
  L.Add('            append out $c');
  L.Add('            incr i');
  L.Add('        }');
  L.Add('    }');
  L.Add('    return [list $out $n]');
  L.Add('}');
  L.Add('proc mcp_regex_quote {s} {');
  L.Add('    set meta "\]\[\\()\{\}.*+?\^\$\|"');
  L.Add('    set out ""');
  L.Add('    foreach ch [split $s ""] {');
  L.Add('        if {[string first $ch $meta] >= 0} { append out "\\" $ch } else { append out $ch }');
  L.Add('    }');
  L.Add('    return $out');
  L.Add('}');
  L.Add('proc mcp_req_field {text key} {');
  L.Add('    set k [mcp_regex_quote $key]');
  L.Add('    set pat "\"$k\"\[ \t\r\n\]*:\[ \t\r\n\]*"');
  L.Add('    if {![regexp -indices -start 0 -- $pat $text pos]} { return "" }');
  L.Add('    set p [expr {[lindex $pos 1] + 1}]');
  L.Add('    set c [string index $text $p]');
  L.Add('    if {$c eq "\""} {');
  L.Add('        set r [mcp_parse_string $text $p]');
  L.Add('        return [list s [lindex $r 0]]');
  L.Add('    }');
  L.Add('    set rest [string range $text $p end]');
  L.Add('    if {![regexp "^\[^,\} \t\r\n\]+" $rest tok]} { return "" }');
  L.Add('    return [list v $tok]');
  L.Add('}');
  L.Add('proc mcp_req_i64 {text key} {');
  L.Add('    set f [mcp_req_field $text $key]');
  L.Add('    if {[llength $f] != 2} { return 0 }');
  L.Add('    lassign $f kind val');
  L.Add('    if {$kind eq "v"} {');
  L.Add('        if {[string is integer -strict $val]} { return $val }');
  L.Add('        if {[string is double -strict $val]} { return [expr {int($val)}] }');
  L.Add('    }');
  L.Add('    if {$kind eq "s" && [string is integer -strict $val]} { return $val }');
  L.Add('    return 0');
  L.Add('}');
  L.Add('proc mcp_req_f64 {text key} {');
  L.Add('    set f [mcp_req_field $text $key]');
  L.Add('    if {[llength $f] != 2} { return 0.0 }');
  L.Add('    lassign $f kind val');
  L.Add('    if {[string is double -strict $val]} { return $val }');
  L.Add('    return 0.0');
  L.Add('}');
  L.Add('proc mcp_req_str {text key} {');
  L.Add('    set f [mcp_req_field $text $key]');
  L.Add('    if {[llength $f] != 2} { return "" }');
  L.Add('    lassign $f kind val');
  L.Add('    if {$kind eq "s"} { return $val }');
  L.Add('    return ""');
  L.Add('}');
end;

function GenerateTclMCPCode(Model: TPascal_Func_Model): TPascalStringList;
var
  L: TPascalStringList;
  Funcs: TMcpValidFuncArray;
  i, j: integer;
  F: TFunctionStructure;
  AppName, ApiName, Suffix, Params, ArgList, RetInit, SafeApi: string;
  Used: TPascalStringList;
  VarNames: array of string;
begin
  Result := nil;
  if Model = nil then Exit;
  L := TPascalStringList.Create;
  Funcs := McpCollectValidFunctions(Model);
  AppName := McpUnitToAppName(Model.UnitName.Text);

  L.Add('# Auto-generated by code_decl_to_mcp (Tcl provider).');
  L.Add('# Source model: ' + Model.UnitName.Text);
  L.Add('if {![info exists ::env(LF_TCL_BINDING)]} { error "LF_TCL_BINDING is not set (path to LingoFuse tcl\\lingofuse directory)" }');
  L.Add('source [file join $::env(LF_TCL_BINDING) lingofuse.tcl]');
  L.Add('');
  L.Add('set ::APP_NAME ' + TclLiteral(AppName));
  L.Add('set ::APP_DESC ' + TclLiteral('MCP tool provider for unit ' + Model.UnitName.Text));
  L.Add('set ::IPC_ENDPOINT "ipc:agent"');
  L.Add('set ::BEACON_APP "agent_main_app"');
  L.Add('set ::REGISTER_API "register_agent"');
  L.Add('set ::AGENT_LOG_API "agent_log"');
  L.Add('');
  L.Add('set ::TOOL_PAYLOADS [list \');
  Used := TPascalStringList.Create;
  try
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := McpUniqueApiName(F.Name.Text, Used);
      L.Add('    ' + TclLiteral(McpToolPayloadJson(F, AppName, ApiName)) + ' \');
    end;
  finally
    Used.Free;
  end;
  L.Add(']');
  L.Add('');
  AddJsonHelpers(L);
  L.Add('');
  L.Add('# ---- User-editable stubs: implement real logic here ----');
  Used := TPascalStringList.Create;
  try
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := McpUniqueApiName(F.Name.Text, Used);
      Suffix := LowerCase(ApiName);
      if F.ReturnType.Text = 'int64' then RetInit := '0'
      else if F.ReturnType.Text = 'double' then RetInit := '0.0'
      else RetInit := '""';
      Params := '';
      for j := 0 to High(F.Params) do
      begin
        if Params <> '' then Params := Params + ' ';
        Params := Params + McpParamVarName(F.Params[j].Name.Text, j);
      end;
      if Params <> '' then Params := ' ' + Params;
      L.Add('proc internal_call_' + Suffix + ' {' + Params + '} {');
      L.Add('    # TODO: replace with real implementation.');
      L.Add('    return ' + RetInit);
      L.Add('}');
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
        if ArgList <> '' then ArgList := ArgList + ' ';
        ArgList := ArgList + '$' + VarNames[j];
      end;
      L.Add('proc handle_' + Suffix + ' {inp out} {');
      L.Add('    set text [string trim [$inp read_string]]');
      L.Add('    if {[string index $text 0] ne "\{" || [string index $text end] ne "\}"} {');
      L.Add('        $out write_string [mcp_reply_error "Request must be a JSON object"]');
      L.Add('        return');
      L.Add('    }');
      L.Add('    if {[catch {');
      for j := 0 to High(VarNames) do
      begin
        if F.Params[j].PascalType.Text = 'int64' then
          L.Add('        set ' + VarNames[j] + ' [mcp_req_i64 $text ' + TclLiteral(F.Params[j].Name.Text) + ']')
        else if F.Params[j].PascalType.Text = 'double' then
          L.Add('        set ' + VarNames[j] + ' [mcp_req_f64 $text ' + TclLiteral(F.Params[j].Name.Text) + ']')
        else
          L.Add('        set ' + VarNames[j] + ' [mcp_req_str $text ' + TclLiteral(F.Params[j].Name.Text) + ']');
      end;
      if F.IsFunction then
      begin
        L.Add('        set result [internal_call_' + Suffix + ' ' + ArgList + ']');
        L.Add('        mcp_reply_result $result');
      end
      else
      begin
        L.Add('        internal_call_' + Suffix + ' ' + ArgList);
        L.Add('        mcp_reply_ok');
      end;
      L.Add('    } reply]} {');
      L.Add('        set reply [mcp_reply_error $reply]');
      L.Add('    }');
      L.Add('    $out write_string $reply');
      L.Add('}');
      L.Add('');
    end;
  finally
    Used.Free;
  end;

  L.Add('proc register_apis {fw app} {');
  Used := TPascalStringList.Create;
  try
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      ApiName := McpUniqueApiName(F.Name.Text, Used);
      Suffix := LowerCase(ApiName);
      L.Add('    $fw register_call $app ' + TclLiteral(ApiName) + ' ' + TclLiteral(McpDescription(F)) + ' handle_' + Suffix);
    end;
  finally
    Used.Free;
  end;
  L.Add('}');
  L.Add('');
  L.Add('proc register_tools {} {');
  L.Add('    set ok 0');
  L.Add('    foreach payload $::TOOL_PAYLOADS {');
  L.Add('        set req [lingofuse::new_data_handle $::REGISTER_API]');
  L.Add('        $req write_string $payload');
  L.Add('        $req set_pos 0');
  L.Add('        set resp [lingofuse::call $::BEACON_APP $req 5000]');
  L.Add('        set text [string trim [$resp read_string]]');
  L.Add('        if {[mcp_req_str $text "status"] eq "ok"} {');
  L.Add('            incr ok');
  L.Add('        } else {');
  L.Add('            puts stderr "\[registerTools\] rejected: $text"');
  L.Add('        }');
  L.Add('        $resp close');
  L.Add('        $req close');
  L.Add('    }');
  L.Add('    puts "[format {\[registerTools\] registered %d/%d tools} $ok [llength $::TOOL_PAYLOADS]]"');
  L.Add('    return [expr {$ok == [llength $::TOOL_PAYLOADS]}]');
  L.Add('}');
  L.Add('');
  L.Add('proc run_main {} {');
  L.Add('    set rt ""');
  L.Add('    if {[info exists ::env(LF_RUNTIME)]} { set rt $::env(LF_RUNTIME) }');
  L.Add('    if {![lingofuse::load_runtime $rt]} { error "failed to load LingoFuse runtime: [lingofuse::last_error]" }');
  L.Add('    lingofuse::set_option Quiet true');
  L.Add('    lingofuse::set_option Wait_Connection_ReadyOk true');
  L.Add('    lingofuse::set_option Overlap_Connection true');
  L.Add('    lfx reset_prepare');
  L.Add('    set fw [lingofuse::new_framework]');
  L.Add('    set app [$fw new_app $::APP_NAME $::APP_DESC]');
  L.Add('    register_apis $fw $app');
  L.Add('    if {[lfx prepare_client $::IPC_ENDPOINT [$app raw]] != 1} { error "prepare_client failed" }');
  L.Add('    lfx prepare_done');
  L.Add('    if {![register_tools]} { error "tool registration failed" }');
  L.Add('    puts "\[ready\] $::APP_NAME provider is running. Press Enter to stop."');
  L.Add('    gets stdin');
  L.Add('    lfx exit_main_thread');
  L.Add('    $app close');
  L.Add('    lingofuse::shutdown');
  L.Add('}');
  L.Add('');
  L.Add('if {![info exists ::env(LF_MCP_NO_AUTORUN)] || $::env(LF_MCP_NO_AUTORUN) ne "1"} { run_main }');
  L.Add('');
  Result := L;
end;

function GenerateTclMCPReadme(Model: TPascal_Func_Model): TPascalStringList;
var
  L: TPascalStringList;
  Funcs: TMcpValidFuncArray;
  BaseName: string;
begin
  BaseName := McpUnitToAppName(Model.UnitName.Text) + '_tool_provider.tcl';
  L := TPascalStringList.Create;
  Funcs := McpCollectValidFunctions(Model);
  McpAddGenericReadmeStart(L, Model, 'Tcl', BaseName,
    '- Tcl 9.x (tclsh).' + #13#10 +
    '- LingoFuse Tcl binding (`<LingoFuse>\tcl\lingofuse\lingofuse.tcl` + `lf_bridge_tcl.dll`).' + #13#10 +
    '- `LingoFuse64.dll` reachable via `LF_RUNTIME`.',
    'Set `LF_TCL_BINDING` to the LingoFuse tcl binding directory, `LF_BRIDGE` to lf_bridge_tcl.dll, `LF_RUNTIME` to the runtime dir:',
    'tclsh ' + BaseName);
  McpAddReadmeToolSection(L, Funcs, BaseName);
  Result := L;
end;

end.