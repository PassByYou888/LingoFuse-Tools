unit perl_abi_generator_tool;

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

function GenerateABIServicePerlCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallPerlCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABIServiceTestPerlCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestPerlCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABITestSetupPerl(Model: TPascal_Func_Model): TPascalStringList;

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

function PerlReadFn(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'read_i32'
  else if T.Same('int64') then Result := 'read_i64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'read_u32'
  else if T.Same('word') then Result := 'read_u16'
  else if T.Same('smallint') then Result := 'read_i16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'read_i8'
  else if T.Same('byte') then Result := 'read_u8'
  else if T.Same('uint64') then Result := 'read_u64'
  else if IsFloatABIType(T) then
  begin
    if T.Same('single') then Result := 'read_f32' else Result := 'read_f64';
  end
  else if IsStringABIType(T) then Result := 'read_string'
  else Result := '';
end;

function PerlWriteFn(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'write_i32'
  else if T.Same('int64') then Result := 'write_i64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'write_u32'
  else if T.Same('word') then Result := 'write_u16'
  else if T.Same('smallint') then Result := 'write_i16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'write_i8'
  else if T.Same('byte') then Result := 'write_u8'
  else if T.Same('uint64') then Result := 'write_u64'
  else if IsFloatABIType(T) then
  begin
    if T.Same('single') then Result := 'write_f32' else Result := 'write_f64';
  end
  else if IsStringABIType(T) then Result := 'write_string'
  else Result := '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeSafeParam(const Name: TP_String; Index: integer): TP_String;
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

function LowerFirst(const S: TP_String): TP_String;
begin
  Result := S;
  if Result.Len > 0 then
    if (Result[1] >= 'A') and (Result[1] <= 'Z') then
      Result[1] := Chr(Ord(Result[1]) + 32);
end;

function PerlStrLit(const S: TP_String): TP_String;
var
  i: integer;
  c: TP_Char;
begin
  Result := '"';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if (c = '"') or (c = '\') or (c = '$') or (c = '@') then
    begin
      Result.Append('\');
      Result.Append(c);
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

function DefaultReturnExpr(const T: TP_String): TP_String;
begin
  if IsStringABIType(T) or ABI_Type_Is_LF_Binary_Data(T) then
    Result := '""'
  else if IsFloatABIType(T) then
    Result := '0.0'
  else
    Result := '0';
end;

function ParamCallArgs(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
    Result := Result + ', $' + MakeSafeParam(F.Params[i].Name, i).Text;
end;

function ParamDeclList(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + '$' + MakeSafeParam(F.Params[i].Name, i).Text;
  end;
end;

function ParamNames(const F: TFunctionStructure): string;
var
  i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + '$' + MakeSafeParam(F.Params[i].Name, i).Text;
  end;
end;

procedure EmitPerlWriteParam(Lines: TPascalStringList; const Indent: string;
  const PName: string; const PType: TP_String);
begin
  if ABI_Type_Is_LF_Binary_Data(PType) then
    Lines.Add(Indent + 'write_blob_field($param, $' + PName + ');')
  else
    Lines.Add(Indent + '$param->' + PerlWriteFn(PType).Text + '($' + PName + ');');
end;

procedure EmitPerlReadParam(Lines: TPascalStringList; const Indent: string;
  const PName: string; const PType: TP_String);
begin
  if ABI_Type_Is_LF_Binary_Data(PType) then
    Lines.Add(Indent + 'my $' + PName + ' = read_blob_field($param);')
  else
    Lines.Add(Indent + 'my $' + PName + ' = $param->' + PerlReadFn(PType).Text + '();');
end;

procedure EmitServiceInternalStub(Lines: TPascalStringList; const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  ParamDecl: string;
begin
  ParamDecl := '$uid, $p2p_name';
  for i := 0 to High(F.Params) do
    ParamDecl := ParamDecl + ', $' + MakeSafeParam(F.Params[i].Name, i).Text;
  Lines.Add('sub internal_call_' + ApiName.Text + ' {');
  Lines.Add('  my (' + ParamDecl + ') = @_;');
  for i := 0 to High(F.Params) do
    Lines.Add('  my $unused_' + umlIntToStr(i).Text + ' = $' + MakeSafeParam(F.Params[i].Name, i).Text + ';');
  if F.IsFunction then
    Lines.Add('  return ' + DefaultReturnExpr(F.ReturnType).Text + ';');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitServiceCallback(Lines: TPascalStringList; const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  PName: TP_String;
begin
  if F.IsFunction then
    Lines.Add('sub callback_' + ApiName.Text + ' {')
  else
    Lines.Add('sub callback_' + ApiName.Text + ' {');
  if F.IsFunction then
    Lines.Add('  my ($inp, $outp) = @_;')
  else
    Lines.Add('  my ($inp) = @_;');
  Lines.Add('  my $ok = eval {');
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeParam(F.Params[i].Name, i);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('    my $' + PName.Text + ' = read_blob_field($inp);')
    else
      Lines.Add('    my $' + PName.Text + ' = $inp->' + PerlReadFn(F.Params[i].PascalType).Text + '();');
  end;
  if F.IsFunction then
  begin
    Lines.Add('    my $ret = internal_call_' + ApiName.Text + '($inp->p2p_uid(), $inp->p2p_name()' + ParamCallArgs(F) + ');');
    if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
      Lines.Add('    write_blob_response($outp, $ret);')
    else
    begin
      Lines.Add('    $outp->write_u8(0);');
      Lines.Add('    $outp->' + PerlWriteFn(F.ReturnType).Text + '($ret);');
    end;
  end
  else
    Lines.Add('    internal_call_' + ApiName.Text + '($inp->p2p_uid(), $inp->p2p_name()' + ParamCallArgs(F) + ');');
  Lines.Add('    1;');
  Lines.Add('  };');
  if F.IsFunction then
    Lines.Add('  write_callback_error($outp, $@) unless $ok;');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABIServicePerlCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, AppName, AppDesc, Desc: TP_String;
  i: integer;
  Pkg: string;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  AppName := NormalizedUnit + '_abi';
  AppDesc := 'ABI service for ' + UnitName;
  Pkg := NormalizedUnit.Text + '_abi_service';
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('# Generated by LingoFuse pascal_c_to_abi (Perl). Do not edit by hand.');
    Lines.Add('package ' + Pkg + ';');
    Lines.Add('use strict; use warnings; use utf8;');
    Lines.Add('use LingoFuse;');
    Lines.Add('');
    Lines.Add('our $DefaultAppName = ' + PerlStrLit(AppName) + ';');
    Lines.Add('our $DefaultAppDesc = ' + PerlStrLit(AppDesc) + ';');
    Lines.Add('');
    Lines.Add('sub write_callback_error { my ($outp, $msg) = @_; $outp->write_u8(255); $outp->write_string("$msg"); }');
    Lines.Add('sub read_blob_field { my ($inp) = @_; my $n = $inp->read_i32(); die "invalid blob length" if $n < 0; return "" if $n == 0; my $d = $inp->read_buffer($n); die "blob truncated" if length($d) != $n; return $d; }');
    Lines.Add('sub write_blob_response { my ($outp, $d) = @_; $outp->write_u8(0); $outp->write_i32(length($d)); $outp->write_buffer($d) if length($d) > 0; }');
    Lines.Add('');
    for i := 0 to High(Funcs) do
      EmitServiceInternalStub(Lines, ApiNames[i], Funcs[i]);
    for i := 0 to High(Funcs) do
      EmitServiceCallback(Lines, ApiNames[i], Funcs[i]);
    Lines.Add('sub register_app_apis {');
    Lines.Add('  my ($fw, $app) = @_;');
    for i := 0 to High(Funcs) do
    begin
      Desc := GetFullDescription(Funcs[i].Comment);
      if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
      if Funcs[i].IsFunction then
        Lines.Add('  $fw->register_call($app, ' + PerlStrLit(ApiNames[i]) + ', ' + PerlStrLit(Desc) + ', \&callback_' + ApiNames[i].Text + ');')
      else
        Lines.Add('  $fw->register_notify($app, ' + PerlStrLit(ApiNames[i]) + ', ' + PerlStrLit(Desc) + ', \&callback_' + ApiNames[i].Text + ');');
    end;
    Lines.Add('}');
    Lines.Add('sub register_p2p_apis {');
    Lines.Add('  my ($fw) = @_;');
    for i := 0 to High(Funcs) do
    begin
      Desc := GetFullDescription(Funcs[i].Comment);
      if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
      if Funcs[i].IsFunction then
        Lines.Add('  $fw->register_p2p_call(' + PerlStrLit(ApiNames[i]) + ', ' + PerlStrLit(Desc) + ', \&callback_' + ApiNames[i].Text + ');')
      else
        Lines.Add('  $fw->register_p2p_notify(' + PerlStrLit(ApiNames[i]) + ', ' + PerlStrLit(Desc) + ', \&callback_' + ApiNames[i].Text + ');');
    end;
    Lines.Add('}');
    Lines.Add('sub create_and_register_app { my ($fw) = @_; my $app = $fw->new_app($DefaultAppName, $DefaultAppDesc); register_app_apis($fw, $app); return $app; }');
    Lines.Add('1;');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

procedure EmitPerlSyncFunc(Lines: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode: string);
var
  i: integer;
  PName: TP_String;
  ArgList: string;
begin
  if Mode = 'app' then
    Lines.Add('sub ' + Api + ' {')
  else if Mode = 'uid' then
    Lines.Add('sub ' + Api + '_uid {')
  else
    Lines.Add('sub ' + Api + '_p2p {');
  ArgList := '';
  if Mode = 'uid' then ArgList := '$uid';
  if Mode = 'p2p' then ArgList := '$p2p_name';
  if (ArgList <> '') and (ParamDeclList(F) <> '') then ArgList := ArgList + ', ';
  ArgList := ArgList + ParamDeclList(F);
  Lines.Add('  my (' + ArgList + ') = @_;');
  Lines.Add('  my $param = LingoFuse::new_data_handle(' + PerlStrLit(LowerFirst(Api)) + ');');
  Lines.Add('  my $ret; my $ok = eval {');
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeParam(F.Params[i].Name, i);
    EmitPerlWriteParam(Lines, '    ', PName.Text, F.Params[i].PascalType);
  end;
  Lines.Add('    $param->rewind();');
  if Mode = 'app' then
    Lines.Add('    my $res = LingoFuse::call($ABI_TargetApp, $param, $ABI_TimeoutMs);')
  else if Mode = 'uid' then
    Lines.Add('    my $res = LingoFuse::uid_call($uid, $param, $ABI_TimeoutMs);')
  else
    Lines.Add('    my $res = LingoFuse::p2pname_call($p2p_name, $param, $ABI_TimeoutMs);');
  Lines.Add('    my $e2 = ""; eval { check_response($res, ' + PerlStrLit(LowerFirst(Api)) + ');');
  if F.IsFunction then
  begin
    if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
      Lines.Add('      $ret = read_blob_field($res);')
    else
      Lines.Add('      $ret = $res->' + PerlReadFn(F.ReturnType).Text + '();');
  end;
  Lines.Add('      1; } or $e2 = $@;');
  Lines.Add('    $res->close() if defined($res) && !$res->is_nil();');
  Lines.Add('    die $e2 if $e2 ne "";');
  Lines.Add('    1;');
  Lines.Add('  };');
  Lines.Add('  my $err = $@; $param->close(); die $err unless $ok;');
  if F.IsFunction then
    Lines.Add('  return $ret;');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitPerlAsyncFunc(Lines: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode: string);
var
  i: integer;
  PName: TP_String;
  ArgList, SendCall: string;
begin
  if Mode = 'app' then
  begin
    Lines.Add('sub ' + Api + '_async {');
    ArgList := '$fw, ' + ParamDeclList(F) + ', $on_result';
    SendCall := '$fw->send_async($ABI_TargetApp, $param, $tag, sub {';
  end
  else if Mode = 'uid' then
  begin
    Lines.Add('sub ' + Api + '_uid_async {');
    ArgList := '$fw, $uid, ' + ParamDeclList(F) + ', $on_result';
    SendCall := '$fw->send_uid_async($uid, $param, $tag, sub {';
  end
  else
  begin
    Lines.Add('sub ' + Api + '_p2p_async {');
    ArgList := '$fw, $p2p_name, ' + ParamDeclList(F) + ', $on_result';
    SendCall := '$fw->send_p2pname_async($p2p_name, $param, $tag, sub {';
  end;
  Lines.Add('  my (' + ArgList + ') = @_;');
  Lines.Add('  my $param = LingoFuse::new_data_handle(' + PerlStrLit(LowerFirst(Api)) + ');');
  Lines.Add('  my $wok = eval {');
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeParam(F.Params[i].Name, i);
    EmitPerlWriteParam(Lines, '    ', PName.Text, F.Params[i].PascalType);
  end;
  Lines.Add('    $param->rewind(); 1;');
  Lines.Add('  };');
  Lines.Add('  if (!$wok) { my $e = $@; $param->close(); $on_result->(0, ' + DefaultReturnExpr(F.ReturnType).Text + ', "$e") if $on_result; return undef; }');
  Lines.Add('  my $tag = alloc_tag();');
  Lines.Add('  my $accepted = ' + SendCall);
  Lines.Add('    my ($t, $res) = @_;');
  Lines.Add('    my ($ok2, $val, $err2) = (0, ' + DefaultReturnExpr(F.ReturnType).Text + ', "");');
  Lines.Add('    eval { check_response($res, ' + PerlStrLit(LowerFirst(Api)) + ');');
  if F.IsFunction then
  begin
    if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
      Lines.Add('      $val = read_blob_field($res);')
    else
      Lines.Add('      $val = $res->' + PerlReadFn(F.ReturnType).Text + '();');
  end;
  Lines.Add('      $ok2 = 1; 1; } or $err2 = $@;');
  Lines.Add('    $res->close() if defined($res) && !$res->is_nil();');
  Lines.Add('    if ($on_result) { $ok2 ? $on_result->(1, $val, "") : $on_result->(0, ' + DefaultReturnExpr(F.ReturnType).Text + ', "$err2"); }');
  Lines.Add('  });');
  Lines.Add('  $param->close();');
  Lines.Add('  return $accepted ? $tag : undef;');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitPerlNotifyFunc(Lines: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode: string);
var
  i: integer;
  PName: TP_String;
  ArgList, SendCall: string;
begin
  if Mode = 'app' then
  begin
    Lines.Add('sub ' + Api + ' {')
  end
  else if Mode = 'seq' then
    Lines.Add('sub ' + Api + '_seqnotify {')
  else if Mode = 'uid' then
    Lines.Add('sub ' + Api + '_uid {')
  else
    Lines.Add('sub ' + Api + '_p2p {');
  ArgList := '';
  if Mode = 'uid' then ArgList := '$uid';
  if Mode = 'p2p' then ArgList := '$p2p_name';
  if (ArgList <> '') and (ParamDeclList(F) <> '') then ArgList := ArgList + ', ';
  ArgList := ArgList + ParamDeclList(F);
  Lines.Add('  my (' + ArgList + ') = @_;');
  Lines.Add('  my $param = LingoFuse::new_data_handle(' + PerlStrLit(LowerFirst(Api)) + ');');
  Lines.Add('  my $ok = eval {');
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeParam(F.Params[i].Name, i);
    EmitPerlWriteParam(Lines, '    ', PName.Text, F.Params[i].PascalType);
  end;
  if Mode = 'app' then SendCall := 'LingoFuse::notify($ABI_TargetApp, $param);'
  else if Mode = 'seq' then SendCall := 'LingoFuse::sequenced_notify($ABI_TargetApp, $param);'
  else if Mode = 'uid' then SendCall := 'LingoFuse::uid_notify($uid, $param);'
  else SendCall := 'LingoFuse::p2pname_notify($p2p_name, $param);';
  Lines.Add('    ' + SendCall + ' 1;');
  Lines.Add('  };');
  Lines.Add('  my $err = $@; $param->close(); die $err unless $ok;');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABICallPerlCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, Pkg: TP_String;
  i: integer;
  Api: string;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  Pkg := NormalizedUnit.Text + '_abi_call';
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('# Generated by LingoFuse pascal_c_to_abi (Perl). Do not edit by hand.');
    Lines.Add('package ' + Pkg + ';');
    Lines.Add('use strict; use warnings; use utf8;');
    Lines.Add('use LingoFuse;');
    Lines.Add('');
    Lines.Add('our $ABI_TargetApp = ' + PerlStrLit(NormalizedUnit + '_abi') + ';');
    Lines.Add('our $ABI_TimeoutMs = 5000;');
    Lines.Add('my $next_tag = 1;');
    Lines.Add('sub alloc_tag { my $t = $next_tag; $next_tag++; return $t; }');
    Lines.Add('sub write_blob_field { my ($param, $d) = @_; $param->write_i32(length($d)); $param->write_buffer($d) if length($d) > 0; }');
    Lines.Add('sub read_blob_field { my ($h) = @_; my $n = $h->read_i32(); die "invalid blob length" if $n < 0; return "" if $n == 0; my $d = $h->read_buffer($n); die "blob truncated" if length($d) != $n; return $d; }');
    Lines.Add('sub check_response { my ($res, $api) = @_; die "ABI call [$api] returned nil handle" if !defined($res) || $res->is_nil(); die "ABI call [$api] returned empty (timeout or target not found)" if $res->size() == 0; $res->rewind(); my $st = $res->read_u8(); if ($st != 0) { my $msg = $res->read_string(); die "ABI call [$api] failed: $msg"; } }');
    Lines.Add('');
    for i := 0 to High(Funcs) do
    begin
      Api := LowerFirst(ApiNames[i]).Text;
      if Funcs[i].IsFunction then
      begin
        EmitPerlSyncFunc(Lines, Api, Funcs[i], 'app');
        EmitPerlSyncFunc(Lines, Api, Funcs[i], 'uid');
        EmitPerlSyncFunc(Lines, Api, Funcs[i], 'p2p');
        EmitPerlAsyncFunc(Lines, Api, Funcs[i], 'app');
        EmitPerlAsyncFunc(Lines, Api, Funcs[i], 'uid');
        EmitPerlAsyncFunc(Lines, Api, Funcs[i], 'p2p');
      end
      else
      begin
        EmitPerlNotifyFunc(Lines, Api, Funcs[i], 'app');
        EmitPerlNotifyFunc(Lines, Api, Funcs[i], 'seq');
        EmitPerlNotifyFunc(Lines, Api, Funcs[i], 'uid');
        EmitPerlNotifyFunc(Lines, Api, Funcs[i], 'p2p');
      end;
    end;
    Lines.Add('1;');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

function GenerateABIServiceTestPerlCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, AppName, P2PName, Pkg: TP_String;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName).Text;
  AppName := NormalizedUnit + '_abi';
  P2PName := NormalizedUnit + '_service_test_p2p';
  Pkg := NormalizedUnit + '_abi_service';
  Lines := TPascalStringList.Create;
  try
    Lines.Add('# Generated by LingoFuse pascal_c_to_abi (Perl). Do not edit by hand.');
    Lines.Add('use strict; use warnings; use utf8;');
    Lines.Add('use FindBin qw($Bin);');
    Lines.Add('use lib $Bin;');
    Lines.Add('use LingoFuse;');
    Lines.Add('require "$Bin/' + Pkg + '.pl";');
    Lines.Add('');
    Lines.Add('my $ServiceEndpoint = "ipc:' + AppName + '";');
    Lines.Add('my $ServiceAppName = "' + AppName + '";');
    Lines.Add('my $ServiceP2PName = "' + P2PName + '";');
    Lines.Add('my $g_fw;');
    Lines.Add('');
    Lines.Add('sub cb_whoami { my ($inp, $outp) = @_; my $ok = eval { my $uid = $inp->p2p_uid(); $outp->write_u8(0); $outp->write_uid($uid); $outp->write_string($inp->p2p_name()); 1; }; unless ($ok) { $outp->write_u8(255); $outp->write_string("$@"); } }');
    Lines.Add('sub cb_ask_call_me { my ($inp) = @_; my $ok = eval { my $uid = $inp->p2p_uid(); $inp->read_string(); my $req = LingoFuse::new_data_handle("LF_TEST_REPORT_SERVICE_IDENTITY"); $req->write_string("service initiates call"); $req->rewind(); $g_fw->send_uid_async($uid, $req, 900001, sub { my ($tag, $res) = @_; $res->close() if defined($res) && !$res->is_nil(); }); $req->close(); 1; }; unless ($ok) { print STDERR "[SERVICE] ask_call_me: $@\n"; } }');
    Lines.Add('sub cb_report_identity { my ($inp, $outp) = @_; $outp->write_u8(0); $outp->write_string("identity received"); }');
    Lines.Add('');
    Lines.Add('sub fail_exit { my ($app, $msg) = @_; print STDERR "[FATAL] $msg\n"; $app->close() if defined($app); LingoFuse::shutdown(); exit(1); }');
    Lines.Add('binmode(STDOUT, ":encoding(UTF-8)"); binmode(STDERR, ":encoding(UTF-8)");');
    Lines.Add('print "=== ' + UnitName.Text + ' ABI service test (Perl) ===\n";');
    Lines.Add('if (!LingoFuse::is_loaded()) { my $rt = $ENV{LF_RUNTIME}; $rt = "LingoFuse64.dll" if !defined($rt) || $rt eq ""; if (!LingoFuse::load_runtime($rt)) { print STDERR "[FATAL] LingoFuse64.dll not found: " . LingoFuse::last_error() . "\n"; exit(1); } }');
    Lines.Add('LingoFuse::set_quiet(1); LingoFuse::set_overlap_connection(1); LingoFuse::set_wait_connection_ready_ok(0); LingoFuse::reset_prepare();');
    Lines.Add('exit(1) if LingoFuse::prepare_service($ServiceEndpoint, $ServiceEndpoint) < 0;');
    Lines.Add('$g_fw = LingoFuse::new_framework();');
    Lines.Add('my $app = ' + Pkg + '::create_and_register_app($g_fw);');
    Lines.Add('fail_exit(undef, "create_and_register_app failed") if !defined($app);');
    Lines.Add('$g_fw->register_call($app, "LF_TEST_WHOAMI", "service-side whoami helper", \&cb_whoami);');
    Lines.Add('$g_fw->register_notify($app, "LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", \&cb_ask_call_me);');
    Lines.Add('$g_fw->register_call($app, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", \&cb_report_identity);');
    Lines.Add('LingoFuse::set_p2p_name($ServiceP2PName);');
    Lines.Add(Pkg + '::register_p2p_apis($g_fw);');
    Lines.Add('$g_fw->register_p2p_call("LF_TEST_WHOAMI", "service-side whoami helper", \&cb_whoami);');
    Lines.Add('$g_fw->register_p2p_notify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", \&cb_ask_call_me);');
    Lines.Add('fail_exit($app, "prepare_client failed") if LingoFuse::prepare_client($ServiceEndpoint, $app) < 0;');
    Lines.Add('fail_exit($app, "prepare_done failed") if !LingoFuse::prepare_done();');
    Lines.Add('print "[OK] Service ready on $ServiceEndpoint\n";');
    Lines.Add('my $run_sec = $ENV{LF_TEST_SECONDS};');
    Lines.Add('if (defined($run_sec) && $run_sec =~ /^[0-9]+$/) { my $end_at = LingoFuse::now_ms() + $run_sec * 1000; while (LingoFuse::now_ms() < $end_at) { $g_fw->pump_once(50); } } else { print "[OK] Press Enter to shut down\n"; <STDIN>; }');
    Lines.Add('$app->close(); LingoFuse::shutdown(); print "[OK] Shutdown complete\n";');
    Result := Lines;
  finally
  end;
end;

procedure EmitCallTestFunction(Lines: TPascalStringList; const Api: string; const F: TFunctionStructure);
var
  i: integer;
  PName: TP_String;
  Args, LitArgs, DefVal: string;
begin
  { generate a per-function Perl closure test block helper via inline code; written by caller using helper functions }
  { This helper intentionally left unused; call test emits generic code using the call module. }
end;

function GenerateABICallTestPerlCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, AppName, P2PName, Pkg, Api, CallPkg: TP_String;
  i, j: integer;
  F: TFunctionStructure;
  PName, TestVal, DefVal: TP_String;
  ArgsDecl, CallArgs, PumpVars: string;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName).Text;
  AppName := NormalizedUnit + '_abi';
  P2PName := NormalizedUnit + '_service_test_p2p';
  CallPkg := NormalizedUnit + '_abi_call';
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('# Generated by LingoFuse pascal_c_to_abi (Perl). Do not edit by hand.');
    Lines.Add('use strict; use warnings; use utf8;');
    Lines.Add('use FindBin qw($Bin);');
    Lines.Add('use lib $Bin;');
    Lines.Add('use LingoFuse;');
    Lines.Add('require "$Bin/' + CallPkg + '.pl";');
    Lines.Add('');
    Lines.Add('my $CallEndpoint = "ipc:' + AppName + '";');
    Lines.Add('my $CallAppName = "' + AppName + '";');
    Lines.Add('my $CallP2PName = "' + P2PName + '";');
    Lines.Add('my $ClientAppName = "LF_TEST_CLIENT_SELF";');
    Lines.Add('my ($g_pass, $g_fail, $g_skip) = (0, 0, 0);');
    Lines.Add('my ($g_has_uid, $g_report_done, $g_report_uid_valid) = (0, 0, 0);');
    Lines.Add('my $g_service_uid = "\0" x 32; my $g_report_uid = "\0" x 32; my $g_fw;');
    Lines.Add('sub report_pass { $g_pass++; print "[PASS] $_[0]\n"; }');
    Lines.Add('sub report_fail { $g_fail++; print STDERR "[FAIL] $_[0] -- $_[1]\n"; }');
    Lines.Add('sub report_skip { $g_skip++; print "[SKIP] $_[0] -- $_[1]\n"; }');
    Lines.Add('sub is_valid_uid { my ($u) = @_; return 0 if !defined($u) || length($u) < 32; for my $b (split //, substr($u, 0, 32)) { return 1 if ord($b) != 0; } return 0; }');
    Lines.Add('sub cb_report_identity { my ($inp, $outp) = @_; my $ok = eval { my $u = $inp->p2p_uid(); if (is_valid_uid($u)) { $g_report_uid = $u; $g_report_uid_valid = 1; } $outp->write_u8(0); $outp->write_string("identity received"); $g_report_done = 1; 1; }; unless ($ok) { $outp->write_u8(255); $outp->write_string("$@"); } }');
    Lines.Add('sub probe_service_uid { my $req = LingoFuse::new_data_handle("LF_TEST_WHOAMI"); my $ok = 0; eval { my $res = LingoFuse::call($CallAppName, $req, 5000); if (defined($res) && !$res->is_nil() && $res->size() > 0) { $res->rewind(); if ($res->read_u8() == 0) { my $u = $res->read_uid(); $res->read_string(); $ok = 1 if is_valid_uid($u); } } $res->close() if defined($res) && !$res->is_nil(); 1; }; $req->close(); return $ok; }');
    Lines.Add('sub ask_service_call_me { $g_report_done = 0; $g_report_uid_valid = 0; my $req = LingoFuse::new_data_handle("LF_TEST_ASK_SERVICE_CALL_ME"); my $sent = eval { $req->write_string("LF_TEST_REPORT_SERVICE_IDENTITY"); $req->rewind(); LingoFuse::notify($CallAppName, $req); 1; }; $req->close(); return 0 unless $sent; my $end_at = LingoFuse::now_ms() + 5000; while (!$g_report_done && LingoFuse::now_ms() < $end_at) { $g_fw->pump_once(50); } if ($g_report_done && $g_report_uid_valid) { $g_service_uid = $g_report_uid; $g_has_uid = 1; return 1; } return 0; }');
    Lines.Add('sub fail_exit { my ($app, $msg) = @_; print STDERR "[FATAL] $msg\n"; $app->close() if defined($app); LingoFuse::shutdown(); exit(1); }');
    Lines.Add('binmode(STDOUT, ":encoding(UTF-8)"); binmode(STDERR, ":encoding(UTF-8)");');
    Lines.Add('print "=== ' + UnitName.Text + ' ABI client test (Perl) ===\n";');
    Lines.Add('print "Endpoint: $CallEndpoint\nAppName : $CallAppName\nP2PName : $CallP2PName\n";');
    Lines.Add('if (!LingoFuse::is_loaded()) { my $rt = $ENV{LF_RUNTIME}; $rt = "LingoFuse64.dll" if !defined($rt) || $rt eq ""; if (!LingoFuse::load_runtime($rt)) { print STDERR "[FATAL] LingoFuse64.dll not found: " . LingoFuse::last_error() . "\n"; exit(1); } }');
    Lines.Add('LingoFuse::set_quiet(1); LingoFuse::set_overlap_connection(1); LingoFuse::set_wait_connection_ready_ok(0); LingoFuse::reset_prepare();');
    Lines.Add('$g_fw = LingoFuse::new_framework(); my $clientApp = $g_fw->new_app($ClientAppName, "client test app");');
    Lines.Add('$g_fw->register_call($clientApp, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", \&cb_report_identity);');
    Lines.Add('fail_exit(undef, "prepare_client failed") if LingoFuse::prepare_client($CallEndpoint, $clientApp) < 0;');
    Lines.Add('fail_exit(undef, "prepare_done failed") if !LingoFuse::prepare_done();');
    Lines.Add('print "[READY] Client online\n";');
    Lines.Add('if (LingoFuse::wait_for_api($CallAppName, "AddInt", 20000)) { print "[OK] service app visible\n"; } else { print STDERR "[WARN] service not detected; proceeding anyway\n"; }');
    Lines.Add('if (probe_service_uid()) { print "[OK] service reachable (whoami)\n"; } else { print STDERR "[WARN] whoami probe failed\n"; }');
    Lines.Add('if (ask_service_call_me()) { print "[OK] service callback probe; UID captured\n"; } else { print STDERR "[WARN] no service UID; UID tests will be skipped\n"; }');
    Lines.Add('LingoFuse::sleep_ms(500);');
    Lines.Add('');
    { per-function tests }
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      Api := LowerFirst(ApiNames[i]).Text;
      { build argument defaults per param }
      ArgsDecl := '';
      CallArgs := '';
      DefVal := DefaultReturnExpr(F.ReturnType).Text;
      { choose sample args based on type }
      { p1: numbers -> 3 etc; string -> "hello"; for simplicity use per-type literals }
      CallArgs := '';
      for j := 0 to High(F.Params) do
      begin
        PName := MakeSafeParam(F.Params[j].Name, j);
        if ABI_Type_Is_LF_Binary_Data(F.Params[j].PascalType) then
        begin { blob literal: "ABC" } CallArgs := CallArgs + 'my $' + PName.Text + ' = "ABC"; '
        end
        else if IsStringABIType(F.Params[j].PascalType) then
          CallArgs := CallArgs + 'my $' + PName.Text + ' = "hello"; '
        else if IsFloatABIType(F.Params[j].PascalType) then
          CallArgs := CallArgs + 'my $' + PName.Text + ' = ' + umlIntToStr(j + 1).Text + '.5; '
        else
          CallArgs := CallArgs + 'my $' + PName.Text + ' = ' + umlIntToStr(j + 1).Text + '; ';
      end;
      { declare at outer scope for test blocks }
      if F.IsFunction then
      begin
        Lines.Add('{');
        Lines.Add('  ' + CallArgs);
        { args passed to call module }
        ArgsDecl := '';
        for j := 0 to High(F.Params) do
        begin
          if ArgsDecl <> '' then ArgsDecl := ArgsDecl + ', ';
          ArgsDecl := ArgsDecl + '$' + MakeSafeParam(F.Params[j].Name, j).Text;
        end;
        if ArgsDecl <> '' then ArgsDecl := ', ' + ArgsDecl;
        Lines.Add('  { my $ok = eval { my $v = ' + CallPkg + '::' + Api + '(' + Copy(ArgsDecl, 3, Length(ArgsDecl) - 2) + '); 1; }; $ok ? report_pass("' + ApiNames[i].Text + '(app)") : report_fail("' + ApiNames[i].Text + '(app)", "$@"); }');
        Lines.Add('  { my ($done, $aok, $amsg) = (0, 0, ""); my $tag = eval { ' + CallPkg + '::' + Api + '_async($g_fw' + ArgsDecl + ', sub { my ($o, $v, $e) = @_; $done = 1; $aok = $o; $amsg = $e; }); }; if (!defined($tag)) { report_fail("' + ApiNames[i].Text + '(app_async)", "dispatch rejected"); } else { my $end_at = LingoFuse::now_ms() + 5000; while (!$done && LingoFuse::now_ms() < $end_at) { $g_fw->pump_once(20); } $done ? ($aok ? report_pass("' + ApiNames[i].Text + '(app_async)") : report_fail("' + ApiNames[i].Text + '(app_async)", $amsg)) : report_fail("' + ApiNames[i].Text + '(app_async)", "timeout"); } }');
        Lines.Add('  if ($g_has_uid) { my $ok = eval { my $v = ' + CallPkg + '::' + Api + '_uid($g_service_uid' + ArgsDecl + '); 1; }; $ok ? report_pass("' + ApiNames[i].Text + '(uid)") : report_fail("' + ApiNames[i].Text + '(uid)", "$@"); } else { report_skip("' + ApiNames[i].Text + '(uid)", "no service UID"); }');
        Lines.Add('  if ($g_has_uid) { my ($done, $aok, $amsg) = (0, 0, ""); my $tag = eval { ' + CallPkg + '::' + Api + '_uid_async($g_fw, $g_service_uid' + ArgsDecl + ', sub { my ($o, $v, $e) = @_; $done = 1; $aok = $o; $amsg = $e; }); }; if (!defined($tag)) { report_fail("' + ApiNames[i].Text + '(uid_async)", "dispatch rejected"); } else { my $end_at = LingoFuse::now_ms() + 5000; while (!$done && LingoFuse::now_ms() < $end_at) { $g_fw->pump_once(20); } $done ? ($aok ? report_pass("' + ApiNames[i].Text + '(uid_async)") : report_fail("' + ApiNames[i].Text + '(uid_async)", $amsg)) : report_fail("' + ApiNames[i].Text + '(uid_async)", "timeout"); } } else { report_skip("' + ApiNames[i].Text + '(uid_async)", "no service UID"); }');
        Lines.Add('  { my $ok = eval { my $v = ' + CallPkg + '::' + Api + '_p2p($CallP2PName' + ArgsDecl + '); 1; }; $ok ? report_pass("' + ApiNames[i].Text + '(p2pname)") : report_fail("' + ApiNames[i].Text + '(p2pname)", "$@"); }');
        Lines.Add('  { my ($done, $aok, $amsg) = (0, 0, ""); my $tag = eval { ' + CallPkg + '::' + Api + '_p2p_async($g_fw, $CallP2PName' + ArgsDecl + ', sub { my ($o, $v, $e) = @_; $done = 1; $aok = $o; $amsg = $e; }); }; if (!defined($tag)) { report_fail("' + ApiNames[i].Text + '(p2pname_async)", "dispatch rejected"); } else { my $end_at = LingoFuse::now_ms() + 5000; while (!$done && LingoFuse::now_ms() < $end_at) { $g_fw->pump_once(20); } $done ? ($aok ? report_pass("' + ApiNames[i].Text + '(p2pname_async)") : report_fail("' + ApiNames[i].Text + '(p2pname_async)", $amsg)) : report_fail("' + ApiNames[i].Text + '(p2pname_async)", "timeout"); } }');
        Lines.Add('}');
      end
      else
      begin
        Lines.Add('{');
        Lines.Add('  ' + CallArgs);
        ArgsDecl := '';
        for j := 0 to High(F.Params) do
        begin
          if ArgsDecl <> '' then ArgsDecl := ArgsDecl + ', ';
          ArgsDecl := ArgsDecl + '$' + MakeSafeParam(F.Params[j].Name, j).Text;
        end;
        if ArgsDecl <> '' then ArgsDecl := ', ' + ArgsDecl;
        Lines.Add('  { my $ok = eval { ' + CallPkg + '::' + Api + '(' + Copy(ArgsDecl, 3, Length(ArgsDecl) - 2) + '); 1; }; $ok ? report_pass("' + ApiNames[i].Text + '(app)") : report_fail("' + ApiNames[i].Text + '(app)", "$@"); }');
        Lines.Add('  { my $ok = eval { ' + CallPkg + '::' + Api + '_seqnotify(' + Copy(ArgsDecl, 3, Length(ArgsDecl) - 2) + '); 1; }; $ok ? report_pass("' + ApiNames[i].Text + '(app_seqnotify)") : report_fail("' + ApiNames[i].Text + '(app_seqnotify)", "$@"); }');
        Lines.Add('  if ($g_has_uid) { my $ok = eval { ' + CallPkg + '::' + Api + '_uid($g_service_uid' + ArgsDecl + '); 1; }; $ok ? report_pass("' + ApiNames[i].Text + '(uid)") : report_fail("' + ApiNames[i].Text + '(uid)", "$@"); } else { report_skip("' + ApiNames[i].Text + '(uid)", "no service UID"); }');
        Lines.Add('  { my $ok = eval { ' + CallPkg + '::' + Api + '_p2p($CallP2PName' + ArgsDecl + '); 1; }; $ok ? report_pass("' + ApiNames[i].Text + '(p2pname)") : report_fail("' + ApiNames[i].Text + '(p2pname)", "$@"); }');
        Lines.Add('}');
      end;
    end;
    Lines.Add('print "Passed: $g_pass, Failed: $g_fail, Skipped: $g_skip\n";');
    Lines.Add('$clientApp->close(); LingoFuse::shutdown();');
    Lines.Add('if ($g_fail == 0) { print "[OK] Client test complete\n"; exit(0); } else { print STDERR "[FAIL] Client test failed\n"; exit(1); }');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

function GenerateABITestSetupPerl(Model: TPascal_Func_Model): TPascalStringList;
var
  Lines: TPascalStringList;
  NormalizedUnit: string;
begin
  Result := nil;
  if Model = nil then Exit;
  if Model.UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(Model.UnitName).Text;
  Lines := TPascalStringList.Create;
  try
    Lines.Add('# setup_perl_tests.ps1 -- generated by LingoFuse pascal_c_to_abi (Perl)');
    Lines.Add('$ErrorActionPreference = "Stop"');
    Lines.Add('$dir = Split-Path -Parent $MyInvocation.MyCommand.Path');
    Lines.Add('$perl = if ($env:LF_PERL) { $env:LF_PERL } else { "D:\\Temp\\lf\\toolchains\\perl\\perl\\bin\\perl.exe" }');
    Lines.Add('$env:LF_BRIDGE = if ($env:LF_BRIDGE) { $env:LF_BRIDGE } else { "D:\\Temp\\lf\\perl\\build\\lf_bridge.dll" }');
    Lines.Add('$env:LF_RUNTIME = if ($env:LF_RUNTIME) { $env:LF_RUNTIME } else { "X:/LingoFuse/Binary/LingoFuse64.dll" }');
    Lines.Add('$env:PATH = "X:\\LingoFuse\\Binary;D:\\Temp\\lf\\perl\\build;" + $env:PATH');
    Lines.Add('Write-Host "Perl: $perl"; Write-Host "Bridge: $($env:LF_BRIDGE)"; Write-Host "Runtime: $($env:LF_RUNTIME)"');
    Lines.Add('Write-Host "Service: $perl "$dir\\' + NormalizedUnit + '_abi_service_test.pl""');
    Lines.Add('Write-Host "Client : $perl "$dir\\' + NormalizedUnit + '_abi_call_test.pl""');
    Result := Lines;
  finally
  end;
end;

initialization
  RegisterGenerator('perl', 'xxx_abi_service.pl', gkService, 'Perl ABI service implementation', @GenerateABIServicePerlCode);
  RegisterGenerator('perl', 'xxx_abi_call.pl', gkCall, 'Perl ABI call implementation', @GenerateABICallPerlCode);
  RegisterGenerator('perl', 'xxx_abi_service_test.pl', gkTest, 'Perl ABI service test script', @GenerateABIServiceTestPerlCode);
  RegisterGenerator('perl', 'xxx_abi_call_test.pl', gkTest, 'Perl ABI call test script', @GenerateABICallTestPerlCode);
  RegisterGenerator('perl', 'setup_perl_tests.ps1', gkScript, 'Perl ABI test setup script', @GenerateABITestSetupPerl);
end.