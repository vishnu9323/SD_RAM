# Phase 7.5 — Complete Top-Level Architecture

## System Overview

```text
                         host_request_t
                                |
                                v
                     sdram_controller_top
                                |
                 +--------------+--------------+
                 |                             |
                 v                             v
            sdram_init                  sdram_command_scheduler
                 |                             |
                 |                    +--------+--------+
                 |                    |                 |
                 |                    v                 v
                 |            address decoder     bank manager
                 |                    |                 |
                 |                    +--------+--------+
                 |                             |
                 |                             v
                 |                    timing controller
                 |                             |
                 +------+----------------------+
                        |
                        v
               refresh + maintenance arbiter
                        |
                        v
               command approval policy
                        |
                        v
               command output stage
                        |
                        v
                 SDRAM command pins
                        |
                        v
               descriptor + datapath
                 |           |
                 v           v
              WRITE        READ
                 |           |
                 +-----+-----+
                       |
                       v
                    sdram_dq
                       |
                       v
               completion + response
                       |
                       v
                     host
```

## Signal Ownership

| Module | Principal Ownership |
|---|---|
| `sdram_init` | CKE, initialization commands, wait intervals, initialization_done |
| Address decoder | Bank, row, and column extraction |
| Bank manager | Open/idle bank state and row-hit/conflict classification |
| Timing controller | Command timing legality and bank timing state |
| Command scheduler | Host operation slot, command lock, descriptor offer, completion guard, response register |
| Periodic refresh controller | Refresh interval demand and inflight refresh request |
| Approval policy | Architecture-state grants for host/refresh/maintenance timing |
| Command output stage | One-pipeline-free physical command encoding and pin presentation |
| Descriptor | One stored host datapath operation |
| Datapath | WRITE beat serialization, READ capture, DQ OE, DQM, completion |
| Controller top | Clock/reset distribution, resolved DQ pad, module wiring |

## Complete WRITE Transaction

1. The host presents a valid request.
2. The scheduler accepts it and stores its fields.
3. Address, bank, and timing state are checked.
4. ACTIVE/PRECHARGE commands are issued as required.
5. The scheduler offers the descriptor.
6. The descriptor stores the data and strobes.
7. The accepted matching WRITE command raises `dp_column_fire`.
8. Beat 0 is already driven before that command edge.
9. Beats 1–3 are driven on subsequent clocks.
10. DQM follows active-high host strobe bits through inversion.
11. Beat 3 produces write-burst-complete and Phase 5 accounting.
12. The datapath produces completion.
13. The scheduler returns zero response data for WRITE.
14. The host consumes the response on response valid/ready.

## Complete READ Transaction

1. The host presents a valid READ request.
2. The scheduler accepts and stores it.
3. Address and bank/row state are classified.
4. ACTIVE/PRECHARGE/READ commands are issued as needed.
5. The descriptor arms the READ.
6. The accepted matching READ command raises `dp_column_fire`.
7. The datapath waits for CL2.
8. Four beats are captured at n+2 through n+5.
9. The 64-bit result is assembled low-beat-first.
10. Completion is asserted once.
11. The scheduler stores the result and host response.
12. The host consumes it or holds the response stable under backpressure.

## Maintenance

Refresh demand is independent of host response consumption. The scheduler may
service refresh or tRAS maintenance while a response remains stalled. An armed
descriptor can be cancelled before `dp_column_fire`; the stored host request
is retained and reoffered after maintenance.

Response backpressure does not prevent refresh or maintenance. It does prevent
new host request admission until the existing response is consumed.

## DQ Architecture

`sdram_controller_top` is the only RTL owner of the resolved `sdram_dq`
assignment:

- Reset or idle releases DQ.
- WRITE enables DQ and applies each beat's DQM.
- READ releases DQ so the external SDRAM/model can drive.
- `dp_dq_in` is the resolved bus sampled by the datapath.

The implementation does not contain vendor I/O primitives or FPGA board timing
constraints.

