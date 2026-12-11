# prj17 构建进展｜2026-12-11（第 1 轮：开工 → 综合）

> 目标：EIF issue #28（A-S3 构建交付，PC2 侧）。基线：EIF `9dc12146`，S0 `e8c38b48`，
> 向量 `110265b3`。本文件只记**本机实测**，跨机结论不写。

## 1. 环境实测

| 项 | 实测值 | 来源 |
|---|---|---|
| Vivado | 2023.1（SW Build 3865809） | `out/create_project.log` 头 |
| Tcl | 8.5.14 | `probe_ip_gen.log` `TCL_OK 8.5.14` |
| 器件 | `xcku060-ffva1156-2-i` | 同上 |
| Vitis / xsct / mb-gcc | `D:\vavido\Vitis\2023.1\bin\xsct.bat`、`gnu\microblaze\nt\bin\mb-gcc.exe` | 存在性检查 |
| git CLI | **不存在**（`Get-Command git` 失败） | 本机实测 |
| Python | 3.12.10（`py`） | `py -V` |

## 2. 本轮产物

| 产物 | 路径 | 状态 |
|---|---|---|
| prj17 工程 | `vivado/prj17.xpr` | ✅ 建成（`CREATE_PROJECT_TCL_OK`，104 s） |
| 3×Aurora IP | `ip/aurora_64b66b_{0,1,2}`（prj15 板证件 import + generate） | ✅ |
| DDR4 MIG | `ip/ddr4_0`（prj10 板证件 import + `System_Clock No_Buffer`） | ✅ `DDR4_XCI_ADDED` |
| MicroBlaze BD | `prj17.srcs/sources_1/bd/mb_ctrl` | ✅ 验证通过（`validate_bd_design` + `save_bd_design`） |
| 自定义 AXI-Lite 从机 | `rtl/relay17_ctrl_axil.v`（BD 内 module reference） | ✅ 段 `relay17_ctrl_axil_0/s_axi/reg0` @ `0x44A0_0000` |
| UARTLite | 115200 8N1 @ `0x4060_0000` | ✅（S0C1 起点） |
| 约束 | `xdc/relay17_board.xdc`（DDR4 107 脚 + GE1 + UART + 三光口 + 时钟/IO 延迟） | ✅ `xdc_lint`：**不阻断**（109 条全部 known-benign） |
| 自写 RTL | 7 个 `relay17_*.v` | ✅ 单元精化 6/6 通过（`UNIT_ELAB_DONE fails=0`） |
| 综合 | `launch_runs synth_1` | 🔄 后台运行（job `tcljob-20261211-233941-05e5d1`） |

## 3. BD 地址映射（实测）

```text
microblaze_0/Data        LMB BRAM        0x0000_0000  64K
microblaze_0/Instruction LMB BRAM        0x0000_0000  64K
microblaze_0/Data        axi_uartlite_0  0x4060_0000  64K
microblaze_0/Data        relay17_ctrl_axil_0  0x44A0_0000  4K
```
来源：`create_project.log` 的 `Slave segment ... is being assigned` 行 + `BD_CTRL_SEGS`。

## 4. 本轮暴露并修复的问题（带证据）

| # | 现象 | 根因 | 修法 |
|---|---|---|---|
| 1 | `[Synth 8-9315] concurrent assignment to a non-net 'm_axi_arid'` | 同一端口既在 always 里赋值又在 `assign` 驱动 | 改 `output reg` 并删掉 `assign`（`relay17_ddr_rd.v`） |
| 2 | `[Synth 8-2577] procedural assignment to a non-register 'm_axi_arid'` | 上一条修复只改了一半 | 同上，最终确定为 `reg` + always 驱动 |
| 3 | `[Vivado_Tcl 4-393] 'Synthesis' target ... is stale (mb_ctrl.bd)` | BD 产物未生成 | `generate_target all [get_files mb_ctrl.bd]`（已并入 `create_project.tcl` 与 `elab_check.tcl`） |
| 4 | `[Synth 8-11365] xpm_cdc_handshake ... 'src_rst'/'dest_rst'/'src_active' does not exist` | **2023.1 的 xpm_cdc_handshake 无复位/active 端口**（`xpm_cdc.sv:469` 实测端口表） | 删掉这三个连接，改 `INIT_SYNC_FF=1` 保证启动确定（`relay17_snapshot_xfer.v`、`relay17_top.v`） |
| 5 | `[Synth 8-439] module 'aurora_64b66b_0' not found`（`synth_design -rtl`） | **`synth_design -rtl` 不解析 OOC IP**：IP 以 OOC DCP 形式提供，RTL-elab 模式读不到 | 放弃 `synth_design -rtl` 作为全设计快速检查；改为「自写模块单元精化 + 真实 `launch_runs synth_1`」 |

## 5. 设计决策（附依据）

1. **写引擎每个 64 B 字一条 AWLEN=0 突发**：MIG 为 512-bit AXI；prj4 实测 AXI4 跨 4 KB
   边界会错帧（`mig_verify_top.v:59-62`），单拍突发天然不跨页，槽 2 KiB 对齐。
2. **不复用 prj10 的 `axi4_master_bridge.v`**：其吞吐为 **1 B/ui_clk ≈ 300 MB/s**
   （`axi4_master_bridge.v:353-361,639-649`），低于 10GbE 线速 1.25 GB/s；本工程自写
   512-bit 宽度路径。prj10 的**契约结论**（校准前禁止发 AXI、坏响应不覆盖、满槽丢弃）
   全部沿用。
3. **Aurora 走 XCI 复制 + `import_ip`**：本仓不存在 `create_ip -name aurora_64b66b`
   （prj15/prj13 都是 import 板证 XCI），不重造参数。
4. **GE1 IDELAY 取 1150 ps**：prj15 RTL 默认 1250，但出件位流由 `finish_routed.tcl:9`
   统一改写为 1150（板测件）。本工程跟板测件，并在 R1 报告登记。
5. **UART 校准期不可用**：`uart_rxd`(AE33) 与 DDR4 校准字节组共 BITSLICE
   （prj13 实测 `[DRC PDRC-203]`），XDC 已加 `UNAVAILABLE_DURING_CALIBRATION`。

## 6. 下一步（按依赖顺序）

1. 综合结束 → 读 `out/synth_utilization.rpt` / `synth_timing_max.rpt` / `synth_cdc.rpt`，
   修 `[Synth 8-*]` 致命项与未约束路径。
2. 实现 + 出流（`build_impl.tcl`）→ R1 报告集；`report_clocks` 钉住 `ui_clk` 实测频率
   （prj10 文档 300/75 MHz 两说，必须实测）。
3. R2/R3/R4 仿真（MIG 模型 + DDR 模型；冻结向量注入）。
4. MicroBlaze 固件（S0C1 命令集，`fw/`）+ ELF；R5 套件打包与干净目录复验。
5. 回 EIF issue #28：分支/源码 SHA/接口引用/复跑入口 + R1–R5 证据；R6 记 `BLOCKED(无硬件)`。


## 7. 第 1 轮补记：仿真（R2/R3/R4 离线判据）

`sim/tb_relay17.v` + `sim/relay17_sim_top.v` + `sim/relay17_axi_ram.v`（行为级 AXI4
从机替代 MIG），xsim 运行结果：**21 个检查全部 PASS，errors=0**（`out/sim/xsim.log`）。

覆盖项与判据映射：

| 用例 | 判据 | 结果 |
|---|---|---|
| T0 | 复位后 free_slots=128 | PASS |
| T1a–d | 关门有数据：写 DDR、SFPB 不启动、槽占用 +1 | PASS |
| T4a–c | 写响应 SLVERR：不发布描述符、槽归还、计错 | PASS |
| T5a–b | 末窗预算不足：门开着也**不**放行 | PASS |
| T6a–d | 开窗后驻留帧发出、长度/字节逐字节一致、槽回收 | PASS |
| T3a–d | 128 槽填满后第 129 帧被拒（不覆盖）、计数正确、复位清空 | PASS |
| T7a–b | SFPC RX → GE1 TX 出口；同时 DDR 写计数不变（结构隔离） | PASS |
| T8a | GE1 RX 反向帧 → SFPC TX（含真实 FCS 与 IPv4 校验和） | PASS |

**仿真过程中发现并修复的 3 个真实设计缺陷**（都不是测试平台问题）：

1. **门控死锁**：`frame_ready` 原取自"输出 FIFO 非空"，而输出 FIFO 只有拿到
   许可（先要 frame_ready）才会被读引擎填充 → 门永远不启动。
   修法：新增 `desc_avail`（描述符 FIFO 非空）经 `xpm_cdc_single` 从 ui_clk 同步到
   clk_b，作为 `frame_ready`（`rtl/relay17_top.v`、`sim/relay17_sim_top.v`）。
2. **帧首拍丢失**：写引擎在帧首拍用 `have_slot` 判定是否写入累加器，而 `have_slot`
   本拍末才置位 ⇒ 每个 512-bit 字错位、首字节为 X（长度仍正确，极隐蔽）。
   修法：改用组合条件 `acc_we = acc_take && !drop_mode && (have_slot || (frame_first && alloc_ok))`
   （`rtl/relay17_ddr_wr.v`）。
3. **GE1 RX sop 错拍**：`rx_sop <= mac_rx_start` 比首字节晚一拍，`relay3_rx_buf`
   因此丢帧。修法按 prj15 `relay3_core.v:158-165`：用帧内标志
   `rx_sop = mac_rx_valid & ~rx_in_frame`（两个顶层同样修正）。

**R2 尚未闭合的部分（如实记录）**：本仿真用**行为级 AXI RAM**，尚未用 2023.1 生成的
**MIG 仿真模型 + DDR memory model** 跑完整路径（任务书 R2 原文要求）。该项仍待补，
不能算 R2 通过。
