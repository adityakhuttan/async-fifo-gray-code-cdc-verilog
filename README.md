# Asynchronous FIFO with Gray-Code Clock Domain Crossing

A parameterized asynchronous FIFO in Verilog with independent read and write clocks. Pointers cross clock domains in Gray code through 2-FF synchronizers, and the full/empty flags are registered.

- **Language:** Verilog HDL
- **Tool:** Xilinx Vivado (simulation, synthesis, implementation)
- **Target:** Artix-7 `xc7a100tcsg324-1` (Nexys A7-100T)

## Features

- Parameterized data width (`DATA_W`) and depth (`2**ADDR_W`)
- Gray-code read/write pointers with one extra bit to separate full from empty
- 2-FF synchronizers marked `ASYNC_REG` for safe clock-domain crossing
- Registered `wfull` and `rempty` flags
- Self-checking testbench with a scoreboard (data order, overflow, underflow)

## Architecture

```
 write domain (wclk)                          read domain (rclk)
 ------------------                           ------------------
 wbin -> wgray ----> [2-FF sync] ------------> rq2_wgray -> rempty
 wq2_rgray <-------- [2-FF sync] <------------ rgray
      |                                             |
   wfull                                  dual-port memory (async read)
```

- **Empty:** the next read Gray pointer equals the synchronized write Gray pointer.
- **Full:** the next write Gray pointer equals the synchronized read Gray pointer with its top two bits inverted.
- Only the Gray-coded pointer crosses domains, so a pointer sampled mid-transition is off by at most one count. The flags are therefore conservative: they may assert early or deassert late, but never unsafely.

## Repository layout

```
async-fifo-gray-cdc/
├── rtl/
│   └── async_fifo.v
├── tb/
│   └── tb_async_fifo.v
├── docs/
│   ├── waveform_fill_drain.png
│   ├── waveform_end_of_run.png
│   └── utilization.png
└── README.md
```

## Parameters

| Parameter | Default | Meaning |
|-----------|---------|---------|
| `DATA_W`  | 8       | Data width in bits |
| `ADDR_W`  | 4       | Address width, depth = 2^ADDR_W (16 words) |

## Ports

| Port | Dir | Domain | Description |
|------|-----|--------|-------------|
| `wclk`, `wrst_n` | in | write | Write clock, active-low async reset |
| `winc`, `wdata`  | in | write | Write enable, write data |
| `wfull`          | out | write | FIFO full |
| `rclk`, `rrst_n` | in | read  | Read clock, active-low async reset |
| `rinc`           | in | read  | Read enable |
| `rdata`          | out | read  | Read data (head of FIFO) |
| `rempty`         | out | read  | FIFO empty |

## Verification

The testbench in `tb/tb_async_fifo.v` checks every word against a scoreboard and runs these tests:

1. Reset state (`rempty = 1`, `wfull = 0`)
2. Directed fill to full (extra writes ignored), then drain to empty
3. Random traffic, write 10 ns / read 27 ns
4. Random traffic, fast write / slow read (7 ns / 31 ns)
5. Random traffic, slow write / fast read (31 ns / 7 ns)
6. Reset in the middle of traffic, then random traffic again (10 ns / 13 ns)

Checks: data order and integrity, no overflow, no underflow, all written words read back.

### Results

| Metric | Result |
|--------|--------|
| Words compared | 6,164 |
| Errors | 0 |
| Max occupancy | 16 / 16 |
| Clock ratios tested | 4 |

Fill and drain (Test 2): `wfull` asserts at 16 words, `rempty` deasserts a few read-clock cycles after the first write, and `errors` stays at 0.

![Fill and drain waveform](docs/waveform_fill_drain.png)

End of run: 6,164 words compared, 0 errors, max occupancy 16.

![End of run waveform](docs/waveform_end_of_run.png)

### Run the simulation

1. Create a Vivado RTL project (part `xc7a100tcsg324-1`).
2. Add `rtl/async_fifo.v` as a design source and `tb/tb_async_fifo.v` as a simulation source, with `tb_async_fifo` as the simulation top.
3. Run Behavioral Simulation, then in the Tcl console type `run all`.
4. The console should end with `Errors : 0` and `RESULT: PASS`.

## Implementation (Artix-7 xc7a100t)

| Resource | Used |
|----------|------|
| Slice LUTs | 26 (20 as logic, 6 as distributed RAM) |
| Slice registers | 40 |
| Block RAM | 0 |

![Utilization](docs/utilization.png)

> Timing was not constrained in this implementation, so no timing or frequency results are reported. Verification is functional, in simulation.

## What I learned

- Why only Gray-coded pointers can cross clock domains, and how binary pointers fail
- How the extra pointer bit separates full from empty
- How 2-FF synchronizers reduce metastability risk, and why the flags are conservative
- Building a scoreboard-based self-checking testbench across unrelated clock ratios

## Possible extensions

- Add timing constraints and a `report_cdc` run
- Almost-full / almost-empty flags
- BRAM-based memory for deeper FIFOs
- Randomized stress test with assertions

## Author

Aditya Khuttan, M.Tech VLSI, Microelectronics and Semiconductors, Ahmedabad University
