unit tcl_abi_generator_tool;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

interface

uses
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Status, Z.UnicodeMixedLib,
  Z.ListEngine, Z.Pascal_Func_Model, Z.Parsing, code_decl_to_abi_registry;

function GenerateABIServiceTclCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTclCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABIServiceTestTclCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestTclCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABITestSetupTcl(Model: TPascal_Func_Model): TPascalStringList;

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

function TclCap(const T: TP_String): TP_String;
begin
  if T.Same('int64') then Result := 'i64'
  else if T.Same('uint64') then Result := 'u64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'u32'
  else if T.Same('word') then Result := 'u16'
  else if T.Same('smallint') then Result := 'i16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'i8'
  else if T.Same('byte') then Result := 'u8'
  else if IsFloatType(T) then begin if T.Same('single') then Result := 'f32' else Result := 'f64'; end
  else if IsStringType(T) then Result := 'string'
  else Result := 'i32';
end;

function MakeApiName(const S: TP_String): TP_String;
begin
  Result := S.ReplaceChar(#32#9'./\@', '_');
end;

function MakeParam(const Name: TP_String; Index: integer): TP_String;
var i: integer; c: TP_Char;
begin
  Result := 'p_';
  if Name.Len = 0 then begin Result := Result + 'arg' + umlIntToStr(Index).Text; Exit; end;
  for i := 1 to Name.Len do
  begin
    c := Name[i];
    if (c = '_') or ((c >= 'a') and (c <= 'z')) or ((c >= 'A') and (c <= 'Z')) or ((i > 1) and (c >= '0') and (c <= '9')) then
      Result.Append(c) else Result.Append('_');
  end;
end;

function LowerFirst(const S: TP_String): string;
begin
  Result := S.Text;
  if (Length(Result) > 0) and (Result[1] >= 'A') and (Result[1] <= 'Z') then
    Result[1] := Chr(Ord(Result[1]) + 32);
end;

function TclLit(const S: TP_String): string;
var i: integer; c: TP_Char; q: string;
begin
  Result := '"';
  for i := 1 to S.Len do
  begin
    c := S[i]; q := c;
    if (c = '"') or (c = '\') or (c = '$') or (c = '[') or (c = ']') then Result := Result + '\' + q
    else if c = #10 then Result := Result + '\n'
    else if c = #13 then Result := Result + '\r'
    else if c = #9 then Result := Result + '\t'
    else Result := Result + q;
  end;
  Result := Result + '"';
end;

function StripComment(const Line: TP_String): TP_String;
var T: TP_String;
begin
  T := Line.TrimChar(#32#9);
  if (T.Len >= 2) and (T[1] = '/') and (T[2] = '/') then T := T.GetString(3, T.Len + 1).TrimChar(#32#9);
  if T.Len > 0 then
  begin
    if T[1] = '{' then T := T.GetString(2, T.Len + 1).TrimChar(#32#9)
    else if (T.Len >= 2) and (T[1] = '(') and (T[2] = '*') then T := T.GetString(3, T.Len + 1).TrimChar(#32#9);
  end;
  if T.Len > 0 then
  begin
    if T[T.Len] = '}' then T := T.GetString(1, T.Len).TrimChar(#32#9)
    else if (T.Len >= 2) and (T[T.Len - 1] = '*') and (T[T.Len] = ')') then T := T.GetString(1, T.Len - 1).TrimChar(#32#9);
  end;
  Result := T;
end;

function FullDesc(const Comment: TP_String): TP_String;
var i, j: integer; Line: TP_String;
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
      Line := StripComment(Comment.GetString(i, j));
      if (Line.Len > 0) and (Line[1] <> '@') then
      begin
        if Result.Len > 0 then Result.Append(' ');
        Result.Append(Line);
      end;
    end;
    i := j;
    while (i <= Comment.Len) and ((Comment[i] = #10) or (Comment[i] = #13)) do Inc(i);
  end;
  if Result.Len > 400 then Result := Result.GetString(1, 401);
end;

function CollectFuncs(Model: TPascal_Func_Model): TArryFunctionStructure;
var i, j: integer; f: TFunctionStructure; ok: boolean;
begin
  SetLength(Result, 0);
  for i := 0 to Model.Funcs.Count - 1 do
  begin
    f := Model.Funcs[i]; ok := True;
    for j := 0 to High(f.Params) do if not IsSupportedType(f.Params[j].PascalType) then begin ok := False; Break; end;
    if ok and f.IsFunction and not IsSupportedType(f.ReturnType) then ok := False;
    if ok and (f.Name.Len = 0) then ok := False;
    if ok then begin SetLength(Result, Length(Result) + 1); Result[High(Result)] := f; end;
  end;
end;

function UniqueNames(const Funcs: TArryFunctionStructure): TPascalStringList;
var i, j: integer; A: TP_String;
begin
  Result := TPascalStringList.Create;
  for i := 0 to High(Funcs) do
  begin
    A := MakeApiName(Funcs[i].Name);
    if Result.IndexOf(A) >= 0 then
    begin
      j := 1;
      while Result.IndexOf(A + '_' + umlIntToStr(j).Text) >= 0 do Inc(j);
      A := A + '_' + umlIntToStr(j).Text;
    end;
    Result.Add(A);
  end;
end;

function DefaultVal(const T: TP_String): string;
begin
  if IsStringType(T) then Result := '""'
  else if IsBlobType(T) then Result := '[binary format H* ""]'
  else if IsFloatType(T) then Result := '0.0'
  else Result := '0';
end;

function ParamList(const F: TFunctionStructure): string;
var i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ' ';
    Result := Result + MakeParam(F.Params[i].Name, i).Text;
  end;
end;

function SampleArg(const T: TP_String; Idx: integer): string;
begin
  if IsStringType(T) then Result := '"hello"'
  else if IsBlobType(T) then Result := '[binary format ccc 1 2 3]'
  else if IsFloatType(T) then Result := umlIntToStr(Idx).Text + '.5'
  else Result := umlIntToStr(Idx).Text;
end;

procedure EmitReads(Lines: TPascalStringList; const F: TFunctionStructure; const Inp: string);
var i: integer; P: TP_String;
begin
  for i := 0 to High(F.Params) do
  begin
    P := MakeParam(F.Params[i].Name, i);
    if IsBlobType(F.Params[i].PascalType) then
      Lines.Add('        set ' + P.Text + ' [readBlobField ' + Inp + ']')
    else
      Lines.Add('        set ' + P.Text + ' [' + Inp + ' read_' + TclCap(F.Params[i].PascalType).Text + ']');
  end;
end;

procedure EmitWrites(Lines: TPascalStringList; const F: TFunctionStructure; const H, Indent: string);
var i: integer; P: TP_String;
begin
  for i := 0 to High(F.Params) do
  begin
    P := MakeParam(F.Params[i].Name, i);
    if IsBlobType(F.Params[i].PascalType) then
    begin
      Lines.Add(Indent + H + ' write_i32 [string length ' + P.Text + ']');
      Lines.Add(Indent + 'if {[string length ' + P.Text + '] > 0} { ' + H + ' write_buffer ' + P.Text + ' }');
    end
    else
      Lines.Add(Indent + H + ' write_' + TclCap(F.Params[i].PascalType).Text + ' $' + P.Text);
  end;
end;

function GenerateABIServiceTclCode(Model: TPascal_Func_Model): TPascalStringList;
var Funcs: TArryFunctionStructure; Names: TPascalStringList; L: TPascalStringList;
  UnitName, Norm: TP_String; AppName, AppDesc, Desc: string; i: integer; F: TFunctionStructure;
begin
  Result := nil; if Model = nil then Exit; UnitName := Model.UnitName; if UnitName.Len = 0 then Exit;
  Norm := MakeApiName(UnitName);
  AppName := Norm.Text + '_abi'; AppDesc := 'ABI service for ' + UnitName.Text;
  Funcs := CollectFuncs(Model); Names := UniqueNames(Funcs); L := TPascalStringList.Create;
  try
    L.Add('# Generated by LingoFuse pascal_c_to_abi (Tcl). Do not edit by hand.');
    L.Add('package require Tcl 9.0');
    L.Add('if {[llength [info commands ::lingofuse::new_framework]] == 0} { source [file join [file dirname [info script]] lingofuse.tcl] }');
    L.Add('');
    L.Add('namespace eval ' + Norm.Text + '_abi_service {');
    L.Add('    variable DefaultAppName ' + TclLit(AppName));
    L.Add('    variable DefaultAppDesc ' + TclLit(AppDesc));
    L.Add('');
    L.Add('    proc writeCallbackError {outp msg} {');
    L.Add('        $outp write_u8 255');
    L.Add('        $outp write_string $msg');
    L.Add('    }');
    L.Add('    proc readBlobField {inp} {');
    L.Add('        set n [$inp read_i32]');
    L.Add('        if {$n < 0} { error "invalid blob length" }');
    L.Add('        if {$n == 0} { return [binary format H* ""] }');
    L.Add('        set d [$inp read_buffer $n]');
    L.Add('        if {[string length $d] != $n} { error "blob truncated" }');
    L.Add('        return $d');
    L.Add('    }');
    L.Add('    proc writeBlobResponse {outp data} {');
    L.Add('        $outp write_u8 0');
    L.Add('        $outp write_i32 [string length $data]');
    L.Add('        if {[string length $data] > 0} { $outp write_buffer $data }');
    L.Add('    }');
    L.Add('');
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      L.Add('    proc internal_call_' + Names[i].Text + ' {uid p2pName ' + ParamList(F) + '} {');
      L.Add('        if {[info exists p2pName]} { set _ $p2pName }');
      if F.IsFunction then L.Add('        return ' + DefaultVal(F.ReturnType)) else L.Add('        return ""');
      L.Add('    }');
      L.Add('');
    end;
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      if F.IsFunction then L.Add('    proc callback_' + Names[i].Text + ' {inp outp} {')
      else L.Add('    proc callback_' + Names[i].Text + ' {inp} {');
      L.Add('        try {');
      EmitReads(L, F, '$inp');
      if F.IsFunction then
      begin
        L.Add('            set ret [internal_call_' + Names[i].Text + ' [$inp p2p_uid] [$inp p2p_name] ' + ParamList(F) + ']');
        if IsBlobType(F.ReturnType) then L.Add('            writeBlobResponse $outp $ret')
        else begin L.Add('            $outp write_u8 0'); L.Add('            $outp write_' + TclCap(F.ReturnType).Text + ' $ret'); end;
      end
      else
        L.Add('            internal_call_' + Names[i].Text + ' [$inp p2p_uid] [$inp p2p_name] ' + ParamList(F));
      L.Add('        } on error {msg} {');
      if F.IsFunction then L.Add('            writeCallbackError $outp $msg')
      else L.Add('            puts stderr "\[SERVICE\] callback error: $msg"');
      L.Add('        }');
      L.Add('    }');
      L.Add('');
    end;
    L.Add('    proc registerAppApis {fw app} {');
    for i := 0 to High(Funcs) do
    begin
      Desc := FullDesc(Funcs[i].Comment).Text; if Desc = '' then Desc := 'ABI api for ' + Funcs[i].Name.Text;
      if Funcs[i].IsFunction then
        L.Add('        $fw register_call $app ' + TclLit(Names[i]) + ' ' + TclLit(Desc) + ' ::' + Norm.Text + '_abi_service::callback_' + Names[i].Text)
      else
        L.Add('        $fw register_notify $app ' + TclLit(Names[i]) + ' ' + TclLit(Desc) + ' ::' + Norm.Text + '_abi_service::callback_' + Names[i].Text);
    end;
    L.Add('    }');
    L.Add('    proc registerP2pApis {fw} {');
    for i := 0 to High(Funcs) do
    begin
      Desc := FullDesc(Funcs[i].Comment).Text; if Desc = '' then Desc := 'ABI api for ' + Funcs[i].Name.Text;
      if Funcs[i].IsFunction then
        L.Add('        $fw register_p2p_call ' + TclLit(Names[i]) + ' ' + TclLit(Desc) + ' ::' + Norm.Text + '_abi_service::callback_' + Names[i].Text)
      else
        L.Add('        $fw register_p2p_notify ' + TclLit(Names[i]) + ' ' + TclLit(Desc) + ' ::' + Norm.Text + '_abi_service::callback_' + Names[i].Text);
    end;
    L.Add('    }');
    L.Add('    proc createAndRegisterApp {fw} {');
    L.Add('        set app [$fw new_app $::' + Norm.Text + '_abi_service::DefaultAppName $::' + Norm.Text + '_abi_service::DefaultAppDesc]');
    L.Add('        registerAppApis $fw $app');
    L.Add('        return $app');
    L.Add('    }');
    L.Add('}');
    Result := L;
  finally Names.Free; end;
end;

procedure EmitTclSync(L: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode, Pkg: string);
var Send, Sig, PName: string;
begin
  PName := Api;
  if Mode = 'app' then begin
    Sig := ParamList(F); Send := '[::lingofuse::call $::' + Pkg + '::ABI_TargetApp $param $::' + Pkg + '::ABI_TimeoutMs]';
  end else if Mode = 'uid' then begin
    PName := Api + 'Uid';
    if ParamList(F) <> '' then Sig := 'uid ' + ParamList(F) else Sig := 'uid';
    Send := '[::lingofuse::uid_call $uid $param $::' + Pkg + '::ABI_TimeoutMs]';
  end else begin
    PName := Api + 'P2p';
    if ParamList(F) <> '' then Sig := 'p2pName ' + ParamList(F) else Sig := 'p2pName';
    Send := '[::lingofuse::p2pname_call $p2pName $param $::' + Pkg + '::ABI_TimeoutMs]';
  end;
  L.Add('    proc ' + PName + ' {' + Sig + '} {');
  L.Add('        set param [::lingofuse::new_data_handle ' + TclLit(LowerFirst(Api)) + ']');
  L.Add('        try {');
  EmitWrites(L, F, '$param', '            ');
  L.Add('            $param set_pos 0');
  L.Add('            set res ' + Send);
  L.Add('            try {');
  L.Add('                checkResponse $res ' + TclLit(LowerFirst(Api)));
  if IsBlobType(F.ReturnType) then L.Add('                return [readBlobField $res]')
  else L.Add('                return [$res read_' + TclCap(F.ReturnType).Text + ']');
  L.Add('            } finally { $res close }');
  L.Add('        } finally { $param close }');
  L.Add('    }');
  L.Add('');
end;

procedure EmitTclAsync(L: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode, Pkg: string);
var Sig, Send, PName: string;
begin
  if Mode = 'app' then begin
    PName := Api + 'Async';
    if ParamList(F) <> '' then Sig := 'fw ' + ParamList(F) + ' callback' else Sig := 'fw callback';
    Send := '[$fw send_app_async $::' + Pkg + '::ABI_TargetApp $param $tag [list ::' + Pkg + '::asyncResponse $callback ' + TclLit(LowerFirst(Api)) + ']]';
  end else if Mode = 'uid' then begin
    PName := Api + 'UidAsync';
    if ParamList(F) <> '' then Sig := 'fw uid ' + ParamList(F) + ' callback' else Sig := 'fw uid callback';
    Send := '[$fw send_uid_async $uid $param $tag [list ::' + Pkg + '::asyncResponse $callback ' + TclLit(LowerFirst(Api)) + ']]';
  end else begin
    PName := Api + 'P2pAsync';
    if ParamList(F) <> '' then Sig := 'fw p2pName ' + ParamList(F) + ' callback' else Sig := 'fw p2pName callback';
    Send := '[$fw send_p2p_async $p2pName $param $tag [list ::' + Pkg + '::asyncResponse $callback ' + TclLit(LowerFirst(Api)) + ']]';
  end;
  L.Add('    proc ' + PName + ' {' + Sig + '} {');
  L.Add('        set param [::lingofuse::new_data_handle ' + TclLit(LowerFirst(Api)) + ']');
  L.Add('        try {');
  EmitWrites(L, F, '$param', '            ');
  L.Add('            $param set_pos 0');
  L.Add('            set tag [allocTag]');
  L.Add('            set accepted ' + Send);
  L.Add('            if {$accepted == 0} { return 0 }');
  L.Add('            return $tag');
  L.Add('        } finally { $param close }');
  L.Add('    }');
  L.Add('');
end;

procedure EmitTclNotify(L: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode, Pkg: string);
var Sig, Send, PName: string;
begin
  PName := Api;
  if Mode = 'app' then begin Sig := ParamList(F); Send := '::lingofuse::notify $::' + Pkg + '::ABI_TargetApp $param 0'; end
  else if Mode = 'seq' then begin PName := Api + 'SeqNotify'; Sig := ParamList(F); Send := '::lingofuse::notify $::' + Pkg + '::ABI_TargetApp $param 1'; end
  else if Mode = 'uid' then begin PName := Api + 'Uid'; if ParamList(F) <> '' then Sig := 'uid ' + ParamList(F) else Sig := 'uid'; Send := '::lingofuse::uid_notify $uid $param 0'; end
  else begin PName := Api + 'P2p'; if ParamList(F) <> '' then Sig := 'p2pName ' + ParamList(F) else Sig := 'p2pName'; Send := '::lingofuse::p2pname_notify $p2pName $param 0'; end;
  L.Add('    proc ' + PName + ' {' + Sig + '} {');
  L.Add('        set param [::lingofuse::new_data_handle ' + TclLit(LowerFirst(Api)) + ']');
  L.Add('        try {');
  EmitWrites(L, F, '$param', '            ');
  L.Add('            ' + Send);
  L.Add('        } finally { $param close }');
  L.Add('    }');
  L.Add('');
end;

function GenerateABICallTclCode(Model: TPascal_Func_Model): TPascalStringList;
var Funcs: TArryFunctionStructure; Names: TPascalStringList; L: TPascalStringList;
  UnitName, Norm: TP_String; i: integer; Api: string;
begin
  Result := nil; if Model = nil then Exit; UnitName := Model.UnitName; if UnitName.Len = 0 then Exit;
  Norm := MakeApiName(UnitName); Funcs := CollectFuncs(Model); Names := UniqueNames(Funcs); L := TPascalStringList.Create;
  try
    L.Add('# Generated by LingoFuse pascal_c_to_abi (Tcl). Do not edit by hand.');
    L.Add('package require Tcl 9.0');
    L.Add('if {[llength [info commands ::lingofuse::new_framework]] == 0} { source [file join [file dirname [info script]] lingofuse.tcl] }');
    L.Add('');
    L.Add('namespace eval ' + Norm.Text + '_abi_call {');
    L.Add('    variable ABI_TargetApp ' + TclLit(Norm.Text + '_abi'));
    L.Add('    variable ABI_TimeoutMs 5000');
    L.Add('    variable nextTag 1');
    L.Add('    proc allocTag {} {');
    L.Add('        variable nextTag');
    L.Add('        set t $nextTag');
    L.Add('        incr nextTag');
    L.Add('        return $t');
    L.Add('    }');
    L.Add('    proc writeBlobField {h d} {');
    L.Add('        $h write_i32 [string length $d]');
    L.Add('        if {[string length $d] > 0} { $h write_buffer $d }');
    L.Add('    }');
    L.Add('    proc readBlobField {h} {');
    L.Add('        set n [$h read_i32]');
    L.Add('        if {$n < 0} { error "invalid blob length" }');
    L.Add('        if {$n == 0} { return [binary format H* ""] }');
    L.Add('        set d [$h read_buffer $n]');
    L.Add('        if {[string length $d] != $n} { error "blob truncated" }');
    L.Add('        return $d');
    L.Add('    }');
    L.Add('    proc checkResponse {res api} {');
    L.Add('        if {$res eq ""} { error "ABI call \[$api\] returned nil handle" }');
    L.Add('        if {[$res size] == 0} { error "ABI call \[$api\] returned empty (timeout or target not found)" }');
    L.Add('        $res set_pos 0');
    L.Add('        set st [$res read_u8]');
    L.Add('        if {$st != 0} {');
    L.Add('            set msg [$res read_string]');
    L.Add('            error "ABI call \[$api\] failed: $msg"');
    L.Add('        }');
    L.Add('    }');
    L.Add('    proc asyncResponse {callback api status res} {');
    L.Add('        set ok 0');
    L.Add('        set msg ""');
    L.Add('        if {$status == 0} { set msg "async dispatch status 0" } else {');
    L.Add('            try { checkResponse $res $api; set ok 1 } on error {m} { set msg $m }');
    L.Add('        }');
    L.Add('        if {[catch { {*}$callback $ok $msg } e]} { puts stderr "\[ASYNC\] callback error: $e" }');
    L.Add('        catch {$res close}');
    L.Add('    }');
    L.Add('');
    for i := 0 to High(Funcs) do
    begin
      Api := LowerFirst(Names[i]);
      if Funcs[i].IsFunction then
      begin
        EmitTclSync(L, Api, Funcs[i], 'app', Norm.Text + '_abi_call');
        EmitTclSync(L, Api, Funcs[i], 'uid', Norm.Text + '_abi_call');
        EmitTclSync(L, Api, Funcs[i], 'p2p', Norm.Text + '_abi_call');
        EmitTclAsync(L, Api, Funcs[i], 'app', Norm.Text + '_abi_call');
        EmitTclAsync(L, Api, Funcs[i], 'uid', Norm.Text + '_abi_call');
        EmitTclAsync(L, Api, Funcs[i], 'p2p', Norm.Text + '_abi_call');
      end
      else
      begin
        EmitTclNotify(L, Api, Funcs[i], 'app', Norm.Text + '_abi_call');
        EmitTclNotify(L, Api, Funcs[i], 'seq', Norm.Text + '_abi_call');
        EmitTclNotify(L, Api, Funcs[i], 'uid', Norm.Text + '_abi_call');
        EmitTclNotify(L, Api, Funcs[i], 'p2p', Norm.Text + '_abi_call');
      end;
    end;
    L.Add('}');
    Result := L;
  finally Names.Free; end;
end;

function GenerateABIServiceTestTclCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; U, N, App, P2P, Pkg: string;
begin
  Result := nil; if Model = nil then Exit; if Model.UnitName.Len = 0 then Exit;
  U := Model.UnitName.Text; N := MakeApiName(Model.UnitName).Text; App := N + '_abi'; P2P := N + '_service_test_p2p'; Pkg := N + '_abi_service';
  L := TPascalStringList.Create;
  try
    L.Add('# Generated by LingoFuse pascal_c_to_abi (Tcl). Do not edit by hand.');
    L.Add('package require Tcl 9.0');
    L.Add('if {[llength [info commands ::lingofuse::new_framework]] == 0} { source [file join [file dirname [info script]] lingofuse.tcl] }');
    L.Add('source [file join [file dirname [info script]] ' + Pkg + '.tcl]');
    L.Add('');
    L.Add('set ServiceEndpoint ' + TclLit('ipc:' + App));
    L.Add('set ServiceAppName ' + TclLit(App));
    L.Add('set ServiceP2PName ' + TclLit(P2P));
    L.Add('set gFw ""');
    L.Add('proc cbWhoami {inp outp} {');
    L.Add('    try {');
    L.Add('        $outp write_u8 0');
    L.Add('        $outp write_uid [$inp p2p_uid]');
    L.Add('        $outp write_string [$inp p2p_name]');
    L.Add('    } on error {msg} { $outp write_u8 255; $outp write_string $msg }');
    L.Add('}');
    L.Add('proc cbAskCallMe {inp} {');
    L.Add('    global gFw');
    L.Add('    try {');
    L.Add('        set uid [$inp p2p_uid]');
    L.Add('        $inp read_string');
    L.Add('        set req [::lingofuse::new_data_handle "LF_TEST_REPORT_SERVICE_IDENTITY"]');
    L.Add('        $req write_string "service initiates call"');
    L.Add('        $req set_pos 0');
    L.Add('        $gFw send_uid_async $uid $req 900001 {::cbNoop}');
    L.Add('        $req close');
    L.Add('    } on error {msg} { puts stderr "\[SERVICE\] ask_call_me: $msg" }');
    L.Add('}');
    L.Add('proc cbNoop {status res} {}');
    L.Add('proc cbReportIdentity {inp outp} {');
    L.Add('    $outp write_u8 0');
    L.Add('    $outp write_string "identity received"');
    L.Add('}');
    L.Add('puts "=== ' + U + ' ABI service test (Tcl) ==="');
    L.Add('::lingofuse::_load_bridge');
    L.Add('if {![::lingofuse::is_loaded]} {');
    L.Add('    set rt ""');
    L.Add('    if {[info exists ::env(LF_RUNTIME)]} { set rt $::env(LF_RUNTIME) }');
    L.Add('    if {$rt eq ""} { set rt "LingoFuse64.dll" }');
    L.Add('    if {![::lingofuse::load_runtime $rt]} { puts stderr "\[FATAL\] LingoFuse64.dll not found: [::lingofuse::last_error]"; exit 1 }');
    L.Add('}');
    L.Add('::lingofuse::set_quiet 1');
    L.Add('::lingofuse::set_overlap_connection 1');
    L.Add('::lingofuse::set_option Wait_Connection_ReadyOk 0');
    L.Add('lfx reset_prepare');
    L.Add('if {[lfx prepare_service $ServiceEndpoint $ServiceEndpoint] < 0} { puts stderr "\[FATAL\] prepareService failed"; exit 1 }');
    L.Add('set fw [::lingofuse::new_framework]');
    L.Add('set gFw $fw');
    L.Add('set app [' + Pkg + '::createAndRegisterApp $fw]');
    L.Add('$fw register_call $app "LF_TEST_WHOAMI" "service-side whoami helper" ::cbWhoami');
    L.Add('$fw register_notify $app "LF_TEST_ASK_SERVICE_CALL_ME" "ask service to call back client" ::cbAskCallMe');
    L.Add('$fw register_call $app "LF_TEST_REPORT_SERVICE_IDENTITY" "report identity" ::cbReportIdentity');
    L.Add('::lingofuse::set_p2p_name $ServiceP2PName');
    L.Add(Pkg + '::registerP2pApis $fw');
    L.Add('$fw register_p2p_call "LF_TEST_WHOAMI" "service-side whoami helper" ::cbWhoami');
    L.Add('$fw register_p2p_notify "LF_TEST_ASK_SERVICE_CALL_ME" "ask service to call back client" ::cbAskCallMe');
    L.Add('if {[lfx prepare_client $ServiceEndpoint [$app raw]] < 0} { puts stderr "\[FATAL\] prepare_client failed"; $app close; ::lingofuse::shutdown; exit 1 }');
    L.Add('if {![lfx prepare_done]} { puts stderr "\[FATAL\] prepare_done failed"; $app close; ::lingofuse::shutdown; exit 1 }');
    L.Add('puts "\[OK\] Service ready on $ServiceEndpoint"');
    L.Add('if {[info exists ::env(LF_TEST_SECONDS)] && [string is integer -strict $::env(LF_TEST_SECONDS)] && $::env(LF_TEST_SECONDS) > 0} {');
    L.Add('    $fw pump [expr {$::env(LF_TEST_SECONDS) * 1000}]');
    L.Add('} else {');
    L.Add('    puts "\[OK\] Press Enter to shut down"');
    L.Add('    gets stdin');
    L.Add('}');
    L.Add('$app close');
    L.Add('::lingofuse::shutdown');
    L.Add('puts "\[OK\] Shutdown complete"');
    L.Add('exit 0');
    Result := L;
  finally end;
end;

function GenerateABICallTestTclCode(Model: TPascal_Func_Model): TPascalStringList;
var Funcs: TArryFunctionStructure; Names: TPascalStringList; L: TPascalStringList;
  U, N, App, P2P, CallPkg: string; i, j: integer; F: TFunctionStructure; Api, Args: string;
begin
  Result := nil; if Model = nil then Exit; if Model.UnitName.Len = 0 then Exit;
  U := Model.UnitName.Text; N := MakeApiName(Model.UnitName).Text; App := N + '_abi'; P2P := N + '_service_test_p2p'; CallPkg := N + '_abi_call';
  Funcs := CollectFuncs(Model); Names := UniqueNames(Funcs); L := TPascalStringList.Create;
  try
    L.Add('# Generated by LingoFuse pascal_c_to_abi (Tcl). Do not edit by hand.');
    L.Add('package require Tcl 9.0');
    L.Add('if {[llength [info commands ::lingofuse::new_framework]] == 0} { source [file join [file dirname [info script]] lingofuse.tcl] }');
    L.Add('source [file join [file dirname [info script]] ' + CallPkg + '.tcl]');
    L.Add('');
    L.Add('namespace eval ' + N + '_abi_call_test {');
    L.Add('    variable gPass 0');
    L.Add('    variable gFail 0');
    L.Add('    variable gSkip 0');
    L.Add('    variable gHasUid 0');
    L.Add('    variable gServiceUid ""');
    L.Add('    variable gDone 0');
    L.Add('    variable gAok 0');
    L.Add('    variable gMsg ""');
    L.Add('    variable gFw ""');
    L.Add('}');
    L.Add('set CallEndpoint ' + TclLit('ipc:' + App));
    L.Add('set CallAppName ' + TclLit(App));
    L.Add('set CallP2PName ' + TclLit(P2P));
    L.Add('set ClientAppName "LF_TEST_CLIENT_SELF"');
    L.Add('proc reportPass {s} { incr ::' + N + '_abi_call_test::gPass; puts "\[PASS\] $s" }');
    L.Add('proc reportFail {s r} { incr ::' + N + '_abi_call_test::gFail; puts stderr "\[FAIL\] $s -- $r" }');
    L.Add('proc reportSkip {s r} { incr ::' + N + '_abi_call_test::gSkip; puts "\[SKIP\] $s -- $r" }');
    L.Add('proc asyncCallback {ok msg} { set ::' + N + '_abi_call_test::gDone 1; set ::' + N + '_abi_call_test::gAok $ok; set ::' + N + '_abi_call_test::gMsg $msg }');
    L.Add('proc waitAsync {label tag} {');
    L.Add('    if {$tag <= 0} { reportFail $label "dispatch rejected"; return }');
    L.Add('    set end [expr {[::lingofuse::now_ms] + 5000}]');
    L.Add('    while {!$::' + N + '_abi_call_test::gDone && [::lingofuse::now_ms] < $end} { $::' + N + '_abi_call_test::gFw pump_once 20 }');
    L.Add('    if {$::' + N + '_abi_call_test::gDone && $::' + N + '_abi_call_test::gAok} { reportPass $label } elseif {$::' + N + '_abi_call_test::gDone} { reportFail $label $::' + N + '_abi_call_test::gMsg } else { reportFail $label "timeout" }');
    L.Add('}');
    L.Add('proc isValidUid {u} { return [expr {[string length $u] >= 32 && [string trim $u "\x00"] ne ""}] }');
    L.Add('proc cbReportIdentity {inp outp} {');
    L.Add('    try {');
    L.Add('        set u [$inp p2p_uid]');
    L.Add('        if {[isValidUid $u]} { set ::' + N + '_abi_call_test::gServiceUid $u; set ::' + N + '_abi_call_test::gHasUid 1 }');
    L.Add('        $outp write_u8 0; $outp write_string "identity received"');
    L.Add('        set ::' + N + '_abi_call_test::gDone 1');
    L.Add('    } on error {msg} { $outp write_u8 255; $outp write_string $msg }');
    L.Add('}');
    L.Add('proc probeServiceUid {} {');
    L.Add('    set req [::lingofuse::new_data_handle "LF_TEST_WHOAMI"]');
    L.Add('    try {');
    L.Add('        set res [::lingofuse::call $::CallAppName $req 5000]');
    L.Add('        try {');
    L.Add('            if {[$res size] == 0} { return 0 }');
    L.Add('            $res set_pos 0');
    L.Add('            if {[$res read_u8] != 0} { return 0 }');
    L.Add('            set uid [$res read_uid]; $res read_string');
    L.Add('            return [isValidUid $uid]');
    L.Add('        } finally { catch {$res close} }');
    L.Add('    } on error {msg} { puts stderr "\[INFO\] whoami probe: $msg"; return 0 } finally { $req close }');
    L.Add('}');
    L.Add('proc askServiceCallMe {} {');
    L.Add('    set ::' + N + '_abi_call_test::gDone 0');
    L.Add('    set req [::lingofuse::new_data_handle "LF_TEST_ASK_SERVICE_CALL_ME"]');
    L.Add('    try {');
    L.Add('        $req write_string "LF_TEST_REPORT_SERVICE_IDENTITY"; $req set_pos 0');
    L.Add('        ::lingofuse::notify $::CallAppName $req 0');
    L.Add('        set end [expr {[::lingofuse::now_ms] + 5000}]');
    L.Add('        while {!$::' + N + '_abi_call_test::gDone && [::lingofuse::now_ms] < $end} { $::' + N + '_abi_call_test::gFw pump_once 50 }');
    L.Add('        return [expr {$::' + N + '_abi_call_test::gDone && $::' + N + '_abi_call_test::gHasUid ? 1 : 0}]');
    L.Add('    } on error {msg} { puts stderr "\[INFO\] ask_service_call_me: $msg"; return 0 } finally { $req close }');
    L.Add('}');
    L.Add('proc failExit {app msg} { puts stderr "\[FATAL\] $msg"; if {$app ne ""} { catch {$app close} }; ::lingofuse::shutdown; exit 1 }');
    L.Add('puts "=== ' + U + ' ABI client test (Tcl) ==="');
    L.Add('puts "Endpoint: $CallEndpoint"');
    L.Add('::lingofuse::_load_bridge');
    L.Add('if {![::lingofuse::is_loaded]} {');
    L.Add('    set rt ""');
    L.Add('    if {[info exists ::env(LF_RUNTIME)]} { set rt $::env(LF_RUNTIME) }');
    L.Add('    if {$rt eq ""} { set rt "LingoFuse64.dll" }');
    L.Add('    if {![::lingofuse::load_runtime $rt]} { puts stderr "\[FATAL\] LingoFuse64.dll not found: [::lingofuse::last_error]"; exit 1 }');
    L.Add('}');
    L.Add('::lingofuse::set_quiet 1; ::lingofuse::set_overlap_connection 1; ::lingofuse::set_option Wait_Connection_ReadyOk 0; lfx reset_prepare');
    L.Add('set fw [::lingofuse::new_framework]');
    L.Add('set ::' + N + '_abi_call_test::gFw $fw');
    L.Add('set clientApp [$fw new_app $ClientAppName "client test app"]');
    L.Add('$fw register_call $clientApp "LF_TEST_REPORT_SERVICE_IDENTITY" "report identity" ::cbReportIdentity');
    L.Add('if {[lfx prepare_client $CallEndpoint [$clientApp raw]] < 0} { failExit "" "prepare_client failed" }');
    L.Add('if {![lfx prepare_done]} { failExit "" "prepare_done failed" }');
    L.Add('puts "\[READY\] Client online"');
    L.Add('if {[::lingofuse::wait_for_api $CallAppName "AddInt" 20000]} { puts "\[OK\] service app visible" } else { puts stderr "\[WARN\] service not detected; proceeding anyway" }');
    L.Add('if {[probeServiceUid]} { puts "\[OK\] service reachable (whoami)" } else { puts stderr "\[WARN\] whoami probe failed" }');
    L.Add('if {[askServiceCallMe]} { puts "\[OK\] service callback probe; UID captured" } else { puts stderr "\[WARN\] no service UID; UID tests will be skipped" }');
    L.Add('::lingofuse::sleep_ms 500');
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i]; Api := LowerFirst(Names[i]); Args := '';
      for j := 0 to High(F.Params) do
      begin
        if Args <> '' then Args := Args + ' ';
        Args := Args + SampleArg(F.Params[j].PascalType, j + 1);
      end;
      if F.IsFunction then
      begin
        L.Add('if {[catch {' + CallPkg + '::' + Api + ' ' + Args + '} e]} { reportFail "' + Names[i].Text + '(app)" $e } else { reportPass "' + Names[i].Text + '(app)" }');
        L.Add('set ::' + N + '_abi_call_test::gDone 0; set ::' + N + '_abi_call_test::gAok 0');
        L.Add('set tag [' + CallPkg + '::' + Api + 'Async $fw ' + Args + ' ::asyncCallback]');
        L.Add('waitAsync "' + Names[i].Text + '(app_async)" $tag');
        L.Add('if {$::' + N + '_abi_call_test::gHasUid} { if {[catch {' + CallPkg + '::' + Api + 'Uid $::' + N + '_abi_call_test::gServiceUid ' + Args + '} e]} { reportFail "' + Names[i].Text + '(uid)" $e } else { reportPass "' + Names[i].Text + '(uid)" } } else { reportSkip "' + Names[i].Text + '(uid)" "no service UID" }');
        L.Add('set ::' + N + '_abi_call_test::gDone 0; set ::' + N + '_abi_call_test::gAok 0');
        L.Add('if {$::' + N + '_abi_call_test::gHasUid} { set tag [' + CallPkg + '::' + Api + 'UidAsync $fw $::' + N + '_abi_call_test::gServiceUid ' + Args + ' ::asyncCallback]; waitAsync "' + Names[i].Text + '(uid_async)" $tag } else { reportSkip "' + Names[i].Text + '(uid_async)" "no service UID" }');
        L.Add('if {[catch {' + CallPkg + '::' + Api + 'P2p $CallP2PName ' + Args + '} e]} { reportFail "' + Names[i].Text + '(p2pname)" $e } else { reportPass "' + Names[i].Text + '(p2pname)" }');
        L.Add('set ::' + N + '_abi_call_test::gDone 0; set ::' + N + '_abi_call_test::gAok 0');
        L.Add('set tag [' + CallPkg + '::' + Api + 'P2pAsync $fw $CallP2PName ' + Args + ' ::asyncCallback]');
        L.Add('waitAsync "' + Names[i].Text + '(p2pname_async)" $tag');
      end
      else
      begin
        L.Add('if {[catch {' + CallPkg + '::' + Api + ' ' + Args + '} e]} { reportFail "' + Names[i].Text + '(app)" $e } else { reportPass "' + Names[i].Text + '(app)" }');
        L.Add('if {[catch {' + CallPkg + '::' + Api + 'SeqNotify ' + Args + '} e]} { reportFail "' + Names[i].Text + '(app_seqnotify)" $e } else { reportPass "' + Names[i].Text + '(app_seqnotify)" }');
        L.Add('if {$::' + N + '_abi_call_test::gHasUid} { if {[catch {' + CallPkg + '::' + Api + 'Uid $::' + N + '_abi_call_test::gServiceUid ' + Args + '} e]} { reportFail "' + Names[i].Text + '(uid)" $e } else { reportPass "' + Names[i].Text + '(uid)" } } else { reportSkip "' + Names[i].Text + '(uid)" "no service UID" }');
        L.Add('if {[catch {' + CallPkg + '::' + Api + 'P2p $CallP2PName ' + Args + '} e]} { reportFail "' + Names[i].Text + '(p2pname)" $e } else { reportPass "' + Names[i].Text + '(p2pname)" }');
      end;
    end;
    L.Add('puts "Passed: $::' + N + '_abi_call_test::gPass, Failed: $::' + N + '_abi_call_test::gFail, Skipped: $::' + N + '_abi_call_test::gSkip"');
    L.Add('$clientApp close');
    L.Add('::lingofuse::shutdown');
    L.Add('if {$::' + N + '_abi_call_test::gFail == 0} { puts "\[OK\] Client test complete"; exit 0 } else { puts stderr "\[FAIL\] Client test failed"; exit 1 }');
    Result := L;
  finally Names.Free; end;
end;

function GenerateABITestSetupTcl(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; N: string;
begin
  Result := nil; if Model = nil then Exit; if Model.UnitName.Len = 0 then Exit;
  N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  try
    L.Add('# setup_tcl_tests.ps1 -- generated by LingoFuse pascal_c_to_abi (Tcl)');
    L.Add('$ErrorActionPreference = "Stop"');
    L.Add('$dir = Split-Path -Parent $MyInvocation.MyCommand.Path');
    L.Add('$tclsh = if ($env:LF_TCLSH) { $env:LF_TCLSH } else { "D:\\Temp\\lf\\toolchains\\tcl\\src\\tcl9.1.0\\win\\Release_AMD64_VC1944\\tclsh91.exe" }');
    L.Add('$env:LF_BRIDGE = if ($env:LF_BRIDGE) { $env:LF_BRIDGE } else { "D:\\Temp\\lf\\tcl\\build\\lf_bridge_tcl.dll" }');
    L.Add('$env:LF_RUNTIME = if ($env:LF_RUNTIME) { $env:LF_RUNTIME } else { "X:/LingoFuse/Binary/LingoFuse64.dll" }');
    L.Add('Write-Host "Service: & $tclsh "$dir\\' + N + '_abi_service_test.tcl""');
    L.Add('Write-Host "Client : & $tclsh "$dir\\' + N + '_abi_call_test.tcl""');
    Result := L;
  finally end;
end;

initialization
  RegisterGenerator('tcl', 'xxx_abi_service.tcl', gkService, 'Tcl ABI service implementation', @GenerateABIServiceTclCode);
  RegisterGenerator('tcl', 'xxx_abi_call.tcl', gkCall, 'Tcl ABI call implementation', @GenerateABICallTclCode);
  RegisterGenerator('tcl', 'xxx_abi_service_test.tcl', gkTest, 'Tcl ABI service test script', @GenerateABIServiceTestTclCode);
  RegisterGenerator('tcl', 'xxx_abi_call_test.tcl', gkTest, 'Tcl ABI call test script', @GenerateABICallTestTclCode);
  RegisterGenerator('tcl', 'setup_tcl_tests.ps1', gkScript, 'Tcl ABI test setup script', @GenerateABITestSetupTcl);
end.