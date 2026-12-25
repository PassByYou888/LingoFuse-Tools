program code_decl_to_mcp;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\zCore\src\Z.Define.inc}

{$apptype console}

uses
  mimalloc4p,
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  {$IFDEF HASAMIGA}
  athreads,
  {$ENDIF}
  Interfaces, // this includes the LCL widgetset
  Forms,
  lingofuse_import,
  code_decl_to_mcp_frm,
  pas_mcp_generator_tool,
  py_mcp_generator_tool,
  cpp_mcp_generator_tool,
  code_decl_to_mcp_api_tool_provider_unit,
  code_decl_to_mcp_cmdline, cmake_for_cpp_mcp_generator_tool, csharp_mcp_generator_tool,
  mcp_generator_common_tool,
  rust_mcp_generator_tool, js_mcp_generator_tool, go_mcp_generator_tool,
  jvm_mcp_generator_tool, ruby_mcp_generator_tool, dart_mcp_generator_tool,
  swift_mcp_generator_tool, zig_mcp_generator_tool, nim_mcp_generator_tool,
  vb_mcp_generator_tool, elixir_mcp_generator_tool, erlang_mcp_generator_tool,
  julia_mcp_generator_tool, r_mcp_generator_tool, fortran_mcp_generator_tool,
  lean4_mcp_generator_tool, gleam_mcp_generator_tool, moonbit_mcp_generator_tool,
  v_mcp_generator_tool, odin_mcp_generator_tool, perl_mcp_generator_tool, luajit_mcp_generator_tool, d_mcp_generator_tool, fsharp_mcp_generator_tool, scala_mcp_generator_tool, tcl_mcp_generator_tool, crystal_mcp_generator_tool, c3_mcp_generator_tool, cangjie_mcp_generator_tool, haskell_mcp_generator_tool, koka_mcp_generator_tool;

  {$R *.res}

begin
  try
    if not Process_CommandLine then
    begin
      exitCode := CommandLine_ExitCode;
      exit;
    end;
    RequireDerivedFormResource := True;
  Application.Scaled:=True;
    {$PUSH}
    {$WARN 5044 OFF}
    Application.MainFormOnTaskbar := True;
    {$POP}
    Application.Initialize;
    Application.CreateForm(TCodeDeclToMcpForm, CodeDeclToMcpForm);
    Application.Run;
  finally
    LF_Shutdown();
  end;
end.
