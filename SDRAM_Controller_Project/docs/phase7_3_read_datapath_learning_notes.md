# Phase 7.3 — READ Datapath Learning Notes

## How an SDRAM READ works

An SDRAM READ is a command sent with a bank and column address. It is not a
request/response bus transaction that returns data in the same cycle. The
device must select the open row and access the addressed column internally.
CAS latency (CL) describes when the first output word appears relative to the
registered READ command.

The project programs CL2. Call the rising edge that accepts READ edge `n`:

1. At `n`, the controller and SDRAM register the READ command; there is no
   first data sample yet.
2. The device starts driving its output after `n+1`.
3. Beat 0 is valid by `n+2`, and the controller samples it there.
4. Sequential BL4 returns one 16-bit word per clock on `n+2`, `n+3`, `n+4`,
   and `n+5`.
5. After beat 3 is sampled at `n+5`, the controller can report a completed
   64-bit result. The scheduler observes the completion on its following
   sample edge, `n+6`.

For example:

| SDRAM edge | Value | Destination |
|---|---|---|
| `n+2` | `16'h1234` | `read_data[15:0]` |
| `n+3` | `16'h5678` | `read_data[31:16]` |
| `n+4` | `16'h9ABC` | `read_data[47:32]` |
| `n+5` | `16'hDEF0` | `read_data[63:48]` |

The host result is `64'hDEF09ABC56781234`. The lowest-addressed/first word is
the least-significant slice; no beat reversal is needed.

## READ versus WRITE

The controller's x16 DQ bus is bidirectional. On READ, the SDRAM drives and
the controller must release its output driver while sampling the same
resolved bus. On WRITE, the controller drives the payload and the SDRAM
receives it. The shared engine has a single DQ OE; its state machine selects
WRITE-only OE, so READ does not need another physical bus driver. Idle also
releases the bus.

WRITE timing starts differently: beat 0 is sampled on the WRITE command edge.
READ data arrives later because of CAS latency. One cannot reuse the WRITE
beat timing for READ.

DQM is active-high masking. During a normal full-width READ both mask bits
remain low so neither byte lane is suppressed. READ-output DQM has two-clock
latency; WRITE input masking is a different, zero-clock behavior. This is why
READ should not use the serializer's inverted per-beat host strobe logic.

## What RTL simulation can and cannot tell us

The self-checking test treats any X or Z on the resolved DQ bus at a required
capture edge as a test failure. It also checks the four-state validity
predicate against X/Z values. That is useful for detecting a missing model
driver or simulated contention. It does not prove that the real FPGA samples
inside the SDRAM's analog-valid window.

Micron Rev. W Table 12 gives `tAC(CL2) <= 6 ns`, `tOH >= 3 ns`, and
`tCK(CL2) >= 10 ns` for the -75 part. The nominal 4 ns `tCK - tAC` remainder
must still accommodate FPGA input setup, board delay, skew, jitter, and
uncertainty. Those implementation-specific values are not in the repository,
so capture at `n+2..n+5` is functionally verified but not electrically signed
off.

The actual shared READ/WRITE RTL predates this milestone in the repository.
Phase 7.3's focused verification reuses that implementation rather than
creating a second read engine or changing the approved completion path.
