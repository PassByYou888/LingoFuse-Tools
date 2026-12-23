unit scala_abi_generator_tool;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

interface

uses
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Status, Z.UnicodeMixedLib,
  Z.ListEngine, Z.Pascal_Func_Model, Z.Parsing, code_decl_to_abi_registry;

function GenerateABIServiceScalaCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallScalaCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABIServiceTestScalaCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABICallTestScalaCode(Model: TPascal_Func_Model): TPascalStringList;
function GenerateABITestSetupScala(Model: TPascal_Func_Model): TPascalStringList;

implementation

type
  TArryFunctionStructure = array of TFunctionStructure;

function ScIf(const Cond: boolean; const A, B: string): string;
begin
  if Cond then Result := A else Result := B;
end;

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

function ScType(const T: TP_String): string;
begin
  if T.Same('int64') then Result := 'Long'
  else if T.Same('uint64') then Result := 'Long'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'Int'
  else if T.Same('word') then Result := 'Int'
  else if T.Same('smallint') then Result := 'Short'
  else if T.Same('shortint') or T.Same('int8') then Result := 'Byte'
  else if T.Same('byte') then Result := 'Int'
  else if IsFloatType(T) then begin if T.Same('single') then Result := 'Float' else Result := 'Double'; end
  else if IsStringType(T) then Result := 'String'
  else if IsBlobType(T) then Result := 'Array[Byte]'
  else Result := 'Int';
end;

function ScCap(const T: TP_String): TP_String;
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

function ScLit(const S: TP_String): string;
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

function ScDefault(const T: TP_String): string;
begin
  if IsStringType(T) then Result := '""'
  else if IsBlobType(T) then Result := 'Array.emptyByteArray'
  else if T.Same('single') then Result := '0.0f'
  else if IsFloatType(T) then Result := '0.0'
  else if T.Same('int64') or T.Same('uint64') then Result := '0L'
  else if T.Same('smallint') then Result := '0.toShort'
  else if T.Same('shortint') or T.Same('int8') then Result := '0.toByte'
  else Result := '0';
end;

function TypedParams(const F: TFunctionStructure): string;
var i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + MakeParam(F.Params[i].Name, i).Text + ': ' + ScType(F.Params[i].PascalType);
  end;
end;

function PlainParams(const F: TFunctionStructure): string;
var i: integer;
begin
  Result := '';
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + MakeParam(F.Params[i].Name, i).Text;
  end;
end;

function SampleArg(const T: TP_String; Idx: integer): string;
begin
  if IsStringType(T) then Result := '"hello"'
  else if IsBlobType(T) then Result := 'Array[Byte](1, 2, 3)'
  else if T.Same('single') then Result := umlIntToStr(Idx).Text + '.5f'
  else if IsFloatType(T) then Result := umlIntToStr(Idx).Text + '.5'
  else if T.Same('int64') or T.Same('uint64') then Result := umlIntToStr(Idx).Text + 'L'
  else if T.Same('smallint') then Result := umlIntToStr(Idx).Text + '.toShort'
  else if T.Same('shortint') or T.Same('int8') then Result := umlIntToStr(Idx).Text + '.toByte'
  else Result := umlIntToStr(Idx).Text;
end;

procedure EmitReads(Lines: TPascalStringList; const F: TFunctionStructure; const Inp: string);
var i: integer; P: TP_String;
begin
  for i := 0 to High(F.Params) do
  begin
    P := MakeParam(F.Params[i].Name, i);
    if IsBlobType(F.Params[i].PascalType) then
      Lines.Add('    val ' + P.Text + ' = readBlobField(' + Inp + ')')
    else
      Lines.Add('    val ' + P.Text + ' = ' + Inp + '.read' + ScCap(F.Params[i].PascalType).Text + '()');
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
      Lines.Add(Indent + H + '.writeI32(' + P.Text + '.length)');
      Lines.Add(Indent + 'if ' + P.Text + '.length > 0 then ' + H + '.writeBuffer(' + P.Text + ')');
    end
    else
      Lines.Add(Indent + H + '.write' + ScCap(F.Params[i].PascalType).Text + '(' + P.Text + ')');
  end;
end;

function GenerateABIServiceScalaCode(Model: TPascal_Func_Model): TPascalStringList;
var Funcs: TArryFunctionStructure; Names: TPascalStringList; L: TPascalStringList;
  UnitName, Norm: TP_String; AppName, AppDesc, Desc: string; i: integer; F: TFunctionStructure;
begin
  Result := nil; if Model = nil then Exit; UnitName := Model.UnitName; if UnitName.Len = 0 then Exit;
  Norm := MakeApiName(UnitName);
  AppName := Norm.Text + '_abi'; AppDesc := 'ABI service for ' + UnitName.Text;
  Funcs := CollectFuncs(Model); Names := UniqueNames(Funcs); L := TPascalStringList.Create;
  try
    L.Add('// Generated by LingoFuse pascal_c_to_abi (Scala). Do not edit by hand.');
    L.Add('import lingofuse.LingoFuse.*');
    L.Add('');
    L.Add('object ' + Norm.Text + '_abi_service {');
    L.Add('  val DefaultAppName: String = ' + ScLit(AppName));
    L.Add('  val DefaultAppDesc: String = ' + ScLit(AppDesc));
    L.Add('');
    L.Add('  def writeCallbackError(outp: DataHandle, msg: String): Unit = {');
    L.Add('    outp.writeU8(255); outp.writeString(if msg == null then "" else msg)');
    L.Add('    ()');
    L.Add('  }');
    L.Add('  def readBlobField(inp: DataHandle): Array[Byte] = {');
    L.Add('    val n = inp.readI32()');
    L.Add('    if n < 0 then throw new RuntimeException("invalid blob length")');
    L.Add('    else if n == 0 then Array.emptyByteArray');
    L.Add('    else {');
    L.Add('      val d = inp.readBuffer(n)');
    L.Add('      if d.length != n then throw new RuntimeException("blob truncated")');
    L.Add('      d');
    L.Add('    }');
    L.Add('  }');
    L.Add('  def writeBlobResponse(outp: DataHandle, data: Array[Byte]): Unit = {');
    L.Add('    outp.writeU8(0); outp.writeI32(data.length)');
    L.Add('    if data.length > 0 then outp.writeBuffer(data)');
    L.Add('    ()');
    L.Add('  }');
    L.Add('');
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      if F.IsFunction then
        L.Add('  def internal_call_' + Names[i].Text + '(uid: Array[Byte], p2pName: String' + ScIf(TypedParams(F) <> '', ', ' + TypedParams(F), '') + '): ' + ScType(F.ReturnType) + ' = {')
      else
        L.Add('  def internal_call_' + Names[i].Text + '(uid: Array[Byte], p2pName: String' + ScIf(TypedParams(F) <> '', ', ' + TypedParams(F), '') + '): Unit = {');
      if Length(TypedParams(F)) > 0 then L.Add('    val _ = uid; val _ = p2pName');
      if F.IsFunction then L.Add('    ' + ScDefault(F.ReturnType)) else L.Add('    ()');
      L.Add('  }');
      L.Add('');
    end;
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i];
      if F.IsFunction then L.Add('  def callback_' + Names[i].Text + '(inp: DataHandle, outp: DataHandle): Unit = {')
      else L.Add('  def callback_' + Names[i].Text + '(inp: DataHandle): Unit = {');
      L.Add('    try {');
      EmitReads(L, F, 'inp');
      if F.IsFunction then
      begin
        L.Add('      val ret = internal_call_' + Names[i].Text + '(inp.p2pUid(), inp.p2pName()' + ScIf(PlainParams(F) <> '', ', ' + PlainParams(F), '') + ')');
        if IsBlobType(F.ReturnType) then L.Add('      writeBlobResponse(outp, ret)')
        else begin L.Add('      outp.writeU8(0)'); L.Add('      outp.write' + ScCap(F.ReturnType).Text + '(ret)'); end;
      end
      else
        L.Add('      internal_call_' + Names[i].Text + '(inp.p2pUid(), inp.p2pName()' + ScIf(PlainParams(F) <> '', ', ' + PlainParams(F), '') + ')');
      L.Add('    } catch {');
      if F.IsFunction then L.Add('      case ex: Throwable => writeCallbackError(outp, String.valueOf(ex.getMessage))')
      else L.Add('      case ex: Throwable => System.err.println("[SERVICE] callback error: " + ex.getMessage)');
      L.Add('    }');
      L.Add('  }');
      L.Add('');
    end;
    L.Add('  def registerAppApis(fw: Framework, app: AppHandle): Unit = {');
    for i := 0 to High(Funcs) do
    begin
      Desc := FullDesc(Funcs[i].Comment).Text; if Desc = '' then Desc := 'ABI api for ' + Funcs[i].Name.Text;
      if Funcs[i].IsFunction then
        L.Add('    fw.registerCall(app, ' + ScLit(Names[i]) + ', ' + ScLit(Desc) + ', (i, o) => callback_' + Names[i].Text + '(i, o))')
      else
        L.Add('    fw.registerNotify(app, ' + ScLit(Names[i]) + ', ' + ScLit(Desc) + ', i => callback_' + Names[i].Text + '(i))');
    end;
    L.Add('    ()');
    L.Add('  }');
    L.Add('  def registerP2pApis(fw: Framework): Unit = {');
    for i := 0 to High(Funcs) do
    begin
      Desc := FullDesc(Funcs[i].Comment).Text; if Desc = '' then Desc := 'ABI api for ' + Funcs[i].Name.Text;
      if Funcs[i].IsFunction then
        L.Add('    fw.registerP2pCall(' + ScLit(Names[i]) + ', ' + ScLit(Desc) + ', (i, o) => callback_' + Names[i].Text + '(i, o))')
      else
        L.Add('    fw.registerP2pNotify(' + ScLit(Names[i]) + ', ' + ScLit(Desc) + ', i => callback_' + Names[i].Text + '(i))');
    end;
    L.Add('    ()');
    L.Add('  }');
    L.Add('  def createAndRegisterApp(fw: Framework): AppHandle = {');
    L.Add('    val app = fw.newApp(DefaultAppName, DefaultAppDesc)');
    L.Add('    registerAppApis(fw, app)');
    L.Add('    app');
    L.Add('  }');
    L.Add('}');
    Result := L;
  finally Names.Free; end;
end;

procedure EmitScSync(L: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode: string);
var Args, Send, Head: string;
begin
  if Mode = 'app' then begin
    Head := '  def ' + Api + '(' + TypedParams(F) + '): ' + ScType(F.ReturnType) + ' = {';
    Send := 'call(ABI_TargetApp, param, ABI_TimeoutMs)';
  end else if Mode = 'uid' then begin
    Head := '  def ' + Api + 'Uid(uid: Array[Byte]' + ScIf(TypedParams(F) <> '', ', ' + TypedParams(F), '') + '): ' + ScType(F.ReturnType) + ' = {';
    Send := 'uidCall(uid, param, ABI_TimeoutMs)';
  end else begin
    Head := '  def ' + Api + 'P2p(p2pName: String' + ScIf(TypedParams(F) <> '', ', ' + TypedParams(F), '') + '): ' + ScType(F.ReturnType) + ' = {';
    Send := 'p2pNameCall(p2pName, param, ABI_TimeoutMs)';
  end;
  L.Add(Head);
  L.Add('    val param = newDataHandle(' + ScLit(LowerFirst(Api)) + ')');
  L.Add('    try {');
  EmitWrites(L, F, 'param', '      ');
  L.Add('      param.rewind()');
  L.Add('      val res = ' + Send);
  L.Add('      try {');
  L.Add('        checkResponse(res, ' + ScLit(LowerFirst(Api)) + ')');
  if IsBlobType(F.ReturnType) then L.Add('        readBlobField(res)')
  else L.Add('        res.read' + ScCap(F.ReturnType).Text + '()');
  L.Add('      } finally { if !res.isNil then res.close() }');
  L.Add('    } finally { param.close() }');
  L.Add('  }');
  L.Add('');
end;

procedure EmitScAsync(L: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode: string);
var Head, Send: string;
begin
  if Mode = 'app' then begin
    Head := '  def ' + Api + 'Async(fw: Framework' + ScIf(TypedParams(F) <> '', ', ' + TypedParams(F), '') + ', onResult: (Boolean, ' + ScType(F.ReturnType) + ', String) => Unit): Int = {';
    Send := 'fw.sendAsync(ABI_TargetApp, param, tag, (_, res) => {';
  end else if Mode = 'uid' then begin
    Head := '  def ' + Api + 'UidAsync(fw: Framework, uid: Array[Byte]' + ScIf(TypedParams(F) <> '', ', ' + TypedParams(F), '') + ', onResult: (Boolean, ' + ScType(F.ReturnType) + ', String) => Unit): Int = {';
    Send := 'fw.sendUidAsync(uid, param, tag, (_, res) => {';
  end else begin
    Head := '  def ' + Api + 'P2pAsync(fw: Framework, p2pName: String' + ScIf(TypedParams(F) <> '', ', ' + TypedParams(F), '') + ', onResult: (Boolean, ' + ScType(F.ReturnType) + ', String) => Unit): Int = {';
    Send := 'fw.sendP2pNameAsync(p2pName, param, tag, (_, res) => {';
  end;
  L.Add(Head);
  L.Add('    val param = newDataHandle(' + ScLit(LowerFirst(Api)) + ')');
  L.Add('    try {');
  L.Add('      try {');
  EmitWrites(L, F, 'param', '        ');
  L.Add('        param.rewind()');
  L.Add('        val tag = allocTag()');
  L.Add('        val accepted = ' + Send);
  L.Add('          try {');
  L.Add('            checkResponse(res, ' + ScLit(LowerFirst(Api)) + ')');
  if IsBlobType(F.ReturnType) then L.Add('            onResult(true, readBlobField(res), "")')
  else L.Add('            onResult(true, res.read' + ScCap(F.ReturnType).Text + '(), "")');
  L.Add('          } catch { case ex: Throwable => onResult(false, ' + ScDefault(F.ReturnType) + ', String.valueOf(ex.getMessage)) }');
  L.Add('          if !res.isNil then res.close()');
  L.Add('        })');
  L.Add('        if accepted != 0 then tag else 0');
  L.Add('      } catch { case ex: Throwable => onResult(false, ' + ScDefault(F.ReturnType) + ', String.valueOf(ex.getMessage)); 0 }');
  L.Add('    } finally { param.close() }');
  L.Add('  }');
  L.Add('');
end;

procedure EmitScNotify(L: TPascalStringList; const Api: string; const F: TFunctionStructure; const Mode: string);
var Send, Head: string;
begin
  if Mode = 'app' then begin Head := '  def ' + Api + '(' + TypedParams(F) + '): Unit = {'; Send := 'lingofuse.LingoFuse.notify(ABI_TargetApp, param)'; end
  else if Mode = 'seq' then begin Head := '  def ' + Api + 'SeqNotify(' + TypedParams(F) + '): Unit = {'; Send := 'sequencedNotify(ABI_TargetApp, param)'; end
  else if Mode = 'uid' then begin Head := '  def ' + Api + 'Uid(uid: Array[Byte]' + ScIf(TypedParams(F) <> '', ', ' + TypedParams(F), '') + '): Unit = {'; Send := 'uidNotify(uid, param)'; end
  else begin Head := '  def ' + Api + 'P2p(p2pName: String' + ScIf(TypedParams(F) <> '', ', ' + TypedParams(F), '') + '): Unit = {'; Send := 'p2pNameNotify(p2pName, param)'; end;
  L.Add(Head);
  L.Add('    val param = newDataHandle(' + ScLit(LowerFirst(Api)) + ')');
  L.Add('    try {');
  EmitWrites(L, F, 'param', '      ');
  L.Add('      ' + Send);
  L.Add('    } finally { param.close() }');
  L.Add('  }');
  L.Add('');
end;

function GenerateABICallScalaCode(Model: TPascal_Func_Model): TPascalStringList;
var Funcs: TArryFunctionStructure; Names: TPascalStringList; L: TPascalStringList;
  UnitName, Norm: TP_String; i: integer; Api: string;
begin
  Result := nil; if Model = nil then Exit; UnitName := Model.UnitName; if UnitName.Len = 0 then Exit;
  Norm := MakeApiName(UnitName); Funcs := CollectFuncs(Model); Names := UniqueNames(Funcs); L := TPascalStringList.Create;
  try
    L.Add('// Generated by LingoFuse pascal_c_to_abi (Scala). Do not edit by hand.');
    L.Add('import lingofuse.LingoFuse.*');
    L.Add('');
    L.Add('object ' + Norm.Text + '_abi_call {');
    L.Add('  val ABI_TargetApp: String = ' + ScLit(Norm.Text + '_abi'));
    L.Add('  val ABI_TimeoutMs: Long = 5000L');
    L.Add('  private var nextTag: Int = 1');
    L.Add('  def allocTag(): Int = { val t = nextTag; nextTag += 1; t }');
    L.Add('  def writeBlobField(h: DataHandle, d: Array[Byte]): Unit = {');
    L.Add('    h.writeI32(d.length)');
    L.Add('    if d.length > 0 then h.writeBuffer(d)');
    L.Add('    ()');
    L.Add('  }');
    L.Add('  def readBlobField(h: DataHandle): Array[Byte] = {');
    L.Add('    val n = h.readI32()');
    L.Add('    if n < 0 then throw new RuntimeException("invalid blob length")');
    L.Add('    else if n == 0 then Array.emptyByteArray');
    L.Add('    else {');
    L.Add('      val d = h.readBuffer(n)');
    L.Add('      if d.length != n then throw new RuntimeException("blob truncated")');
    L.Add('      d');
    L.Add('    }');
    L.Add('  }');
    L.Add('  def checkResponse(res: DataHandle, api: String): Unit = {');
    L.Add('    if res == null || res.isNil then throw new RuntimeException("ABI call [" + api + "] returned nil handle")');
    L.Add('    if res.size == 0 then throw new RuntimeException("ABI call [" + api + "] returned empty (timeout or target not found)")');
    L.Add('    res.rewind()');
    L.Add('    val st = res.readU8()');
    L.Add('    if st != 0 then {');
    L.Add('      val msg = res.readString()');
    L.Add('      throw new RuntimeException("ABI call [" + api + "] failed: " + msg)');
    L.Add('    }');
    L.Add('  }');
    L.Add('');
    for i := 0 to High(Funcs) do
    begin
      Api := LowerFirst(Names[i]);
      if Funcs[i].IsFunction then
      begin
        EmitScSync(L, Api, Funcs[i], 'app');
        EmitScSync(L, Api, Funcs[i], 'uid');
        EmitScSync(L, Api, Funcs[i], 'p2p');
        EmitScAsync(L, Api, Funcs[i], 'app');
        EmitScAsync(L, Api, Funcs[i], 'uid');
        EmitScAsync(L, Api, Funcs[i], 'p2p');
      end
      else
      begin
        EmitScNotify(L, Api, Funcs[i], 'app');
        EmitScNotify(L, Api, Funcs[i], 'seq');
        EmitScNotify(L, Api, Funcs[i], 'uid');
        EmitScNotify(L, Api, Funcs[i], 'p2p');
      end;
    end;
    L.Add('}');
    Result := L;
  finally Names.Free; end;
end;

function GenerateABIServiceTestScalaCode(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; U, N, App, P2P, Pkg: string;
begin
  Result := nil; if Model = nil then Exit; if Model.UnitName.Len = 0 then Exit;
  U := Model.UnitName.Text; N := MakeApiName(Model.UnitName).Text; App := N + '_abi'; P2P := N + '_service_test_p2p'; Pkg := N + '_abi_service';
  L := TPascalStringList.Create;
  try
    L.Add('// Generated by LingoFuse pascal_c_to_abi (Scala). Do not edit by hand.');
    L.Add('import lingofuse.LingoFuse.*');
    L.Add('');
    L.Add('object ' + N + '_abi_service_test {');
    L.Add('  val ServiceEndpoint: String = ' + ScLit('ipc:' + App));
    L.Add('  val ServiceAppName: String = ' + ScLit(App));
    L.Add('  val ServiceP2PName: String = ' + ScLit(P2P));
    L.Add('  var gFw: Framework = null');
    L.Add('  def cbWhoami(inp: DataHandle, outp: DataHandle): Unit = {');
    L.Add('    try {');
    L.Add('      val uid = inp.p2pUid()');
    L.Add('      outp.writeU8(0); outp.writeUid(uid); outp.writeString(inp.p2pName()); ()');
    L.Add('    } catch { case ex: Throwable => outp.writeU8(255); outp.writeString(String.valueOf(ex.getMessage)); () }');
    L.Add('  }');
    L.Add('  def cbAskCallMe(inp: DataHandle): Unit = {');
    L.Add('    try {');
    L.Add('      val uid = inp.p2pUid()');
    L.Add('      inp.readString()');
    L.Add('      val req = newDataHandle("LF_TEST_REPORT_SERVICE_IDENTITY")');
    L.Add('      req.writeString("service initiates call"); req.rewind()');
    L.Add('      gFw.sendUidAsync(uid, req, 900001, (_, res) => { if !res.isNil then res.close(); () })');
    L.Add('      req.close()');
    L.Add('    } catch { case ex: Throwable => System.err.println("[SERVICE] ask_call_me: " + ex.getMessage) }');
    L.Add('  }');
    L.Add('  def cbReportIdentity(inp: DataHandle, outp: DataHandle): Unit = {');
    L.Add('    outp.writeU8(0); outp.writeString("identity received"); ()');
    L.Add('  }');
    L.Add('  def failExit(app: AppHandle, msg: String): Unit = {');
    L.Add('    System.err.println("[FATAL] " + msg)');
    L.Add('    if app != null then app.close()');
    L.Add('    shutdown()');
    L.Add('    System.exit(1)');
    L.Add('  }');
    L.Add('  def main(args: Array[String]): Unit = {');
    L.Add('    println("=== ' + U + ' ABI service test (Scala) ===")');
    L.Add('    if !isLoaded() then {');
    L.Add('      val rt = Option(System.getenv("LF_RUNTIME")).filter(_.nonEmpty).getOrElse("LingoFuse64.dll")');
    L.Add('      if !loadRuntime(rt) then { System.err.println("[FATAL] LingoFuse64.dll not found: " + lastError()); System.exit(1) }');
    L.Add('    }');
    L.Add('    setQuiet(true); setOverlapConnection(true); setWaitConnectionReadyOk(false); resetPrepare()');
    L.Add('    if prepareService(ServiceEndpoint, ServiceEndpoint) < 0 then { System.err.println("[FATAL] prepareService failed"); System.exit(1) }');
    L.Add('    val fw = new Framework()');
    L.Add('    gFw = fw');
    L.Add('    val app = ' + Pkg + '.createAndRegisterApp(fw)');
    L.Add('    fw.registerCall(app, "LF_TEST_WHOAMI", "service-side whoami helper", (i, o) => cbWhoami(i, o))');
    L.Add('    fw.registerNotify(app, "LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", i => cbAskCallMe(i))');
    L.Add('    fw.registerCall(app, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", (i, o) => cbReportIdentity(i, o))');
    L.Add('    setP2pName(ServiceP2PName)');
    L.Add('    ' + Pkg + '.registerP2pApis(fw)');
    L.Add('    fw.registerP2pCall("LF_TEST_WHOAMI", "service-side whoami helper", (i, o) => cbWhoami(i, o))');
    L.Add('    fw.registerP2pNotify("LF_TEST_ASK_SERVICE_CALL_ME", "ask service to call back client", i => cbAskCallMe(i))');
    L.Add('    if prepareClient(ServiceEndpoint, app) < 0 then failExit(app, "prepare_client failed")');
    L.Add('    if !prepareDone() then failExit(app, "prepare_done failed")');
    L.Add('    println("[OK] Service ready on " + ServiceEndpoint)');
    L.Add('    val runSec = Option(System.getenv("LF_TEST_SECONDS")).flatMap(s => scala.util.Try(s.toInt).toOption).filter(_ > 0)');
    L.Add('    runSec match {');
    L.Add('      case Some(sec) => val endAt = nowMs() + sec.toLong * 1000L; while nowMs() < endAt do fw.pumpOnce(50)');
    L.Add('      case None => println("[OK] Press Enter to shut down"); scala.io.StdIn.readLine()');
    L.Add('    }');
    L.Add('    app.close(); shutdown()');
    L.Add('    println("[OK] Shutdown complete")');
    L.Add('  }');
    L.Add('}');
    Result := L;
  finally end;
end;

function GenerateABICallTestScalaCode(Model: TPascal_Func_Model): TPascalStringList;
var Funcs: TArryFunctionStructure; Names: TPascalStringList; L: TPascalStringList;
  U, N, App, P2P, CallPkg: string; i, j: integer; F: TFunctionStructure; Api, Args: string;
begin
  Result := nil; if Model = nil then Exit; if Model.UnitName.Len = 0 then Exit;
  U := Model.UnitName.Text; N := MakeApiName(Model.UnitName).Text; App := N + '_abi'; P2P := N + '_service_test_p2p'; CallPkg := N + '_abi_call';
  Funcs := CollectFuncs(Model); Names := UniqueNames(Funcs); L := TPascalStringList.Create;
  try
    L.Add('// Generated by LingoFuse pascal_c_to_abi (Scala). Do not edit by hand.');
    L.Add('import lingofuse.LingoFuse.*');
    L.Add('');
    L.Add('object ' + N + '_abi_call_test {');
    L.Add('  val CallEndpoint: String = ' + ScLit('ipc:' + App));
    L.Add('  val CallAppName: String = ' + ScLit(App));
    L.Add('  val CallP2PName: String = ' + ScLit(P2P));
    L.Add('  val ClientAppName: String = "LF_TEST_CLIENT_SELF"');
    L.Add('  var gPass = 0; var gFail = 0; var gSkip = 0');
    L.Add('  var gHasUid = false');
    L.Add('  var gServiceUid: Array[Byte] = Array.emptyByteArray');
    L.Add('  var gReportDone = false');
    L.Add('  var gReportUid: Array[Byte] = Array.emptyByteArray');
    L.Add('  var gReportValid = false');
    L.Add('  var gFw: Framework = null');
    L.Add('  def reportPass(s: String): Unit = { gPass += 1; println("[PASS] " + s) }');
    L.Add('  def reportFail(s: String, r: String): Unit = { gFail += 1; System.err.println("[FAIL] " + s + " -- " + r) }');
    L.Add('  def reportSkip(s: String, r: String): Unit = { gSkip += 1; println("[SKIP] " + s + " -- " + r) }');
    L.Add('  def runAsync[T](label: String, start: ((Boolean, T, String) => Unit) => Int): Unit = {');
    L.Add('    var done_ = false; var aok = false; var msg = ""; var tag = 0');
    L.Add('    try { tag = start((ok, _, m) => { done_ = true; aok = ok; msg = m; () }) } catch { case ex: Throwable => msg = String.valueOf(ex.getMessage) }');
    L.Add('    if tag <= 0 then reportFail(label, "dispatch rejected")');
    L.Add('    else {');
    L.Add('      val endAt = nowMs() + 5000L');
    L.Add('      while !done_ && nowMs() < endAt do gFw.pumpOnce(20)');
    L.Add('      if done_ && aok then reportPass(label) else if done_ then reportFail(label, msg) else reportFail(label, "timeout")');
    L.Add('    }');
    L.Add('  }');
    L.Add('  def isValidUid(u: Array[Byte]): Boolean = u != null && u.length >= 32 && u.exists(_ != 0.toByte)');
    L.Add('  def cbReportIdentity(inp: DataHandle, outp: DataHandle): Unit = {');
    L.Add('    try {');
    L.Add('      val u = inp.p2pUid()');
    L.Add('      if isValidUid(u) then { gReportUid = u; gReportValid = true }');
    L.Add('      outp.writeU8(0); outp.writeString("identity received"); gReportDone = true; ()');
    L.Add('    } catch { case ex: Throwable => outp.writeU8(255); outp.writeString(String.valueOf(ex.getMessage)); () }');
    L.Add('  }');
    L.Add('  def probeServiceUid(): Boolean = {');
    L.Add('    val req = newDataHandle("LF_TEST_WHOAMI")');
    L.Add('    try {');
    L.Add('      try {');
    L.Add('        val res = call(CallAppName, req, 5000L)');
    L.Add('        try {');
    L.Add('          if res == null || res.isNil || res.size == 0 then false');
    L.Add('          else {');
    L.Add('            res.rewind()');
    L.Add('            if res.readU8() != 0 then false');
    L.Add('            else { val uid = res.readUid(); res.readString(); isValidUid(uid) }');
    L.Add('          }');
    L.Add('        } finally { if res != null && !res.isNil then res.close() }');
    L.Add('      } catch { case ex: Throwable => System.err.println("[INFO] whoami probe: " + ex.getMessage); false }');
    L.Add('    } finally { req.close() }');
    L.Add('  }');
    L.Add('  def askServiceCallMe(): Boolean = {');
    L.Add('    gReportDone = false; gReportValid = false');
    L.Add('    val req = newDataHandle("LF_TEST_ASK_SERVICE_CALL_ME")');
    L.Add('    try {');
    L.Add('      try {');
    L.Add('        req.writeString("LF_TEST_REPORT_SERVICE_IDENTITY"); req.rewind()');
    L.Add('        lingofuse.LingoFuse.notify(CallAppName, req)');
    L.Add('        val endAt = nowMs() + 5000L');
    L.Add('        while !gReportDone && nowMs() < endAt do gFw.pumpOnce(50)');
    L.Add('        if gReportDone && gReportValid then { gServiceUid = gReportUid; gHasUid = true; true } else false');
    L.Add('      } catch { case ex: Throwable => System.err.println("[INFO] ask_service_call_me: " + ex.getMessage); false }');
    L.Add('    } finally { req.close() }');
    L.Add('  }');
    L.Add('  def failExit(app: AppHandle, msg: String): Unit = { System.err.println("[FATAL] " + msg); if app != null then app.close(); shutdown(); System.exit(1) }');
    L.Add('  def main(args: Array[String]): Unit = {');
    L.Add('    println("=== ' + U + ' ABI client test (Scala) ===")');
    L.Add('    println("Endpoint: " + CallEndpoint)');
    L.Add('    if !isLoaded() then {');
    L.Add('      val rt = Option(System.getenv("LF_RUNTIME")).filter(_.nonEmpty).getOrElse("LingoFuse64.dll")');
    L.Add('      if !loadRuntime(rt) then { System.err.println("[FATAL] LingoFuse64.dll not found: " + lastError()); System.exit(1) }');
    L.Add('    }');
    L.Add('    setQuiet(true); setOverlapConnection(true); setWaitConnectionReadyOk(false); resetPrepare()');
    L.Add('    val fw = new Framework()');
    L.Add('    gFw = fw');
    L.Add('    val clientApp = fw.newApp(ClientAppName, "client test app")');
    L.Add('    fw.registerCall(clientApp, "LF_TEST_REPORT_SERVICE_IDENTITY", "report identity", (i, o) => cbReportIdentity(i, o))');
    L.Add('    if prepareClient(CallEndpoint, clientApp) < 0 then failExit(null, "prepare_client failed")');
    L.Add('    if !prepareDone() then failExit(null, "prepare_done failed")');
    L.Add('    println("[READY] Client online")');
    L.Add('    if waitForApi(CallAppName, "AddInt", 20000) then println("[OK] service app visible") else System.err.println("[WARN] service not detected; proceeding anyway")');
    L.Add('    if probeServiceUid() then println("[OK] service reachable (whoami)") else System.err.println("[WARN] whoami probe failed")');
    L.Add('    if askServiceCallMe() then println("[OK] service callback probe; UID captured") else System.err.println("[WARN] no service UID; UID tests will be skipped")');
    L.Add('    sleepMs(500)');
    for i := 0 to High(Funcs) do
    begin
      F := Funcs[i]; Api := LowerFirst(Names[i]); Args := '';
      for j := 0 to High(F.Params) do
      begin
        if Args <> '' then Args := Args + ', ';
        Args := Args + SampleArg(F.Params[j].PascalType, j + 1);
      end;
      if F.IsFunction then
      begin
        L.Add('    try { ' + CallPkg + '.' + Api + '(' + Args + '); reportPass("' + Names[i].Text + '(app)") } catch { case ex: Throwable => reportFail("' + Names[i].Text + '(app)", String.valueOf(ex.getMessage)) }');
        L.Add('    runAsync[' + ScType(F.ReturnType) + ']("' + Names[i].Text + '(app_async)", cb => ' + CallPkg + '.' + Api + 'Async(fw' + ScIf(Args <> '', ', ' + Args, '') + ', cb))');
        L.Add('    if gHasUid then { try { ' + CallPkg + '.' + Api + 'Uid(gServiceUid' + ScIf(Args <> '', ', ' + Args, '') + '); reportPass("' + Names[i].Text + '(uid)") } catch { case ex: Throwable => reportFail("' + Names[i].Text + '(uid)", String.valueOf(ex.getMessage)) } } else reportSkip("' + Names[i].Text + '(uid)", "no service UID")');
        L.Add('    if gHasUid then runAsync[' + ScType(F.ReturnType) + ']("' + Names[i].Text + '(uid_async)", cb => ' + CallPkg + '.' + Api + 'UidAsync(fw, gServiceUid' + ScIf(Args <> '', ', ' + Args, '') + ', cb)) else reportSkip("' + Names[i].Text + '(uid_async)", "no service UID")');
        L.Add('    try { ' + CallPkg + '.' + Api + 'P2p(CallP2PName' + ScIf(Args <> '', ', ' + Args, '') + '); reportPass("' + Names[i].Text + '(p2pname)") } catch { case ex: Throwable => reportFail("' + Names[i].Text + '(p2pname)", String.valueOf(ex.getMessage)) }');
        L.Add('    runAsync[' + ScType(F.ReturnType) + ']("' + Names[i].Text + '(p2pname_async)", cb => ' + CallPkg + '.' + Api + 'P2pAsync(fw, CallP2PName' + ScIf(Args <> '', ', ' + Args, '') + ', cb))');
      end
      else
      begin
        L.Add('    try { ' + CallPkg + '.' + Api + '(' + Args + '); reportPass("' + Names[i].Text + '(app)") } catch { case ex: Throwable => reportFail("' + Names[i].Text + '(app)", String.valueOf(ex.getMessage)) }');
        L.Add('    try { ' + CallPkg + '.' + Api + 'SeqNotify(' + Args + '); reportPass("' + Names[i].Text + '(app_seqnotify)") } catch { case ex: Throwable => reportFail("' + Names[i].Text + '(app_seqnotify)", String.valueOf(ex.getMessage)) }');
        L.Add('    if gHasUid then { try { ' + CallPkg + '.' + Api + 'Uid(gServiceUid' + ScIf(Args <> '', ', ' + Args, '') + '); reportPass("' + Names[i].Text + '(uid)") } catch { case ex: Throwable => reportFail("' + Names[i].Text + '(uid)", String.valueOf(ex.getMessage)) } } else reportSkip("' + Names[i].Text + '(uid)", "no service UID")');
        L.Add('    try { ' + CallPkg + '.' + Api + 'P2p(CallP2PName' + ScIf(Args <> '', ', ' + Args, '') + '); reportPass("' + Names[i].Text + '(p2pname)") } catch { case ex: Throwable => reportFail("' + Names[i].Text + '(p2pname)", String.valueOf(ex.getMessage)) }');
      end;
    end;
    L.Add('    println("Passed: " + gPass + ", Failed: " + gFail + ", Skipped: " + gSkip)');
    L.Add('    clientApp.close(); shutdown()');
    L.Add('    if gFail == 0 then { println("[OK] Client test complete"); System.exit(0) } else { System.err.println("[FAIL] Client test failed"); System.exit(1) }');
    L.Add('  }');
    L.Add('}');
    Result := L;
  finally Names.Free; end;
end;

function GenerateABITestSetupScala(Model: TPascal_Func_Model): TPascalStringList;
var L: TPascalStringList; N: string;
begin
  Result := nil; if Model = nil then Exit; if Model.UnitName.Len = 0 then Exit;
  N := MakeApiName(Model.UnitName).Text; L := TPascalStringList.Create;
  try
    L.Add('# setup_scala_tests.ps1 -- generated by LingoFuse pascal_c_to_abi (Scala)');
    L.Add('$ErrorActionPreference = "Stop"');
    L.Add('$dir = Split-Path -Parent $MyInvocation.MyCommand.Path');
    L.Add('$scalaHome = if ($env:LF_SCALA_HOME) { $env:LF_SCALA_HOME } else { "D:\\Temp\\lf\\toolchains\\scala\\scala3-3.10.1-x86_64-pc-win32" }');
    L.Add('$java = if ($env:LF_JAVA) { $env:LF_JAVA } else { "C:\\Java\\jdk-26.0.2\\bin\\java.exe" }');
    L.Add('$build = "D:\\Temp\\lf\\scala\\build"');
    L.Add('$cp = (Get-Content (Join-Path $build "cp.txt") -Raw).Trim()');
    L.Add('$classes = Join-Path $dir "classes"; New-Item -ItemType Directory -Path $classes -Force | Out-Null');
    L.Add('$srcs = @((Join-Path $dir "LingoFuse.scala"), (Join-Path $dir "' + N + '_abi_service.scala"), (Join-Path $dir "' + N + '_abi_call.scala"), (Join-Path $dir "' + N + '_abi_service_test.scala"), (Join-Path $dir "' + N + '_abi_call_test.scala"))');
    L.Add('& $java -cp $cp dotty.tools.dotc.Main -classpath $cp -d $classes @srcs');
    L.Add('if ($LASTEXITCODE -ne 0) { throw "scalac failed" }');
    L.Add('$env:LF_BRIDGE = Join-Path $build "lf_bridge.dll"');
    L.Add('$env:LF_RUNTIME = if ($env:LF_RUNTIME) { $env:LF_RUNTIME } else { "X:/LingoFuse/Binary/LingoFuse64.dll" }');
    L.Add('$runCp = "$classes;$cp"');
    L.Add('Write-Host "Service: & $java -cp $runCp ' + N + '_abi_service_test"');
    L.Add('Write-Host "Client : & $java -cp $runCp ' + N + '_abi_call_test"');
    Result := L;
  finally end;
end;

initialization
  RegisterGenerator('scala', 'xxx_abi_service.scala', gkService, 'Scala ABI service implementation', @GenerateABIServiceScalaCode);
  RegisterGenerator('scala', 'xxx_abi_call.scala', gkCall, 'Scala ABI call implementation', @GenerateABICallScalaCode);
  RegisterGenerator('scala', 'xxx_abi_service_test.scala', gkTest, 'Scala ABI service test program', @GenerateABIServiceTestScalaCode);
  RegisterGenerator('scala', 'xxx_abi_call_test.scala', gkTest, 'Scala ABI call test program', @GenerateABICallTestScalaCode);
  RegisterGenerator('scala', 'setup_scala_tests.ps1', gkScript, 'Scala ABI test setup script', @GenerateABITestSetupScala);
end.