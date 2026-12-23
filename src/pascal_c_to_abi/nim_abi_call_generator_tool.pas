unit nim_abi_call_generator_tool;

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

function GenerateABICallNimCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_Nim_Decl(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'int32'
  else if T.Same('int64') then Result := 'int64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'uint32'
  else if T.Same('word') then Result := 'uint16'
  else if T.Same('smallint') then Result := 'int16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'int8'
  else if T.Same('byte') then Result := 'uint8'
  else if T.Same('uint64') then Result := 'uint64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'float64'
  else if T.Same('single') then Result := 'float32'
  else if IsStringABIType(T) then Result := 'string'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := 'seq[byte]'
  else Result := '';
end;

function ABI_Type_To_Nim_Read_Func(const T: TP_String): TP_String;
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

function ABI_Type_To_Nim_Write_Func(const T: TP_String): TP_String;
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
  Result := ABI_Type_To_Nim_Decl(T) <> '';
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

function MakeSafeNimParam(const Name: TP_String; Index: integer): TP_String;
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

function NimStrLit(const S: TP_String): TP_String;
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

function BuildParamDecl(const F: TFunctionStructure; const Extra: string): string;
var
  i: integer;
begin
  Result := Extra;
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + MakeSafeNimParam(F.Params[i].Name, i).Text + ': ' +
      ABI_Type_To_Nim_Decl(F.Params[i].PascalType).Text;
  end;
end;

procedure EmitParamWrites(Lines: TPascalStringList; const F: TFunctionStructure);
var
  i: integer;
  PName: TP_String;
begin
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeNimParam(F.Params[i].Name, i);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('    writeBlobField(param, ' + PName + ')')
    else
      Lines.Add('    param.' + ABI_Type_To_Nim_Write_Func(F.Params[i].PascalType) + '(' + PName + ')');
  end;
end;

procedure EmitSyncFunction(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl, TargetExpr, TargetKind: string);
var
  RetType, ReadExpr: TP_String;
begin
  RetType := ABI_Type_To_Nim_Decl(F.ReturnType);
  Lines.Add('proc ' + ProcName + '*(' + BuildParamDecl(F, ExtraDecl) + '): ' + RetType + ' =');
  Lines.Add('  let param = newDataHandle(' + NimStrLit(ApiName) + ')');
  Lines.Add('  try:');
  EmitParamWrites(Lines, F);
  Lines.Add('    param.resetCursor()');
  if TargetKind = 'app' then
    Lines.Add('    let res = call(ABI_TargetApp, param, ABI_TimeoutMs)')
  else if TargetKind = 'uid' then
    Lines.Add('    let res = callUid(p_uid, param, ABI_TimeoutMs)')
  else
    Lines.Add('    let res = callP2PName(p_p2pName, param, ABI_TimeoutMs)');
  Lines.Add('    try:');
  Lines.Add('      checkResponseStatus(res, ' + NimStrLit(ApiName) + ')');
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
    ReadExpr := 'readBlobField(res)'
  else
    ReadExpr := 'res.' + ABI_Type_To_Nim_Read_Func(F.ReturnType);
  Lines.Add('      result = ' + ReadExpr);
  Lines.Add('    finally:');
  Lines.Add('      res.close()');
  Lines.Add('  finally:');
  Lines.Add('    param.close()');
  Lines.Add('');
end;

procedure EmitAsyncFunction(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl, DispatchExpr: string);
var
  RetType, ReadExpr: TP_String;
  AllParams: string;
begin
  RetType := ABI_Type_To_Nim_Decl(F.ReturnType);
  AllParams := BuildParamDecl(F, ExtraDecl);
  if AllParams <> '' then AllParams := AllParams + ', ';
  AllParams := AllParams + 'onResult: proc(ok: bool, value: ' + RetType.Text + ', err: string)';
  Lines.Add('proc ' + ProcName + '*(' + AllParams + '): bool =');
  Lines.Add('  let param = newDataHandle(' + NimStrLit(ApiName) + ')');
  Lines.Add('  try:');
  EmitParamWrites(Lines, F);
  Lines.Add('    param.resetCursor()');
  Lines.Add('    result = ' + DispatchExpr + ', param, proc(res: DataHandle) =');
  Lines.Add('      try:');
  Lines.Add('        checkResponseStatus(res, ' + NimStrLit(ApiName) + ')');
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
    ReadExpr := 'readBlobField(res)'
  else
    ReadExpr := 'res.' + ABI_Type_To_Nim_Read_Func(F.ReturnType);
  Lines.Add('        let v = ' + ReadExpr);
  Lines.Add('        onResult(true, v, "")');
  Lines.Add('      except CatchableError as e:');
  Lines.Add('        onResult(false, default(' + RetType + '), e.msg)');
  Lines.Add('    )');
  Lines.Add('  finally:');
  Lines.Add('    param.close()');
  Lines.Add('');
end;

procedure EmitNotifyProc(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl, DispatchExpr: string);
begin
  Lines.Add('proc ' + ProcName + '*(' + BuildParamDecl(F, ExtraDecl) + ') =');
  Lines.Add('  let param = newDataHandle(' + NimStrLit(ApiName) + ')');
  Lines.Add('  try:');
  EmitParamWrites(Lines, F);
  Lines.Add('    param.resetCursor()');
  Lines.Add('    ' + DispatchExpr + ', param)');
  Lines.Add('  finally:');
  Lines.Add('    param.close()');
  Lines.Add('');
end;

function GenerateABICallNimCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add('# Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('import lingofuse');
    Lines.Add('');
    Lines.Add('const');
    Lines.Add('  ABI_TargetApp* = ' + NimStrLit(TargetApp));
    Lines.Add('  ABI_TimeoutMs* = 5000''u64');
    Lines.Add('  AbiStatusOK = 0x00''u8');
    Lines.Add('  AbiStatusError = 0xFF''u8');
    Lines.Add('');
    Lines.Add('proc writeBlobField(h: DataHandle; data: seq[byte]) =');
    Lines.Add('  if data.len > 2147483647:');
    Lines.Add('    raise newException(LfCallError, "blob too large")');
    Lines.Add('  h.writeInt32(int32(data.len))');
    Lines.Add('  if data.len > 0:');
    Lines.Add('    h.writeBuffer(addr data[0], data.len)');
    Lines.Add('');
    Lines.Add('proc readBlobField(h: DataHandle): seq[byte] =');
    Lines.Add('  let n = int(h.readInt32)');
    Lines.Add('  if n < 0:');
    Lines.Add('    raise newException(LfCallError, "invalid blob length")');
    Lines.Add('  result = newSeq[byte](n)');
    Lines.Add('  if n > 0:');
    Lines.Add('    let got = h.readBuffer(addr result[0], n)');
    Lines.Add('    if got != n:');
    Lines.Add('      raise newException(LfCallError, "blob truncated")');
    Lines.Add('');
    Lines.Add('proc checkResponseStatus(res: DataHandle; apiName: string) =');
    Lines.Add('  if res.isNil:');
    Lines.Add('    raise newException(LfCallError, "ABI call [" & apiName & "] returned nil handle")');
    Lines.Add('  if res.size == 0:');
    Lines.Add('    raise newException(LfCallError, "ABI call [" & apiName & "] returned empty (timeout or target not found)")');
    Lines.Add('  res.pos = 0');
    Lines.Add('  let status = res.readUInt8');
    Lines.Add('  if status != AbiStatusOK:');
    Lines.Add('    let msg = res.readString');
    Lines.Add('    raise newException(LfCallError, "ABI call [" & apiName & "] failed: " & msg)');
    Lines.Add('');

    for i := 0 to High(Funcs) do
    begin
      ApiName := ApiNames[i];
      BaseName := MakeLowerFirst(ApiName);
      if Funcs[i].IsFunction then
      begin
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName, '', '', 'app');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'Async', '',
          'asyncCall(ABI_TargetApp');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'AsyncSeq', '',
          'asyncSequencedCall(ABI_TargetApp');
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName + 'Uid', 'p_uid: TP2P_UID', '', 'uid');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'UidAsync', 'p_uid: TP2P_UID',
          'asyncCallUid(p_uid');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'UidAsyncSeq', 'p_uid: TP2P_UID',
          'asyncSequencedCallUid(p_uid');
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName + 'P2PName', 'p_p2pName: string', '', 'p2p');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'P2PNameAsync', 'p_p2pName: string',
          'asyncCallP2PName(p_p2pName');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'P2PNameAsyncSeq', 'p_p2pName: string',
          'asyncSequencedCallP2PName(p_p2pName');
      end
      else
      begin
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName, '', 'notify(ABI_TargetApp');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'SeqNotify', '',
          'sequencedNotify(ABI_TargetApp');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'UidNotify', 'p_uid: TP2P_UID',
          'notifyUid(p_uid');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'UidSeqNotify', 'p_uid: TP2P_UID',
          'sequencedNotifyUid(p_uid');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'P2PNameNotify', 'p_p2pName: string',
          'notifyP2PName(p_p2pName');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'P2PNameSeqNotify', 'p_p2pName: string',
          'sequencedNotifyP2PName(p_p2pName');
      end;
    end;

    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('nim', 'xxx_abi_call.nim', gkCall,
    'Nim ABI call implementation', @GenerateABICallNimCode);
end.