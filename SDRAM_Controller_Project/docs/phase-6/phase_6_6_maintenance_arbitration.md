# Phase 6.6 Maintenance Arbitration

## Existing Priority and Ownership

| Priority at scheduler arbitration | Condition | Action |
|---:|---|---|
| 1 | Initialization is active and supplies a command | Accept only the initialization command through the shared command handshake. |
| 2 | Refresh request already pending or accepted that cycle | Close banks with a Phase 5-legal PRECHARGE ALL or individually legal PRECHARGE fallback, then issue AUTO REFRESH only when idle and Phase 5 allows it. |
| 3 | Any bank has tRAS warning/deadline | Select a warned bank and issue only a Phase 5-legal PRECHARGE. |
| 4 | Host request is valid and actual `request_ready` is true | Capture and sequence the host request. |

The scheduler accepts a refresh request while an operation is active, but it does not preempt the operation. Host `request_ready` is low while refresh valid/pending or tRAS warning/deadline is present. A refresh command acceptance and its later `refresh_service_done` after tRFC are separate events. The periodic source does not offer a duplicate in-flight request before completion and counts additional due intervals.

## Timing Safety

Every normal host command still requires Phase 5 `timing_command_allowed`. Refresh PRECHARGE and tRAS maintenance PRECHARGE also require Phase 5 legality and the independently generated maintenance class grant. AUTO REFRESH requires all banks idle, refresh class grant, and Phase 5 legality. Phase 5 checks tRAS minimum, tWR, the current READ-to-PRECHARGE interval, tRP, tRFC, tMRD, tREFI, and bank state as applicable. The approval policy does not bypass these checks.

## Starvation Bound

The scheduler's arbitration priority prevents a new host request from overtaking a queued refresh or tRAS warning after the current host response returns. Unconditional refresh or maintenance completion is not guaranteed because the current datapath has no bounded completion, the host can hold `response_ready` low, and an external command boundary can stall. The proposed physical command stage has no ready backpressure once reset is released and CKE is high, but that alone is insufficient.

The valid conditional fairness assumption is:

```text
Every accepted datapath operation completes and reports its final write beat
within approved finite bounds; every generated host response is consumed within
an approved finite bound; reset remains inactive; initialization completed.
```

With this assumption, new host requests are blocked and the fixed scheduler priority services pending refresh/maintenance before another host admission. Without it, host operation/response stall can starve refresh and tRAS maintenance; the design must remain marked BLOCKED for an unconditional bound.

## Verification Results and Limits

The Phase 6.6 top integration bench passed 99 checks. It holds a host datapath operation across a refresh due event, confirms refresh does not interrupt that operation, releases the datapath, then observes maintenance PRECHARGE and AUTO REFRESH before another host admission. The preserved scheduler architectural audit passed 53 checks and uses real Phase 5 age progression to verify the actual tRAS warning, deadline behavior during datapath stall, legal maintenance selection, and command stability under backpressure. Results verify priority under these finite scenarios, not arbitrary external fairness.
