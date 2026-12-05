<div align="center">

# SPI Master & Slave in Verilog

**A parameterized, full-duplex SPI bus with one master and four slaves.**<br>
All four SPI modes · 8, 16 or 32-bit frames · adjustable SCLK · self-checking testbenches

<br>

![HDL](https://img.shields.io/badge/HDL-Verilog-1f6feb?style=for-the-badge)
![Vivado](https://img.shields.io/badge/Vivado-XSim-f0883e?style=for-the-badge)
![Icarus Verilog](https://img.shields.io/badge/Icarus_Verilog-12-8957e5?style=for-the-badge)
![Regression](https://img.shields.io/badge/regression-12%2F12_passing-2ea44f?style=for-the-badge)

[Features](#-features) · [Architecture](#-architecture) · [Parameters](#-parameters-and-spi-modes) · [How it works](#-how-it-works) · [Verification](#-verification) · [RAM demo](#-ram-exchange-demo) · [Run it](#-run-it-yourself)

<br>

<img src="docs/block-diagram.svg" alt="Block diagram: one SPI master connected to four slaves" width="92%">

</div>

<br>

## ✨ Features

<table>
<tr>
<td width="33%" valign="top">

**🔁 Full duplex**<br>
One word goes out on `mosi` while another comes in on `miso`, MSB first.

</td>
<td width="33%" valign="top">

**📏 8, 16 or 32 bits**<br>
The frame size is a single parameter, `data_width`.

</td>
<td width="33%" valign="top">

**🎛️ Every SPI mode**<br>
`cpol` and `cpha` cover modes 0, 1, 2 and 3.

</td>
</tr>
<tr>
<td valign="top">

**⏱️ Adjustable SCLK**<br>
f<sub>sclk</sub> = f<sub>clk</sub> / (2 × `clk_div`)

</td>
<td valign="top">

**🎯 Four slaves**<br>
One active-low `cs_n` per slave, with `miso` picked by a multiplexer.

</td>
<td valign="top">

**✅ Fully tested**<br>
Three self-checking testbenches and a RAM demo, passing in all 12 configurations.

</td>
</tr>
</table>

## 🧩 Architecture

The top module **`spi_system`** holds one `spi_master` and four `spi_slave` instances.

- `sclk` and `mosi` are shared by all four slaves
- every slave has its own chip select, `cs_n[i]`
- the master reads `miso` through a 4-to-1 multiplexer controlled by `cs_n`
- each slave has its own `tx_data`, `rx_data` and `rx_valid` ports at the top level

<p align="center">
  <img src="docs/rtl-schematic.png" alt="Vivado RTL schematic of spi_system" width="95%"><br>
  <sub><b>Elaborated design in Vivado:</b> the master, the four slaves and the chain of MISO multiplexers.</sub>
</p>

### 📂 Files

| File | Module | What's inside |
|---|---|---|
| `master.v` | `spi_master` | FSM, clock divider, shift registers |
| `slave.v` | `spi_slave` | SCLK-driven slave with a tri-state `miso` |
| `spi_wrapper.v` | `spi_system` | One master, four slaves, MISO multiplexer |
| `spi_master_tb.v` | `tb_spi_master` | Master testbench |
| `spi_slave_tb.v` | `tb_spi_slave` | Slave testbench |
| `spi_wrapper_tb.v` | `tb_spi_system` | Full-system testbench |
| `spi_ram.v` | `spi_ram` | Small RAM for the demo |
| `spi_ram_system.v` | `spi_ram_system` | RAM exchange demo |
| `spi_ram_tb.v` | `tb_spi_ram_system` | Demo testbench |

## 📐 Parameters and SPI modes

| Parameter | Values | Default | What it sets |
|---|:---:|:---:|---|
| `data_width` | 8, 16, 32 | 8 | Bits per frame |
| `cpol` | 0, 1 | 0 | Idle level of `sclk` |
| `cpha` | 0, 1 | 0 | Read on the first (0) or second (1) edge |
| `clk_div` | ≥ 1 | 4 | System clocks per half SCLK period |
| `num_slaves` | | 4 | Number of chip selects (master only) |

> [!TIP]
> **One rule covers every mode.** Data is read on the rising edge when `cpol == cpha` and on the falling edge otherwise. The other edge shifts out the next bit. The master and the slave share this rule: `read_on_rising = (cpol == cpha)`.

<table>
<tr>
<td width="44%">

| Mode | cpol | cpha | Idle | Read | Shift |
|:---:|:---:|:---:|:---:|:---:|:---:|
| **0** | 0 | 0 | low | ↑ | ↓ |
| **1** | 0 | 1 | low | ↓ | ↑ |
| **2** | 1 | 0 | high | ↓ | ↑ |
| **3** | 1 | 1 | high | ↑ | ↓ |

<sub>↑ rising edge · ↓ falling edge</sub>

</td>
<td width="56%">

<img src="docs/spi-modes.svg" alt="Timing of the four SPI modes" width="100%">

</td>
</tr>
</table>

<details>
<summary><b>👀 See the four modes in simulation</b></summary>
<br>
<p align="center">
  <img src="docs/modes-waveforms.png" alt="Vivado waveforms of the first bits of a frame in modes 0 to 3" width="100%"><br>
  <sub>Start of the same 8-bit frame in each mode. <code>sclk</code> idles at <code>cpol</code>, and the data changes half a period before it is read.</sub>
</p>
</details>

## 🔧 How it works

### Master FSM

<p align="center">
  <img src="docs/fsm.svg" alt="Master FSM: idle, transfer, complete" width="85%">
</p>

| State | What happens | Goes to |
|:---:|---|:---:|
| `idle` | `sclk` rests at `cpol` and every `cs_n` is high. On `start` it loads `tx_data`, pulls `cs_n[slave_sel]` low and clears the counters. | `transfer` |
| `transfer` | Toggles `sclk` every `clk_div` clocks. Read edges shift `miso` in, shift edges move the next bit onto `mosi`. | `complete` after 2 × `data_width` edges |
| `complete` | Copies the received word to `rx_data`, raises every `cs_n` and pulses `done` for one clock. | `idle` |

`busy` is simply `state != idle`, so a `start` pulse in the middle of a frame is ignored.

### Clock divider

```math
f_{sclk} = \frac{f_{clk}}{2 \times \text{clk\_div}}
```

| Example | 100 MHz clock, `clk_div = 4` |
|---|---|
| Half period | 4 clocks = **40 ns** |
| SCLK | **12.5 MHz** |
| One frame (2 × `data_width` edges) | **640 ns** for 8 bits · **1.28 µs** for 16 · **2.56 µs** for 32 |

### Getting the first bit right

> [!NOTE]
> `mosi` is wired to the MSB of the transmit register, so the first bit is on the line the moment `cs_n` falls. With `cpha = 1` the first edge is a *shift* edge that arrives before anything has been read, so the master (`edge_count != 0`) and the slave (`first_edge` flag) both skip it. Without this, every word in modes 1 and 3 would come out one bit off.

### Slave

| | |
|---|---|
| ⏲️&nbsp;**SCLK&#8209;driven** | No system clock. `sample_clk` (read edge) and `shift_clk = ~sample_clk` come from `sclk`, so the same logic works in every mode. |
| 🔒&nbsp;**Stable&nbsp;word** | `tx_data` is latched when `cs_n` falls, so it can't change in the middle of a frame. |
| 🔌&nbsp;**Tri&#8209;state** | `miso` is `Z` whenever the slave isn't selected. |
| 📥&nbsp;**Clean&nbsp;receive** | `rx_valid` rises only after a full frame. `cs_n` going high clears the bit counter, so a cut-off frame never counts. |

### MISO selection

```verilog
assign miso = (cs_n == 4'b1110) ? miso0 :
              (cs_n == 4'b1101) ? miso1 :
              (cs_n == 4'b1011) ? miso2 :
              (cs_n == 4'b0111) ? miso3 :
                                  1'b0;      // nobody selected
```

<p align="center">
  <img src="docs/miso-select.png" alt="Waveform of the MISO selection" width="100%"><br>
  <sub>Only the selected slave drives its line (the others are high-Z, shown in blue) and <code>miso</code> follows it. The master never sees <code>Z</code> or <code>X</code>.</sub>
</p>

## 🧪 Verification

Every testbench is self-checking: each test prints `PASS` or `FAIL`, and the run ends with a `SUMMARY` line.

| Testbench | What it tests | Checks |
|---|---|:---:|
| `tb_spi_master` | `spi_master` against a behavioral slave model | 12 |
| `tb_spi_slave` | four `spi_slave` instances on one tri-state `miso` line, driven by a behavioral master model | 11 |
| `tb_spi_system` | the complete `spi_system` | 14 |
| `tb_spi_ram_system` | the RAM exchange demo | 20 RAM words |

### Results

| | Mode 0 | Mode 1 | Mode 2 | Mode 3 | Sim time |
|:---:|:---:|:---:|:---:|:---:|:---:|
| **8-bit** | ✅ 14/14 | ✅ 14/14 | ✅ 14/14 | ✅ 14/14 | 14.5 µs |
| **16-bit** | ✅ 14/14 | ✅ 14/14 | ✅ 14/14 | ✅ 14/14 | 27.6 µs |
| **32-bit** | ✅ 14/14 | ✅ 14/14 | ✅ 14/14 | ✅ 14/14 | 53.9 µs |

<sub>Full-system testbench, run in Vivado XSim and Icarus Verilog 12. The master, slave and RAM testbenches also pass in all 12 configurations.</sub>

<p align="center">
  <img src="docs/regression-summary.png" alt="SUMMARY lines of all 12 Vivado runs" width="60%"><br>
  <sub>The <code>SUMMARY</code> line of each of the 12 Vivado runs.</sub>
</p>

### A frame up close

<p align="center">
  <img src="docs/single-frame.png" alt="Waveform of one 8-bit transfer" width="100%"><br>
  <sub><b>8-bit, mode 0.</b> The master sends <code>6c</code> to slave 0 and gets <code>b2</code> back. <code>done</code> pulses as <code>busy</code> drops.</sub>
</p>

<details>
<summary><b>📋 What the system testbench checks</b></summary>
<br>

| Test | What it checks |
|---|---|
| T01 · Reset / idle | `busy` = 0, `done` = 0, `sclk` = `cpol`, all `cs_n` high |
| T02–T05 · Each slave | Full-duplex exchange with slave 0 to 3, only its `cs_n` low |
| T06 · Data patterns | `a5`, `3c`, `96` and `e1` in both directions |
| T07 · All 0s / all 1s | No stuck bits |
| T08 · Alternating bits | `1010…` and `0101…` |
| T09 · Back-to-back | Frames with no gap, same slave twice and then another one |
| T10 · Start while busy | A second start in the middle of a frame is ignored |
| T11 · Reset mid-frame | The frame stops cleanly and the next one works |
| Bus monitor | Only one `cs_n` low while busy, idle levels otherwise |
| SCLK monitor | Every edge comes exactly `clk_div` clocks after the previous one |
| `done` monitor | One `done` pulse per frame |

Every frame is also checked for the words received on both sides, `rx_valid` and `rx_data` on all four slaves, and the number of `sclk` edges.

</details>

<details>
<summary><b>🖥️ Full console log (8-bit, mode 0)</b></summary>
<br>
<p align="center"><img src="docs/console-8bit-mode0.png" alt="Vivado console output of one full run" width="90%"></p>
</details>

<details>
<summary><b>📈 The whole 8-bit run</b></summary>
<br>
<p align="center"><img src="docs/full-run.png" alt="Waveform of the complete 8-bit run" width="100%"></p>
</details>

## 💾 RAM exchange demo

Every device gets its own 4-word RAM. The master swaps all four words with slave 0, then with slaves 1, 2 and 3. That is **16 full-duplex frames**, each followed by a write-back of the received word. Because the master hands its current data on every time, the data ends up **rotated by one place**.

<p align="center">
  <img src="docs/ram-rotation.svg" alt="RAM contents before and after the exchange" width="88%">
</p>

<p align="center">
  <img src="docs/ram-console.png" alt="Console output of the RAM test" width="80%"><br>
  <sub>Before and after dump, checked word by word.</sub>
</p>

<p align="center">
  <img src="docs/ram-waveform.png" alt="Waveform of the RAM test controller" width="100%"><br>
  <sub><code>slave_idx</code> and <code>addr</code> step through all 16 transfers, and <code>write_now</code> follows each <code>done</code>.</sub>
</p>

## 🚀 Run it yourself

> [!NOTE]
> The commands assume all `.v` files are in one folder.

**Icarus Verilog**

```bash
# full system with the default settings (8-bit, mode 0)
iverilog -o sim master.v slave.v spi_wrapper.v spi_wrapper_tb.v && vvp sim

# any other setting, for example 16-bit, mode 3
iverilog -o sim -P tb_spi_system.data_width=16 -P tb_spi_system.cpol=1 -P tb_spi_system.cpha=1 \
    master.v slave.v spi_wrapper.v spi_wrapper_tb.v && vvp sim
```

<details>
<summary><b>More commands: all 12 configurations, unit testbenches, RAM demo</b></summary>
<br>

```bash
# all 12 configurations
for w in 8 16 32; do
  for mode in "0 0" "0 1" "1 0" "1 1"; do
    set -- $mode
    iverilog -o sim -P tb_spi_system.data_width=$w -P tb_spi_system.cpol=$1 -P tb_spi_system.cpha=$2 \
        master.v slave.v spi_wrapper.v spi_wrapper_tb.v
    vvp -n sim | grep SUMMARY
  done
done

# master and slave on their own
iverilog -o sim master.v spi_master_tb.v && vvp sim
iverilog -o sim slave.v spi_slave_tb.v && vvp sim

# RAM exchange demo
iverilog -o sim master.v slave.v spi_wrapper.v spi_ram.v spi_ram_system.v spi_ram_tb.v && vvp sim
```

</details>

**Vivado**

1. Add `master.v`, `slave.v` and `spi_wrapper.v` as design sources (plus `spi_ram.v` and `spi_ram_system.v` for the demo), and the testbenches as simulation sources.
2. Set the testbench you want, for example `tb_spi_system`, as the simulation top.
3. Pick `data_width`, `cpol` and `cpha` at the top of the testbench.
4. Run **Behavioral Simulation**.

> [!TIP]
> Vivado stops after 1000 ns by default, before the tests are done. Type `run all` in the Tcl console to finish them.

## 📌 Limitations

- The slave works in the `sclk` domain, so `rx_data` and `rx_valid` are not synchronized to the system clock. That is fine in simulation, but real hardware would need a synchronizer.
- Width, mode and divider are parameters, so they are fixed at compile time and shared by all slaves.
- `miso` reads 0 when no slave is selected.
- So far the design has only been simulated, not tested on an FPGA.
