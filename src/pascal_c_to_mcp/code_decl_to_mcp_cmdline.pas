unit code_decl_to_mcp_cmdline;

(*
  code_decl_to_mcp_cmdline

  Command-line front end for the code_decl_to_mcp generator.

  This unit is fully independent from the GUI and from LingoFuse. It
  performs the same parsing and code generation work as the graphical
  tool, but it never creates a form and never touches the beacon or the
  UI thread. It is intended to be called at the very start of the host
  program, before the LCL application object is created.

  Typical usage inside the host program (code_decl_to_mcp.lpr):

      begin
        if not Process_CommandLine then
        begin
          exitCode := CommandLine_ExitCode;
          exit;
        end;

        RequireDerivedFormResource := True;
        Application.Scaled := True;
        Application.MainFormOnTaskbar := True;
        Application.Initialize;
        Application.CreateForm(TCodeDeclToMcpForm, CodeDeclToMcpForm);
        Application.Run;
      end.

  Process_CommandLine returns True when the process has no command-line
  arguments at all, indicating that the caller should continue with the
  normal GUI startup. It returns False when a command-line action has
  been handled; the host program should then exit with the code stored
  in CommandLine_ExitCode.

  CONSOLE HANDLING
  ----------------

  The host project is built as a CONSOLE-subsystem application (via the
  {$apptype console} directive). This is required so that the parent
  shell waits for our output before printing its next prompt; a GUI-
  subsystem build would let the parent shell return immediately and
  would interleave the shell prompt with our help text.

  Two console behaviours are handled by this unit:

      - No command-line arguments. The console window that a console-
        subsystem build allocates at startup is hidden before returning
        True. The LCL application then runs exactly as a normal GUI
        application; double-clicking the executable does not leave an
        empty console window on screen.

      - At least one command-line argument. The console is kept visible.
        A custom DoStatus hook routes every message straight to standard
        output, bypassing the queue-based mechanism of Z.Status that
        requires a running main loop. When the requested work is done
        the function flushes stdout and returns False so that the host
        program exits normally with the code in CommandLine_ExitCode.

  All status output goes through DoStatus. No direct WriteLn is used by
  this unit's logic; only the console hook (private to this unit)
  writes to standard output.

  Supported command-line forms:

      code_decl_to_mcp --help
      code_decl_to_mcp <input_file> <output_file>

  The source language is detected from the input file extension. The
  target language is detected from the output file extension. See the
  help text for the full list of supported extensions.

  TARGET LANGUAGES
  ----------------

  This unit supports 26 target languages:

      Pascal   (.pas / .pp / .p)   → GeneratePascalCode    + GeneratePascalReadme
      Python   (.py)               → GeneratePythonCode    + GeneratePythonReadme
      C++      (.hpp / .cpp / ...) → GenerateHPPCode +
                                     GenerateCPPCode       + GenerateCPPReadme
      C#       (.cs)               → GenerateCSharpCode   + GenerateCSharpReadme
      Rust     (.rs)               → GenerateRustCode      + GenerateRustReadme
      Node.js  (.js / .mjs)        → GenerateNodeMCPCode   + GenerateNodeMCPReadme
      TypeScript (.ts)             → GenerateTypeScriptMCPCode
      Go       (.go)               → GenerateGoMCPCode     + GenerateGoMCPReadme
      Java     (.java)             → GenerateJavaMCPCode   + GenerateJavaMCPReadme
      Kotlin   (.kt)               → GenerateKotlinMCPCode + GenerateKotlinMCPReadme
      Ruby     (.rb)               → GenerateRubyMCPCode   + GenerateRubyMCPReadme
      Dart     (.dart)             → GenerateDartMCPCode   + GenerateDartMCPReadme
      Swift    (.swift)            → GenerateSwiftMCPCode  + GenerateSwiftMCPReadme
      Zig      (.zig)              → GenerateZigMCPCode    + GenerateZigMCPReadme
      Nim      (.nim)              → GenerateNimMCPCode    + GenerateNimMCPReadme
      VB.NET   (.vb)               → GenerateVBMCPCode     + GenerateVBMCPReadme
      Elixir   (.exs / .ex)        → GenerateElixirMCPCode + GenerateElixirMCPReadme
      Erlang   (.erl)              → GenerateErlangMCPCode + GenerateErlangMCPReadme
      Julia    (.jl)               → GenerateJuliaMCPCode  + GenerateJuliaMCPReadme
      R        (.r)                → GenerateRMCPCode      + GenerateRMCPReadme
      Fortran  (.f90)              → GenerateFortranMCPCode + GenerateFortranMCPReadme
      Lean 4   (.lean)             → GenerateLean4MCPCode  + GenerateLean4MCPReadme
      Gleam    (.gleam)            → GenerateGleamMCPCode  + GenerateGleamMCPReadme
      MoonBit  (.mbt)              → GenerateMoonBitMCPCode + GenerateMoonBitMCPReadme
      V        (.v)                → GenerateVMCPCode      + GenerateVMCPReadme
      Odin     (.odin)             → GenerateOdinMCPCode   + GenerateOdinMCPReadme

  C++ and C# emit only the main code artifact (plus its README). They
  deliberately do not emit a test program or a CMakeLists.txt. Those
  are build-time artifacts and are produced by the GUI wizard or by the
  MCP-API mode, which both know the full output directory layout and
  can therefore guarantee that the generated CMake source-file names
  match the generated provider source-file names. The CLI, which lets
  the user choose any output file name, cannot make that guarantee, so
  it emits only the primary code file per target.
*)

interface

uses
  SysUtils;

(*
  Exit code produced by the last Process_CommandLine call. The host
  program should pass this value to the process exit code (Delphi mode:
  exitCode := CommandLine_ExitCode; exit;).
*)
var
  CommandLine_ExitCode: Integer = 0;

(*
  Inspect the process command line.

  Return value:
    True   no command-line arguments were supplied; the caller should
           continue with the normal GUI startup.
    False  a command-line action was performed; the caller should exit
           with the code stored in CommandLine_ExitCode.
*)
function Process_CommandLine: Boolean;

implementation

uses
  Classes,
  {$IFDEF MSWINDOWS}
  Windows,
  {$ENDIF}
  Z.Core,
  Z.PascalStrings,
  Z.UPascalStrings,
  Z.Status,
  Z.ListEngine,
  Z.UnicodeMixedLib,
  Z.Pascal_Func_Model,
  Z.Pascal_Func_Tool,
  pas_mcp_generator_tool,
  py_mcp_generator_tool,
  cpp_mcp_generator_tool,
  csharp_mcp_generator_tool,
  rust_mcp_generator_tool,
  js_mcp_generator_tool,
  go_mcp_generator_tool,
  jvm_mcp_generator_tool,
  ruby_mcp_generator_tool,
  dart_mcp_generator_tool,
  swift_mcp_generator_tool,
  zig_mcp_generator_tool,
  nim_mcp_generator_tool,
  vb_mcp_generator_tool,
  elixir_mcp_generator_tool,
  erlang_mcp_generator_tool,
  julia_mcp_generator_tool,
  r_mcp_generator_tool,
  fortran_mcp_generator_tool,
  lean4_mcp_generator_tool,
  gleam_mcp_generator_tool,
  moonbit_mcp_generator_tool,
  v_mcp_generator_tool,
  perl_mcp_generator_tool,
  luajit_mcp_generator_tool,
  d_mcp_generator_tool,
  fsharp_mcp_generator_tool,
  scala_mcp_generator_tool,
  tcl_mcp_generator_tool,
  crystal_mcp_generator_tool,
  c3_mcp_generator_tool,
  cangjie_mcp_generator_tool,
  haskell_mcp_generator_tool,
  koka_mcp_generator_tool,
  odin_mcp_generator_tool;

const
  EXIT_OK           = 0;
  EXIT_BAD_ARGS     = 1;
  EXIT_PARSE_FAILED = 2;
  EXIT_GEN_FAILED   = 3;
  EXIT_IO_ERROR     = 4;

type
  TSourceLang = (slPascal, slC, slUnknown);
  TTargetLang = (tlPascal, tlPython, tlCpp, tlCSharp, tlRust, tlNodeJS, tlTypeScript,
    tlGo, tlJava, tlKotlin, tlRuby, tlDart, tlSwift, tlZig, tlNim, tlVBNet,
    tlElixir, tlErlang, tlJulia, tlR, tlFortran, tlLean4, tlGleam, tlMoonBit,
    tlV, tlOdin, tlPerl, tlLuaJit, tlD, tlFSharp, tlScala, tlTcl, tlCrystal, tlC3, tlCangjie, tlHaskell, tlKoka, tlUnknown);

(* ------------------------------------------------------------------------ *)
(* Console output hook                                                        *)
(* ------------------------------------------------------------------------ *)

(*
  DoStatus hook used in command-line mode. Every message is written to
  standard output immediately. Because the host project is built as a
  console-subsystem application, WriteLn reaches the same console the
  parent shell is already waiting on; no AttachConsole or AllocConsole
  is needed.
*)
procedure CmdLine_DoStatus_Hook(Text_: SystemString; const ID: Integer);
begin
  WriteLn(Text_);
end;

(* ------------------------------------------------------------------------ *)
(* Help text                                                                  *)
(* ------------------------------------------------------------------------ *)

procedure Print_Help;
begin
  DoStatus('code_decl_to_mcp - MCP tool provider code generator');
  DoStatus('');
  DoStatus('USAGE');
  DoStatus('  code_decl_to_mcp                          Launch the GUI.');
  DoStatus('  code_decl_to_mcp --help                   Show this help text.');
  DoStatus('  code_decl_to_mcp <input> <output>         Convert on the command line.');
  DoStatus('');
  DoStatus('SOURCE LANGUAGE (detected from the input file extension)');
  DoStatus('  .pas .pp .p                   Pascal unit');
  DoStatus('  .h .hpp .hh .c .cpp .cc .cxx  C header');
  DoStatus('');
  DoStatus('TARGET LANGUAGE (detected from the output file extension)');
  DoStatus('  .pas .pp .p                   Pascal MCP tool provider unit');
  DoStatus('  .py                           Python MCP tool provider module');
  DoStatus('  .hpp .hh .h                   C++ MCP tool provider header');
  DoStatus('  .cpp .cc .cxx .c              C++ MCP tool provider implementation');
  DoStatus('  .cs                           C# MCP tool provider class');
  DoStatus('  .rs                           Rust MCP tool provider');
  DoStatus('  .js .mjs                      Node.js MCP tool provider');
  DoStatus('  .ts                           TypeScript MCP tool provider');
  DoStatus('  .go                           Go MCP tool provider');
  DoStatus('  .java                         Java MCP tool provider');
  DoStatus('  .kt                           Kotlin MCP tool provider');
  DoStatus('  .rb                           Ruby MCP tool provider');
  DoStatus('  .dart                         Dart MCP tool provider');
  DoStatus('  .swift                        Swift MCP tool provider');
  DoStatus('  .zig                          Zig MCP tool provider');
  DoStatus('  .nim                          Nim MCP tool provider');
  DoStatus('  .vb                           Visual Basic (.NET) MCP tool provider');
  DoStatus('  .exs .ex                      Elixir MCP tool provider');
  DoStatus('  .erl                          Erlang MCP tool provider');
  DoStatus('  .jl                           Julia MCP tool provider');
  DoStatus('  .r                            R MCP tool provider');
  DoStatus('  .f90                          Fortran MCP tool provider');
  DoStatus('  .lean                         Lean 4 MCP tool provider');
  DoStatus('  .gleam                        Gleam MCP tool provider');
  DoStatus('  .mbt                          MoonBit MCP tool provider');
  DoStatus('  .v                            V MCP tool provider');
  DoStatus('  .odin                         Odin MCP tool provider');
  DoStatus('  .pl                           Perl MCP tool provider');
  DoStatus('  .lua                          LuaJIT MCP tool provider');
  DoStatus('  .d                            D MCP tool provider');
  DoStatus('  .fs                           F# MCP tool provider');
  DoStatus('  .scala                        Scala MCP tool provider');
  DoStatus('  .tcl                          Tcl MCP tool provider');
  DoStatus('  .cr                           Crystal MCP tool provider');
  DoStatus('  .c3                           C3 MCP tool provider');
  DoStatus('  .cj                           Cangjie MCP tool provider');
  DoStatus('  .hs                           Haskell MCP tool provider');
  DoStatus('');
  DoStatus('C++ PAIRING');
  DoStatus('  When the target is C++, two files are written together: the');
  DoStatus('  header and the implementation. Naming either one causes the');
  DoStatus('  other to be written next to it under the same base name.');
  DoStatus('  To also produce CMakeLists.txt and a C++ test program, use the');
  DoStatus('  GUI wizard or the MCP-API mode.');
  DoStatus('');
  DoStatus('C# NOTE');
  DoStatus('  The generated .cs file contains the provider class only. The');
  DoStatus('  test program and the CMake/MSBuild scaffolding are produced by');
  DoStatus('  the GUI wizard and the MCP-API mode, where the full output');
  DoStatus('  directory layout is known.');
  DoStatus('');
  DoStatus('README');
  DoStatus('  A Markdown user guide is written next to the generated code');
  DoStatus('  file. Its name is the output base name plus "_readme.md".');
  DoStatus('');
  DoStatus('EXAMPLES');
  DoStatus('  code_decl_to_mcp calculator.pas calculator_provider.pas');
  DoStatus('  code_decl_to_mcp ComplexTestUnit.h calculator_provider.py');
  DoStatus('  code_decl_to_mcp ComplexTestUnit.h calculator_provider.hpp');
  DoStatus('  code_decl_to_mcp ComplexTestUnit.h CalculatorToolProvider.cs');
  DoStatus('');
  DoStatus('EXIT CODES');
  DoStatus('  0  Conversion succeeded.');
  DoStatus('  1  Missing or invalid arguments.');
  DoStatus('  2  Source parsing failed.');
  DoStatus('  3  Code generation failed.');
  DoStatus('  4  File I/O error.');
end;

(* ------------------------------------------------------------------------ *)
(* File name helpers                                                          *)
(* ------------------------------------------------------------------------ *)

function Detect_Source_Lang(const FileName: string): TSourceLang;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(FileName));
  if (Ext = '.pas') or (Ext = '.pp') or (Ext = '.p') then
    Result := slPascal
  else if (Ext = '.h') or (Ext = '.hpp') or (Ext = '.hh')
       or (Ext = '.c') or (Ext = '.cpp') or (Ext = '.cc') or (Ext = '.cxx') then
    Result := slC
  else
    Result := slUnknown;
end;

function Detect_Target_Lang(const FileName: string): TTargetLang;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(FileName));
  if (Ext = '.pas') or (Ext = '.pp') or (Ext = '.p') then
    Result := tlPascal
  else if Ext = '.py' then
    Result := tlPython
  else if (Ext = '.hpp') or (Ext = '.hh') or (Ext = '.h')
       or (Ext = '.cpp') or (Ext = '.cc') or (Ext = '.cxx') or (Ext = '.c') then
    Result := tlCpp
  else if Ext = '.cs' then
    Result := tlCSharp
  else if Ext = '.rs' then
    Result := tlRust
  else if (Ext = '.js') or (Ext = '.mjs') then
    Result := tlNodeJS
  else if Ext = '.ts' then
    Result := tlTypeScript
  else if Ext = '.go' then
    Result := tlGo
  else if Ext = '.java' then
    Result := tlJava
  else if Ext = '.kt' then
    Result := tlKotlin
  else if Ext = '.rb' then
    Result := tlRuby
  else if Ext = '.dart' then
    Result := tlDart
  else if Ext = '.swift' then
    Result := tlSwift
  else if Ext = '.zig' then
    Result := tlZig
  else if Ext = '.nim' then
    Result := tlNim
  else if Ext = '.vb' then
    Result := tlVBNet
  else if (Ext = '.exs') or (Ext = '.ex') then
    Result := tlElixir
  else if Ext = '.erl' then
    Result := tlErlang
  else if Ext = '.jl' then
    Result := tlJulia
  else if Ext = '.r' then
    Result := tlR
  else if Ext = '.f90' then
    Result := tlFortran
  else if Ext = '.lean' then
    Result := tlLean4
  else if Ext = '.gleam' then
    Result := tlGleam
  else if Ext = '.mbt' then
    Result := tlMoonBit
  else if Ext = '.v' then
    Result := tlV
  else if Ext = '.odin' then
    Result := tlOdin
  else if Ext = '.pl' then
    Result := tlPerl
  else if Ext = '.lua' then
    Result := tlLuaJit
  else if Ext = '.d' then
    Result := tlD
  else if Ext = '.fs' then
    Result := tlFSharp
  else if Ext = '.scala' then
    Result := tlScala
  else if Ext = '.tcl' then
    Result := tlTcl
  else if Ext = '.cr' then
    Result := tlCrystal
  else if Ext = '.c3' then
    Result := tlC3
  else if Ext = '.cj' then
    Result := tlCangjie
  else if Ext = '.hs' then
    Result := tlHaskell
  else if Ext = '.kk' then
    Result := tlKoka
  else
    Result := tlUnknown;
end;

function Read_Text_File(const FileName: string): string;
var
  fs: TFileStream;
  bytes: TBytes;
begin
  if not umlFileExists(FileName) then
    raise Exception.CreateFmt('Input file not found: %s', [FileName]);
  fs := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  try
    if fs.Size <= 0 then
    begin
      Result := '';
      Exit;
    end;
    SetLength(bytes, fs.Size);
    fs.ReadBuffer(bytes[0], fs.Size);
  finally
    fs.Free;
  end;
  Result := TEncoding.UTF8.GetString(bytes);
end;

function Write_Text_List(const FileName: string; L: TPascalStringList): Boolean;
var
  Dir: string;
begin
  Result := False;
  if L = nil then
    Exit;
  Dir := ExtractFileDir(FileName);
  if (Dir <> '') and (not umlDirectoryExists(Dir)) then
    umlCreateDirectory(Dir);
  try
    L.SaveToFile(FileName);
    Result := True;
  except
    Result := False;
  end;
end;

(*
  Companion README path.

  The README is written next to the primary output file, with the same
  base name and the suffix "_readme.md".

      <output_dir>/<output_base>_readme.md

  This rule is deliberately independent of the target language and of
  the generator that produced the code file. It is the same rule that
  the CLI has used since v1.0. The GUI wizard uses a different rule
  (<UnitName>_tool_provider_<lang>.md); the CLI chooses its own rule
  because the user names the primary output file explicitly.
*)
function Companion_Readme_Path(const OutputFile: string): string;
var
  Dir, Base: string;
begin
  Dir := ExtractFileDir(OutputFile);
  Base := ChangeFileExt(ExtractFileName(OutputFile), '');
  Result := IncludeTrailingPathDelimiter(Dir) + Base + '_readme.md';
end;

(*
  C++ pairing helper.

  When the target language is C++, two files are written together:
  the header and the implementation. The user may name either one; the
  other is derived from the same directory and base name.

      /path/to/calc_provider.hpp  →  /path/to/calc_provider.cpp
      /path/to/calc_provider.cpp  →  /path/to/calc_provider.hpp
*)
procedure Cpp_Paths_From_Output(const OutputFile: string; out HppPath, CppPath: string);
var
  Dir, Base: string;
begin
  Dir := ExtractFileDir(OutputFile);
  Base := ChangeFileExt(ExtractFileName(OutputFile), '');
  HppPath := IncludeTrailingPathDelimiter(Dir) + Base + '.hpp';
  CppPath := IncludeTrailingPathDelimiter(Dir) + Base + '.cpp';
end;

function Generate_Target_Code(Lang: TTargetLang;
  Model: TPascal_Func_Model): TPascalStringList;
begin
  Result := nil;
  case Lang of
    tlPascal:      Result := GeneratePascalCode(Model);
    tlPython:      Result := GeneratePythonCode(Model);
    tlCSharp:      Result := GenerateCSharpCode(Model);
    tlRust:        Result := GenerateRustCode(Model);
    tlNodeJS:      Result := GenerateNodeMCPCode(Model);
    tlTypeScript:  Result := GenerateTypeScriptMCPCode(Model);
    tlGo:          Result := GenerateGoMCPCode(Model);
    tlJava:        Result := GenerateJavaMCPCode(Model);
    tlKotlin:      Result := GenerateKotlinMCPCode(Model);
    tlRuby:        Result := GenerateRubyMCPCode(Model);
    tlDart:        Result := GenerateDartMCPCode(Model);
    tlSwift:       Result := GenerateSwiftMCPCode(Model);
    tlZig:         Result := GenerateZigMCPCode(Model);
    tlNim:         Result := GenerateNimMCPCode(Model);
    tlVBNet:       Result := GenerateVBMCPCode(Model);
    tlElixir:      Result := GenerateElixirMCPCode(Model);
    tlErlang:      Result := GenerateErlangMCPCode(Model);
    tlJulia:       Result := GenerateJuliaMCPCode(Model);
    tlR:           Result := GenerateRMCPCode(Model);
    tlFortran:     Result := GenerateFortranMCPCode(Model);
    tlLean4:       Result := GenerateLean4MCPCode(Model);
    tlGleam:       Result := GenerateGleamMCPCode(Model);
    tlMoonBit:     Result := GenerateMoonBitMCPCode(Model);
    tlV:           Result := GenerateVMCPCode(Model);
    tlOdin:        Result := GenerateOdinMCPCode(Model);
    tlPerl:        Result := GeneratePerlMCPCode(Model);
    tlLuaJit:      Result := GenerateLuaJitMCPCode(Model);
    tlD:           Result := GenerateDMCPCode(Model);
    tlFSharp:      Result := GenerateFSharpMCPCode(Model);
    tlScala:       Result := GenerateScalaMCPCode(Model);
    tlTcl:         Result := GenerateTclMCPCode(Model);
    tlCrystal:     Result := GenerateCrystalMCPCode(Model);
    tlC3:          Result := GenerateC3MCPCode(Model);
    tlCangjie:     Result := GenerateCangjieMCPCode(Model);
    tlHaskell:     Result := GenerateHaskellMCPCode(Model);
    tlKoka:        Result := GenerateKokaMCPCode(Model);
  end;
end;

function Generate_Target_Readme(Lang: TTargetLang;
  Model: TPascal_Func_Model): TPascalStringList;
begin
  Result := nil;
  case Lang of
    tlPascal:      Result := GeneratePascalReadme(Model);
    tlPython:      Result := GeneratePythonReadme(Model);
    tlCSharp:      Result := GenerateCSharpReadme(Model);
    tlRust:        Result := GenerateRustReadme(Model);
    tlNodeJS:      Result := GenerateNodeMCPReadme(Model);
    tlTypeScript:  Result := GenerateTypeScriptMCPReadme(Model);
    tlGo:          Result := GenerateGoMCPReadme(Model);
    tlJava:        Result := GenerateJavaMCPReadme(Model);
    tlKotlin:      Result := GenerateKotlinMCPReadme(Model);
    tlRuby:        Result := GenerateRubyMCPReadme(Model);
    tlDart:        Result := GenerateDartMCPReadme(Model);
    tlSwift:       Result := GenerateSwiftMCPReadme(Model);
    tlZig:         Result := GenerateZigMCPReadme(Model);
    tlNim:         Result := GenerateNimMCPReadme(Model);
    tlVBNet:       Result := GenerateVBMCPReadme(Model);
    tlElixir:      Result := GenerateElixirMCPReadme(Model);
    tlErlang:      Result := GenerateErlangMCPReadme(Model);
    tlJulia:       Result := GenerateJuliaMCPReadme(Model);
    tlR:           Result := GenerateRMCPReadme(Model);
    tlFortran:     Result := GenerateFortranMCPReadme(Model);
    tlLean4:       Result := GenerateLean4MCPReadme(Model);
    tlGleam:       Result := GenerateGleamMCPReadme(Model);
    tlMoonBit:     Result := GenerateMoonBitMCPReadme(Model);
    tlV:           Result := GenerateVMCPReadme(Model);
    tlOdin:        Result := GenerateOdinMCPReadme(Model);
    tlPerl:        Result := GeneratePerlMCPReadme(Model);
    tlLuaJit:      Result := GenerateLuaJitMCPReadme(Model);
    tlD:           Result := GenerateDMCPReadme(Model);
    tlFSharp:      Result := GenerateFSharpMCPReadme(Model);
    tlScala:       Result := GenerateScalaMCPReadme(Model);
    tlTcl:         Result := GenerateTclMCPReadme(Model);
    tlCrystal:     Result := GenerateCrystalMCPReadme(Model);
    tlC3:          Result := GenerateC3MCPReadme(Model);
    tlCangjie:     Result := GenerateCangjieMCPReadme(Model);
    tlHaskell:     Result := GenerateHaskellMCPReadme(Model);
    tlKoka:        Result := GenerateKokaMCPReadme(Model);
  end;
end;

(* ------------------------------------------------------------------------ *)
(* Conversion                                                                 *)
(* ------------------------------------------------------------------------ *)

function Execute_Conversion(const InputFile, OutputFile: string): Integer;
var
  SrcLang: TSourceLang;
  TgtLang: TTargetLang;
  SourceText: string;
  Tool: tpascal_func_decl_tool;
  Model: TPascal_Func_Model;
  Report: TPascalStringList;
  CodeList: TPascalStringList;
  ReadmeList: TPascalStringList;
  HppPath, CppPath, ReadmePath: string;
begin
  SrcLang := Detect_Source_Lang(InputFile);
  TgtLang := Detect_Target_Lang(OutputFile);

  if SrcLang = slUnknown then
  begin
    DoStatus('Error: cannot detect the source language from "%s".', [InputFile]);
    DoStatus('Supported input extensions: .pas .pp .p .h .hpp .hh .c .cpp .cc .cxx');
    Exit(EXIT_BAD_ARGS);
  end;

  if TgtLang = tlUnknown then
  begin
    DoStatus('Error: cannot detect the target language from "%s".', [OutputFile]);
    DoStatus('Supported output extensions: .pas .pp .p .py .hpp .hh .h .cpp .cc .cxx .c .cs .rs .js .mjs .ts .go .java .kt .rb .dart .swift .zig .nim .vb .exs .ex .erl .jl .r .f90 .lean .gleam .mbt .v .odin .pl .lua .d .fs .scala .tcl .cr .c3 .cj .hs .kk');
    Exit(EXIT_BAD_ARGS);
  end;

  try
    SourceText := Read_Text_File(InputFile);
  except
    on E: Exception do
    begin
      DoStatus('Error: cannot read "%s": %s', [InputFile, E.Message]);
      Exit(EXIT_IO_ERROR);
    end;
  end;

  DoStatus('Reading: %s (%d chars)', [InputFile, Length(SourceText)]);
  DoStatus('Output : %s', [OutputFile]);

  Tool := nil;
  Model := nil;
  Report := nil;
  try
    try
      if SrcLang = slPascal then
        Tool := tpascal_func_decl_tool.CreateFrom_Pascal_Code(SourceText)
      else
        Tool := tpascal_func_decl_tool.CreateFrom_C_Code(SourceText);
    except
      on E: Exception do
      begin
        DoStatus('Error: parse failed: %s', [E.Message]);
        Exit(EXIT_PARSE_FAILED);
      end;
    end;

    if (Tool = nil) or (not Tool.ParseSuccess) then
    begin
      DoStatus('Error: the parser did not accept the source text.');
      Exit(EXIT_PARSE_FAILED);
    end;

    Model := TPascal_Func_Model.Create;
    Report := TPascalStringList.Create;
    Model.LoadFromParser(Tool, Report);

    if Model.FuncCount <= 0 then
    begin
      DoStatus('Error: no usable declarations were found in the source file.');
      DoStatus(Report.Text);
      Exit(EXIT_PARSE_FAILED);
    end;

    DoStatus('Unit   : %s', [Model.UnitName.Text]);
    DoStatus('Funcs  : %d', [Model.FuncCount]);

    if TgtLang = tlCpp then
    begin
      Cpp_Paths_From_Output(OutputFile, HppPath, CppPath);

      CodeList := GenerateHPPCode(Model);
      try
        if (CodeList = nil) or (not Write_Text_List(HppPath, CodeList)) then
        begin
          DoStatus('Error: cannot write "%s".', [HppPath]);
          Exit(EXIT_GEN_FAILED);
        end;
        DoStatus('Wrote  : %s', [HppPath]);
      finally
        CodeList.Free;
        CodeList := nil;
      end;

      CodeList := GenerateCPPCode(Model);
      try
        if (CodeList = nil) or (not Write_Text_List(CppPath, CodeList)) then
        begin
          DoStatus('Error: cannot write "%s".', [CppPath]);
          Exit(EXIT_GEN_FAILED);
        end;
        DoStatus('Wrote  : %s', [CppPath]);
      finally
        CodeList.Free;
        CodeList := nil;
      end;

      ReadmeList := GenerateCPPReadme(Model);
      if ReadmeList <> nil then
      begin
        ReadmePath := Companion_Readme_Path(HppPath);
        if Write_Text_List(ReadmePath, ReadmeList) then
          DoStatus('Wrote  : %s', [ReadmePath]);
        ReadmeList.Free;
        ReadmeList := nil;
      end;
    end
    else
    begin
      CodeList := Generate_Target_Code(TgtLang, Model);
      try
        if (CodeList = nil) or (not Write_Text_List(OutputFile, CodeList)) then
        begin
          DoStatus('Error: cannot write "%s".', [OutputFile]);
          Exit(EXIT_GEN_FAILED);
        end;
        DoStatus('Wrote  : %s', [OutputFile]);
      finally
        CodeList.Free;
        CodeList := nil;
      end;

      ReadmeList := Generate_Target_Readme(TgtLang, Model);
      if ReadmeList <> nil then
      begin
        ReadmePath := Companion_Readme_Path(OutputFile);
        if Write_Text_List(ReadmePath, ReadmeList) then
          DoStatus('Wrote  : %s', [ReadmePath]);
        ReadmeList.Free;
        ReadmeList := nil;
      end;
    end;

    Result := EXIT_OK;

  finally
    if ReadmeList <> nil then
      ReadmeList.Free;
    if Report <> nil then
      Report.Free;
    if Model <> nil then
      Model.Free;
    if Tool <> nil then
      Tool.Free;
  end;
end;

(* ------------------------------------------------------------------------ *)
(* Entry point                                                                *)
(* ------------------------------------------------------------------------ *)

function Process_CommandLine: Boolean;
var
  Arg1, Arg2: string;
  Code: Integer;
begin
  (* No arguments: let the caller start the GUI normally. *)
  if ParamCount <= 0 then
  begin
    Result := True;
    Exit;
  end;

  (* Command-line mode. Route every DoStatus message straight to the
     console so that no main loop is required. *)
  OnDoStatusHook := @CmdLine_DoStatus_Hook;

  CommandLine_ExitCode := EXIT_OK;

  try
    try
      Arg1 := ParamStr(1);

      (* Help. *)
      if (Arg1 = '--help') or (Arg1 = '-h') or (Arg1 = '-?') or (Arg1 = '/?') then
      begin
        Print_Help;
        CommandLine_ExitCode := EXIT_OK;
        Result := False;
        Exit;
      end;

      (* Any other argument requires two positional parameters. *)
      if ParamCount < 2 then
      begin
        DoStatus('Error: expected <input_file> <output_file>.');
        DoStatus('Run "code_decl_to_mcp --help" for usage.');
        CommandLine_ExitCode := EXIT_BAD_ARGS;
        Result := False;
        Exit;
      end;

      Arg2 := ParamStr(2);

      Code := Execute_Conversion(Arg1, Arg2);
      CommandLine_ExitCode := Code;

      if Code = EXIT_OK then
        DoStatus('Done.')
      else
        DoStatus('Failed.');

      Result := False;

    except
      on E: Exception do
      begin
        DoStatus('Unexpected error: %s', [E.Message]);
        CommandLine_ExitCode := EXIT_BAD_ARGS;
        Result := False;
      end;
    end;
  finally
    (* Flush stdout so the parent shell sees every line before the
       process exits. *)
    Flush(Output);
  end;
end;

end.
