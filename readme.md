> English version: [readme_en.md](readme_en.md)

# LingoFuse-Tools

> **Z 系开源项目导航**：本项目属于 Z 系开源生态。项目入口 [github.com/PassByYou888/Z-AgentHub](https://github.com/PassByYou888/Z-AgentHub) · 能力与下载总览 [zpascal.net](https://zpascal.net/) · 桌面工作台 [Z-Studio](https://zpascal.net/zstudio.html) · 开源主页 [GitHub @PassByYou888](https://github.com/PassByYou888) · 问题反馈 [Issues](https://github.com/PassByYou888/LingoFuse-Tools/issues)


> **开发理念：以人类为中心，借助 AI 的力量。** 老张的所有项目都坚持这一原则：离开 AI 之后，人类仍然可以胜任并接手现有的开发。例如，你现在使用一个仓库的代码继续开发，可以完全脱离 AI，依靠源码、文档和常规工程流程独立完成；AI 只是加速开发的力量，不是接手项目的门槛。

> **一份 Pascal 单元或一个 C 头文件，铺开整条跨语言接口线。**
>
> 代码、测试、构建脚本、知识库——从同一个模型长出来，不会漂移。

[LingoFuse](https://github.com/PassByYou888/LingoFuse) 是跨语言通讯地基。**LingoFuse-Tools** 是它的**接口生成层**：把你已经在写的 Pascal 函数或 C 函数，一次性变成任意目标语言可以**直接调用**的 service / call 代码——不需要写 IDL，不需要手写桩，不需要为每种语言重复维护一份“接口长什么样”。

[下载预构建包](https://github.com/PassByYou888/LingoFuse-Tools/releases/tag/pre_build)

> **作者的话**：这个仓库也是自用顺手开源的。它解决的问题很具体——我改一次 Pascal 声明，不想再手动同步 39 种语言的调用代码和测试断言。它不追求成为“通用代码生成框架”，也不做社区运营。MIT，拿去用。

---

## 这个仓库解决的真实问题：接口的维护熵增

跨语言接口最贵的不是“第一次写出来”，而是**改一次之后，所有语言、所有测试、所有构建脚本、所有文档能不能一起跟上**。

一个 `Add(a, b: Integer): Integer` 写出来，要在 Python 里写一遍调用、在 C++ 里写一遍 header/impl、在 C# 里写一遍 P/Invoke 封装、在测试里各写一遍断言、在 CMake 里加一个 target、在 README 里写一遍“这个 API 怎么用”。**每多一种语言，熵增翻一倍；每改一次签名，所有地方都可能留下一个不一致的字节。**

LingoFuse-Tools 做的事只有一件：**把“接口”从“维护物”变成“生成物”。** 你维护**一份声明**。生成器负责把这份声明投影到每一种目标语言、每一种协议、每一套测试和构建脚本上。改声明，重新生成，所有目标一起刷新。**不存在“C++ 改了但 Rust 忘了改”这种事，因为根本没有手写的“Rust 版本”需要去记。**

---

## 三条工具线：同一份声明，三种“到对面”的方式

仓库里不是“一个生成器”，而是**三条并行的投影线**。它们共享同一套解析器、同一套中间模型（LV1）、同一套类型白名单。区别只在**用什么协议把请求送到对面**，以及**产物集长什么样**。

**`code_decl_to_abi`**：协议：LingoFuse 二进制 ABI；一句话定位：两端都是 LingoFuse 原生时，走最短路径：定宽二进制、零 JSON 解析、零文本编码。

**`code_decl_to_json_abi`**：协议：HTTP + JSON（经 `bridge.py`）；一句话定位：一端是浏览器、外部 HTTP 客户端，或某种没有 LingoFuse 绑定的语言时，用 HTTP 把 LingoFuse 的 mesh 能力“借”出去。

**`code_decl_to_mcp`**：协议：MCP（Model Context Protocol）；一句话定位：把函数直接变成 AI Agent 可以发现的工具，不需要 Agent 懂 LingoFuse，只需要懂 MCP。

**选择规则可以压缩成一句话**：如果对面**能**加载 LingoFuse 运行时，优先用 ABI；如果对面**不能**，用 JSON ABI；如果对面是 **Agent**，用 MCP。

三者的产物集不同——ABI 出 service/call 源码和测试，JSON ABI 额外出 bridge 配置和 HTML 测试页，MCP 出 tool provider 和 tool schema——但**输入契约是同一份**。你在 `.pas` 或 `.h` 里写的东西，三条线都认。

---

## 语言支持：三条线各自覆盖什么

以下三张表**全部以仓库目录树中的生成器文件为唯一依据**。表中出现即代表该语言在该工具线下有生成器单元。

### `code_decl_to_abi` — 二进制 ABI 线

**Pascal**：✅ Service、Call、Test；Setup：—。

**Python**：✅ Service、Call、Test；Setup：—。

**C++**：✅ Service、Call、Test；Setup：—（由 `CMakeLists.txt` 承担）。

**C#**：✅ Service、Call、Test；Setup：—。

**Rust**：✅ Service、Call、Test、Setup。

**Go**：✅ Service、Call、Test、Setup。

**Java**：✅ Service、Call、Test、Setup。

**Node.js**：✅ Service、Call、Test、Setup。

**TypeScript**：✅ Service、Call、Test、Setup。

**Erlang**：✅ Service、Call、Test、Setup。

**Julia**：✅ Service、Call、Test、Setup。

**Zig**：✅ Service、Call、Test、Setup。

**Swift**：✅ Service、Call、Test、Setup。

**Ruby**：✅ Service、Call、Test、Setup。

**Fortran**：✅ Service、Call、Test、Setup。

**Dart**：✅ Service、Call、Test、Setup。

**R**：✅ Service、Call、Test、Setup。

**Nim**：✅ Service、Call、Test、Setup。

**Kotlin**：✅ Service、Call、Test、Setup。

**Visual Basic (.NET)**：✅ Service、Call、Test、Setup。

**V**：✅ Service、Call、Test、Setup。

**Odin**：✅ Service、Call、Test、Setup。

**Elixir**：✅ Service、Call、Test、Setup。

**Lean 4**：✅ Service、Call、Test、Setup。

**Gleam**：✅ Service、Call、Test、Setup。

**MoonBit**：✅ Service、Call、Test、Setup。

**LuaJIT**：✅ Service、Call、Test、Setup。

**D**：✅ Service、Call、Test、Setup。

**Perl**：✅ Service、Call、Test、Setup。

**F#**：✅ Service、Call、Test、Setup。

**Scala**：✅ Service、Call、Test、Setup。

**Tcl**：✅ Service、Call、Test、Setup。

**Crystal**：✅ Service、Call、Test、Setup。

**Haskell**：✅ Service、Call、Test、Setup。

**C3**：✅ Service、Call、Test、Setup。

**Cangjie**：✅ Service、Call、Test、Setup。

**Koka**：✅ Service、Call、Test；备注：新增语言，当前支持 int/float/string；ABI 生成测试本机 14/17（3 项 UID 回调与手写样例同机一致）。

**37 种目标语言，全部同时具备 Service 与 Call 生成能力。**

### `code_decl_to_json_abi` — HTTP/JSON 线

**Pascal / Python / C++ / C# / Rust / Go / Java / Node.js / TypeScript / Erlang / Julia / Zig / Swift / Ruby / Fortran / Dart / R / Nim / Kotlin / Visual Basic (.NET) / V / Odin / Elixir / Lean 4 / Gleam / MoonBit / LuaJIT / D / Perl / F# / Scala / Tcl / Crystal / Haskell / C3 / Cangjie / Koka**：✅ Service、Call；备注：37 种，与 ABI 线一致（Koka 已三进程实跑 4/4，当前支持 int/float/string）。

**JavaScript（浏览器）**：❌ Service；✅ Call；备注：**仅 Call 侧**。

**PHP**：❌ Service；✅ Call；备注：**仅 Call 侧**。

**Delphi**：❌ Service；✅ Call；备注：**仅 Call 侧**。

**JSON 线覆盖 39 种目标语言，其中 3 种（JS / PHP / Delphi）只有 Call 侧，其余 36 种 Service + Call；另有 `bridge` 作为桥接转发器注册，因此 `--list-languages` 显示 40 个注册 ID（179 个模板）。**

### `code_decl_to_mcp` — MCP 线

**Pascal**：生成器：`pas_mcp_generator_tool`。

**Python**：生成器：`py_mcp_generator_tool`。

**C++**：生成器：`cpp_mcp_generator_tool`。

**C#**：生成器：`csharp_mcp_generator_tool`。

**Rust**：生成器：`rust_mcp_generator_tool`。

**Node.js / TypeScript**：生成器：`js_mcp_generator_tool`（`.js` / `.mjs` / `.ts`）。

**Go**：生成器：`go_mcp_generator_tool`。

**Java / Kotlin**：生成器：`jvm_mcp_generator_tool`（`.java` / `.kt`）。

**Ruby**：生成器：`ruby_mcp_generator_tool`。

**Dart**：生成器：`dart_mcp_generator_tool`。

**Swift**：生成器：`swift_mcp_generator_tool`。

**Zig**：生成器：`zig_mcp_generator_tool`。

**Nim**：生成器：`nim_mcp_generator_tool`。

**Visual Basic (.NET)**：生成器：`vb_mcp_generator_tool`。

**Elixir**：生成器：`elixir_mcp_generator_tool`。

**Erlang**：生成器：`erlang_mcp_generator_tool`。

**Julia**：生成器：`julia_mcp_generator_tool`。

**R**：生成器：`r_mcp_generator_tool`。

**Fortran**：生成器：`fortran_mcp_generator_tool`。

**Lean 4**：生成器：`lean4_mcp_generator_tool`。

**Gleam**：生成器：`gleam_mcp_generator_tool`。

**MoonBit**：生成器：`moonbit_mcp_generator_tool`。

**V**：生成器：`v_mcp_generator_tool`。

**Odin**：生成器：`odin_mcp_generator_tool`。

**LuaJIT**：生成器：`luajit_mcp_generator_tool`。

**D**：生成器：`d_mcp_generator_tool`。

**Perl**：生成器：`perl_mcp_generator_tool`。

**F#**：生成器：`fsharp_mcp_generator_tool`。

**Scala**：生成器：`scala_mcp_generator_tool`。

**Tcl**：生成器：`tcl_mcp_generator_tool`。

**Crystal**：生成器：`crystal_mcp_generator_tool`。

**Haskell**：生成器：`haskell_mcp_generator_tool`。

**C3**：生成器：`c3_mcp_generator_tool`。

**Cangjie**：生成器：`cangjie_mcp_generator_tool`。

**Koka**：生成器：`koka_mcp_generator_tool`（provider 已编译通过，`LF_MCP_NO_AUTORUN=1` 冒烟退出码 0；当前支持 int/float/string）。

**MCP 线当前覆盖 37 种目标语言**，与 ABI / JSON ABI 的 37 种 LingoFuse 原生绑定语言一致。原有 22 个扩展生成器与 2026-12-24 新增的 10 个生成器（`luajit`、`d`、`perl`、`fsharp`、`scala`、`tcl`、`crystal`、`haskell`、`c3`、`cangjie`）以及 2026-12-25 新增的 `koka` 共享 `mcp_generator_common_tool.pas` 的工具过滤、命名、描述、JSON Schema 与 README 骨架，并统一设置 `Wait_Connection_ReadyOk=True` 等待 Beacon 连接就绪后再注册工具。CLI 与 GUI 均已支持全部 37 种目标语言扩展名；原有 Pascal / Python / C++ / C# 四个生成器保持原样（另有 `cmake_for_cpp_mcp_generator_tool` 为 C++ 侧生成 CMake 构建脚本）。

**验证口径**：前 22 种扩展语言的生成产物通过各自语法/类型/编译检查（Julia、R 为语法解析级）；2026-12-24 新增的 10 种语言通过编译/类型检查与 5 用例 handler 冒烟测试，但尚未重跑 LM Studio / Beacon 全链路端到端验证。LM Studio 本地端到端链路已用 Node.js 生成的 `calculator` provider 实测：模型收到 “5 + 7” 后经 MCP 网关调用 `Add(5, 7)`，返回 `12`。

### 汇总

**`code_decl_to_abi`**：Service 语言数：37；Call 语言数：37；合计涉及语言数：**37**（187 个模板）。

**`code_decl_to_json_abi`**：Service 语言数：37；Call 语言数：40；合计涉及语言数：**40**（不含 `bridge` 辅助注册项；含 bridge 共 40 个注册 ID、179 个模板）。

**`code_decl_to_mcp`**：Service 语言数：37；Call 语言数：37；合计涉及语言数：**37**。

**三线去重合计**：Service 语言数：37；Call 语言数：40；合计涉及语言数：**40**。

> **Delphi、PHP、JavaScript（浏览器）只在 JSON 线出现，且只有 Call 侧。** 它们没有 Service 生成能力，也没有 ABI / MCP 生成器。

---

## 应用规律：生成的边界由“类型白名单”划定，不由“语言”划定

LingoFuse-Tools 有一个不太像“代码生成器”的设计：**它不试图理解任意类型，只承认三个 ABI 家族——整数、浮点、字符串。**

这意味着：

- 一个函数**能不能被生成**，不取决于它是 Pascal 还是 C，不取决于目标语言是 Rust 还是 R，只取决于它的参数和返回值是否落在这三个家族里。
- `Boolean`、`Variant`、数组、记录、类、接口、枚举、指针、`TDateTime`——**整条声明被静默丢弃**，不是“部分生成”，不是“运行时再报错”。生成器在规范化阶段就把它们筛掉，日志里留一行原因。
- 复杂结构不能“透传”，但可以**降级**：把 JSON 塞进 `string`，对面自己反序列化。这是唯一被支持的“复杂类型逃生通道”。

这条规律决定了这个仓库的**适用形状**：它最适合**接口本身是数值/字符串密集**的系统——计算引擎、协议网关、数据管道、嵌入式控制面。如果接口天然是“传一个对象进来、改一个对象出去”，LingoFuse-Tools 会强迫你在声明层面做一次显式序列化决策，这是刻意的摩擦，不是缺陷。

---

## 工程定位：不是“又一个 gRPC 代码生成”，而是“跨语言接口的单一真相源”

gRPC 的 `.proto` 是**接口定义**，生成的是**桩**。LingoFuse-Tools 的 `.pas` / `.h` 是**实现本身**，生成的是**把实现暴露成远程可调用的那一层**。

这个差别带来三个工程后果：

**第一，它没有“IDL 漂移”这个故障模式。** 函数本来就在头文件里。你不需要维护一份和实现分离的 IDL，也就不会出现“IDL 改了实现没改”或“实现改了 IDL 没改”的经典漂移。

**第二，它是“全产物”生成，不是“只生成客户端桩”。** 一次 `code_decl_to_abi` 会同时产出 service 侧（把函数注册进 mesh）、call 侧（让别的语言能调它）、测试程序（端到端跑通）、构建脚本（CMake / Cargo / Maven 等）和知识库（这个产物怎么构建、怎么部署、怎么排错）。**调用方拿到的不只是一份“可以调用的 API”，而是一整条从编译到运行的路径。**

**第三，它是“Agent 原生”的，不是“Agent 兼容”的。** 每个工具本身就是 MCP tool provider，每个工具都自带一份给 AI 读的知识库（输入契约、线格式、踩坑记录、调试树）。**Agent 不需要读生成器源码就能驱动整个工具链**——它通过 MCP 调 `Generate`，然后读知识库来理解生成出来的东西。这是这个仓库和大多数“AI-friendly”工具最本质的区别：**AI 是主用户，不是附加功能。**

---

## 统一能力：四个前端入口，一个后端

三个工具**全部**共享同一套前端形态。没有“这个工具有 GUI 但那个只有 CLI”的分裂。

**GUI**：具体形态：五标签页向导：Welcome → Source Code → Source ↔ JSON → JSON ↔ Model → Final Source。每一步可以手工检查/修正中间 JSON，不是黑盒。

**CLI**：具体形态：文件到文件，无 UI，退出码语义明确（0 成功 / 1 参数错 / 2 解析失败 / 3 生成失败 / 4 I/O 错）。

**MCP**：具体形态：GUI 启动后自动注册为 MCP tool provider。`code_decl_to_abi` 暴露 31 个工具，`code_decl_to_json_abi` 3 个，`code_decl_to_mcp` 3 个（`CodeDeclToMcp_GenerateAll`、`CodeDeclToMcp_ListTargets`、`CodeDeclToMcp_GetTarget`）——数量不同是因为工作流粒度不同，不是能力差异。

**程序化接口**：具体形态：每个生成器都是独立的 Pascal 单元，导出 `GenerateXxxCode(Model)` 函数。你可以绕过所有前端，直接在自己的 Pascal 程序里调用。

**GUI / CLI / MCP 三者的输出是字节一致的。** MCP 层的 `internal_call_*` 内部就是调用 GUI 的按钮处理器，不存在“MCP 路径悄悄做了不一样的事”。

---

## 快速开始

**前置条件**：Free Pascal 3.2+ 或 Delphi 10.4+；Lazarus（GUI 构建）或 `fpc` 命令行；仓库已内置完整 zCore 源码（`zCore/`，无需子模块）；LingoFuse 运行时（`LingoFuse64.dll` / `liblingofuse.so` / `liblingofuse.dylib` + `z_ipc_*`）在 `PATH` 或工具可执行文件同目录。

```bash
lazbuild -B src/pascal_c_to_abi/code_decl_to_abi.lpi
lazbuild -B src/pascal_c_to_json_abi/code_decl_to_json_abi.lpi
lazbuild -B src/pascal_c_to_mcp/code_decl_to_mcp.lpi
```

**CLI 示例**：

```bash
# Pascal → 二进制 ABI（36 种语言之一）
code_decl_to_abi calculator.pas
# 产物包含：calculator_service.hpp + calculator_call.hpp + 测试 + CMake

# C++ 头文件 → HTTP/JSON ABI（39 种语言，含仅 Call 的 JS/PHP/Delphi）
code_decl_to_json_abi ComplexTestUnit.h
# 产物包含：calculator_service.hpp + bridge 配置 + HTML 测试页

# Pascal → MCP tool provider（36 种目标语言之一，按输出文件扩展名选择）
code_decl_to_mcp calculator.pas calculator_provider.rs
# 产物包含：<基名> provider（tool schema + handler）+ `<基名>_readme.md`
```

**MCP**：GUI 启动后，工具自动向 `agent_main_app` beacon 注册。以 `code_decl_to_mcp` 为例，Agent 只需要三步：`SetSourceCode` → `ConvertToXxxMCP` → `GetLastXxxCode/Readme`。没有 GUI 交互，没有 CLI 调用，和调用任何其他 MCP tool 没有区别。

---

## 知识库：给 AI 读的“接口手册”，和代码同源

每个工具都自带知识库，内容不是“人类写的教程”，而是 **AI 可以直接消费的契约**：

- **输入契约**（`pascal_code_abi_rule.md` / `C_code_abi_rule.md` / `pascal_code_json_abi_rule.md` / `C_code_json_abi_rule.md` / `pascal_code_mcp_rule.md` / `C_code_mcp_rule.md`）：哪些声明会被提取、哪些会被静默丢弃、参数名必须出现在行首、`{ }` 注释里不能有 `}`、C 的 `void *` 为什么会在 Pascal 侧被拒绝——**每一条规则都有 ✅/❌ 代码示例**。
- **线协议**（`MCP_API_Contract.md`）：UTF-8 + NUL 帧、状态字节语义、`required` 数组包含所有参数、`ensure_ascii=False` 的强制要求——**字节级，不是伪代码级**。
- **踩坑记录**（`R_ABI_Generator_Knowledge_Base.md` / `Dart_ABI_Generators_Fix_Report.md` / `Fortran_ABI_Generator_Work_Report.md` / `LingoFuse_Ruby_ABI_Integration_Report.md` / `swift_abi_generator_development_log.md` / `TypeScript_ABI_Generator_Development_Report.md` / `LingoFuse_JS_Async_Generator_Fix_Knowledge_Base.md`）：记录了“我以为”被实测推翻的地方——`int64` 在 JS 丢精度、`_timer.unref()` 让 async 永远卡死、Ruby 的 dispatcher 线程在 DLL 卸载后访问野指针、Swift 的 `LF_LoadLibrary` 漏调用导致所有 `LF_*` 静默失败。

**喂给 Agent，Agent 就能接管这个工具。** 这是仓库的设计承诺：知识库不是“文档”，是**可执行的接口规格**。

---

## 仓库结构（速览）

- `src/pascal_c_to_abi` — code_decl_to_abi（二进制 ABI）
- `src/pascal_c_to_abi/code_decl_to_abi.lpr` — 主程序（CLI/GUI 分发）
- `src/pascal_c_to_abi/code_decl_to_abi_frm.pas`
- `src/pascal_c_to_abi/code_decl_to_abi_cmdline.pas`
- `src/pascal_c_to_abi/*_abi_*_generator_tool.pas` — 36 种语言的生成器
- `src/pascal_c_to_abi/*_rule.md / *Knowledge*.md` — 输入契约 + 踩坑库
- `src/pascal_c_to_json_abi` — code_decl_to_json_abi（HTTP/JSON）
- `src/pascal_c_to_json_abi/http_bridge_setup_generator_tool.pas` — bridge 启动脚本
- `src/pascal_c_to_json_abi/http_*_abi_*generator_tool.pas` — 39 种语言的生成器（含桥接辅助单元）
- `src/pascal_c_to_mcp` — code_decl_to_mcp（MCP）
- `src/pascal_c_to_mcp/*_mcp_generator_tool.pas` — 36 种语言的生成器（含共享公共层 `mcp_generator_common_tool.pas`）
- `src/pascal_c_to_mcp/MCP_API_Contract.md`
- `src/common` — 共享底层（lingofuse_import / helper）
- `zCore/` — 内置的完整 Z 框架源码（含 `src/` 与许可证，无需子模块）

每个工具目录下**生成器单元和知识库并排**——这是刻意的：读生成器行为和读契约文档在同一个视野里，不会出现“代码在这里、文档在另一个仓库”的断裂。

---

## 这个仓库不适合谁

- **想要“装好就能跑、一条命令出全部语言”的人**：生成器本身需要 FPC/Lazarus 构建，目标语言的构建脚本需要你该语言的工具链。生成器只保证“生成出来的代码是完整的”，不保证“你的机器上什么编译器都装好了”。
- **接口天然是“对象进、对象出”的人**：三个 ABI 家族之外的类型会被丢弃。你需要先在声明层面做序列化决策，这不是生成器替你做的事。
- **需要成熟社区、Stack Overflow 问答、第三方教程的人**：单人维护，Issue 会回，但没有 SLA。

**反过来**：如果你需要**把一组已经在用的 Pascal / C 函数，以最小的手工维护成本暴露给 39 种语言**，并且你接受“只支持整数 / 浮点 / 字符串、复杂结构自己序列化成字符串”这个边界，那这个仓库是目前能找到的最接近“单一真相源”的实现。

---

## 版权与授权协议

本仓库的生成器源码、模板、脚本与文档由老张（PassByYou888 / LingoFuse Team）编写，按根目录 [`LICENSE`](LICENSE) 的 **MIT License** 发布（Copyright (c) 2026 老张）；再分发时保留版权声明与许可声明。

本仓库不随仓打包第三方源码、二进制库或模型权重。生成器面向的 FPC / Lazarus、Delphi、各目标语言编译器与运行时，以及 LingoFuse 原生库均为外部依赖，分别适用其上游许可；文档中提到的第三方模型（包括 NVIDIA Nemotron 等）不包含在本仓库中，使用前请遵守对应模型发布方的许可。仓库中链接的 `zIPC` 等外部项目仅作生态说明，不改变各自许可。

---

## 相关项目

- **[LingoFuse](https://github.com/PassByYou888/LingoFuse)** —— 通讯地基
- **[LingoFuse-pasAgent-v3](https://github.com/PassByYou888/LingoFuse-pasAgent-v3)** —— Agent 与 MCP 运行时
- **[zIPC](https://github.com/PassByYou888/zIPC)** —— 底层同机 IPC

---

## 技术体系构成

按项目源码文件归类：

- 跨语言 RPC 与分布式体系（S07）
- 基础库体系（S01）
- 对象数据与存储体系（S02）
- 脚本引擎与 Pascal VM 体系（S08）

---

## 代码量统计

- 代码行（非空、非注释）：269,905 行
- 物理行：327,806 行
- 代码文件：294 个
- 语言构成：Pascal 269,468 行（99.8%）；ASM 415 行（0.2%）；Shell/Bat/PS 22 行（0.0%）
- 统计口径：代码行为非空且非注释行，不统计二进制、窗体与工程描述文件。

---

## AI 重生成成本假设估算

> 说明：本仓库代码不一定是全部由 AI 生成，很多可能由人工编写；以下仅为“如果本项目全部代码由 AI 从零重新生成”的假设性估算，不代表实际发生费用。价格按 2026 年 12 月 API 标价（1 美元 ≈ 7.1 元人民币）；假设白天工作（不使用 DeepSeek 夜间空闲折扣），按统计学估算，平均每个项目会失败 3 次以上；这里按 3 次失败保守计算（1 次成功 + 3 次失败重试，共 4 次尝试），每轮尝试按源码 token 的输入 5 倍、输出 2 倍计算，不含缓存与 Batch 折扣。
>
> 所有项目都不是凭空造出来的，而是在反反复复的失败、跌倒与重试中不断尝试做出来的，这也是 AI 智能体开发项目的常态。在智能体与 AI 时代普及之前，作者经常推翻自己的设计与架构；每一次推翻都是一次进步，每一次推翻也都是从头再来。大家可以从 ZServer4D，以及从 ZNet 到 ZNetV2 等项目的演进中看到这种蛛丝马迹。

- 源码规模：约 3,381,387 tokens（按 3.34 字符/token 抽样换算）
- 假设 token 消耗：输入约 67,627,740 tokens、输出约 27,051,096 tokens
- DeepSeek（deepseek-v4-pro 白天价）：约 ¥1,339（$189）
- Claude（Claude Sonnet 5.5/5.6）：约 ¥2,881（$406）
- GPT（GPT-6.2 Sol）：约 ¥2,881（$406）

---

## 授权与法律风险自评清单

> 本清单为工程自评，不构成法律意见，也不构成权利无瑕疵担保；使用或分发前请阅读根 `LICENSE`、`THIRD_PARTY_NOTICES.md` 与 `LICENSES/`。

- **根许可**：MIT（见根目录 `LICENSE`）；第三方组件（如有）保留其原许可。
- **源码再分发**：保留根 `LICENSE`、版权声明、源文件头归属与第三方许可提示；修改第三方文件须保留原声明并注明修改。
- **二进制与模型分发**：随包附带本仓库的许可与第三方声明；若 Release 附件包含第三方库/模型，按上游要求附带其许可全文与归属。
- **商业/闭源分发**：可保留版权与许可声明后使用原创部分；如包含 GPL/LGPL/专有第三方文件，须先逐项核对其义务并替换或取得授权。
- **专利与标准**：如涉及编解码、算法、模型或行业标准，仓库许可不授予专利许可，商业分发前自行做 FTO/专利评估。
- **无担保**：软件按“现状”提供，不附带适销性、特定用途适用性或不侵权担保，使用风险自担。
- **结论**：如不能接受上述任一残余风险，请先替换相关组件、取得授权或停止使用/分发。

## 关于作者

**老张（QQ: 600585）** — 独立开发者（PassByYou888），长期维护 Z 系开源项目。项目与反馈：<https://github.com/PassByYou888>。
