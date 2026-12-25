unit d_abi_call_generator_tool;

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

function GenerateABICallDCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_D_Decl(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'int'
  else if T.Same('int64') then Result := 'long'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'uint'
  else if T.Same('word') then Result := 'ushort'
  else if T.Same('smallint') then Result := 'short'
  else if T.Same('shortint') or T.Same('int8') then Result := 'byte'
  else if T.Same('byte') then Result := 'ubyte'
  else if T.Same('uint64') then Result := 'ulong'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'double'
  else if T.Same('single') then Result := 'float'
  else if IsStringABIType(T) then Result := 'string'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := 'ubyte[]'
  else Result := '';
end;

function ABI_Type_To_D_Read(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'readI32'
  else if T.Same('int64') then Result := 'readI64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'readU32'
  else if T.Same('word') then Result := 'readU16'
  else if T.Same('smallint') then Result := 'readI16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'readI8'
  else if T.Same('byte') then Result := 'readU8'
  else if T.Same('uint64') then Result := 'readU64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'readF64'
  else if T.Same('single') then Result := 'readF32'
  else if IsStringABIType(T) then Result := 'readString'
  else Result := '';
end;

function ABI_Type_To_D_Write(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'writeI32'
  else if T.Same('int64') then Result := 'writeI64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'writeU32'
  else if T.Same('word') then Result := 'writeU16'
  else if T.Same('smallint') then Result := 'writeI16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'writeI8'
  else if T.Same('byte') then Result := 'writeU8'
  else if T.Same('uint64') then Result := 'writeU64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'writeF64'
  else if T.Same('single') then Result := 'writeF32'
  else if IsStringABIType(T) then Result := 'writeString'
  else Result := '';
end;

function ABI_Type_To_CallbackAlias(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'IntCallback'
  else if T.Same('int64') then Result := 'LongCallback'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'UIntCallback'
  else if T.Same('word') then Result := 'UShortCallback'
  else if T.Same('smallint') then Result := 'ShortCallback'
  else if T.Same('shortint') or T.Same('int8') then Result := 'ByteCallback'
  else if T.Same('byte') then Result := 'UByteCallback'
  else if T.Same('uint64') then Result := 'ULongCallback'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'DoubleCallback'
  else if T.Same('single') then Result := 'FloatCallback'
  else if IsStringABIType(T) then Result := 'StringCallback'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := 'BytesCallback'
  else Result := 'IntCallback';
end;

function MakeApiName(const FuncName: TP_String): TP_String;
begin
  Result := FuncName.ReplaceChar(#32#9'./\@', '_');
end;

function MakeLowerFirst(const S: TP_String): TP_String;
begin
  Result := S;
  if Result.Len > 0 then
  begin
    if (Result[1] >= 'A') and (Result[1] <= 'Z') then
      Result[1] := Chr(Ord(Result[1]) + 32);
  end;
end;

function MakePascalName(const S: TP_String): TP_String;
begin
  Result := MakeLowerFirst(S);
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

function DStrLit(const S: TP_String): TP_String;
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

function DefaultReturnExpr(const T: TP_String): TP_String;
begin
  if IsStringABIType(T) then Result := '""'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := '[]'
  else if IsFloatABIType(T) then Result := '0.0'
  else Result := '0';
end;

function ParamDeclList(const F: TFunctionStructure; const ExtraDecl: string): string;
var
  i: integer;
begin
  Result := ExtraDecl;
  for i := 0 to High(F.Params) do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + ABI_Type_To_D_Decl(F.Params[i].PascalType).Text + ' ' +
      MakeSafeParam(F.Params[i].Name, i).Text;
  end;
end;

procedure EmitParamWrites(Lines: TPascalStringList; const F: TFunctionStructure);
var
  i: integer;
  PName: TP_String;
begin
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeParam(F.Params[i].Name, i);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('    writeBlobField(param, ' + PName.Text + ');')
    else
      Lines.Add('    param.' + ABI_Type_To_D_Write(F.Params[i].PascalType).Text + '(' + PName.Text + ');');
  end;
end;

function ReturnReadExpr(const T: TP_String): TP_String;
begin
  if ABI_Type_Is_LF_Binary_Data(T) then
    Result := 'readBlobField(res)'
  else
    Result := 'res.' + ABI_Type_To_D_Read(T).Text + '()';
end;

procedure EmitSyncFunction(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl: string; const CallFn, TargetArg: TP_String);
var
  RetType: TP_String;
begin
  RetType := ABI_Type_To_D_Decl(F.ReturnType);
  Lines.Add(RetType.Text + ' ' + ProcName.Text + '(' + ParamDeclList(F, ExtraDecl) + ')');
  Lines.Add('{');
  Lines.Add('    auto param = newDataHandle(' + DStrLit(ApiName).Text + ');');
  Lines.Add('    scope(exit) param.close();');
  EmitParamWrites(Lines, F);
  Lines.Add('    param.rewind();');
  Lines.Add('    auto res = ' + CallFn.Text + '(' + TargetArg.Text + ', param, ABI_TimeoutMs);');
  Lines.Add('    scope(exit) res.close();');
  Lines.Add('    checkResponseStatus(res, ' + DStrLit(ApiName).Text + ');');
  Lines.Add('    return ' + ReturnReadExpr(F.ReturnType).Text + ';');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitAsyncFunction(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl, SendExpr, TargetArg: TP_String);
var
  RetType, CtxName, Alias: TP_String;
begin
  RetType := ABI_Type_To_D_Decl(F.ReturnType);
  Alias := ABI_Type_To_CallbackAlias(F.ReturnType);
  CtxName := ProcName + 'Ctx';
  Lines.Add('class ' + CtxName.Text);
  Lines.Add('{');
  Lines.Add('    ' + Alias.Text + ' cb;');
  Lines.Add('    void handle(int tag, DataHandle res)');
  Lines.Add('    {');
  Lines.Add('        bool ok = false;');
  Lines.Add('        ' + RetType.Text + ' value = ' + DefaultReturnExpr(F.ReturnType).Text + ';');
  Lines.Add('        string err = "";');
  Lines.Add('        try');
  Lines.Add('        {');
  Lines.Add('            auto owned = DataHandle(res.raw, res.api, true);');
  Lines.Add('            scope(exit) owned.close();');
  Lines.Add('            checkResponseStatus(owned, ' + DStrLit(ApiName).Text + ');');
  Lines.Add('            value = ' + ReturnReadExpr(F.ReturnType).Text + ';');
  Lines.Add('            ok = true;');
  Lines.Add('        }');
  Lines.Add('        catch (Exception e) { err = e.msg; }');
  Lines.Add('        if (cb !is null) cb(ok, value, err);');
  Lines.Add('    }');
  Lines.Add('}');
  Lines.Add('');
  Lines.Add('bool ' + ProcName.Text + '(Framework fw, ' + ParamDeclList(F, ExtraDecl) + ', ' + Alias.Text + ' onResult)');
  Lines.Add('{');
  Lines.Add('    auto param = newDataHandle(' + DStrLit(ApiName).Text + ');');
  Lines.Add('    bool writeOk = true;');
  Lines.Add('    try');
  Lines.Add('    {');
  EmitParamWrites(Lines, F);
  Lines.Add('        param.rewind();');
  Lines.Add('    }');
  Lines.Add('    catch (Exception e) { writeOk = false; }');
  Lines.Add('    if (!writeOk) { param.close(); if (onResult !is null) onResult(false, ' +
    DefaultReturnExpr(F.ReturnType).Text + ', "write failed"); return false; }');
  Lines.Add('    auto ctx = new ' + CtxName.Text + '();');
  Lines.Add('    ctx.cb = onResult;');
  Lines.Add('    auto tag = nextAsyncTag();');
  Lines.Add('    auto accepted = fw.' + SendExpr.Text + '(' + TargetArg.Text + ', param, tag, &ctx.handle);');
  Lines.Add('    param.close();');
  Lines.Add('    return accepted != 0;');
  Lines.Add('}');
  Lines.Add('');
end;

procedure EmitNotifyProc(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl: string; const NotifyFn, TargetArg: TP_String);
begin
  Lines.Add('void ' + ProcName.Text + '(' + ParamDeclList(F, ExtraDecl) + ')');
  Lines.Add('{');
  Lines.Add('    auto param = newDataHandle(' + DStrLit(ApiName).Text + ');');
  Lines.Add('    scope(exit) param.close();');
  EmitParamWrites(Lines, F);
  Lines.Add('    param.rewind();');
  Lines.Add('    ' + NotifyFn.Text + '(' + TargetArg.Text + ', param);');
  Lines.Add('}');
  Lines.Add('');
end;

function GenerateABICallDCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add('// Generated by LingoFuse pascal_c_to_abi (D). Do not edit by hand.');
    Lines.Add('module ' + NormalizedUnit.Text + '_abi_call;');
    Lines.Add('import lingofuse;');
    Lines.Add('');
    Lines.Add('enum string ABI_TargetApp = ' + DStrLit(TargetApp) + ';');
    Lines.Add('enum ulong ABI_TimeoutMs = 5000;');
    Lines.Add('enum ubyte AbiStatusOK = 0;');
    Lines.Add('');
    Lines.Add('alias IntCallback = void delegate(bool ok, int value, string err);');
    Lines.Add('alias LongCallback = void delegate(bool ok, long value, string err);');
    Lines.Add('alias UIntCallback = void delegate(bool ok, uint value, string err);');
    Lines.Add('alias UShortCallback = void delegate(bool ok, ushort value, string err);');
    Lines.Add('alias ShortCallback = void delegate(bool ok, short value, string err);');
    Lines.Add('alias ByteCallback = void delegate(bool ok, byte value, string err);');
    Lines.Add('alias UByteCallback = void delegate(bool ok, ubyte value, string err);');
    Lines.Add('alias ULongCallback = void delegate(bool ok, ulong value, string err);');
    Lines.Add('alias DoubleCallback = void delegate(bool ok, double value, string err);');
    Lines.Add('alias FloatCallback = void delegate(bool ok, float value, string err);');
    Lines.Add('alias StringCallback = void delegate(bool ok, string value, string err);');
    Lines.Add('alias BytesCallback = void delegate(bool ok, ubyte[] value, string err);');
    Lines.Add('');
    Lines.Add('private int g_nextTag = 1;');
    Lines.Add('private int nextAsyncTag() { auto t = g_nextTag; g_nextTag++; return t; }');
    Lines.Add('');
    Lines.Add('void writeBlobField(DataHandle h, const(ubyte)[] data)');
    Lines.Add('{');
    Lines.Add('    if (data.length > 2147483647) throw new Exception("blob too large");');
    Lines.Add('    h.writeI32(cast(int) data.length);');
    Lines.Add('    if (data.length > 0) h.writeBuffer(data);');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('ubyte[] readBlobField(DataHandle h)');
    Lines.Add('{');
    Lines.Add('    auto n = h.readI32();');
    Lines.Add('    if (n < 0) throw new Exception("invalid blob length");');
    Lines.Add('    if (n == 0) return [];');
    Lines.Add('    auto data = h.readBuffer(n);');
    Lines.Add('    if (data.length != cast(size_t) n) throw new Exception("blob truncated");');
    Lines.Add('    return data;');
    Lines.Add('}');
    Lines.Add('');
    Lines.Add('void checkResponseStatus(DataHandle res, string apiName)');
    Lines.Add('{');
    Lines.Add('    if (res.isNil()) throw new Exception("ABI call [" ~ apiName ~ "] returned nil handle");');
    Lines.Add('    if (res.size() == 0) throw new Exception("ABI call [" ~ apiName ~ "] returned empty (timeout or target not found)");');
    Lines.Add('    res.rewind();');
    Lines.Add('    auto status = res.readU8();');
    Lines.Add('    if (status != AbiStatusOK)');
    Lines.Add('    {');
    Lines.Add('        auto msg = res.readString();');
    Lines.Add('        throw new Exception("ABI call [" ~ apiName ~ "] failed: " ~ msg);');
    Lines.Add('    }');
    Lines.Add('}');
    Lines.Add('');

    for i := 0 to High(Funcs) do
    begin
      ApiName := ApiNames[i];
      BaseName := MakePascalName(ApiName);
      if Funcs[i].IsFunction then
      begin
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName, '', 'call', 'ABI_TargetApp');
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName + 'Uid', 'const(ubyte)[] uid',
          'uidCall', 'uid');
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName + 'P2pName', 'string p2p_name',
          'p2pNameCall', 'p2p_name');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'Async', '',
          'sendAsync', 'ABI_TargetApp');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'UidAsync', 'const(ubyte)[] uid',
          'sendUidAsync', 'uid');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'P2pNameAsync', 'string p2p_name',
          'sendP2pNameAsync', 'p2p_name');
      end
      else
      begin
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName, '', 'notify', 'ABI_TargetApp');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'SeqNotify', '', 'sequencedNotify', 'ABI_TargetApp');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'UidNotify', 'const(ubyte)[] uid',
          'uidNotify', 'uid');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'P2pNameNotify', 'string p2p_name',
          'p2pNameNotify', 'p2p_name');
      end;
    end;

    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('d', 'xxx_abi_call.d', gkCall,
    'D ABI call implementation', @GenerateABICallDCode);
end.