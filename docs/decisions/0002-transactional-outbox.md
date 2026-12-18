# ADR 0002: Transactional Outbox Pattern

## Status

Accepted

## Context

The platform uses PostgreSQL to persist events and
RabbitMQ to distribute delivery jobs to workers.

Writing to PostgreSQL and publishing to RabbitMQ are
two independent operations.

If the database transaction commits but queue publication
fails, a delivery could remain unscheduled.

If publication succeeds but the database transaction fails,
a worker could receive a job for nonexistent work.

## Decision

Implement the Transactional Outbox Pattern.

Event acceptance will atomically persist:

1. The Event.
2. All corresponding Delivery records.
3. The corresponding Outbox records.

A separate publisher process will read unpublished
outbox records and publish messages to RabbitMQ.

After successful publication, the publisher will mark
the corresponding outbox record as published.

## Alternatives Considered

### Direct RabbitMQ Publishing

Publish directly after inserting the event.

Rejected because a failure between the database commit
and queue publication can result in lost delivery work.

### Distributed Transactions

Use distributed transaction coordination between
PostgreSQL and RabbitMQ.

Rejected due to additional complexity and operational cost.

## Consequences

- PostgreSQL remains the source of truth.
- Queue publication can be retried.
- Outbox records require cleanup and retention policies.
- Duplicate message publication is possible.
- Consumers must be idempotent.

The system targets at-least-once processing,
not exactly-once delivery.
