# Phase 7.7 — Final Architecture

## Sign-Off Architecture

The checked-out integrated controller is a 100 MHz functional RTL model around
one host-operation slot, one datapath descriptor, one response slot, and a
single SDRAM command arbiter.

```text
Host
  |
  v
host_request_t / host_response_t
  |
  v
sdram_controller_top
  +-- sdram_init
  +-- sdram_address_decoder
  +-- sdram_bank_manager
  +-- sdram_command_scheduler
  |     +-- sdram_timing_controller
  +-- sdram_periodic_refresh_controller
  +-- sdram_command_approval_policy
  +-- sdram_command_output_stage
  +-- sdram_datapath_descriptor
  +-- sdram_datapath
  +-- sdram DQ/DQM pin ownership
  |
  v
Micron SDRAM model/device interface
```

## Ownership

- Host request capture and response storage: command scheduler.
- Bank/row state: bank manager.
- Timing legality: timing controller.
- Refresh demand: periodic refresh controller.
- Arbitration and maintenance priority: command scheduler.
- Command grants: approval policy.
- SDRAM pins: command output stage.
- Descriptor storage: datapath descriptor module.
- READ/WRITE DQ and burst sequencing: shared datapath.
- Top-level pad resolution: controller top.

## Transfer Sequence

The host request is captured only on valid/ready. The scheduler decodes it,
queries bank and timing state, selects required commands, offers a datapath
descriptor, and waits for the matching accepted READ/WRITE command. That
accepted command raises `dp_column_fire`, which starts fixed BL4 movement.

WRITE completion follows the fourth beat. READ completion follows the fourth
CL2 capture. The scheduler stores one terminal host response and blocks new
host admission while it is occupied.

## Sign-Off Boundary

The hierarchy is complete enough for functional Icarus simulation, but it is
not a hardware-signoff architecture because the required physical timing
constraints, finite latency bounds, FPGA I/O primitives, and board pin budget
are absent.
