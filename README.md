# SPI Master and Slave in Verilog

A parameterized SPI master and slave written in plain Verilog, with a top module that connects one master to four slaves. The design supports 8, 16 and 32-bit frames, all four SPI modes and an adjustable SCLK speed. Each part has a self-checking testbench, and a small demo uses the bus to swap data between five RAMs.

## Features

- Full-duplex transfers, MSB first
- 8, 16 or 32-bit frames (`data_width`)
- All four SPI modes (`cpol`, `cpha`)
- SCLK generated from the system clock: f<sub>sclk</sub> = f<sub>clk</sub> / (2 × `clk_div`)
- One active-low chip select per slave, and only one slave selected at a time
- `busy` flag and a one-clock `done` pulse
- Slave runs directly on `sclk`, and its `miso` is high-Z while it is not selected
- Illegal parameter values stop the simulation with an error message
- Self-checking testbenches for the master, the slave and the complete system
- RAM exchange demo with one master and four slaves

## Files

| File | Module | Description |
|---|---|---|
| `master.v` | `spi_master` | SPI master: FSM, clock divider and shift registers |
| `slave.v` | `spi_slave` | SPI slave |
| `spi_wrapper.v` | `spi_system` | One master and four slaves, with the MISO multiplexer |
| `spi_master_tb.v` | `tb_spi_master` | Master testbench |
| `spi_slave_tb.v` | `tb_spi_slave` | Slave testbench |
| `spi_wrapper_tb.v` | `tb_spi_system` | Testbench for the complete system |
| `spi_ram.v` | `spi_ram` | Small RAM used by the demo |
| `spi_ram_system.v` | `spi_ram_system` | Demo: master and slave RAMs swap data over SPI |
| `spi_ram_tb.v` | `tb_spi_ram_system` | Testbench for the demo |

## Parameters

| Parameter | Values | Default | Meaning |
|---|---|---|---|
| `data_width` | 8, 16, 32 | 8 | Bits per frame |
| `cpol` | 0, 1 | 0 | SCLK level when idle |
| `cpha` | 0, 1 | 0 | 0: data read on the first edge, 1: data read on the second edge |
| `clk_div` | 1 or more | 4 | System clocks per half SCLK period |
| `num_slaves` | | 4 | Number of chip select lines |

`spi_master` takes all five. `spi_slave` takes `data_width`, `cpol` and `cpha`. `spi_system` takes the first four and always has four slaves.

## SPI modes

The master and the slave use the same rule: data is read on the rising edge of `sclk` when `cpol == cpha`, and on the falling edge otherwise. The other edge shifts out the next bit.

| Mode | cpol | cpha | SCLK idle | Read edge | Shift edge |
|:---:|:---:|:---:|:---:|:---:|:---:|
| 0 | 0 | 0 | low | rising | falling |
| 1 | 0 | 1 | low | falling | rising |
| 2 | 1 | 0 | high | falling | rising |
| 3 | 1 | 1 | high | rising | falling |

## How it works

### Master

The master is a three-state FSM:

```mermaid
stateDiagram-v2
    direction LR
    [*] --> idle
    idle --> idle: start = 0
    idle --> transfer: start = 1
    transfer --> transfer: toggle sclk every clk_div clocks
    transfer --> complete: last edge
    complete --> idle: next clock
```

- **idle**: `sclk` stays at `cpol` and all `cs_n` lines are high. When `start` is high, `tx_data` is loaded into the transmit shift register, `cs_n[slave_sel]` goes low and the counters are cleared. `start` is only checked here, so a start pulse during a frame is ignored.
- **transfer**: `sclk` toggles every `clk_div` clocks. Each toggle is either a read edge, where `miso` is shifted into the receive register, or a shift edge, where the next bit moves onto `mosi`. After `2 × data_width` toggles the frame is over.
- **complete**: lasts one clock. The received word goes to `rx_data`, all `cs_n` lines go high and `done` pulses for one clock.

`busy` is high in transfer and complete.

**Clock divider.** A counter counts system clocks and toggles `sclk` when it reaches `clk_div - 1`, so half an SCLK period is `clk_div` clocks. With a 100 MHz clock and `clk_div = 4`, `sclk` toggles every 40 ns and runs at 12.5 MHz. A frame has `2 × data_width` edges, so the clocking part of a frame takes 640 ns for 8 bits, 1.28 µs for 16 bits and 2.56 µs for 32 bits.

**First bit.** `mosi` is always the MSB of the transmit register, so the first bit is already on the line when `cs_n` goes low. In modes 0 and 2 this bit is read on the very first edge. In modes 1 and 3 (`cpha = 1`) the first edge is a shift edge that comes before anything has been read, so the master and the slave both skip that first shift. Otherwise the MSB would be lost.

### Slave

The slave has no system clock. It runs on `sclk` and uses `cs_n` as a reset between frames.

- Two internal clocks are made from `sclk`: `sample_clk`, whose rising edge is always the read edge, and `shift_clk = ~sample_clk`. The same logic then works in every mode.
- `tx_data` is latched when `cs_n` goes low, so the word being sent cannot change in the middle of a frame.
- `miso` is driven only while the slave is selected and is `Z` otherwise.
- After `data_width` bits, `rx_data` is updated and `rx_valid` goes high. When `cs_n` goes high, the bit counter and `rx_valid` are cleared, so an incomplete frame is never reported as valid. `rx_data` keeps the last complete word.

### Four-slave system

`spi_system` connects one `spi_master` to four `spi_slave` instances (`slave0` to `slave3`) with the same `data_width`, `cpol` and `cpha`. `sclk` and `mosi` go to all slaves and `cs_n[i]` goes to slave `i`. Each slave has its own `tx_data`, `rx_data` and `rx_valid` ports at the top level.

MISO is selected with a multiplexer instead of a shared tri-state wire:

```verilog
assign miso = (cs_n == 4'b1110) ? miso0 :
              (cs_n == 4'b1101) ? miso1 :
              (cs_n == 4'b1011) ? miso2 :
              (cs_n == 4'b0111) ? miso3 :
                                  1'b0;      // nobody selected
```

This way the master never samples `Z` or `X`, even between frames.

## Using the master

```verilog
spi_master #(
  .data_width(8), .cpol(0), .cpha(0), .clk_div(4), .num_slaves(4)
) master (
  .clk(clk), .rst_n(rst_n),
  .start(start), .slave_sel(slave_sel), .tx_data(tx_data),
  .rx_data(rx_data), .busy(busy), .done(done),
  .sclk(sclk), .mosi(mosi), .cs_n(cs_n), .miso(miso)
);
```

| Port | Direction | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | System clock |
| `rst_n` | in | 1 | Asynchronous reset, active low |
| `start` | in | 1 | Starts a frame (ignored while `busy`) |
| `slave_sel` | in | log2(`num_slaves`) | Slave to talk to |
| `tx_data` | in | `data_width` | Word to send |
| `rx_data` | out | `data_width` | Word received in the last frame |
| `busy` | out | 1 | High during a frame |
| `done` | out | 1 | One-clock pulse at the end of a frame |
| `sclk` | out | 1 | SPI clock |
| `mosi` | out | 1 | Master out, slave in |
| `cs_n` | out | `num_slaves` | Chip selects, active low |
| `miso` | in | 1 | Master in, slave out |

To send a word, put it on `tx_data`, put the slave number on `slave_sel` and pulse `start` for one clock while `busy` is low. When `done` pulses, `rx_data` holds the word that came back from the slave.

## Verification

All testbenches are self-checking. They print `PASS` or `FAIL` for every test and end with a summary line.

| Testbench | What it tests | Checks |
|---|---|---|
| `tb_spi_master` | The master against a behavioral slave model | 12 |
| `tb_spi_slave` | Four slaves on a shared tri-state MISO line, driven by a behavioral master model | 11 |
| `tb_spi_system` | The complete system, one master and four slaves | 14 |
| `tb_spi_ram_system` | The RAM exchange demo | all 20 RAM words |

The system testbench runs these tests:

| Test | What it checks |
|---|---|
| T01 Reset / idle | `busy` = 0, `done` = 0, `sclk` = `cpol`, all `cs_n` high |
| T02–T05 Select slave 0–3 | Full-duplex exchange with each slave, only its `cs_n` low |
| T06 Data patterns | a5, 3c, 96 and e1 in both directions |
| T07 All 0s / all 1s | No stuck bits in either direction |
| T08 Alternating bits | 1010… and 0101… |
| T09 Back-to-back frames | No gap between frames, same slave twice and then another one |
| T10 Start while busy | A second start in the middle of a frame is ignored |
| T11 Reset during a frame | The frame stops cleanly and the next one works |

For every frame it also checks the words received on both sides, `rx_valid` and `rx_data` on all four slaves, and the number of `sclk` edges. Three more checks run for the whole simulation: only one `cs_n` is low while busy, every `sclk` edge comes `clk_div` clocks after the previous one, and there is exactly one `done` pulse per frame.

### Results

Every testbench passes in all 12 configurations (3 widths × 4 modes). For the system testbench:

| data_width | Modes | Result | Simulation end |
|:---:|:---:|:---:|:---:|
| 8 | 0, 1, 2, 3 | 14 passed, 0 failed | 14505 ns |
| 16 | 0, 1, 2, 3 | 14 passed, 0 failed | 27625 ns |
| 32 | 0, 1, 2, 3 | 14 passed, 0 failed | 53865 ns |

Simulated with Vivado XSim and Icarus Verilog 12.

## RAM exchange demo

Each device has its own RAM of four 8-bit words, filled with different values. The demo controller swaps every word of the master RAM with slave0, then with slave1, slave2 and slave3. For each word, both RAMs put the word at the current address on their `tx_data` inputs, one full-duplex frame swaps them, and in the clock after `done` both RAMs write back the word they received. That makes 16 frames in total.

Since the master passes its current data on to each slave in turn, the data ends up rotated by one place:

```
RAM contents BEFORE:
  addr   master   slave0   slave1   slave2   slave3
   0      a0       b0       c0       d0       e0
   1      a1       b1       c1       d1       e1
   2      a2       b2       c2       d2       e2
   3      a3       b3       c3       d3       e3
RAM contents AFTER (master <-> slave0, slave1, slave2, slave3 in turn):
  addr   master   slave0   slave1   slave2   slave3
   0      e0       a0       b0       c0       d0
   1      e1       a1       b1       c1       d1
   2      e2       a2       b2       c2       d2
   3      e3       a3       b3       c3       d3
PASS: data rotated master -> slave0 -> slave1 -> slave2 -> slave3 -> master
```

The demo takes the same `data_width`, `cpol`, `cpha` and `clk_div` parameters and passes in every width and mode.

## Running the simulations

The commands below assume all the `.v` files are in one folder.

### Icarus Verilog

```bash
# complete system with the default settings (8-bit, mode 0)
iverilog -o sim master.v slave.v spi_wrapper.v spi_wrapper_tb.v
vvp sim

# another setting, for example 16-bit, mode 3
iverilog -o sim -P tb_spi_system.data_width=16 -P tb_spi_system.cpol=1 -P tb_spi_system.cpha=1 \
    master.v slave.v spi_wrapper.v spi_wrapper_tb.v
vvp sim
```

All 12 configurations in one go:

```bash
for w in 8 16 32; do
  for mode in "0 0" "0 1" "1 0" "1 1"; do
    set -- $mode
    iverilog -o sim -P tb_spi_system.data_width=$w -P tb_spi_system.cpol=$1 -P tb_spi_system.cpha=$2 \
        master.v slave.v spi_wrapper.v spi_wrapper_tb.v
    vvp -n sim | grep SUMMARY
  done
done
```

The master and slave testbenches and the demo:

```bash
iverilog -o sim master.v spi_master_tb.v && vvp sim
iverilog -o sim slave.v spi_slave_tb.v && vvp sim
iverilog -o sim master.v slave.v spi_wrapper.v spi_ram.v spi_ram_system.v spi_ram_tb.v && vvp sim
```

### Vivado

1. Add `master.v`, `slave.v` and `spi_wrapper.v` as design sources (plus `spi_ram.v` and `spi_ram_system.v` for the demo), and the testbenches as simulation sources.
2. Set the testbench you want, for example `tb_spi_system`, as the simulation top.
3. Change `data_width`, `cpol` and `cpha` at the top of the testbench.
4. Run Behavioral Simulation, then type `run all` in the Tcl console. The default run stops at 1000 ns, before the tests are finished.

## Limitations

- The slave runs on `sclk`, so `rx_data` and `rx_valid` are not synchronized to the system clock. This is fine in simulation, where they are read after the frame ends, but real hardware would need a synchronizer or a handshake.
- Width, mode and clock divider are parameters, so they are fixed at compile time, and all slaves use the same settings.
- `miso` reads 0 when no slave is selected.
- The design has only been simulated so far, not tested on an FPGA.
