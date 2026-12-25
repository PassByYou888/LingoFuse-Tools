# LingoFuse-Tools

> **Z-series open-source navigation**: this project is part of the Z-series open-source ecosystem. Project entry [zpascal.net/platform.html](https://zpascal.net/platform.html) · Capability and download overview [zpascal.net](https://zpascal.net/) · Desktop workbench [Z-Studio](https://zpascal.net/zstudio.html) · GitHub [@PassByYou888](https://github.com/PassByYou888) · Feedback [Issues](https://github.com/PassByYou888/LingoFuse-Tools/issues)

> Chinese version: [readme.md](readme.md) | English version: [readme_en.md](readme_en.md)

> **Development philosophy: human-centered, AI-assisted.** All of Lao Zhang's projects follow this principle: without AI, people can still competently take over and continue the existing development. For example, you can take a repository's code and carry on development completely independently of AI, relying on the source code, documentation and standard engineering workflows; AI is a force that accelerates development, not a barrier to taking over a project.

> *English translation of [readme.md](readme.md).*

> **One Pascal unit or one C header file covers the entire cross-language interface line.**
>
> Code, tests, build scripts, knowledge bases — all grown from the same model, so they never drift.

[LingoFuse](https://github.com/PassByYou888/LingoFuse) is the foundation for cross-language communication. **LingoFuse-Tools** is its **interface generation layer**: it turns the Pascal functions or C functions you are already writing into service / call code that any target language can **call directly** — no IDL to write, no stubs to hand-code, no need to maintain a separate "what the interface looks like" copy for every language.

[Download the pre-built package](https://github.com/PassByYou888/LingoFuse-Tools/releases/tag/pre_build)

> **A note from the author**: this repository was open-sourced simply because it was convenient for my own use. The problem it solves is very specific — I change a Pascal declaration once and do not want to manually sync call code and test assertions across 39 languages. It does not aim to be a "general-purpose code generation framework", and it does no community management. MIT, take it and use it.

---

## The real problem this repository solves: the maintenance entropy of interfaces

The expensive part of a cross-language interface is not "writing it the first time", but **whether, after one change, all languages, all tests, all build scripts and all documentation can keep up together**.

Once `Add(a, b: Integer): Integer` is written, you have to write a call once in Python, a header/impl once in C++, a P/Invoke wrapper once in C#, an assertion once in each test, add a target in CMake, and write "how to use this API" once in the README. **Every additional language doubles the entropy; every signature change can leave an inconsistent byte somewhere.**

LingoFuse-Tools does exactly one thing: **turn the "interface" from something you maintain into something you generate.** You maintain **one declaration**. The generator is responsible for projecting that declaration onto every target language, every protocol, every test and build script. Change the declaration, regenerate, and all targets refresh together. **There is no such thing as "C++ was changed but Rust was forgotten", because there is no hand-written "Rust version" to remember.**

---

## Three tool lines: one declaration, three ways to "reach the other side"

This repository is not "one generator" but **three parallel projection lines**. They share the same parser, the same intermediate model (LV1), and the same type whitelist. The only differences are **which protocol ships the request to the other side** and **what the product set looks like**.

**`code_decl_to_abi`**: Protocol: LingoFuse binary ABI; Positioning in one sentence: When both ends are LingoFuse native, take the shortest path: fixed-width binary, zero JSON parsing, zero text encoding.

**`code_decl_to_json_abi`**: Protocol: HTTP + JSON (via `bridge.py`); Positioning in one sentence: When one end is a browser, an external HTTP client, or a language without a LingoFuse binding, "lend out" LingoFuse's mesh capabilities over HTTP.

**`code_decl_to_mcp`**: Protocol: MCP (Model Context Protocol); Positioning in one sentence: Turn functions directly into tools an AI Agent can discover; the Agent does not need to know LingoFuse, only MCP.

**The selection rule compresses into one sentence**: if the other side **can** load the LingoFuse runtime, prefer ABI; if it **cannot**, use JSON ABI; if the other side is an **Agent**, use MCP.

The three product sets differ — ABI emits service/call source code and tests, JSON ABI additionally emits bridge configuration and an HTML test page, MCP emits a tool provider and tool schema — but **the input contract is the same one**. What you write in a `.pas` or `.h` file is understood by all three lines.

---

## Language support: what each line covers

All three tables below **rely solely on the generator files in the repository's directory tree**. A language appears in the table only if there is a generator unit for it on that tool line.

### `code_decl_to_abi` — the binary ABI line

**Pascal**: ✅ Service, Call, Test; Setup: —.

**Python**: ✅ Service, Call, Test; Setup: —.

**C++**: ✅ Service, Call, Test; Setup: — (handled by `CMakeLists.txt`).

**C#**: ✅ Service, Call, Test; Setup: —.

**Rust**: ✅ Service, Call, Test, Setup.

**Go**: ✅ Service, Call, Test, Setup.

**Java**: ✅ Service, Call, Test, Setup.

**Node.js**: ✅ Service, Call, Test, Setup.

**TypeScript**: ✅ Service, Call, Test, Setup.

**Erlang**: ✅ Service, Call, Test, Setup.

**Julia**: ✅ Service, Call, Test, Setup.

**Zig**: ✅ Service, Call, Test, Setup.

**Swift**: ✅ Service, Call, Test, Setup.

**Ruby**: ✅ Service, Call, Test, Setup.

**Fortran**: ✅ Service, Call, Test, Setup.

**Dart**: ✅ Service, Call, Test, Setup.

**R**: ✅ Service, Call, Test, Setup.

**Nim**: ✅ Service, Call, Test, Setup.

**Kotlin**: ✅ Service, Call, Test, Setup.

**Visual Basic (.NET)**: ✅ Service, Call, Test, Setup.

**V**: ✅ Service, Call, Test, Setup.

**Odin**: ✅ Service, Call, Test, Setup.

**Elixir**: ✅ Service, Call, Test, Setup.

**Lean 4**: ✅ Service, Call, Test, Setup.

**Gleam**: ✅ Service, Call, Test, Setup.

**MoonBit**: ✅ Service, Call, Test, Setup.

**LuaJIT**: ✅ Service, Call, Test, Setup.

**D**: ✅ Service, Call, Test, Setup.

**Perl**: ✅ Service, Call, Test, Setup.

**F#**: ✅ Service, Call, Test, Setup.

**Scala**: ✅ Service, Call, Test, Setup.

**Tcl**: ✅ Service, Call, Test, Setup.

**Crystal**: ✅ Service, Call, Test, Setup.

**Haskell**: ✅ Service, Call, Test, Setup.

**C3**: ✅ Service, Call, Test, Setup.

**Cangjie**: ✅ Service, Call, Test, Setup.

**Koka**: ✅ Service, Call, Test; Notes: new language, currently supports int/float/string; generated ABI tests 14/17 on this machine (the 3 UID callback failures match the hand-written sample on the same machine).

**37 target languages, all with both Service and Call generation capability.**

### `code_decl_to_json_abi` — the HTTP/JSON line

**Pascal / Python / C++ / C# / Rust / Go / Java / Node.js / TypeScript / Erlang / Julia / Zig / Swift / Ruby / Fortran / Dart / R / Nim / Kotlin / Visual Basic (.NET) / V / Odin / Elixir / Lean 4 / Gleam / MoonBit / LuaJIT / D / Perl / F# / Scala / Tcl / Crystal / Haskell / C3 / Cangjie / Koka**: ✅ Service, Call; Notes: 37 languages, consistent with the ABI line (Koka verified end-to-end across three processes 4/4; currently supports int/float/string).

**JavaScript (browser)**: ❌ Service; ✅ Call; Notes: **Call side only**.

**PHP**: ❌ Service; ✅ Call; Notes: **Call side only**.

**Delphi**: ❌ Service; ✅ Call; Notes: **Call side only**.

**The JSON line covers 39 target languages, of which 3 (JS / PHP / Delphi) have only the Call side and the other 36 have both Service and Call; `bridge` is also registered as a helper forwarder, so `--list-languages` reports 40 registered IDs (179 templates).**

### `code_decl_to_mcp` — the MCP line

**Pascal**: Generator: `pas_mcp_generator_tool`.

**Python**: Generator: `py_mcp_generator_tool`.

**C++**: Generator: `cpp_mcp_generator_tool`.

**C#**: Generator: `csharp_mcp_generator_tool`.

**Rust**: Generator: `rust_mcp_generator_tool`.

**Node.js / TypeScript**: Generator: `js_mcp_generator_tool` (`.js` / `.mjs` / `.ts`).

**Go**: Generator: `go_mcp_generator_tool`.

**Java / Kotlin**: Generator: `jvm_mcp_generator_tool` (`.java` / `.kt`).

**Ruby**: Generator: `ruby_mcp_generator_tool`.

**Dart**: Generator: `dart_mcp_generator_tool`.

**Swift**: Generator: `swift_mcp_generator_tool`.

**Zig**: Generator: `zig_mcp_generator_tool`.

**Nim**: Generator: `nim_mcp_generator_tool`.

**Visual Basic (.NET)**: Generator: `vb_mcp_generator_tool`.

**Elixir**: Generator: `elixir_mcp_generator_tool`.

**Erlang**: Generator: `erlang_mcp_generator_tool`.

**Julia**: Generator: `julia_mcp_generator_tool`.

**R**: Generator: `r_mcp_generator_tool`.

**Fortran**: Generator: `fortran_mcp_generator_tool`.

**Lean 4**: Generator: `lean4_mcp_generator_tool`.

**Gleam**: Generator: `gleam_mcp_generator_tool`.

**MoonBit**: Generator: `moonbit_mcp_generator_tool`.

**V**: Generator: `v_mcp_generator_tool`.

**Odin**: Generator: `odin_mcp_generator_tool`.

**LuaJIT**: Generator: `luajit_mcp_generator_tool`.

**D**: Generator: `d_mcp_generator_tool`.

**Perl**: Generator: `perl_mcp_generator_tool`.

**F#**: Generator: `fsharp_mcp_generator_tool`.

**Scala**: Generator: `scala_mcp_generator_tool`.

**Tcl**: Generator: `tcl_mcp_generator_tool`.

**Crystal**: Generator: `crystal_mcp_generator_tool`.

**Haskell**: Generator: `haskell_mcp_generator_tool`.

**C3**: Generator: `c3_mcp_generator_tool`.

**Cangjie**: Generator: `cangjie_mcp_generator_tool`.

**Koka**: Generator: `koka_mcp_generator_tool` (provider compiles; `LF_MCP_NO_AUTORUN=1` smoke exits 0; currently supports int/float/string).

**The MCP line now covers 37 target languages**, aligned with the 37 native LingoFuse binding languages of the ABI and JSON ABI lines. The earlier 22 extension generators, the 10 added on 2026-12-24 (`luajit`, `d`, `perl`, `fsharp`, `scala`, `tcl`, `crystal`, `haskell`, `c3`, `cangjie`), and `koka` added on 2026-12-25 share `mcp_generator_common_tool.pas` for function filtering, naming, descriptions, JSON Schema, and README scaffolding, and all set `Wait_Connection_ReadyOk=True` so tools register only after the Beacon connection is ready. Both CLI and GUI support all 37 target extensions; the original four Pascal / Python / C++ / C# generators are unchanged, and `cmake_for_cpp_mcp_generator_tool` still emits the C++ CMake build script.

**Verification scope**: the earlier 22 extension languages passed their language-specific syntax, type, or compile checks (Julia and R at syntax-parse level only); the 10 added on 2026-12-24 passed compile/type checks and a 5-case handler smoke test, but full LM Studio / Beacon end-to-end verification has not yet been rerun for them. The local LM Studio end-to-end chain was verified with a generated Node.js `calculator` provider: the model received "5 + 7", called `Add(5, 7)` through the MCP gateway, and returned `12`.

### Summary

**`code_decl_to_abi`**: Service languages: 37; Call languages: 37; Total languages involved: **37** (187 templates).

**`code_decl_to_json_abi`**: Service languages: 37; Call languages: 40; Total languages involved: **40** (excluding the `bridge` helper registration; 40 registered IDs and 179 templates including `bridge`).

**`code_decl_to_mcp`**: Service languages: 37; Call languages: 37; Total languages involved: **37**.

**Total across the three lines (deduplicated)**: Service languages: 37; Call languages: 40; Total languages involved: **40**.

> **Delphi, PHP and JavaScript (browser) appear only on the JSON line, and only on the Call side.** They have no Service generation capability, and no ABI / MCP generators.

---

## The governing principle: generation boundaries are set by the "type whitelist", not by "language"

LingoFuse-Tools has a design that does not look much like a "code generator": **it does not try to understand arbitrary types; it only recognizes three ABI families — integers, floats, and strings.**

This means:

- Whether a function **can be generated** depends neither on whether it is Pascal or C, nor on whether the target language is Rust or R, but only on whether its parameters and return value fall into these three families.
- `Boolean`, `Variant`, arrays, records, classes, interfaces, enums, pointers, `TDateTime` — **the whole declaration is silently dropped**. It is not "partially generated", and it is not "reported later at runtime". The generator filters them out during the normalization stage and leaves one line in the log with the reason.
- Complex structures cannot "pass through", but they can be **downgraded**: stuff JSON into a `string` and let the other side deserialize it itself. This is the only supported "complex type escape hatch".

This principle determines the **applicable shape** of this repository: it best fits systems whose **interfaces are naturally numeric/string intensive** — compute engines, protocol gateways, data pipelines, embedded control planes. If an interface is inherently "pass an object in, pass an object out", LingoFuse-Tools forces you to make an explicit serialization decision at the declaration level. That friction is deliberate, not a defect.

---

## Engineering positioning: not "yet another gRPC code generator", but "a single source of truth for cross-language interfaces"

A gRPC `.proto` is an **interface definition**, and what it generates are **stubs**. LingoFuse-Tools' `.pas` / `.h` is **the implementation itself**, and what it generates is **the layer that exposes the implementation as remotely callable**.

This difference has three engineering consequences:

**First, it has no "IDL drift" failure mode.** The function is already in the header file. You do not need to maintain an IDL separate from the implementation, so the classic drift of "the IDL changed but the implementation did not" or "the implementation changed but the IDL did not" cannot occur.

**Second, it is "whole-product" generation, not "client stub only".** One run of `code_decl_to_abi` produces the service side (registering the function into the mesh), the call side (letting other languages call it), test programs (end-to-end verification), build scripts (CMake / Cargo / Maven etc.) and a knowledge base (how to build, deploy and troubleshoot this product). **The caller does not just get "an API that can be called", but a complete path from compilation to execution.**

**Third, it is "Agent native", not "Agent compatible".** Each tool is itself an MCP tool provider, and each tool ships with a knowledge base written for AI (input contract, wire format, pitfall records, debugging tree). **An Agent can drive the entire tool chain without reading the generator source code** — it calls `Generate` over MCP, then reads the knowledge base to understand what was generated. This is the most essential difference between this repository and most "AI-friendly" tools: **AI is the primary user, not an added feature.**

---

## Unified capabilities: four front ends, one back end

All three tools share the same front-end shapes. There is no split of "this tool has a GUI but that one only has a CLI".

**GUI**: Concrete form: A five-tab wizard: Welcome → Source Code → Source ↔ JSON → JSON ↔ Model → Final Source. At every step you can manually inspect/correct the intermediate JSON — it is not a black box.

**CLI**: Concrete form: File to file, no UI, with clear exit-code semantics (0 success / 1 bad arguments / 2 parse failure / 3 generation failure / 4 I/O error).

**MCP**: Concrete form: After the GUI starts, it automatically registers as an MCP tool provider. `code_decl_to_abi` exposes 31 tools, `code_decl_to_json_abi` 3, and `code_decl_to_mcp` 3 (`CodeDeclToMcp_GenerateAll`, `CodeDeclToMcp_ListTargets`, `CodeDeclToMcp_GetTarget`) — the counts differ because workflow granularity differs, not because capability differs.

**Programmatic interface**: Concrete form: Every generator is an independent Pascal unit exporting a `GenerateXxxCode(Model)` function. You can bypass all front ends and call it directly from your own Pascal program.

**The output of GUI / CLI / MCP is byte-identical.** The `internal_call_*` functions of the MCP layer literally call the GUI's button handlers; there is no "the MCP path quietly does something different".

---

## Quick start

**Prerequisites**: Free Pascal 3.2+ or Delphi 10.4+; Lazarus (for GUI builds) or the `fpc` command line; the bundled zCore source in `zCore/` (no submodule required); the LingoFuse runtime (`LingoFuse64.dll` / `liblingofuse.so` / `liblingofuse.dylib` + `z_ipc_*`) on `PATH` or in the same directory as the tool executable.

```bash
lazbuild -B src/pascal_c_to_abi/code_decl_to_abi.lpi
lazbuild -B src/pascal_c_to_json_abi/code_decl_to_json_abi.lpi
lazbuild -B src/pascal_c_to_mcp/code_decl_to_mcp.lpi
```

**CLI examples**:

```bash
# Pascal -> binary ABI (one of 36 languages)
code_decl_to_abi calculator.pas
# Products include: calculator_service.hpp + calculator_call.hpp + tests + CMake

# C++ header file -> HTTP/JSON ABI (39 languages, including Call-only JS/PHP/Delphi)
code_decl_to_json_abi ComplexTestUnit.h
# Products include: calculator_service.hpp + bridge configuration + HTML test page

# Pascal -> MCP tool provider (one of 36 target languages, selected by output extension)
code_decl_to_mcp calculator.pas calculator_provider.rs
# Products include: <base> provider (tool schema + handler) + `<base>_readme.md`
```

**MCP**: after the GUI starts, the tool automatically registers with the `agent_main_app` beacon. Taking `code_decl_to_mcp` as an example, an Agent needs only three steps: `SetSourceCode` → `ConvertToXxxMCP` → `GetLastXxxCode/Readme`. No GUI interaction, no CLI invocation — no different from calling any other MCP tool.

---

## Knowledge bases: "interface manuals" written for AI, from the same source as the code

Every tool ships with a knowledge base whose content is not "a tutorial written for humans" but **a contract that AI can consume directly**:

- **Input contract** (`pascal_code_abi_rule.md` / `C_code_abi_rule.md` / `pascal_code_json_abi_rule.md` / `C_code_json_abi_rule.md` / `pascal_code_mcp_rule.md` / `C_code_mcp_rule.md`): which declarations get extracted, which get silently dropped, that parameter names must appear at the start of the line, that `{ }` comments must not contain `}`, why C's `void *` is rejected on the Pascal side — **every rule comes with ✅/❌ code examples**.
- **Wire protocol** (`MCP_API_Contract.md`): UTF-8 + NUL framing, status byte semantics, the `required` array containing all parameters, the mandatory `ensure_ascii=False` — **at the byte level, not the pseudocode level**.
- **Pitfall records** (`R_ABI_Generator_Knowledge_Base.md` / `Dart_ABI_Generators_Fix_Report.md` / `Fortran_ABI_Generator_Work_Report.md` / `LingoFuse_Ruby_ABI_Integration_Report.md` / `swift_abi_generator_development_log.md` / `TypeScript_ABI_Generator_Development_Report.md` / `LingoFuse_JS_Async_Generator_Fix_Knowledge_Base.md`): records of the places where "what I assumed" was overturned by actual testing — `int64` losing precision in JS, `_timer.unref()` making async hang forever, Ruby's dispatcher thread touching a dangling pointer after the DLL unloads, Swift's missing `LF_LoadLibrary` call causing all `LF_*` calls to fail silently.

**Feed them to an Agent and the Agent can take over the tool.** This is the repository's design promise: the knowledge base is not "documentation", it is **an executable interface specification**.

---

## Repository structure (quick look)

- `src/pascal_c_to_abi` — <- code_decl_to_abi (binary ABI)
- `src/pascal_c_to_abi/code_decl_to_abi.lpr` — <- main program (CLI/GUI dispatch)
- `src/pascal_c_to_abi/code_decl_to_abi_frm.pas`
- `src/pascal_c_to_abi/code_decl_to_abi_cmdline.pas`
- `src/pascal_c_to_abi/*_abi_*_generator_tool.pas` — generators for 36 languages
- `src/pascal_c_to_abi/*_rule.md / *Knowledge*.md` — <- input contracts + pitfall library
- `src/pascal_c_to_json_abi` — <- code_decl_to_json_abi (HTTP/JSON)
- `src/pascal_c_to_json_abi/http_bridge_setup_generator_tool.pas` — <- bridge startup script
- `src/pascal_c_to_json_abi/http_*_abi_*generator_tool.pas` — generators for 39 languages (plus bridge helper unit)
- `src/pascal_c_to_mcp` — <- code_decl_to_mcp (MCP)
- `src/pascal_c_to_mcp/*_mcp_generator_tool.pas` — generators for 36 languages (plus shared `mcp_generator_common_tool.pas`)
- `src/pascal_c_to_mcp/MCP_API_Contract.md`
- `src/common` — <- shared foundation (lingofuse_import / helper)
- `zCore/` — <- bundled Z framework source (vendored in-repo, no submodule)

In every tool directory, **generator units sit side by side with knowledge bases** — deliberately: reading generator behavior and reading contract documentation happen in the same field of view, so there is no break of the kind "the code is here, the documentation is in another repository".

---

## Who this repository is not for

- **People who want "install it and run, one command for all languages"**: the generator itself must be built with FPC/Lazarus, and the target languages' build scripts need that language's toolchain. The generator only guarantees that "the generated code is complete", not that "every compiler is installed on your machine".
- **People whose interfaces are inherently "object in, object out"**: types outside the three ABI families are dropped. You need to make a serialization decision at the declaration level first; that is not something the generator does for you.
- **People who need a mature community, Stack Overflow Q&A, and third-party tutorials**: it is maintained by one person; Issues get answered, but there is no SLA.

**Conversely**: if you need to **expose a set of Pascal / C functions you are already using to 39 languages with minimal manual maintenance cost**, and you accept the boundary of "only integers / floats / strings, complex structures are serialized into strings yourself", then this repository is the implementation closest to a "single source of truth" that can be found today.

---

## Copyright and license

The generator source, templates, scripts and documentation in this repository were written by Lao Zhang (PassByYou888 / LingoFuse Team) and are released under the **MIT License** in [`LICENSE`](LICENSE) (Copyright (c) 2026 Lao Zhang). Keep the copyright and license notices when redistributing.

No third-party source code, binary libraries or model weights are bundled in this repository. FPC / Lazarus, Delphi, the target-language compilers and runtimes, and the LingoFuse native library are external dependencies governed by their own licenses. Third-party models mentioned in the docs (including NVIDIA Nemotron) are not included and remain subject to the model publisher's license. Links to external projects such as `zIPC` are for ecosystem reference only and do not change their licenses.

---

## Related projects

- **[LingoFuse](https://github.com/PassByYou888/LingoFuse)** — the communication foundation
- **[LingoFuse-pasAgent-v3](https://github.com/PassByYou888/LingoFuse-pasAgent-v3)** — the Agent and MCP runtime
- **[zIPC](https://github.com/PassByYou888/zIPC)** — the underlying same-machine IPC

---

## Technology Systems

Classified by source files:

- Cross-Language RPC & Distributed Systems (S07)
- Core Library (S01)
- Object Data & Storage (S02)
- Script Engine & Pascal VM (S08)

---

## Code Statistics

- Code lines (non-empty, non-comment): 269,905
- Physical lines: 327,806
- Code files: 294
- Language breakdown: Pascal 269,468 (99.8%); ASM 415 (0.2%); Shell/Bat/PS 22 (0.0%)
- Counting rules: code lines are non-empty, non-comment lines; binaries and form/project descriptor files are excluded.

---

## Hypothetical AI Regeneration Cost Estimate

> Note: This repository was not necessarily written entirely by AI; much of the code may be human-written. The figures below are only a hypothetical budget for regenerating the entire codebase with AI from scratch, not actual expenses. Based on December 2026 API list prices (1 USD ≈ 7.1 CNY), assuming daytime work (no DeepSeek off-peak discount) and, based on statistical estimates, an average of 3 or more failed attempts per project; here we conservatively assume 3 failures (1 success + 3 failed retries = 4 attempts in total), with 5x source tokens for input and 2x for output per attempt, excluding caching and Batch discounts.
>
> No project is conjured out of thin air: every project is built through repeated failures, setbacks, and retries, which is the normal way an AI agent develops software. Before agents and the AI era became mainstream, the author also frequently overturned his own designs and architectures; each overturn was a step forward, and each overturn meant starting over from scratch. Traces of this evolution can be seen in projects such as ZServer4D and in the path from ZNet to ZNetV2.

- Source size: about 3,381,387 tokens (estimated at 3.34 characters/token)
- Estimated token consumption: about 67,627,740 input tokens, about 27,051,096 output tokens
- DeepSeek (deepseek-v4-pro daytime): about ¥1,339 ($189)
- Claude (Claude Sonnet 5.5/5.6): about ¥2,881 ($406)
- GPT (GPT-6.2 Sol): about ¥2,881 ($406)

---

## About the author

**Lao Zhang (QQ: 600585)** — independent developer (PassByYou888), maintaining the Z-family open-source projects. Projects and feedback: <https://github.com/PassByYou888>.
