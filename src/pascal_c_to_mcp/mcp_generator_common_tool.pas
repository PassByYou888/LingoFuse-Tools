unit mcp_generator_common_tool;

{*******************************************************************************
 * mcp_generator_common_tool
 *
 * Shared helpers for the multi-language LingoFuse MCP provider generators.
 * Existing four generators (Pascal / Python / C++ / C#) keep their own
 * implementations untouched. All newly added language generators share this
 * unit so that filtering, naming, JSON schema construction and description
 * normalisation stay identical across all 26 targets.
 * ****************************************************************************}

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

{$IFDEF FPC}
  {$CODEPAGE UTF8}
{$ENDIF FPC}

interface

uses
  SysUtils,
  Z.Core,
  Z.PascalStrings, Z.UPascalStrings,
  Z.Status, Z.ListEngine,
  Z.Pascal_Func_Model;

type
  TMcpValidFuncArray = array of TFunctionStructure;

function McpIsSupportedType(const Typ: TP_String): boolean;
function McpCollectValidFunctions(Model: TPascal_Func_Model): TMcpValidFuncArray;
function McpUnitToAppName(const UnitName: string): string;
function McpMakeApiName(const Raw: string): string;
function McpUniqueApiName(const Raw: string; Used: TPascalStringList): string;
function McpParamVarName(const ParamName: string; Index: integer): string;
function McpDescription(const F: TFunctionStructure): string;
function McpJsonEscape(const S: string): string;
function McpSchemaType(const Typ: string): string;
function McpToolPayloadJson(const F: TFunctionStructure; const AppName, ApiName: string): string;
function McpCStringLiteral(const S: string): string;
function McpPascalStringLiteral(const S: string): string;
function McpDoubleLiteral(const Typ: string): string;

procedure McpAddGenericReadmeStart(L: TPascalStringList;
  Model: TPascal_Func_Model; const LangTitle, ArtifactName, Prerequisites,
  BuildNotes, RunCommand: string);
procedure McpAddReadmeToolSection(L: TPascalStringList; const Funcs: TMcpValidFuncArray; const ArtifactName: string);

implementation

function McpIsSupportedType(const Typ: TP_String): boolean;
begin
  Result := Typ.Same('int64', 'double', 'string');
end;

function McpCollectValidFunctions(Model: TPascal_Func_Model): TMcpValidFuncArray;
var
  i, j: integer;
  f: TFunctionStructure;
  Supported: boolean;
begin
  SetLength(Result, 0);
  if Model = nil then Exit;

  for i := 0 to Model.Funcs.Count - 1 do
  begin
    f := Model.Funcs[i];
    Supported := True;

    for j := 0 to High(f.Params) do
      if not McpIsSupportedType(f.Params[j].PascalType) then
      begin
        Supported := False;
        Break;
      end;

    if Supported and f.IsFunction and not McpIsSupportedType(f.ReturnType) then
      Supported := False;

    if Supported then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := f;
    end;
  end;
end;

function McpUnitToAppName(const UnitName: string): string;
var
  i: integer;
  c: char;
begin
  Result := UnitName;
  i := Pos('.', Result);
  if i > 0 then
    Result := Copy(Result, 1, i - 1);
  for i := 1 to Length(Result) do
  begin
    c := Result[i];
    if not (c in ['A'..'Z', 'a'..'z', '0'..'9', '_']) then
      Result[i] := '_';
  end;
  if Result = '' then
    Result := 'LingoFuseProvider';
end;

function McpMakeApiName(const Raw: string): string;
const
  BadChars = [' ', #9, '.', '/', '\', '@', '-'];
var
  i: integer;
begin
  Result := Raw;
  for i := 1 to Length(Result) do
    if Result[i] in BadChars then
      Result[i] := '_';
  if Result = '' then
    Result := 'Api';
end;

function McpUniqueApiName(const Raw: string; Used: TPascalStringList): string;
var
  suffix: integer;
begin
  Result := McpMakeApiName(Raw);
  if Used = nil then Exit;
  if Used.IndexOf(Result) >= 0 then
  begin
    suffix := 1;
    while Used.IndexOf(Result + '_' + IntToStr(suffix)) >= 0 do
      Inc(suffix);
    Result := Result + '_' + IntToStr(suffix);
  end;
  Used.Add(Result);
end;

function McpParamVarName(const ParamName: string; Index: integer): string;
var
  i: integer;
  c: char;
  Raw: string;
begin
  Raw := ParamName;
  if Raw = '' then
    Raw := 'arg' + IntToStr(Index);
  Result := '';
  for i := 1 to Length(Raw) do
  begin
    c := Raw[i];
    if c in ['A'..'Z', 'a'..'z', '0'..'9', '_'] then
      Result := Result + c
    else
      Result := Result + '_';
  end;
  if Result = '' then
    Result := 'arg' + IntToStr(Index);
  Result := 'p_' + Result;
end;

function McpDescription(const F: TFunctionStructure): string;
var
  Lines: TPascalStringList;
  i: integer;
  Line: TP_String;
begin
  Result := '';
  if F.Comment = '' then
  begin
    Result := 'API ' + F.Name.Text;
    Exit;
  end;

  Lines := TPascalStringList.Create;
  try
    Lines.AsText := F.Comment;
    for i := 0 to Lines.Count - 1 do
    begin
      Line := TP_String(Lines[i]);
      Line := Line.TrimChar(#32#9);
      if Line.Len = 0 then Continue;
      if Line[1] = '@' then Continue;
      if Line[1] = '*' then
        Line := Line.GetString(2, Line.Len + 1).TrimChar(#32#9);
      if (Line.Len > 0) and (Line[1] = '*') then
        Line := Line.GetString(2, Line.Len + 1).TrimChar(#32#9);
      if Line.Len > 0 then
      begin
        if Result <> '' then
          Result := Result + ' ';
        Result := Result + Line.Text;
      end;
    end;
  finally
    Lines.Free;
  end;

  Result := Trim(Result);
  if Result = '' then
    Result := 'API ' + F.Name.Text;
end;

function McpJsonEscape(const S: string): string;
const
  HexDigits: array[0..15] of char = '0123456789ABCDEF';
var
  i: integer;
  c: char;
  code: integer;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    c := S[i];
    case c of
      '"': Result := Result + '\"';
      '\': Result := Result + '\\';
      #8: Result := Result + '\b';
      #9: Result := Result + '\t';
      #10: Result := Result + '\n';
      #12: Result := Result + '\f';
      #13: Result := Result + '\r';
    else
      code := Ord(c);
      if code < 32 then
        Result := Result + '\u00' + HexDigits[(code shr 4) and 15] + HexDigits[code and 15]
      else
        Result := Result + c;
    end;
  end;
end;

function McpSchemaType(const Typ: string): string;
begin
  if Typ = 'int64' then
    Result := 'integer'
  else if Typ = 'double' then
    Result := 'number'
  else
    Result := 'string';
end;

function McpToolPayloadJson(const F: TFunctionStructure; const AppName, ApiName: string): string;
var
  i: integer;
  Props, Required, ParamKey, ParamDesc: string;
begin
  Props := '';
  Required := '';
  for i := 0 to High(F.Params) do
  begin
    ParamKey := F.Params[i].Name.Text;
    ParamDesc := ParamKey + ' parameter';
    if Props <> '' then
      Props := Props + ',';
    Props := Props + '"' + McpJsonEscape(ParamKey) + '":{"type":"' +
      McpSchemaType(F.Params[i].PascalType.Text) + '","description":"' +
      McpJsonEscape(ParamDesc) + '"}';
    if Required <> '' then
      Required := Required + ',';
    Required := Required + '"' + McpJsonEscape(ParamKey) + '"';
  end;

  Result := '{"name":"' + McpJsonEscape(ApiName) + '","description":"' +
    McpJsonEscape(McpDescription(F)) + '","target_app":"' + McpJsonEscape(AppName) +
    '","target_api":"' + McpJsonEscape(ApiName) + '","parameters":{"type":"object","properties":{' +
    Props + '},"required":[' + Required + ']}}';
end;

function McpCStringLiteral(const S: string): string;
var
  i: integer;
  c: char;
begin
  Result := '"';
  for i := 1 to Length(S) do
  begin
    c := S[i];
    case c of
      '"': Result := Result + '\"';
      '\': Result := Result + '\\';
      #9: Result := Result + '\t';
      #10: Result := Result + '\n';
      #13: Result := Result + '\r';
    else
      Result := Result + c;
    end;
  end;
  Result := Result + '"';
end;

function McpPascalStringLiteral(const S: string): string;
begin
  Result := '''' + StringReplace(S, '''', '''''', [rfReplaceAll]) + '''';
end;

function McpDoubleLiteral(const Typ: string): string;
begin
  if Typ = 'double' then
    Result := '0.0'
  else if Typ = 'string' then
    Result := '""'
  else
    Result := '0';
end;

procedure McpAddGenericReadmeStart(L: TPascalStringList;
  Model: TPascal_Func_Model; const LangTitle, ArtifactName, Prerequisites,
  BuildNotes, RunCommand: string);
begin
  L.Add('# ' + Model.UnitName.Text + ' - ' + LangTitle + ' MCP Tool Provider');
  L.Add('');
  L.Add('Generated by `code_decl_to_mcp`. Do not hand-edit generated sections;');
  L.Add('implement your business logic in each `internal_call_*` stub instead.');
  L.Add('');
  L.Add('## Files');
  L.Add('');
  L.Add('- Provider source: `' + ArtifactName + '`');
  L.Add('- Source model: `' + Model.UnitName.Text + '` (' + IntToStr(Model.FuncCount) + ' routines parsed)');
  L.Add('');
  L.Add('## Startup Order');
  L.Add('');
  L.Add('1. Start `pascal_agent_service` (the beacon, App `agent_main_app` on `ipc:agent`).');
  L.Add('2. Start this provider. It creates the LingoFuse App, connects to `ipc:agent`,');
  L.Add('   waits for `PrepareDone`, then calls `agent_main_app.register_agent` for each tool.');
  L.Add('3. Start `mcp_api_tool` / LM Studio MCP client and use the registered tools.');
  L.Add('');
  L.Add('## Prerequisites');
  L.Add('');
  if Prerequisites <> '' then
    L.Add(Prerequisites)
  else
    L.Add('- LingoFuse native runtime library (`LingoFuse64.dll` on Windows).');
  L.Add('');
  L.Add('## Build');
  L.Add('');
  if BuildNotes <> '' then
    L.Add(BuildNotes);
  L.Add('');
  L.Add('## Run');
  L.Add('');
  L.Add('```');
  L.Add(RunCommand);
  L.Add('```');
  L.Add('');
  L.Add('The provider registers itself when the beacon is reachable. Press Enter or');
  L.Add('send `exit` to stop it cleanly; it calls `ExitMainThread`, frees the App,');
  L.Add('and calls `Shutdown`.');
  L.Add('');
  L.Add('## Tools');
  L.Add('');
end;

procedure McpAddReadmeToolSection(L: TPascalStringList; const Funcs: TMcpValidFuncArray; const ArtifactName: string);
var
  i, j: integer;
  F: TFunctionStructure;
  ParamList: string;
  RetType: string;
begin
  for i := 0 to High(Funcs) do
  begin
    F := Funcs[i];
    ParamList := '';
    for j := 0 to High(F.Params) do
    begin
      if ParamList <> '' then
        ParamList := ParamList + ', ';
      ParamList := ParamList + F.Params[j].Name.Text + ': ' + F.Params[j].PascalType.Text;
    end;
    if F.IsFunction then
      RetType := F.ReturnType.Text
    else
      RetType := 'void';
    L.Add('### `' + McpMakeApiName(F.Name.Text) + '`');
    L.Add('');
    L.Add('- Signature: `' + F.Name.Text + '(' + ParamList + '): ' + RetType + '`');
    L.Add('- Description: ' + McpDescription(F));
    L.Add('- Request JSON: `{' + ParamList + '}` (named fields from the MCP call).');
    if F.IsFunction then
      L.Add('- Response JSON: `{"result": <' + F.ReturnType.Text + '>}`')
    else
      L.Add('- Response JSON: `{"status": "ok"}`');
    L.Add('');
  end;
end;

end.