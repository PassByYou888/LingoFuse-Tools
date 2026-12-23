unit kotlin_abi_call_generator_tool;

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

function GenerateABICallKotlinCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_Kotlin_Decl(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'Int'
  else if T.Same('int64') then Result := 'Long'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'Long'
  else if T.Same('word') then Result := 'Int'
  else if T.Same('smallint') then Result := 'Short'
  else if T.Same('shortint') or T.Same('int8') then Result := 'Byte'
  else if T.Same('byte') then Result := 'Int'
  else if T.Same('uint64') then Result := 'Long'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'Double'
  else if T.Same('single') then Result := 'Float'
  else if IsStringABIType(T) then Result := 'String'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := 'ByteArray'
  else Result := '';
end;

function ABI_Type_To_Kotlin_Read_Func(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'readInt32'
  else if T.Same('int64') then Result := 'readInt64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'readUInt32'
  else if T.Same('word') then Result := 'readUInt16'
  else if T.Same('smallint') then Result := 'readInt16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'readInt8'
  else if T.Same('byte') then Result := 'readUInt8'
  else if T.Same('uint64') then Result := 'readUInt64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'readDouble'
  else if T.Same('single') then Result := 'readSingle'
  else if IsStringABIType(T) then Result := 'readString'
  else Result := '';
end;

function ABI_Type_To_Kotlin_Write_Func(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'writeInt32'
  else if T.Same('int64') then Result := 'writeInt64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'writeUInt32'
  else if T.Same('word') then Result := 'writeUInt16'
  else if T.Same('smallint') then Result := 'writeInt16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'writeInt8'
  else if T.Same('byte') then Result := 'writeUInt8'
  else if T.Same('uint64') then Result := 'writeUInt64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'writeDouble'
  else if T.Same('single') then Result := 'writeSingle'
  else if IsStringABIType(T) then Result := 'writeString'
  else Result := '';
end;

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := ABI_Type_To_Kotlin_Decl(T) <> '';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeLowerFirst(const S: TP_String): TP_String;
var
  T: string;
begin
  T := S.Text;
  if (Length(T) > 0) and (T[1] >= 'A') and (T[1] <= 'Z') then
    T[1] := Chr(Ord(T[1]) + 32);
  Result := T;
end;

function MakeSafeKotlinParam(const Name: TP_String; Index: integer): TP_String;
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

function KotlinStrLit(const S: TP_String): TP_String;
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
    else if c = '$' then
    begin
      Result.Append('\');
      Result.Append('$');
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

function DefaultValueForDecl(const Decl: TP_String): string;
begin
  if Decl = 'Int' then Result := '0'
  else if Decl = 'Long' then Result := '0L'
  else if Decl = 'Short' then Result := '0.toShort()'
  else if Decl = 'Byte' then Result := '0.toByte()'
  else if Decl = 'Double' then Result := '0.0'
  else if Decl = 'Float' then Result := '0.0f'
  else if Decl = 'String' then Result := '""'
  else if Decl = 'ByteArray' then Result := 'ByteArray(0)'
  else Result := '0';
end;

function ParamDecls(const F: TFunctionStructure; const Lead: string): TP_String;
var
  i: integer;
begin
  Result := Lead;
  for i := 0 to High(F.Params) do
  begin
    if Result.Len > 0 then Result.Append(', ');
    Result.Append(MakeSafeKotlinParam(F.Params[i].Name, i) + ': ' +
      ABI_Type_To_Kotlin_Decl(F.Params[i].PascalType));
  end;
end;

function ParamCallArgs(const F: TFunctionStructure; const Lead: string): TP_String;
var
  i: integer;
begin
  Result := Lead;
  for i := 0 to High(F.Params) do
  begin
    if Result.Len > 0 then Result.Append(', ');
    Result.Append(MakeSafeKotlinParam(F.Params[i].Name, i));
  end;
end;

procedure EmitParamWrites(Lines: TPascalStringList; const F: TFunctionStructure);
var
  i: integer;
  PName: TP_String;
begin
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeKotlinParam(F.Params[i].Name, i);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('        writeBlobField(param, ' + PName + ')')
    else
      Lines.Add('        param.' + ABI_Type_To_Kotlin_Write_Func(F.Params[i].PascalType) + '(' + PName + ')');
  end;
end;

function TargetExprForKind(const Kind, ParamName: string): string;
begin
  if Kind = 'app' then
    Result := 'Target.App(ABI_TARGET_APP)'
  else if Kind = 'uid' then
    Result := 'Target.Uid(' + ParamName + ')'
  else
    Result := 'Target.P2p(' + ParamName + ')';
end;

procedure EmitSyncFunction(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl, TargetKind: string);
var
  RetDecl, CallArgs, TargetExpr: TP_String;
begin
  RetDecl := ABI_Type_To_Kotlin_Decl(F.ReturnType);
  Lines.Add('fun ' + ProcName + '(' + ParamDecls(F, ExtraDecl) + '): ' + RetDecl + ' {');
  Lines.Add('    val param = DataHandle(' + KotlinStrLit(ApiName) + ')');
  Lines.Add('    try {');
  EmitParamWrites(Lines, F);
  Lines.Add('        param.position = 0L');
  if TargetKind = 'app' then
    TargetExpr := 'Target.App(ABI_TARGET_APP)'
  else if TargetKind = 'uid' then
    TargetExpr := 'Target.Uid(p_uid)'
  else
    TargetExpr := 'Target.P2p(p_p2pName)';
  Lines.Add('        val res = Framework.call(' + TargetExpr + ', param, ABI_TIMEOUT_MS)');
  Lines.Add('        try {');
  Lines.Add('            if (res.size == 0L) throw RuntimeException("ABI call [' + ApiName + '] returned empty (timeout or target not found)")');
  Lines.Add('            res.position = 0L');
  Lines.Add('            if (res.readUInt8() != 0) {');
  Lines.Add('                val msg = res.readString()');
  Lines.Add('                throw RuntimeException("ABI call [' + ApiName + '] failed: " + msg)');
  Lines.Add('            }');
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
    Lines.Add('            return readBlobField(res)')
  else
    Lines.Add('            return res.' + ABI_Type_To_Kotlin_Read_Func(F.ReturnType) + '()');
  Lines.Add('        } finally {');
  Lines.Add('            res.close()');
  Lines.Add('        }');
  Lines.Add('    } finally {');
  Lines.Add('        param.close()');
  Lines.Add('    }');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitAsyncFunction(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl, TargetKind, DispatchFunc: string);
var
  RetDecl, CBArgs, TargetExpr: TP_String;
begin
  RetDecl := ABI_Type_To_Kotlin_Decl(F.ReturnType);
  CBArgs := ParamDecls(F, ExtraDecl);
  if CBArgs.Len > 0 then CBArgs.Append(', ');
  CBArgs.Append('cb: (Boolean, ' + RetDecl + ', String) -> Unit');
  Lines.Add('fun ' + ProcName + '(' + CBArgs + '): Boolean {');
  Lines.Add('    val param = DataHandle(' + KotlinStrLit(ApiName) + ')');
  Lines.Add('    try {');
  EmitParamWrites(Lines, F);
  Lines.Add('        param.position = 0L');
  if TargetKind = 'app' then
    TargetExpr := 'Target.App(ABI_TARGET_APP)'
  else if TargetKind = 'uid' then
    TargetExpr := 'Target.Uid(p_uid)'
  else
    TargetExpr := 'Target.P2p(p_p2pName)';
  Lines.Add('        val task = Framework.' + DispatchFunc + '(' + TargetExpr + ', param) ?: return false');
  Lines.Add('        val worker = Thread {');
  Lines.Add('            try {');
  Lines.Add('                val r = task.await(ABI_TIMEOUT_MS)');
  Lines.Add('                if (!r.isSuccess) {');
  Lines.Add('                    val err = (r as? AsyncResult.Failure)?.error');
  Lines.Add('                    cb(false, ' + DefaultValueForDecl(RetDecl) + ', err?.message ?: "async failure")');
  Lines.Add('                } else {');
  Lines.Add('                    try {');
  Lines.Add('                        val rd = AbiReader(r.bytesOrEmpty())');
  Lines.Add('                        checkAbi(rd, ' + KotlinStrLit(ApiName) + ')');
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
    Lines.Add('                        val v = rd.readBlob()')
  else
    Lines.Add('                        val v = rd.' + ABI_Type_To_Kotlin_Read_Func(F.ReturnType) + '()');
  Lines.Add('                        cb(true, v, "")');
  Lines.Add('                    } catch (e: Throwable) {');
  Lines.Add('                        cb(false, ' + DefaultValueForDecl(RetDecl) + ', e.message ?: e.toString())');
  Lines.Add('                    }');
  Lines.Add('                }');
  Lines.Add('            } catch (e: Throwable) {');
  Lines.Add('                cb(false, ' + DefaultValueForDecl(RetDecl) + ', e.message ?: e.toString())');
  Lines.Add('            }');
  Lines.Add('        }');
  Lines.Add('        worker.isDaemon = true');
  Lines.Add('        worker.start()');
  Lines.Add('        return true');
  Lines.Add('    } finally {');
  Lines.Add('        param.close()');
  Lines.Add('    }');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitNotifyProc(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl, TargetKind, DispatchFunc: string);
var
  TargetExpr: TP_String;
begin
  Lines.Add('fun ' + ProcName + '(' + ParamDecls(F, ExtraDecl) + ') {');
  Lines.Add('    val param = DataHandle(' + KotlinStrLit(ApiName) + ')');
  Lines.Add('    try {');
  EmitParamWrites(Lines, F);
  Lines.Add('        param.position = 0L');
  if TargetKind = 'app' then
    TargetExpr := 'Target.App(ABI_TARGET_APP)'
  else if TargetKind = 'uid' then
    TargetExpr := 'Target.Uid(p_uid)'
  else
    TargetExpr := 'Target.P2p(p_p2pName)';
  Lines.Add('        Framework.' + DispatchFunc + '(' + TargetExpr + ', param)');
  Lines.Add('    } finally {');
  Lines.Add('        param.close()');
  Lines.Add('    }');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitReaderSupport(Lines: TPascalStringList);
begin
  Lines.Add('class AbiReader(private val bytes: ByteArray) {');
  Lines.Add('    private var pos: Int = 0');
  Lines.Add('    private fun take(n: Int): Int {');
  Lines.Add('        if (n < 0 || pos + n > bytes.size) throw RuntimeException("ABI response truncated")');
  Lines.Add('        val at = pos');
  Lines.Add('        pos += n');
  Lines.Add('        return at');
  Lines.Add('    }');
  Lines.Add('    fun readUInt8(): Int = bytes[take(1)].toInt() and 0xFF');
  Lines.Add('    fun readInt8(): Byte = bytes[take(1)]');
  Lines.Add('    fun readInt16(): Short {');
  Lines.Add('        val i = take(2)');
  Lines.Add('        return (((bytes[i].toInt() and 0xFF) or ((bytes[i + 1].toInt() and 0xFF) shl 8))).toShort()');
  Lines.Add('    }');
  Lines.Add('    fun readUInt16(): Int = readInt16().toInt() and 0xFFFF');
  Lines.Add('    fun readInt32(): Int {');
  Lines.Add('        val i = take(4)');
  Lines.Add('        return (bytes[i].toInt() and 0xFF) or');
  Lines.Add('            ((bytes[i + 1].toInt() and 0xFF) shl 8) or');
  Lines.Add('            ((bytes[i + 2].toInt() and 0xFF) shl 16) or');
  Lines.Add('            ((bytes[i + 3].toInt() and 0xFF) shl 24)');
  Lines.Add('    }');
  Lines.Add('    fun readUInt32(): Long = readInt32().toLong() and 0xFFFFFFFFL');
  Lines.Add('    fun readInt64(): Long {');
  Lines.Add('        val i = take(8)');
  Lines.Add('        var v = 0L');
  Lines.Add('        for (b in 0 until 8) v = v or ((bytes[i + b].toLong() and 0xFFL) shl (b * 8))');
  Lines.Add('        return v');
  Lines.Add('    }');
  Lines.Add('    fun readUInt64(): Long = readInt64()');
  Lines.Add('    fun readSingle(): Float = java.lang.Float.intBitsToFloat(readInt32())');
  Lines.Add('    fun readDouble(): Double = java.lang.Double.longBitsToDouble(readInt64())');
  Lines.Add('    fun readString(): String {');
  Lines.Add('        val start = pos');
  Lines.Add('        var end = start');
  Lines.Add('        while (end < bytes.size && bytes[end].toInt() != 0) end++');
  Lines.Add('        val s = String(bytes, start, end - start, Charsets.UTF_8)');
  Lines.Add('        pos = if (end < bytes.size) end + 1 else end');
  Lines.Add('        return s');
  Lines.Add('    }');
  Lines.Add('    fun readBlob(): ByteArray {');
  Lines.Add('        val n = readInt32()');
  Lines.Add('        if (n < 0) throw RuntimeException("invalid blob length")');
  Lines.Add('        val at = take(n)');
  Lines.Add('        return bytes.copyOfRange(at, at + n)');
  Lines.Add('    }');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('fun checkAbi(rd: AbiReader, apiName: String) {');
  Lines.Add('    if (rd.readUInt8() != 0) {');
  Lines.Add('        val msg = rd.readString()');
  Lines.Add('        throw RuntimeException("ABI call [" + apiName + "] failed: " + msg)');
  Lines.Add('    }');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABICallKotlinCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, TargetApp, ApiName, BaseName: TP_String;
  i: integer;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  TargetApp := NormalizedUnit + '_abi';
  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('import lingofuse.DataHandle');
    Lines.Add('import lingofuse.Framework');
    Lines.Add('import lingofuse.address.Target');
    Lines.Add('import lingofuse.async.AsyncResult');
    Lines.Add('');
    Lines.Add('const val ABI_TARGET_APP: String = ' + KotlinStrLit(TargetApp));
    Lines.Add('const val ABI_TIMEOUT_MS: Long = 5000L');
    Lines.Add('');
    Lines.Add('fun writeBlobField(h: DataHandle, data: ByteArray) {');
    Lines.Add('    h.writeInt32(data.size)');
    Lines.Add('if (data.isNotEmpty()) h.writeBytes(data)');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('fun readBlobField(h: DataHandle): ByteArray {');
    Lines.Add('    val n = h.readInt32()');
    Lines.Add('    if (n < 0) throw RuntimeException("invalid blob length")');
    Lines.Add('    return if (n == 0) ByteArray(0) else h.readBytesExact(n)');
    Lines.Add('}');
    Lines.Add('');
    EmitReaderSupport(Lines);

    for i := 0 to High(Funcs) do
    begin
      ApiName := ApiNames[i];
      BaseName := MakeLowerFirst(ApiName);
      if Funcs[i].IsFunction then
      begin
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName, '', 'app');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'Async', '', 'app', 'asyncCall');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'AsyncSeq', '', 'app', 'asyncSequencedCall');
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName + 'Uid', 'p_uid: ByteArray', 'uid');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'UidAsync', 'p_uid: ByteArray', 'uid', 'asyncCall');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'UidAsyncSeq', 'p_uid: ByteArray', 'uid', 'asyncSequencedCall');
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName + 'P2PName', 'p_p2pName: String', 'p2p');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'P2PNameAsync', 'p_p2pName: String', 'p2p', 'asyncCall');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'P2PNameAsyncSeq', 'p_p2pName: String', 'p2p', 'asyncSequencedCall');
      end
      else
      begin
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName, '', 'app', 'notify');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'SeqNotify', '', 'app', 'sequencedNotify');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'UidNotify', 'p_uid: ByteArray', 'uid', 'notify');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'UidSeqNotify', 'p_uid: ByteArray', 'uid', 'sequencedNotify');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'P2PNameNotify', 'p_p2pName: String', 'p2p', 'notify');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'P2PNameSeqNotify', 'p_p2pName: String', 'p2p', 'sequencedNotify');
      end;
    end;

    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('kotlin', 'xxx_abi_call.kt', gkCall,
    'Kotlin ABI call implementation', @GenerateABICallKotlinCode);
end.
