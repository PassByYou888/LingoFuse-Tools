unit vb_abi_service_generator_tool;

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

function GenerateABIServiceVBCode(Model: TPascal_Func_Model): TPascalStringList;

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

function DefaultValueForDecl(const Decl: string): string;
begin
  if Decl = 'Integer' then Result := '0'
  else if Decl = 'Long' then Result := '0L'
  else if Decl = 'UInteger' then Result := '0UI'
  else if Decl = 'UShort' then Result := '0US'
  else if Decl = 'Short' then Result := '0S'
  else if Decl = 'SByte' then Result := '0'
  else if Decl = 'Byte' then Result := '0'
  else if Decl = 'ULong' then Result := '0UL'
  else if Decl = 'Double' then Result := '0.0'
  else if Decl = 'Single' then Result := '0.0F'
  else if Decl = 'String' then Result := '""'
  else if Decl = 'Byte()' then Result := 'New Byte() {}'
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
    Result.Append(MakeSafeVBParam(F.Params[i].Name, i) + ' As ' +
      ABI_Type_To_VB_Decl(F.Params[i].PascalType));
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
    Result.Append(MakeSafeVBParam(F.Params[i].Name, i));
  end;
end;

procedure EmitInternalStub(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  ParamDecl, RetDecl: TP_String;
begin
  ParamDecl := 'uid As LfUid, p2pName As String';
  for i := 0 to High(F.Params) do
    ParamDecl := ParamDecl + ', ' + MakeSafeVBParam(F.Params[i].Name, i) + ' As ' +
      ABI_Type_To_VB_Decl(F.Params[i].PascalType);
  if F.IsFunction then
  begin
    RetDecl := ABI_Type_To_VB_Decl(F.ReturnType);
    Lines.Add('    Private Function InternalCall' + ApiName + '(' + ParamDecl + ') As ' + RetDecl);
    Lines.Add('        Return ' + DefaultValueForDecl(RetDecl.Text));
    Lines.Add('    End Function');
  end
  else
  begin
    Lines.Add('    Private Sub InternalCall' + ApiName + '(' + ParamDecl + ')');
    Lines.Add('        Return');
    Lines.Add('    End Sub');
  end;
  Lines.Add('');
end;

procedure EmitCallback(Lines: TPascalStringList;
  const ApiName: TP_String; const F: TFunctionStructure);
var
  i: integer;
  PName, CallArgs: TP_String;
begin
  if F.IsFunction then
    Lines.Add('    Public Sub Callback' + ApiName + '(inp As LfData, outp As LfData)')
  else
    Lines.Add('    Public Sub Callback' + ApiName + '(inp As LfData)');
  Lines.Add('        Try');
  for i := 0 to High(F.Params) do
  begin
    PName := MakeSafeVBParam(F.Params[i].Name, i);
    if ABI_Type_Is_LF_Binary_Data(F.Params[i].PascalType) then
      Lines.Add('            Dim ' + PName + ' As Byte() = ReadBlobField(inp)')
    else
      Lines.Add('            Dim ' + PName + ' As ' + ABI_Type_To_VB_Decl(F.Params[i].PascalType) +
        ' = inp.' + ABI_Type_To_VB_Read_Func(F.Params[i].PascalType) + '()');
  end;
  CallArgs := ParamCallArgs(F, 'inp.GetSenderUid(), inp.GetSenderP2PName()');
  if F.IsFunction then
  begin
    Lines.Add('            Dim ret As ' + ABI_Type_To_VB_Decl(F.ReturnType) + ' = InternalCall' + ApiName + '(' + CallArgs + ')');
    if ABI_Type_Is_LF_Binary_Data(F.ReturnType) then
    begin
      Lines.Add('            outp.WriteUInt8(0)');
      Lines.Add('            WriteBlobField(outp, ret)');
    end
    else
    begin
      Lines.Add('            outp.WriteUInt8(0)');
      Lines.Add('            outp.' + ABI_Type_To_VB_Write_Func(F.ReturnType) + '(ret)');
    end;
    Lines.Add('        Catch ex As Exception');
    Lines.Add('            outp.Position = 0');
    Lines.Add('            outp.Size = 0');
    Lines.Add('            outp.WriteUInt8(&HFF)');
    Lines.Add('            outp.WriteString(ex.Message)');
    Lines.Add('        End Try');
  end
  else
  begin
    Lines.Add('            InternalCall' + ApiName + '(' + CallArgs + ')');
    Lines.Add('        Catch ex As Exception');
    Lines.Add('        End Try');
  end;
  Lines.Add('    End Sub');
  Lines.Add('');
end;

procedure EmitRegisterAll(Lines: TPascalStringList;
  const Funcs: TArryFunctionStructure; const ApiNames: TPascalStringList);
var
  i: integer;
  Desc: TP_String;
  S: string;
begin
  Lines.Add('    Public Sub RegisterAllABIAPIs(app As LfApp)');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then
      S := '        app.RegisterCall(' + VBStrLit(ApiNames[i]).Text + ', ' + VBStrLit(Desc).Text + ', AddressOf Callback' + ApiNames[i].Text + ')'
    else
      S := '        app.RegisterNotify(' + VBStrLit(ApiNames[i]).Text + ', ' + VBStrLit(Desc).Text + ', AddressOf Callback' + ApiNames[i].Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('    End Sub');
  Lines.Add('');
  Lines.Add('    Public Sub RegisterAllP2PABIAPIs()');
  for i := 0 to High(Funcs) do
  begin
    Desc := GetFullDescription(Funcs[i].Comment);
    if Desc.Len = 0 then Desc := 'ABI api for ' + Funcs[i].Name;
    if Funcs[i].IsFunction then
      S := '        LfFramework.RegisterP2PCall(' + VBStrLit(ApiNames[i]).Text + ', ' + VBStrLit(Desc).Text + ', AddressOf Callback' + ApiNames[i].Text + ')'
    else
      S := '        LfFramework.RegisterP2PNotify(' + VBStrLit(ApiNames[i]).Text + ', ' + VBStrLit(Desc).Text + ', AddressOf Callback' + ApiNames[i].Text + ')';
    Lines.Add(S);
  end;
  Lines.Add('    End Sub');
  Lines.Add('');
  Lines.Add('    Public Function CreateAndRegisterABIApp() As LfApp');
  Lines.Add('        Dim app As New LfApp(DEFAULT_APP_NAME, DEFAULT_APP_DESC)');
  Lines.Add('        RegisterAllABIAPIs(app)');
  Lines.Add('        Return app');
  Lines.Add('    End Function');
end;

function GenerateABIServiceVBCode(Model: TPascal_Func_Model): TPascalStringList;
var
  Funcs: TArryFunctionStructure;
  ApiNames: TPascalStringList;
  Lines: TPascalStringList;
  UnitName, NormalizedUnit, AppName, AppDesc: TP_String;
  i: integer;
begin
  Result := nil;
  if Model = nil then Exit;
  UnitName := Model.UnitName;
  if UnitName.Len = 0 then Exit;
  NormalizedUnit := MakeApiName(UnitName);
  AppName := NormalizedUnit + '_abi';
  AppDesc := 'ABI service for ' + UnitName;

  Funcs := CollectSupportedFunctions(Model);
  ApiNames := BuildUniqueApiNames(Funcs);
  Lines := TPascalStringList.Create;
  try
    Lines.Add(''' Generated by LingoFuse pascal_c_to_abi. Do not edit by hand.');
    Lines.Add('Imports LingoFuse');
    Lines.Add('');
    Lines.Add('Module ' + NormalizedUnit + 'AbiService');
    Lines.Add('');
    Lines.Add('    Public Const DEFAULT_APP_NAME As String = ' + VBStrLit(AppName));
    Lines.Add('    Public Const DEFAULT_APP_DESC As String = ' + VBStrLit(AppDesc));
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
    for i := 0 to High(Funcs) do
      EmitInternalStub(Lines, ApiNames[i], Funcs[i]);
    for i := 0 to High(Funcs) do
      EmitCallback(Lines, ApiNames[i], Funcs[i]);
    EmitRegisterAll(Lines, Funcs, ApiNames);
    Lines.Add('');
    Lines.Add('End Module');
    Result := Lines;
  finally
    ApiNames.Free;
  end;
end;

initialization
  RegisterGenerator('vb', 'xxx_abi_service.vb', gkService,
    'Visual Basic ABI service implementation', @GenerateABIServiceVBCode);
end.
