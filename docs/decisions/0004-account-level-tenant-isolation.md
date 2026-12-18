# ADR 0004: Account-Level Tenant Isolation

## Status

Accepted

## Context

Multiple independent accounts use the platform.

An account must not access or deliver events to
resources owned by another account.

Application-level authorization alone is insufficient
to guarantee relational consistency.

## Decision

Every tenant-owned resource references its owning tenant (`tenants.tenant_id`).

The `deliveries` table stores `tenant_id` alongside `event_id`
and `endpoint_id`.

Composite foreign keys enforce that both the event
and endpoint belong to the same tenant.

The constraints are:

- `UNIQUE (tenant_id, event_id)` on `events`.
- `UNIQUE (tenant_id, endpoint_id)` on `endpoints`.
- `FOREIGN KEY (tenant_id, event_id)` on `deliveries`.
- `FOREIGN KEY (tenant_id, endpoint_id)` on `deliveries`.

Application-level authorization will additionally
validate ownership for every incoming request.

Subscription creation will also validate that the
endpoint belongs to the requesting account.

For the initial version, event types are represented
as strings and validated by application logic.

## Alternatives Considered

### Application-Level Validation Only

Rejected because bugs in application logic could create
cross-account relationships.

### Separate Database Per Account

Rejected because it introduces unnecessary operational
complexity for the initial platform.

## Consequences

- Database-enforced tenant consistency.
- Stronger protection against accidental cross-account
  relationships.
- Additional composite indexes and constraints.
- Application authorization is still required.
