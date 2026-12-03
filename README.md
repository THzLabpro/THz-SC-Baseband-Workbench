# THz-SC-Baseband-Workbench

面向学生的单载波复数 I/Q 基带工作台，提供未编码离线闭环、47DR 发射波形导出和回采解调。默认配置使用 QPSK，FEC 关闭，学生可先观察同步、星座、BER、EVM 与 MER。

## 五分钟上手

在 MATLAB 当前文件夹切到本仓库根目录，然后运行下面两条命令。

```matlab
run_self_check
out = SC_Workbench('simulate', 'sc_sim_qpsk');
```

仿真结果保存在 `results/simulation/`，包括九宫格解调图和数值数据。直接运行 `SC_Workbench()` 会显示交互入口，导入回采时会提示填写文件路径。查看运行命令可调用 `SC_Workbench('help')`，查看已有结果可调用 `SC_Workbench('history')`。

## 47DR 收发流程

本工作台配套 47DR-AWG-Scope 使用。发射端生成 `tx_iq.mat`，其中 `waveform_i16` 为两列 `int16` I/Q 波形，使用 14-bit 左对齐码值、9.8 GSa/s 和向上取整的 32 点长度对齐。导出器默认按两路 DAC 的 524,288 点容量上限检查，也可在函数接口中指定更小上限。文件接口按配套仓库 main 的 `6d048e9` 版本核对。[47DR-AWG-Scope](https://github.com/THzLabpro/47DR-AWG-Scope)

1. 运行 `out = SC_Workbench('export47dr', '47dr_qpsk_loopback')`，在 `out.output_dir` 下找到 `tx_iq.mat` 和配套的 `reference.mat`。使用 16QAM 时将配置名换成 `47dr_16qam_loopback`。
2. 在 47DR-AWG-Scope 的波形导入界面打开 `tx_iq.mat`，将两列分别接到 I、Q 输出，并选择按 `int16` 码值缩放。
3. 按台架现有流程播放并采集 ADC 数据，将回采保存为 CSV 和同名 JSON。JSON 使用 `format`、`fs_hz`、`channels`、`samples` 字段，CSV 表头形如 `ADC0,ADC1`，样点为 14-bit 左对齐码值。
4. 在 MATLAB 运行 `SC_Workbench('import47dr', capture_csv, reference_mat, 'A')`。结果会包含选中帧九宫格 PNG 和去重后的全帧 `decode_all_frames.csv`。

一次实验统一使用编号 `SC_YYYYMMDD_NNN`，例如 `SC_20261203_001`。将编号用于发射包目录、回采 CSV/JSON 文件名和实验记录，`reference.mat` 与对应发射包一起保存。回采 CSV 与 JSON 必须保持同名。

`payload_pair` 选择参考文件里的逻辑数据流名称。只有两通道的回采按 JSON 中的通道顺序读取 I、Q，多通道默认按 A→ADC0/1、B→ADC2/3 等对应，也可显式指定物理通道。

```matlab
options = struct('adc_channels', [2 3]);
out = SC_Workbench('import47dr', capture_csv, reference_mat, 'A', options);
```

`decode_all_frames.csv` 每行对应一个完整帧，包含 BER、EVM、MER、频偏、采样率偏差和解调状态。采样相位产生的重复同步峰只保留相关性最高的一处。逐帧处理复用整次回采的 I/Q 方向、SRO、CFO 和匹配滤波结果。`selected_raw_start` 把匹配滤波后的帧起点映射至原始 ADC 样点坐标，包含接收滤波延迟。FEC 关闭时 Post-FEC 和译码块错误指标留为 NaN。

`examples/sample_47dr_qpsk/` 中的数据是软件合成样例，包含配套 TX 波形、参考文件和 5 GSa/s 格式回采文件。可直接运行下面的命令解调样例。

```matlab
sample = fullfile(pwd, 'examples', 'sample_47dr_qpsk');
out = SC_Workbench('import47dr', fullfile(sample, 'capture.csv'), ...
    fullfile(sample, 'reference.mat'), 'A');
```

## MATLAB 与 FEC

建议使用 MATLAB R2023b。波形成形、重采样和绘图需要 Signal Processing Toolbox，QAM/PSK 调制解调需要 Communications Toolbox。默认 `fec.enabled=false`，发射端直接生成随机信息比特，接收端直接硬判决并统计 Pre-FEC BER、EVM 和 MER，不构造 LDPC 矩阵，也不需要 Satellite Communications Toolbox 或短帧矩阵文件。

将配置中的 `fec.enabled` 改为 `true` 可尝试 DVB-S2 LDPC 进阶流程，支持常规帧 9/10 和短帧 8/9。该模式需要可用的 Communications Toolbox LDPC 函数。常规帧 9/10 已在本机完成离线闭环，Pre-FEC BER 与 Post-FEC BER 均为零。短帧模式还需本机已有且经验证的短帧矩阵文件，工作台缺少依赖时会给出明确错误。

## 离线损伤示例

默认配置采用 245 MBd、2048 bit 未编码载荷、127 符号重复两次的同步序列、256 符号训练段和 RRC 成形。修改配置后保留对应的发射参考文件。下面的示例分别改变 SNR、CFO、SRO、I/Q 幅度与相位失衡，并保存各条件的图和指标。

```matlab
addpath('examples');
results = demo_offline_impairments;
```

## 文件结构

| 路径 | 用途 |
|---|---|
| `SC_Workbench.m` | 仿真、导出、回采解调和历史结果入口 |
| `run_self_check.m` | 无硬件自检 |
| `config/` | QPSK 与 16QAM 单载波配置 |
| `code/+msiq/` | 发射、接收、FEC、47DR 文件接口 |
| `code/plotting/` | 公共绘图函数 |
| `code/result_management/` | 运行结果目录和记录管理 |
| `examples/` | 离线损伤对照和合成回采样例 |
| `results/` | 本机运行生成的结果，默认不纳入版本控制 |


## 软件自检

2026-12-03 在 MATLAB R2023b 干净路径会话中，`run_self_check` 全项通过。检查覆盖未编码 QPSK 与 16QAM 离线闭环和 47DR 格式闭环、MAT v7 与 32 点对齐导出、当前 CSV/JSON 与历史 MAT/JSON 格式、ADC 通道选择、SRO 校正后的 10 帧去重解调、全帧 CSV、九宫格 PNG、五组离线损伤和合成样例解调。自检成功后清理临时输出，失败时保留诊断文件并显示其位置。板卡收发性能需用实物台架另行验证。
