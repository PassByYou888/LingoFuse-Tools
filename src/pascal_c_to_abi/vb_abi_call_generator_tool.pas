unit vb_abi_call_generator_tool;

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

function GenerateABICallVBCode(Model: TPascal_Func_Model): TPascalStringList;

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

function ABI_Type_To_VB_Decl(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'Integer'
  else if T.Same('int64') then Result := 'Long'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'UInteger'
  else if T.Same('word') then Result := 'UShort'
  else if T.Same('smallint') then Result := 'Short'
  else if T.Same('shortint') or T.Same('int8') then Result := 'SByte'
  else if T.Same('byte') then Result := 'Byte'
  else if T.Same('uint64') then Result := 'ULong'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'Double'
  else if T.Same('single') then Result := 'Single'
  else if IsStringABIType(T) then Result := 'String'
  else if ABI_Type_Is_LF_Binary_Data(T) then Result := 'Byte()'
  else Result := '';
end;

function ABI_Type_To_VB_Read_Func(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'ReadInt32'
  else if T.Same('int64') then Result := 'ReadInt64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'ReadUInt32'
  else if T.Same('word') then Result := 'ReadUInt16'
  else if T.Same('smallint') then Result := 'ReadInt16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'ReadInt8'
  else if T.Same('byte') then Result := 'ReadUInt8'
  else if T.Same('uint64') then Result := 'ReadUInt64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'ReadDouble'
  else if T.Same('single') then Result := 'ReadSingle'
  else if IsStringABIType(T) then Result := 'ReadString'
  else Result := '';
end;

function ABI_Type_To_VB_Write_Func(const T: TP_String): TP_String;
begin
  if T.Same('integer') or T.Same('longint') then Result := 'WriteInt32'
  else if T.Same('int64') then Result := 'WriteInt64'
  else if T.Same('cardinal') or T.Same('dword') or T.Same('longword') then Result := 'WriteUInt32'
  else if T.Same('word') then Result := 'WriteUInt16'
  else if T.Same('smallint') then Result := 'WriteInt16'
  else if T.Same('shortint') or T.Same('int8') then Result := 'WriteInt8'
  else if T.Same('byte') then Result := 'WriteUInt8'
  else if T.Same('uint64') then Result := 'WriteUInt64'
  else if T.Same('double') or T.Same('extended') or T.Same('real') then Result := 'WriteDouble'
  else if T.Same('single') then Result := 'WriteSingle'
  else if IsStringABIType(T) then Result := 'WriteString'
  else Result := '';
end;

function IsSupportedABIType(const T: TP_String): boolean;
begin
  Result := ABI_Type_To_VB_Decl(T) <> '';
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

function SafeVBProcName(const S: TP_String): TP_String;
begin
  Result := S;
  if S.Same('sub') or S.Same('function') or S.Same('property') or S.Same('get') or
     S.Same('set') or S.Same('read') or S.Same('write') or S.Same('close') or
     S.Same('open') or S.Same('print') or S.Same('input') or S.Same('type') or
     S.Same('error') or S.Same('resume') or S.Same('declare') or S.Same('call') or
     S.Same('event') or S.Same('operator') or S.Same('delegate') or S.Same('class') or
     S.Same('module') or S.Same('string') or S.Same('object') or S.Same('default') or
     S.Same('new') or S.Same('delete') or S.Same('end') or S.Same('if') or
     S.Same('then') or S.Same('else') or S.Same('for') or S.Same('next') or
     S.Same('while') or S.Same('do') or S.Same('loop') or S.Same('return') or
     S.Same('exit') or S.Same('select') or S.Same('case') or S.Same('try') or
     S.Same('catch') or S.Same('finally') or S.Same('throw') or S.Same('using') or
     S.Same('with') or S.Same('namespace') or S.Same('interface') or S.Same('enum') or
     S.Same('structure') or S.Same('boolean') or S.Same('integer') or S.Same('long') or
     S.Same('short') or S.Same('byte') or S.Same('single') or S.Same('double') or
     S.Same('char') or S.Same('date') or S.Same('decimal') or S.Same('true') or
     S.Same('false') or S.Same('nothing') or S.Same('me') or S.Same('shared') or
     S.Same('static') or S.Same('dim') or S.Same('const') or S.Same('imports') or
     S.Same('inherits') or S.Same('implements') or S.Same('handles') or S.Same('async') or
     S.Same('await') or S.Same('yield') or S.Same('from') or S.Same('in') or
     S.Same('is') or S.Same('as') or S.Same('and') or S.Same('or') or
     S.Same('not') or S.Same('xor') or S.Same('mod') then
    Result := S + '_';
end;
function MakeSafeVBParam(const Name: TP_String; Index: integer): TP_String;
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

function VBStrLit(const S: TP_String): TP_String;
var
  i: integer;
  c: TP_Char;
begin
  Result := '"';
  for i := 1 to S.Len do
  begin
    c := S[i];
    if c = '"' then
      Result.Append('""')
    else if (c = #10) or (c = #13) or (c = #9) then
      Result.Append(' ')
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

function ParamDecls(const F: TFunctionStructure; const Lead: string): TP_String;
var
  i: integer;
begin
  Result := Lead;
  for i := 0 to High(F.Params) do
  begin
    if Result.Len > 0 then Result.Append(', ');
    Result.Append(MakeSafeVBParam(F.Params[i].Name, i) + ' As ' +
      ABI_Type_To_VB_Decl(F.Params[i].PascalType));
  end;
end;

procedure EmitParamWrites(Lines: TPascalStringList; const F: TFunctionStructure);
var
  i: integer;
  PName: TP_String;
begin
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeVBParam(F.Params[i].Name, i);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('            WriteBlobField(param, ' + PName + ')')
    else
      Lines.Add('            param.' + ABI_Type_To_VB_Write_Func(F.Params[i].PascalType) + '(' + PName + ')');
  end;
end;

function SyncTargetCall(const Kind: string): string;
begin
  if Kind = 'app' then Result := 'LfFramework.Call(ABI_TARGET_APP, param, ABI_TIMEOUT_MS)'
  else if Kind = 'uid' then Result := 'LfFramework.CallByUid(p_uid, param, ABI_TIMEOUT_MS)'
  else Result := 'LfFramework.CallByP2PName(p_p2pName, param, ABI_TIMEOUT_MS)';
end;

function AsyncTargetCall(const Kind, SeqFlag: string): string;
var
  Suffix: string;
begin
  if SeqFlag = 'seq' then Suffix := 'Sequenced' else Suffix := '';
  if Kind = 'app' then
    Result := 'LfFramework.Call' + Suffix + 'Async(ABI_TARGET_APP, param, ABI_TIMEOUT_MS)'
  else if Kind = 'uid' then
    Result := 'LfFramework.CallByUid' + Suffix + 'Async(p_uid, param, ABI_TIMEOUT_MS)'
  else
    Result := 'LfFramework.CallByP2PName' + Suffix + 'Async(p_p2pName, param, ABI_TIMEOUT_MS)';
end;

function NotifyTargetCall(const Kind, SeqFlag: string): string;
var
  SeqPref: string;
begin
  if SeqFlag = 'seq' then SeqPref := 'Sequenced' else SeqPref := '';
  if Kind = 'app' then
    Result := 'LfFramework.' + SeqPref + 'Notify(ABI_TARGET_APP, param)'
  else if Kind = 'uid' then
    Result := 'LfFramework.' + SeqPref + 'NotifyByUid(p_uid, param)'
  else
    Result := 'LfFramework.' + SeqPref + 'NotifyByP2PName(p_p2pName, param)';
end;

procedure EmitSyncFunction(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl, TargetKind: string);
var
  RetDecl: TP_String;
begin
  RetDecl := ABI_Type_To_VB_Decl(F.ReturnType);
  Lines.Add('    Public Function ' + ProcName + '(' + ParamDecls(F, ExtraDecl) + ') As ' + RetDecl);
  Lines.Add('        Dim param As New LfData(' + VBStrLit(ApiName) + ')');
  Lines.Add('        Try');
  EmitParamWrites(Lines, F);
  Lines.Add('            param.Position = 0');
  Lines.Add('            Dim res As LfData = ' + SyncTargetCall(TargetKind));
  Lines.Add('            Try');
  Lines.Add('                CheckResponse(res, ' + VBStrLit(ApiName) + ')');
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
    Lines.Add('                Return ReadBlobField(res)')
  else
    Lines.Add('                Return res.' + ABI_Type_To_VB_Read_Func(F.ReturnType) + '()');
  Lines.Add('            Finally');
  Lines.Add('                res.Dispose()');
  Lines.Add('            End Try');
  Lines.Add('        Finally');
  Lines.Add('            param.Dispose()');
  Lines.Add('        End Try');
  Lines.Add('    End Function');
  Lines.Add('');
end;

procedure EmitAsyncFunction(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl, TargetKind, SeqFlag: string);
var
  RetDecl: TP_String;
begin
  RetDecl := ABI_Type_To_VB_Decl(F.ReturnType);
  Lines.Add('    Public Async Function ' + ProcName + '(' + ParamDecls(F, ExtraDecl) + ') As Task(Of ' + RetDecl + ')');
  Lines.Add('        Dim param As New LfData(' + VBStrLit(ApiName) + ')');
  Lines.Add('        Try');
  EmitParamWrites(Lines, F);
  Lines.Add('            param.Position = 0');
  Lines.Add('            Dim res As LfData = Await ' + AsyncTargetCall(TargetKind, SeqFlag));
  Lines.Add('            Try');
  Lines.Add('                CheckResponse(res, ' + VBStrLit(ApiName) + ')');
  if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
    Lines.Add('                Return ReadBlobField(res)')
  else
    Lines.Add('                Return res.' + ABI_Type_To_VB_Read_Func(F.ReturnType) + '()');
  Lines.Add('            Finally');
  Lines.Add('                res.Dispose()');
  Lines.Add('            End Try');
  Lines.Add('        Finally');
  Lines.Add('            param.Dispose()');
  Lines.Add('        End Try');
  Lines.Add('    End Function');
  Lines.Add('');
end;

procedure EmitNotifyProc(Lines: TPascalStringList;
  const F: TFunctionStructure; const ApiName, ProcName: TP_String;
  const ExtraDecl, TargetKind, SeqFlag: string);
begin
  Lines.Add('    Public Sub ' + ProcName + '(' + ParamDecls(F, ExtraDecl) + ')');
  Lines.Add('        Dim param As New LfData(' + VBStrLit(ApiName) + ')');
  Lines.Add('        Try');
  EmitParamWrites(Lines, F);
  Lines.Add('            param.Position = 0');
  Lines.Add('            ' + NotifyTargetCall(TargetKind, SeqFlag));
  Lines.Add('        Finally');
  Lines.Add('            param.Dispose()');
  Lines.Add('        End Try');
  Lines.Add('    End Sub');
  Lines.Add('');
end;

function GenerateABICallVBCode(Model: TPascal_Func_Model): TPascalStringList;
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
    Lines.Add(''' Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('Imports LingoFuse');
    Lines.Add('Imports System.Threading.Tasks');
    Lines.Add('');
    Lines.Add('Module ' + NormalizedUnit + 'AbiCall');
    Lines.Add('');
    Lines.Add('    Public Const ABI_TARGET_APP As String = ' + VBStrLit(TargetApp));
    Lines.Add('    Public Const ABI_TIMEOUT_MS As ULong = 5000UL');
    Lines.Add('');
    Lines.Add('    Private Function ReadBlobField(h As LfData) As Byte()');
    Lines.Add('        Dim n As Integer = h.ReadInt32()');
    Lines.Add('        If n < 0 Then Throw New LfException("invalid blob length")');
    Lines.Add('        If n = 0 Then Return New Byte() {}');
    Lines.Add('        Return h.ReadBytesExact(n)');
    Lines.Add('    End Function');
    Lines.Add('');
    Lines.Add('    Private Sub WriteBlobField(h As LfData, data As Byte())');
    Lines.Add('        h.WriteInt32(data.Length)');
    Lines.Add('        If data.Length > 0 Then h.WriteBytes(data)');
    Lines.Add('    End Sub');
    Lines.Add('');
    Lines.Add('    Private Sub CheckResponse(res As LfData, apiName As String)');
    Lines.Add('        If res Is Nothing Then Throw New LfException("ABI call [" & apiName & "] returned nil handle")');
    Lines.Add('        If res.Size = 0 Then Throw New LfException("ABI call [" & apiName & "] returned empty (timeout or target not found)")');
    Lines.Add('        res.Position = 0');
    Lines.Add('        Dim status As Byte = res.ReadUInt8()');
    Lines.Add('        If status <> 0 Then');
    Lines.Add('            Dim msg As String = res.ReadString()');
    Lines.Add('            Throw New LfException("ABI call [" & apiName & "] failed: " & msg)');
    Lines.Add('        End If');
    Lines.Add('    End Sub');
    Lines.Add('');

    for i := 0 to High(Funcs) do
    begin
      ApiName := ApiNames[i];
      BaseName := SafeVBProcName(MakeLowerFirst(ApiName));
      if Funcs[i].IsFunction then
      begin
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName, '', 'app');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'Async', '', 'app', '');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'AsyncSeq', '', 'app', 'seq');
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName + 'Uid', 'p_uid As LfUid', 'uid');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'UidAsync', 'p_uid As LfUid', 'uid', '');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'UidAsyncSeq', 'p_uid As LfUid', 'uid', 'seq');
        EmitSyncFunction(Lines, Funcs[i], ApiName, BaseName + 'P2PName', 'p_p2pName As String', 'p2p');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'P2PNameAsync', 'p_p2pName As String', 'p2p', '');
        EmitAsyncFunction(Lines, Funcs[i], ApiName, BaseName + 'P2PNameAsyncSeq', 'p_p2pName As String', 'p2p', 'seq');
      end
      else
      begin
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName, '', 'app', '');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'SeqNotify', '', 'app', 'seq');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'UidNotify', 'p_uid As LfUid', 'uid', '');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'UidSeqNotify', 'p_uid As LfUid', 'uid', 'seq');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'P2PNameNotify', 'p_p2pName As String', 'p2p', '');
        EmitNotifyProc(Lines, Funcs[i], ApiName, BaseName + 'P2PNameSeqNotify', 'p_p2pName As String', 'p2p', 'seq');
      end;
    end;

    Lines.Add('End Module');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('vb', 'xxx_abi_call.vb', gkCall,
    'Visual Basic ABI call implementation', @GenerateABICallVBCode);
end.

