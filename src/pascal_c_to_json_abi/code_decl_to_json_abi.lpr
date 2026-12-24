program code_decl_to_json_abi;

{$mode objfpc}{$H+}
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
  Forms, lingofuse_import, code_decl_to_abi_json_frm, http_pas_abi_service_generator_tool, http_pas_abi_call_generator_tool, http_pas_abi_test_generator_tool,
  http_js_abi_call_generator_tool, http_py_abi_service_generator_tool, http_py_abi_call_generator_tool, http_cpp_abi_service_generator_tool, http_cpp_abi_call_generator_tool,
  code_decl_to_json_abi_mcp_api_tool_provider_unit, code_decl_to_json_abi_cmdline, http_cmake_generator_tool, http_csharp_abi_service_generator_tool,
  http_csharp_abi_call_generator_tool, http_csharp_abi_test_generator_tool, code_decl_to_json_abi_registry, http_py_abi_test_generator_tool, http_nodejs_abi_call_generator_tool,
  http_nodejs_abi_service_generator_tool, http_nodejs_abi_test_generator_tool, http_ts_abi_service_generator_tool, http_ts_abi_call_generator_tool, http_ts_abi_test_generator_tool,
  http_php_abi_call_generator_tool, http_php_abi_test_generator_tool, http_rust_abi_call_generator_tool, http_rust_abi_service_generator_tool, http_rust_abi_test_generator_tool,
  http_go_abi_call_generator_tool, http_go_abi_service_generator_tool, http_go_abi_test_generator_tool, http_java_abi_call_generator_tool, http_java_abi_service_generator_tool,
  http_java_abi_test_generator_tool, http_delphi_abi_call_generator_tool, http_delphi_abi_test_generator_tool, http_dart_abi_call_generator_tool,
  http_dart_abi_service_generator_tool, http_dart_abi_test_generator_tool, http_swift_abi_call_generator_tool, http_swift_abi_service_generator_tool,
  http_swift_abi_test_generator_tool, http_ruby_abi_call_generator_tool, http_ruby_abi_service_generator_tool, http_ruby_abi_test_generator_tool, http_zig_abi_call_generator_tool,
  http_zig_abi_service_generator_tool, http_zig_abi_test_generator_tool, http_zig_abi_test_setup_generator_tool, http_erlang_abi_call_generator_tool, 
http_erlang_abi_service_generator_tool, http_erlang_abi_test_generator_tool, http_erlang_abi_test_setup_generator_tool, http_fortran_abi_service_generator_tool, 
http_fortran_abi_call_generator_tool, http_fortran_abi_test_generator_tool, http_fortran_abi_test_setup_generator_tool, http_julia_abi_call_generator_tool, 
http_julia_abi_service_generator_tool, http_julia_abi_test_generator_tool, http_julia_abi_test_setup_generator_tool, http_R_abi_call_generator_tool, 
http_R_abi_service_generator_tool, http_R_abi_test_generator_tool, http_R_abi_test_setup_generator_tool, http_nodejs_abi_test_setup_generator_tool, 
http_ts_abi_test_setup_generator_tool, http_bridge_setup_generator_tool, http_nim_abi_generator_tool, http_kotlin_abi_generator_tool, http_vb_abi_generator_tool, http_v_abi_generator_tool, http_odin_abi_generator_tool, http_elixir_abi_generator_tool, http_lean4_abi_generator_tool, http_gleam_abi_generator_tool, http_moonbit_abi_generator_tool, http_c3_abi_generator_tool, http_cangjie_abi_generator_tool, http_luajit_abi_generator_tool, http_crystal_abi_generator_tool, http_d_abi_generator_tool, http_perl_abi_generator_tool, http_fsharp_abi_generator_tool, http_scala_abi_generator_tool, http_tcl_abi_generator_tool, http_haskell_abi_generator_tool, http_koka_abi_generator_tool;

  {$R *.res}

begin
  try
    if not Process_CommandLine then
    begin
      exitCode := CommandLine_ExitCode;
      exit;
    end;

    RequireDerivedFormResource := True;
    Application.Scaled := True;
    {$PUSH}
    {$WARN 5044 OFF}
    Application.MainFormOnTaskbar := True;
    {$POP}
    Application.Initialize;
    Application.CreateForm(Tcode_decl_to_abi_json_form, code_decl_to_abi_json_form);
    Application.Run;
  finally
    LF_Shutdown;
  end;
end.










