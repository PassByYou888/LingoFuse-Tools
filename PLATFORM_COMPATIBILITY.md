# LingoFuse-Tools 平台、编译器与兼容性统一规范

> 适用项目：`LingoFuse-Tools`（GitHub：`PassByYou888/LingoFuse-Tools`）
> 规范版本：Z 系 GitHub 开源项目《平台与编译器兼容性统一规范》v1.0（2026-12-21）
> 整理基线：`main` 分支提交 `69cc2f6`（整理前 HEAD）；证据来自仓库 README、`docs/`、`THIRD_PARTY_NOTICES.md` 与本次文件扫描。

## 1. 规范摘要

- 项目定位：跨语言接口代码生成器（ABI / JSON ABI / MCP 三条工具线）
- 实现语言：Object Pascal 与脚本化生成器工具；产物覆盖 36 种 LingoFuse 原生绑定语言（ABI 36 种原生 FFI 目标 / 187 模板，JSON ABI 额外含 JS/PHP/Delphi 仅 Call 共 39 种 HTTP/JSON 目标 / 179 模板，MCP 36 种目标）
- 已验证平台与编译器：见第 3 节（只列仓库有记录者）。
- 源码设计或可移植目标：2 条，见第 4 节。
- 明确不支持或未实测：1 条，见第 4 节。
- 统一结论：Windows 预构建包为主；目标语言工具链各异，仓库没有统一的 OS × 目标语言验证矩阵。

## 2. 兼容性分级图例

- L1 运行级验证：已在目标 OS/CPU 上编译并实际运行测试、演示或自测通过。
- L2 编译级验证：已在目标 OS/CPU 上编译链接通过，但未运行或仅少量运行。
- L3 源码可用、未记录实测：源码或构建脚本面向该目标，但仓库内没有可核实的构建/运行记录；对外不宣称已支持。
- L4 明确不支持/不适用：编译期拒绝、文档明确不支持或不在项目职责范围。

## 3. 已验证环境

- GitHub Release `pre_build` 提供 Windows 预构建包；README 的逐语言开发报告与踩坑记录显示主要验证在 Windows 环境完成。
- 各目标语言的编译、测试与运行环境由对应工具链提供；生成器测试随 LingoFuse 家族各语言目录记录。

## 4. 源码设计目标、未验证平台与不支持项

源码设计或可移植目标：

- 生成器面向多平台设计，但仓库未给出统一的 Linux/macOS 工具链验证矩阵；目标语言产物可在其工具链支持的任何受支持 OS 上编译。
- ABI 产物的运行依赖 LingoFuse 原生库；JSON ABI / MCP 产物依赖 HTTP 桥或 MCP 宿主。

未验证或明确不支持：

- MCP 线覆盖 36 种 LingoFuse 原生绑定语言，与 ABI / JSON ABI 的 36 种原生目标一致；前 22 种扩展生成器已通过语法/类型/编译检查（Julia、R 仅语法解析），2026-12-24 新增的 10 种通过编译/类型检查与 5 用例 handler 冒烟，运行期全链路端到端仅在 Node.js 生成 provider 上完成 LM Studio 实测。
- ABI 线不覆盖 JavaScript（浏览器）、PHP、Delphi；这三种语言目前只在 JSON ABI 线提供 Call 侧生成。

## 5. 编译器、语言模式与构建链

- 工具本身随 `pre_build` 以 Windows 预编译包分发；从源码构建需按其构建说明准备 Object Pascal / 脚本环境。
- 各目标语言：C++、Rust、Go、Java、Kotlin、Python、C#、TypeScript/JavaScript、Swift、Zig、Erlang、Elixir、Ruby、Fortran、Julia、R、Dart、Nim、Visual Basic (.NET)、V、Odin、Lean 4、Gleam、MoonBit、Pascal、Delphi（仅 Call），版本要求以各子目录 README 为准。

## 6. 运行时与外部依赖

- LingoFuse 原生库（ABI 目标运行时）；HTTP 桥 `bridge.py`（JSON ABI）；MCP 宿主（MCP 目标）。
- 各目标语言的编译器、运行时与包管理器。

## 7. 兼容性边界与已知限制

- 仓库只承诺生成器文件树中存在后端的语言；不承诺每种语言的所有 OS 组合均已验证。
- 工具不随仓打包模型权重；文档中提到的模型仅作示例。

## 8. 构建与验证入口

- 从 GitHub Release 下载 `pre_build` 预构建包，直接运行 `code_decl_to_abi`、`code_decl_to_json_abi` 或 `code_decl_to_mcp`。
- 从源码：按 readme 的构建说明准备生成器源码与依赖，再运行对应入口；生成的代码按目标语言目录的测试脚本验证。

## 9. 复核记录与维护规则

- 本文件整理日期：2026-12-23；初版基线提交：`69cc2f6`（初版 2026-12-21，2026-12-23 同步 9 种新语言生成器后的语言覆盖口径）。
- 本次整理只新增说明文档，不改动源码、工程文件或构建脚本，不把 L2/L3 结论升级为运行级验证。
- 若在目标平台完成真实运行验证，请补充：OS 与版本、CPU 架构、编译器与版本、构建命令、运行或自测结果、日期，再把相应目标从 L2/L3 上调。
- 新增目标平台、编译器版本或条件编译分支时，须同步更新本文件与 README；若只记录理论可移植性，必须明确标注 L3 而非“已支持”。
