# ADR 0003: Separate Delivery and Delivery Attempt

## Status

Accepted

## Context

A single event can be delivered to multiple endpoints.

Each endpoint can independently succeed or fail.

A failed HTTP request may require retries.

If delivery information and individual HTTP executions
are stored in the same record, retry history becomes
difficult to represent and maintain.

## Decision

Represent logical delivery and actual HTTP execution
using separate entities.

### Delivery

Represents the logical task of delivering one event
to one endpoint.

It maintains the current status, attempt count,
retry configuration and next execution time.

### DeliveryAttempt

Represents one actual HTTP execution.

Each attempt stores its own execution status,
response information, error information and duration.

A delivery can have multiple attempts.

## Alternatives Considered

### Store Attempts as JSON Inside Delivery

Rejected because individual attempts need independent
querying, indexing and historical retention.

### Create a New Delivery for Every Retry

Rejected because retries belong to the same logical
delivery and should share one lifecycle.

## Consequences

- Independent delivery tracking.
- Complete retry history.
- Easier debugging and monitoring.
- Additional joins when retrieving attempt history.
- Attempt counters must remain consistent with attempt records.
