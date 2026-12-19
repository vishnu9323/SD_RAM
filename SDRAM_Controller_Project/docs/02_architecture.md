# 02 Architecture

## Approved Architectural Rule

The controller shall use a centralized command scheduler as the common arbitration and command issue point. Per-feature modules shall provide state and request information, while the centralized scheduler remains responsible for issuing SDRAM commands according to approved policy.

## Planned Top-Level Domains

- `rtl/common`
- `rtl/initialization`
- `rtl/frontend`
- `rtl/bank_management`
- `rtl/scheduler`
- `rtl/timing`
- `rtl/datapath`
- `rtl/refresh`
- `rtl/physical`
- `rtl/top`

Implementation of these domains is deferred beyond Phase 0.

