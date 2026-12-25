unit fsharp_abi_generator_tool;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

interface

uses
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Status, Z.UnicodeMixedLib,
  Z.ListEngine, Z.Pascal_Func_Model, Z.Parsing, code_decl_to_abi_registry;

function GenerateABIServiceFSharpCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallFSharpCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABIServiceTestFSharpCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestFSharpCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABITestSetupFSharp(Model: TPascal_Func_Model): TPascalStringList;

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

function IsSupportedType(const T: TP_String): boolean;
begin
  Result := T.Same('integer') or T.Same('longint') or T.Same('int64') or
    T.Same('cardinal') or T.Same('dword') or T.Same('longword') or T.Same('word') or
    T.Same('smallint') or T.Same('shortint') or T.Same('int8') or T.Same('byte') or
    T.Same('uint64') or T.Same('double') or T.Same('extended') or T.Same('real') or
    T.Same('single') or IsStringType(T) or IsBlobType(T);
end;

function IsFloatType(const T: TP_String): boolean;
begin
  Result := T.Same('double') or T.Same('extended') or T.Same('real') or T.Same('single');
end;

function FsType(const T: TP_String): string;
begin
  if T.Same('int64') then Result := 'int64'
  else if T.Same('uint64') then Result := 'uint64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'uint32'
  else if T.Same('word') then Result := 'uint16'
  else if T.Same('smallint') then Result := 'int16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'sbyte'
  else if T.Same('byte') then Result := 'byte'
  else if IsFloatType(T) then begin if T.Same('single') then Result := 'float32' else Result := 'double'; end
  else if IsStringType(T) then Result := 'string'
  else if IsBlobType(T) then Result := 'byte[]'
  else Result := 'int32';
end;

function FsCap(const T: TP_String): TP_String;
begin
  if T.Same('int64') then Result := 'I64'
  else if T.Same('uint64') then Result := 'U64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'U32'
  else if T.Same('word') then Result := 'U16'
  else if T.Same('smallint') then Result := 'I16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'I8'
  else if T.Same('byte') then Result := 'U8'
  else if IsFloatType(T) then begin if T.Same('single') then Result := 'F32' else Result := 'F64'; end
  else if IsStringType(T) then Result := 'String'
  else Result := 'I32';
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

function FsLit(const S: TP_String): string;
var i: integer; c: TP_Char; q: string;
begin
  Result := '"';
  for i := 1 to S.Len do
  begin
    c := S[i]; q := c;
    if (c = '"') or (c = '\') then Result := Result + '\' + q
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
  else if IsBlobType(T) then Result := '[||]'
  else if T.Same('single') then Result := '0.0f'
  else if IsFloatType(T) then Result := '0.0'
  else if T.Same('int64') then Result := '0L'
  else if T.Same('uint64') then Result := '0UL'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := '0u'
  else if T.Same('word') then Result := '0us'
  else if T.Same('smallint') then Result := '0s'
  else if T.Same('shortint') or T.Same('int8') then Result := '0y'
  else if T.Same('byte') then Result := '0uy'
  else Result := '0';
end;

function TypedParams(const F: TFunctionStructure): string;
var i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    Result := Result + ' (' + MakeParam(F.Params[i].Name, i).Text + ': ' + FsType(F.Params[i].PascalType) + ')';
  end;
end;

function PlainParams(const F: TFunctionStructure): string;
var i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do Result := Result + ' ' + MakeParam(F.Params[i].Name, i).Text;
end;

function SampleArg(const T: TP_String; Idx: integer): string;
begin
  if IsStringType(T) then Result := '"hello"'
  else if IsBlobType(T) then Result := '[|1uy; 2uy; 3uy|]'
  else if T.Same('single') then Result := umlIntToStr(Idx).Text + '.5f'
  else if IsFloatType(T) then Result := umlIntToStr(Idx).Text + '.5'
  else if T.Same('int64') then Result := umlIntToStr(Idx).Text + 'L'
  else if T.Same('uint64') then Result := umlIntToStr(Idx).Text + 'UL'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := umlIntToStr(Idx).Text + 'u'
  else if T.Same('word') then Result := umlIntToStr(Idx).Text + 'us'
  else if T.Same('smallint') then Result := umlIntToStr(Idx).Text + 's'
  else if T.Same('shortint') or T.Same('int8') then Result := umlIntToStr(Idx).Text + 'y'
  else if T.Same('byte') then Result := umlIntToStr(Idx).Text + 'uy'
  else Result := umlIntToStr(Idx).Text;
end;

procedure EmitReads(Lines: TPascalStringList; const F: TFunctionStructure; const Inp: string);
var i: integer; P: TP_String;
begin
  for i := 0 to High(F.Params) do
  begin
    P := MakeParam(F.Params[i].Name, i);
    if IsBlobType(F.Params[i].PascalType) then
      Lines.Add('        let ' + P.Text + ' = readBlobField ' + Inp)
    else
      Lines.Add('        let ' + P.Text + ' = ' + Inp + '.Read' + FsCap(F.Params[i].PascalType).Text + '()');
  end;
end;

procedure EmitWrites(Lines: TPascalStringList; const F: TFunctionStructure; const H, Indent: string);
var i: integer; P: TP_String;
begin
  for i := 0 to High(F.Params) do
  begin
    P := MakeParam(F.Params[i].Name, i);
    if IsBlobType(F.Params[i].PascalType) then
      Lines.Add(Indent + H + '.WriteI32(' + P.Text + '.Length) |> ignore' )
    else
      Lines.Add(Indent + H + '.Write' + FsCap(F.Params[i].PascalType).Text + '(' + P.Text + ') |> ignore');
    if IsBlobType(F.Params[i].PascalType) then
      Lines.Add(Indent + 'if ' + P.Text + '.Length > 0 then ' + H + '.WriteBuffer(' + P.Text + ') |> ignore');
  end;
end;

function GenerateABIServiceFSharpCode(Model: TPascal_Func_Model): TPascalStringList;
var Funcs: TArryFunctionStructure; Names: TPascalStringList; L: TPascalStringList;
  UnitName, Norm: TP_String; AppName, AppDesc, Desc, R: string; i: integer; F: TFunctionStructure;
begin
  Result := nil; if Model = nil then Exit; UnitName := Model.UnitName; if UnitName.Len = 0 then Exit;
  Norm := MakeApiName(UnitName);
  AppName := Norm.Text + '_abi'; AppDesc := 'ABI service for ' + UnitName.Text;
  Funcs := CollectFuncs(Model); Names := UniqueNames(Funcs); L := TPascalStringList.Create;
  try
    L.Add('// Generated by LingoFuse pascal_c_to_abi (F#). Do not edit by hand.');
    L.Add('module ' + Norm.Text + '_abi_service');
    L.Add('open System');
    L.Add('open LingoFuse');
    L.Add('');
    L.Add('let DefaultAppName = ' + FsLit(AppName));
    L.Add('let DefaultAppDesc = ' + FsLit(AppDesc));
    L.Add('');
    L.Add('let writeCallbackError (outp: DataHandle) (msg: string) =');
    L.Add('    outp.WriteU8(255uy) |> ignore');
    L.Add('    outp.WriteString(msg) |> ignore');
    L.Add('let readBlobField (inp: DataHandle) : byte[] =');
    L.Add('    let n = inp.ReadI32()');
    L.Add('    if n < 0 then failwith "invalid blob length"');
    L.Add('    elif n = 0 then [||]');
    L.Add('    else');
    L.Add('        let d = inp.ReadBuffer(n)');
    L.Add('        if d.Length <> n then failwith "blob truncated"');
    L.Add('        d');
    L.Add('let writeBlobResponse (outp: DataHandle) (data: byte[]) =');
    L.Add('    outp.WriteU8(0uy) |> ignore');
    L.Add('    outp.WriteI32(data.Length) |> ignore');
    L.Add('    if data.Length > 0 then outp.WriteBuffer(data) |> ignore');
    L.Add('');
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      if F.IsFunction then
        L.Add('let internal_call_' + Names[i].Text + ' (uid: byte[]) (p2pName: string)' + TypedParams(F) + ' : ' + FsType(F.ReturnType) + ' =')
      else
        L.Add('let internal_call_' + Names[i].Text + ' (uid: byte[]) (p2pName: string)' + TypedParams(F) + ' =');
      L.Add('    let _ = uid');
      L.Add('    let _ = p2pName');
      if F.IsFunction then L.Add('    ' + DefaultVal(F.ReturnType)) else L.Add('    ()');
      L.Add('');
    end;
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      if F.IsFunction then L.Add('let callback_' + Names[i].Text + ' (inp: DataHandle) (outp: DataHandle) =')
      else L.Add('let callback_' + Names[i].Text + ' (inp: DataHandle) =');
      L.Add('    try');
      EmitReads(L, F, 'inp');
      if F.IsFunction then
      begin
        L.Add('        let ret = internal_call_' + Names[i].Text + ' (inp.P2pUid()) (inp.P2pName())' + PlainParams(F));
        if IsBlobType(F.ReturnType) then L.Add('        writeBlobResponse outp ret')
        else begin L.Add('        outp.WriteU8(0uy) |> ignore'); L.Add('        outp.Write' + FsCap(F.ReturnType).Text + '(ret) |> ignore'); end;
      end
      else
        L.Add('        internal_call_' + Names[i].Text + ' (inp.P2pUid()) (inp.P2pName())' + PlainParams(F) + ' |> ignore');
      if F.IsFunction then L.Add('    with ex -> writeCallbackError outp ex.Message')
      else L.Add('    with ex -> eprintfn "[SERVICE] callback error: %s" ex.Message');
      L.Add('');
    end;
    L.Add('let registerAppApis (fw: Framework) (app: AppHandle) =');
    for i := 0 to High(Funcs) do
    begin
      Desc := FullDesc(Funcs[i].Comment).Text; if Desc = '' then Desc := 'ABI api for ' + Funcs[i].Name.Text;
      if Funcs[i].IsFunction then
        L.Add('    fw.RegisterCall(app, ' + FsLit(Names[i]) + ', ' + FsLit(Desc) + ', fun inp outp -> callback_' + Names[i].Text + ' inp outp) |> ignore')
      else
        L.Add('    fw.RegisterNotify(app, ' + FsLit(Names[i]) + ', ' + FsLit(Desc) + ', fun inp -> callback_' + Names[i].Text + ' inp) |> ignore');
    end;
    L.Add('let registerP2pApis (fw: Framework) =');
    for i := 0 to High(Funcs) do
    begin
      Desc := FullDesc(Funcs[i].Comment).Text; if Desc = '' then Desc := 'ABI api for ' + Funcs[i].Name.Text;
      if Funcs[i].IsFunction then
        L.Add('    fw.RegisterP2pCall(' + FsLit(Names[i]) + ', ' + FsLit(Desc) + ', fun inp outp -> callback_' + Names[i].Text + ' inp outp) |> ignore')
      else
        L.Add('    fw.RegisterP2pNotify(' + FsLit(Names[i]) + ', ' + FsLit(Desc) + ', fun inp -> callback_' + Names[i].Text + ' inp) |> ignore');
    end;
    L.Add('let createAndRegisterApp (fw: Framework) =');
    L.Add('    let app = fw.NewApp(DefaultAppName, DefaultAppDesc)');
    L.Add('    registerAppApis fw app');
    L.Add('    app');
    Result := L;
  finally Names.Free; end;
end;

procedure EmitFsSync(L: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode: string);
var i: integer; Args, Send: string; RetVar: string;
begin
  RetVar := 'ret';
  if Mode = 'app' then begin L.Add('let ' + Api + PlainParams(F) + ' : ' + FsType(F.ReturnType) + ' ='); Args := ''; end
  else if Mode = 'uid' then begin L.Add('let ' + Api + 'Uid (uid: byte[])' + TypedParams(F) + ' : ' + FsType(F.ReturnType) + ' ='); end
  else begin L.Add('let ' + Api + 'P2p (p2pName: string)' + TypedParams(F) + ' : ' + FsType(F.ReturnType) + ' ='); end;
  L.Add('    let param = newDataHandle ' + FsLit(LowerFirst(Api)));
  L.Add('    try');
  EmitWrites(L, F, 'param', '        ');
  L.Add('        param.Rewind()');
  if Mode = 'app' then Send := 'call ABI_TargetApp param ABI_TimeoutMs'
  else if Mode = 'uid' then Send := 'uidCall uid param ABI_TimeoutMs'
  else Send := 'p2pNameCall p2pName param ABI_TimeoutMs';
  L.Add('        let res = ' + Send);
  L.Add('        try');
  L.Add('            checkResponse res ' + FsLit(LowerFirst(Api)));
  if IsBlobType(F.ReturnType) then L.Add('            readBlobField res')
  else L.Add('            res.Read' + FsCap(F.ReturnType).Text + '()');
  L.Add('        finally');
  L.Add('            if not res.IsNil then res.Close()');
  L.Add('    finally');
  L.Add('        param.Close()');
  L.Add('');
end;

procedure EmitFsAsync(L: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode: string);
var Send: string; Head: string;
begin
  if Mode = 'app' then begin
    L.Add('let ' + Api + 'Async (fw: Framework)' + TypedParams(F) + ' (onResult: bool -> ' + FsType(F.ReturnType) + ' -> string -> unit) : int =');
    Send := 'fw.SendAsync(ABI_TargetApp, param, tag, fun _ res ->';
  end else if Mode = 'uid' then begin
    L.Add('let ' + Api + 'UidAsync (fw: Framework) (uid: byte[])' + TypedParams(F) + ' (onResult: bool -> ' + FsType(F.ReturnType) + ' -> string -> unit) : int =');
    Send := 'fw.SendUidAsync(uid, param, tag, fun _ res ->';
  end else begin
    L.Add('let ' + Api + 'P2pAsync (fw: Framework) (p2pName: string)' + TypedParams(F) + ' (onResult: bool -> ' + FsType(F.ReturnType) + ' -> string -> unit) : int =');
    Send := 'fw.SendP2pNameAsync(p2pName, param, tag, fun _ res ->';
  end;
  L.Add('    let param = newDataHandle ' + FsLit(LowerFirst(Api)));
  L.Add('    try');
  L.Add('        try');
  EmitWrites(L, F, 'param', '            ');
  L.Add('            param.Rewind()');
  L.Add('            let tag = allocTag()');
  L.Add('            let accepted = ' + Send);
  L.Add('                try');
  L.Add('                    checkResponse res ' + FsLit(LowerFirst(Api)));
  if IsBlobType(F.ReturnType) then L.Add('                    onResult true (readBlobField res) ""')
  else L.Add('                    onResult true (res.Read' + FsCap(F.ReturnType).Text + '()) ""');
  L.Add('                with ex -> onResult false (' + DefaultVal(F.ReturnType) + ') ex.Message');
  L.Add('                if not res.IsNil then res.Close())');
  L.Add('            if accepted <> 0 then tag else 0');
  L.Add('        with ex -> onResult false (' + DefaultVal(F.ReturnType) + ') ex.Message; 0');
  L.Add('    finally');
  L.Add('        param.Close()');
  L.Add('');
end;

procedure EmitFsNotify(L: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode: string);
var Send: string;
begin
  if Mode = 'app' then begin L.Add('let ' + Api + PlainParams(F) + ' ='); Send := 'notify ABI_TargetApp param'; end
  else if Mode = 'seq' then begin L.Add('let ' + Api + 'SeqNotify' + PlainParams(F) + ' ='); Send := 'sequencedNotify ABI_TargetApp param'; end
  else if Mode = 'uid' then begin L.Add('let ' + Api + 'Uid (uid: byte[])' + TypedParams(F) + ' ='); Send := 'uidNotify uid param'; end
  else begin L.Add('let ' + Api + 'P2p (p2pName: string)' + TypedParams(F) + ' ='); Send := 'p2pNameNotify p2pName param'; end;
  L.Add('    let param = newDataHandle ' + FsLit(LowerFirst(Api)));
  L.Add('    try');
  EmitWrites(L, F, 'param', '        ');
  L.Add('        ' + Send);
  L.Add('    finally');
  L.Add('        param.Close()');
  L.Add('');
end;

function GenerateABICallFSharpCode(Model: TPascal_Func_Model): TPascalStringList;
var Funcs: TArryFunctionStructure; Names: TPascalStringList; L: TPascalStringList;
  UnitName, Norm: TP_String; i: integer; Api: string;
begin
  Result := nil; if Model = nil then Exit; UnitName := Model.UnitName; if UnitName.Len = 0 then Exit;
  Norm := MakeApiName(UnitName); Funcs := CollectFuncs(Model); Names := UniqueNames(Funcs); L := TPascalStringList.Create;
  try
    L.Add('// Generated by LingoFuse pascal_c_to_abi (F#). Do not edit by hand.');
    L.Add('module ' + Norm.Text + '_abi_call');
    L.Add('open System');
    L.Add('open LingoFuse');
    L.Add('');
    L.Add('let ABI_TargetApp = ' + FsLit(Norm.Text + '_abi'));
    L.Add('let ABI_TimeoutMs = 5000UL');
    L.Add('let mutable private nextTag = 1');
    L.Add('let allocTag () = let t = nextTag in nextTag <- nextTag + 1; t');
    L.Add('let writeBlobField (h: DataHandle) (d: byte[]) =');
    L.Add('    h.WriteI32(d.Length) |> ignore');
    L.Add('    if d.Length > 0 then h.WriteBuffer(d) |> ignore');
    L.Add('let readBlobField (h: DataHandle) : byte[] =');
    L.Add('    let n = h.ReadI32()');
    L.Add('    if n < 0 then failwith "invalid blob length"');
    L.Add('    elif n = 0 then [||]');
    L.Add('    else');
    L.Add('        let d = h.ReadBuffer(n)');
    L.Add('        if d.Length <> n then failwith "blob truncated"');
    L.Add('        d');
    L.Add('let checkResponse (res: DataHandle) (api: string) =');
    L.Add('    if res.IsNil then failwithf "ABI call [%s] returned nil handle" api');
    L.Add('    if res.Size = 0 then failwithf "ABI call [%s] returned empty (timeout or target not found)" api');
    L.Add('    res.Rewind()');
    L.Add('    let st = res.ReadU8()');
    L.Add('    if st <> 0uy then let msg = res.ReadString() in failwithf "ABI call [%s] failed: %s" api msg');
    L.Add('');
    for i := 0 to High(Funcs) do
    begin
      Api := LowerFirst(Names[i]);
      if Funcs[i].IsFunction then
      begin
        EmitFsSync(L, Api, Funcs[i], 'app');
        EmitFsSync(L, Api, Funcs[i], 'uid');
        EmitFsSync(L, Api, Funcs[i], 'p2p');
        EmitFsAsync(L, Api, Funcs[i], 'app');
        EmitFsAsync(L, Api, Funcs[i], 'uid');
        EmitFsAsync(L, Api, Funcs[i], 'p2p');
      end
      else
      begin
        EmitFsNotify(L, Api, Funcs[i], 'app');
        EmitFsNotify(L, Api, Funcs[i], 'seq');
        EmitFsNotify(L, Api, Funcs[i], 'uid');
        EmitFsNotify(L, Api, Funcs[i], 'p2p');
      end;
    end;
    Result := L;
  finally Names.Free; end;
end;

function GenerateABIServiceTestFSharpCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; U, N, App, P2P, Pkg: string;
begin
  Result := nil; if Model = nil then Exit; if Model.UnitName.Len = 0 then Exit;
  U := Model.UnitName.Text; N := MakeApiName(Model.UnitName).Text; App := N + '_abi'; P2P := N + '_service_test_p2p'; Pkg := N + '_abi_service';
  L := TPascalStringList.Create;
  try
    L.Add('// Generated by LingoFuse pascal_c_to_abi (F#). Do not edit by hand.');
    L.Add('#r "D:/Temp/lf/fsharp/build/LingoFuse.FSharp.dll"');
    L.Add('#load "' + Pkg + '.fs"');
    L.Add('open System');
    L.Add('open LingoFuse');
    L.Add('');
    L.Add('let ServiceEndpoint = ' + FsLit('ipc:' + App));
    L.Add('let ServiceAppName = ' + FsLit(App));
    L.Add('let ServiceP2PName = ' + FsLit(P2P));
    L.Add('let mutable gFw : Framework = Unchecked.defaultof<Framework>');
    L.Add('let cbWhoami (inp: DataHandle) (outp: DataHandle) =');
    L.Add('    try');
    L.Add('        let uid = inp.P2pUid()');
    L.Add('        outp.WriteU8(0uy) |> ignore');
    L.Add('        outp.WriteUid(uid) |> ignore');
    L.Add('        outp.WriteString(inp.P2pName()) |> ignore');
    L.Add('    with ex -> outp.WriteU8(255uy) |> ignore; outp.WriteString(ex.Message) |> ignore');
    L.Add('let cbAskCallMe (inp: DataHandle) =');
    L.Add('    try');
    L.Add('        let uid = inp.P2pUid()');
    L.Add('        inp.ReadString() |> ignore');
    L.Add('        let req = newDataHandle "LF_TEST_REPORT_SERVICE_IDENTITY"');
    L.Add('        req.WriteString("service initiates call") |> ignore');
    L.Add('        req.Rewind()');
    L.Add('        gFw.SendUidAsync(uid, req, 900001, fun _ res -> if not res.IsNil then res.Close()) |> ignore');
    L.Add('        req.Close()');
    L.Add('    with ex -> eprintfn "[SERVICE] ask_call_me: %s" ex.Message');
    L.Add('let cbReportIdentity (inp: DataHandle) (outp: DataHandle) =');
    L.Add('    outp.WriteU8(0uy) |> ignore');
    L.Add('    outp.WriteString("identity received") |> ignore');
    L.Add('let failExit (app: AppHandle) (msg: string) =');
    L.Add('    eprintfn "[FATAL] %s" msg');
    L.Add('    if not (isNull (box app)) then app.Close()');
    L.Add('    shutdown()');
    L.Add('    exit 1');
    L.Add('let main () =');
    L.Add('    printfn "=== ' + U + ' ABI service test (F#) ==="');
    L.Add('    if not (isLoaded()) then');
    L.Add('        let rt = match Environment.GetEnvironmentVariable("LF_RUNTIME") with null | "" -> "LingoFuse64.dll" | v -> v');
    L.Add('        if not (loadRuntime rt) then eprintfn "[FATAL] LingoFuse64.dll not found: %s" (lastError()); exit 1');
    L.Add('    setQuiet true');
    L.Add('    setOverlapConnection true');
    L.Add('    setWaitConnectionReadyOk false');
    L.Add('    resetPrepare()');
    L.Add('    if prepareService ServiceEndpoint ServiceEndpoint < 0 then eprintfn "[FATAL] prepareService failed"; exit 1');
    L.Add('    let fw = Framework()');
    L.Add('    gFw <- fw');
    L.Add('    let app = ' + Pkg + '.createAndRegisterApp fw');
    L.Add('    fw.RegisterCall(app, "LF_TEST_WHOAMI", "service-side whoami helper", fun i o -> cbWhoami i o) |> ignore');
    L.Add('    fw.RegisterNotify(app, "LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", fun i -> cbAskCallMe i) |> ignore');
    L.Add('    fw.RegisterCall(app, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", fun i o -> cbReportIdentity i o) |> ignore');
    L.Add('    setP2pName ServiceP2PName');
    L.Add('    ' + Pkg + '.registerP2pApis fw');
    L.Add('    fw.RegisterP2pCall("LF_TEST_WHOAMI", "service-side whoami helper", fun i o -> cbWhoami i o) |> ignore');
    L.Add('    fw.RegisterP2pNotify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", fun i -> cbAskCallMe i) |> ignore');
    L.Add('    if prepareClient ServiceEndpoint app < 0 then failExit app "prepare_client failed"');
    L.Add('    if not (prepareDone()) then failExit app "prepare_done failed"');
    L.Add('    printfn "[OK] Service ready on %s" ServiceEndpoint');
    L.Add('    let runSec = Environment.GetEnvironmentVariable("LF_TEST_SECONDS")');
    L.Add('    let mutable sec = 0');
    L.Add('    if not (isNull runSec) && Int32.TryParse(runSec, &sec) && sec > 0 then');
    L.Add('        let endAt = nowMs() + int64 sec * 1000L');
    L.Add('        while nowMs() < endAt do fw.PumpOnce 50 |> ignore');
    L.Add('    else');
    L.Add('        printfn "[OK] Press Enter to shut down"');
    L.Add('        Console.ReadLine() |> ignore');
    L.Add('    app.Close()');
    L.Add('    shutdown()');
    L.Add('    printfn "[OK] Shutdown complete"');
    L.Add('    0');
    L.Add('exit (main ())');
    Result := L;
  finally end;
end;

function GenerateABICallTestFSharpCode(Model: TPascal_Func_Model): TPascalStringList;
var Funcs: TArryFunctionStructure; Names: TPascalStringList; L: TPascalStringList;
  U, N, App, P2P, CallPkg: string; i, j: integer; F: TFunctionStructure; Api, Args, DefV: string;
begin
  Result := nil; if Model = nil then Exit; if Model.UnitName.Len = 0 then Exit;
  U := Model.UnitName.Text; N := MakeApiName(Model.UnitName).Text; App := N + '_abi'; P2P := N + '_service_test_p2p'; CallPkg := N + '_abi_call';
  Funcs := CollectFuncs(Model); Names := UniqueNames(Funcs); L := TPascalStringList.Create;
  try
    L.Add('// Generated by LingoFuse pascal_c_to_abi (F#). Do not edit by hand.');
    L.Add('#r "D:/Temp/lf/fsharp/build/LingoFuse.FSharp.dll"');
    L.Add('#load "' + CallPkg + '.fs"');
    L.Add('open System');
    L.Add('open LingoFuse');
    L.Add('');
    L.Add('let CallEndpoint = ' + FsLit('ipc:' + App));
    L.Add('let CallAppName = ' + FsLit(App));
    L.Add('let CallP2PName = ' + FsLit(P2P));
    L.Add('let ClientAppName = "LF_TEST_CLIENT_SELF"');
    L.Add('let mutable gPass = 0');
    L.Add('let mutable gFail = 0');
    L.Add('let mutable gSkip = 0');
    L.Add('let mutable gHasUid = false');
    L.Add('let mutable gServiceUid : byte[] = [||]');
    L.Add('let mutable gReportDone = false');
    L.Add('let mutable gReportUid : byte[] = [||]');
    L.Add('let mutable gReportValid = false');
    L.Add('let mutable gFw : Framework = Unchecked.defaultof<Framework>');
    L.Add('let reportPass (s: string) = gPass <- gPass + 1; printfn "[PASS] %s" s');
    L.Add('let reportFail (s: string) (r: string) = gFail <- gFail + 1; eprintfn "[FAIL] %s -- %s" s r');
    L.Add('let reportSkip (s: string) (r: string) = gSkip <- gSkip + 1; printfn "[SKIP] %s -- %s" s r');
    L.Add('let runAsync<''T> (label: string) (start: (bool -> ''T -> string -> unit) -> int) =');
    L.Add('    let mutable done_ = false');
    L.Add('    let mutable aok = false');
    L.Add('    let mutable msg = ""');
    L.Add('    let mutable tag = 0');
    L.Add('    try tag <- start (fun ok (_: ''T) m -> done_ <- true; aok <- ok; msg <- m) with ex -> msg <- ex.Message');
    L.Add('    if tag <= 0 then reportFail label "dispatch rejected"');
    L.Add('    else');
    L.Add('        let endAt = nowMs() + 5000L');
    L.Add('        while not done_ && nowMs() < endAt do gFw.PumpOnce(20) |> ignore');
    L.Add('        if done_ && aok then reportPass label elif done_ then reportFail label msg else reportFail label "timeout"');
    L.Add('let isValidUid (u: byte[]) = u.Length >= 32 && (u |> Array.exists (fun b -> b <> 0uy))');
    L.Add('let cbReportIdentity (inp: DataHandle) (outp: DataHandle) =');
    L.Add('    try');
    L.Add('        let u = inp.P2pUid()');
    L.Add('        if isValidUid u then gReportUid <- u; gReportValid <- true');
    L.Add('        outp.WriteU8(0uy) |> ignore');
    L.Add('        outp.WriteString("identity received") |> ignore');
    L.Add('        gReportDone <- true');
    L.Add('    with ex -> outp.WriteU8(255uy) |> ignore; outp.WriteString(ex.Message) |> ignore');
    L.Add('let probeServiceUid () =');
    L.Add('    let req = newDataHandle "LF_TEST_WHOAMI"');
    L.Add('    try');
    L.Add('        try');
    L.Add('            let res = call CallAppName req 5000UL');
    L.Add('            try');
    L.Add('                if res.IsNil || res.Size = 0 then false');
    L.Add('                else');
    L.Add('                    res.Rewind()');
    L.Add('                    if res.ReadU8() <> 0uy then false');
    L.Add('                    else');
    L.Add('                        let uid = res.ReadUid()');
    L.Add('                        res.ReadString() |> ignore');
    L.Add('                        isValidUid uid');
    L.Add('            finally if not res.IsNil then res.Close()');
    L.Add('        with ex -> eprintfn "[INFO] whoami probe: %s" ex.Message; false');
    L.Add('    finally req.Close()');
    L.Add('let askServiceCallMe () =');
    L.Add('    gReportDone <- false; gReportValid <- false');
    L.Add('    let req = newDataHandle "LF_TEST_ASK_SERVICE_CALL_ME"');
    L.Add('    try');
    L.Add('        try');
    L.Add('            req.WriteString("LF_TEST_REPORT_SERVICE_IDENTITY") |> ignore');
    L.Add('            req.Rewind()');
    L.Add('            notify CallAppName req');
    L.Add('            let endAt = nowMs() + 5000L');
    L.Add('            while not gReportDone && nowMs() < endAt do gFw.PumpOnce(50) |> ignore');
    L.Add('            if gReportDone && gReportValid then gServiceUid <- gReportUid; gHasUid <- true; true else false');
    L.Add('        with ex -> eprintfn "[INFO] ask_service_call_me: %s" ex.Message; false');
    L.Add('    finally req.Close()');
    L.Add('let failExit (app: AppHandle) (msg: string) = eprintfn "[FATAL] %s" msg; if not (isNull (box app)) then app.Close(); shutdown(); exit 1');
    L.Add('let main () =');
    L.Add('    printfn "=== ' + U + ' ABI client test (F#) ==="');
    L.Add('    printfn "Endpoint: %s" CallEndpoint');
    L.Add('    if not (isLoaded()) then');
    L.Add('        let rt = match Environment.GetEnvironmentVariable("LF_RUNTIME") with null | "" -> "LingoFuse64.dll" | v -> v');
    L.Add('        if not (loadRuntime rt) then eprintfn "[FATAL] LingoFuse64.dll not found: %s" (lastError()); exit 1');
    L.Add('    setQuiet true; setOverlapConnection true; setWaitConnectionReadyOk false; resetPrepare()');
    L.Add('    let fw = Framework()');
    L.Add('    gFw <- fw');
    L.Add('    let clientApp = fw.NewApp(ClientAppName, "client test app")');
    L.Add('    fw.RegisterCall(clientApp, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", fun i o -> cbReportIdentity i o) |> ignore');
    L.Add('    if prepareClient CallEndpoint clientApp < 0 then failExit (Unchecked.defaultof<AppHandle>) "prepare_client failed"');
    L.Add('    if not (prepareDone()) then failExit (Unchecked.defaultof<AppHandle>) "prepare_done failed"');
    L.Add('    printfn "[READY] Client online"');
    L.Add('    if waitForApi CallAppName "AddInt" 20000 then printfn "[OK] service app visible" else eprintfn "[WARN] service not detected; proceeding anyway"');
    L.Add('    if probeServiceUid () then printfn "[OK] service reachable (whoami)" else eprintfn "[WARN] whoami probe failed"');
    L.Add('    if askServiceCallMe () then printfn "[OK] service callback probe; UID captured" else eprintfn "[WARN] no service UID; UID tests will be skipped"');
    L.Add('    sleepMs 500');
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i]; Api := LowerFirst(Names[i]); DefV := DefaultVal(F.ReturnType);
      Args := '';
      for j := 0 to High(F.Params) do
      begin
        if Args <> '' then Args := Args + ' ';
        Args := Args + SampleArg(F.Params[j].PascalType, j + 1);
      end;
      if F.IsFunction then
      begin
        L.Add('    (try ' + CallPkg + '.' + Api + ' ' + Args + ' |> ignore; reportPass "' + Names[i].Text + '(app)" with ex -> reportFail "' + Names[i].Text + '(app)" ex.Message)');
    L.Add('    runAsync "' + Names[i].Text + '(app_async)" (fun cb -> ' + CallPkg + '.' + Api + 'Async fw ' + Args + ' cb)');
        L.Add('    if gHasUid then (try ' + CallPkg + '.' + Api + 'Uid gServiceUid ' + Args + ' |> ignore; reportPass "' + Names[i].Text + '(uid)" with ex -> reportFail "' + Names[i].Text + '(uid)" ex.Message) else reportSkip "' + Names[i].Text + '(uid)" "no service UID"');
    L.Add('    if gHasUid then runAsync "' + Names[i].Text + '(uid_async)" (fun cb -> ' + CallPkg + '.' + Api + 'UidAsync fw gServiceUid ' + Args + ' cb) else reportSkip "' + Names[i].Text + '(uid_async)" "no service UID"');
        L.Add('    (try ' + CallPkg + '.' + Api + 'P2p CallP2PName ' + Args + ' |> ignore; reportPass "' + Names[i].Text + '(p2pname)" with ex -> reportFail "' + Names[i].Text + '(p2pname)" ex.Message)');
    L.Add('    runAsync "' + Names[i].Text + '(p2pname_async)" (fun cb -> ' + CallPkg + '.' + Api + 'P2pAsync fw CallP2PName ' + Args + ' cb)');
      end
      else
      begin
        L.Add('    (try ' + CallPkg + '.' + Api + ' ' + Args + '; reportPass "' + Names[i].Text + '(app)" with ex -> reportFail "' + Names[i].Text + '(app)" ex.Message)');
        L.Add('    (try ' + CallPkg + '.' + Api + 'SeqNotify ' + Args + '; reportPass "' + Names[i].Text + '(app_seqnotify)" with ex -> reportFail "' + Names[i].Text + '(app_seqnotify)" ex.Message)');
        L.Add('    if gHasUid then (try ' + CallPkg + '.' + Api + 'Uid gServiceUid ' + Args + '; reportPass "' + Names[i].Text + '(uid)" with ex -> reportFail "' + Names[i].Text + '(uid)" ex.Message) else reportSkip "' + Names[i].Text + '(uid)" "no service UID"');
        L.Add('    (try ' + CallPkg + '.' + Api + 'P2p CallP2PName ' + Args + '; reportPass "' + Names[i].Text + '(p2pname)" with ex -> reportFail "' + Names[i].Text + '(p2pname)" ex.Message)');
      end;
    end;
    L.Add('    printfn "Passed: %d, Failed: %d, Skipped: %d" gPass gFail gSkip');
    L.Add('    clientApp.Close()');
    L.Add('    shutdown()');
    L.Add('    if gFail = 0 then printfn "[OK] Client test complete"; 0 else eprintfn "[FAIL] Client test failed"; 1');
    L.Add('exit (main ())');
    Result := L;
  finally Names.Free; end;
end;

function GenerateABITestSetupFSharp(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; N: string;
begin
  Result := nil; if Model = nil then Exit; if Model.UnitName.Len = 0 then Exit;
  N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  try
    L.Add('# setup_fsharp_tests.ps1 -- generated by LingoFuse pascal_c_to_abi (F#)');
    L.Add('$ErrorActionPreference = "Stop"');
    L.Add('$dir = Split-Path -Parent $MyInvocation.MyCommand.Path');
    L.Add('$dotnet = if ($env:LF_DOTNET) { $env:LF_DOTNET } else { "C:\\Program Files\\dotnet\\dotnet.exe" }');
    L.Add('$env:LF_RUNTIME = if ($env:LF_RUNTIME) { $env:LF_RUNTIME } else { "X:/LingoFuse/Binary/LingoFuse64.dll" }');
    L.Add('$env:PATH = "X:\\LingoFuse\\Binary;D:\\Temp\\lf\\fsharp\\build;" + $env:PATH');
    L.Add('Write-Host "Service: & $dotnet fsi "$dir\\' + N + '_abi_service_test.fsx""');
    L.Add('Write-Host "Client : & $dotnet fsi "$dir\\' + N + '_abi_call_test.fsx""');
    Result := L;
  finally end;
end;

initialization
  RegisterGenerator('fsharp', 'xxx_abi_service.fs', gkService, 'F# ABI service implementation', @GenerateABIServiceFSharpCode);
  RegisterGenerator('fsharp', 'xxx_abi_call.fs', gkCall, 'F# ABI call implementation', @GenerateABICallFSharpCode);
  RegisterGenerator('fsharp', 'xxx_abi_service_test.fsx', gkTest, 'F# ABI service test script', @GenerateABIServiceTestFSharpCode);
  RegisterGenerator('fsharp', 'xxx_abi_call_test.fsx', gkTest, 'F# ABI call test script', @GenerateABICallTestFSharpCode);
  RegisterGenerator('fsharp', 'setup_fsharp_tests.ps1', gkScript, 'F# ABI test setup script', @GenerateABITestSetupFSharp);
end.
