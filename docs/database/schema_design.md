# Database Schema Design

## 1. Overview

The Webhook Delivery Platform uses PostgreSQL as its primary database and source of truth.

The database is responsible for:

- Managing tenants and API credentials.
- Managing webhook endpoints and event subscriptions.
- Persisting incoming events.
- Creating and tracking logical deliveries.
- Recording individual HTTP delivery attempts.
- Persisting messages that must be published to the message broker through a transactional outbox.

The initial schema is designed around tenant-level isolation (`tenant_id`). A delivery must never associate an event from one tenant with an endpoint belonging to another tenant.

## 2. Entities

### 2.1 Tenant (`tenants`)

Represents a customer or application using the platform.

**Attributes:**

- `tenant_id`: Primary key (`UUID`, generated via `uuidv7()`).
- `name`: Tenant name (`VARCHAR(255)`).
- `created_at`: Tenant creation timestamp (`TIMESTAMPTZ`).

A tenant owns its API keys, endpoints, and events.

### 2.2 APIKey (`api_keys`)

Stores authentication credentials associated with a tenant.

**Attributes:**

- `key_id`: Primary key (`UUID`, generated via `uuidv7()`).
- `tenant_id`: Foreign key referencing `tenants`.
- `key_hash`: Hash of the API key (`VARCHAR(64)`).
- `created_at`: Creation timestamp (`TIMESTAMPTZ`).
- `revoked_at`: Nullable timestamp indicating when the key was revoked.

**Rules:**

- Raw API keys must never be stored in the database.
- The raw key is shown to the user only when it is created.
- Each API key can be revoked independently.
- `key_hash` must be unique.

### 2.3 Endpoint (`endpoints`)

Represents a destination URL that receives webhook events.

**Attributes:**

- `endpoint_id`: Primary key (`UUID`, generated via `uuidv7()`).
- `tenant_id`: Foreign key referencing `tenants`.
- `url`: Destination URL (`TEXT`).
- `description`: Optional endpoint description (`TEXT`).
- `signing_secret`: Encrypted signing secret (`BYTEA`).
- `is_active`: Whether the endpoint is active (`BOOLEAN`, defaults to `TRUE`).
- `retry_policy`: Retry configuration (`JSONB`).
- `created_at`: Creation timestamp (`TIMESTAMPTZ`).

Default `retry_policy`:

```json
{
  "max_attempts": 5,
  "initial_delay_seconds": 10,
  "max_delay_seconds": 3600,
  "backoff_multiplier": 2
}
```

Each endpoint has an independent signing secret.

The signing secret must be encrypted because the platform needs to retrieve it when generating webhook signatures. It must not be stored as plaintext.

Disabling an endpoint prevents new deliveries from being created for it. Existing delivery records are retained.

### 2.4 Subscription (`subscriptions`)

Defines which event types an endpoint wants to receive.

**Attributes:**

- `endpoint_id`: Foreign key referencing `endpoints`.
- `event_type`: Event type subscribed to (`VARCHAR(255)`).
- `created_at`: Subscription creation timestamp (`TIMESTAMPTZ`).

**Primary key:**

`(endpoint_id, event_type)`

This composite primary key prevents an endpoint from subscribing to the same event type more than once.

A subscription belongs to the tenant that owns its endpoint. An additional `tenant_id` column is unnecessary because ownership is inherited through the endpoint relationship.

Removing a subscription prevents future matching deliveries from being created. It does not delete existing deliveries.

### 2.5 Event (`events`)

Represents an event submitted by a tenant.

**Attributes:**

- `event_id`: Primary key (`UUID`, generated via `uuidv7()`).
- `tenant_id`: Foreign key referencing `tenants`.
- `event_type`: Type of event (`VARCHAR(255)`).
- `payload`: Event data stored as `JSONB`.
- `created_at`: Event creation timestamp (`TIMESTAMPTZ`).

Events are immutable after acceptance.

The event payload is stored once and shared by all associated deliveries through the event reference. This avoids duplicating the same payload for every endpoint.

### 2.6 Delivery (`deliveries`)

Represents one logical delivery of an event to one endpoint.

For example, if an event matches three endpoints, the platform creates three independent delivery records.

**Attributes:**

- `delivery_id`: Primary key (`UUID`, generated via `uuidv7()`).
- `tenant_id`: Tenant reference (`UUID`).
- `event_id`: Event reference (`UUID`).
- `endpoint_id`: Endpoint reference (`UUID`).
- `status`: Current delivery state (`VARCHAR(30)`, defaults to `'pending'`).
- `attempt_count`: Number of attempts made so far (`INTEGER`, defaults to `0`).
- `retry_policy`: Snapshot of the retry configuration used by this delivery (`JSONB`).
- `next_attempt_at`: Timestamp when the next attempt becomes eligible (`TIMESTAMPTZ`).
- `created_at`: Creation timestamp (`TIMESTAMPTZ`).
- `updated_at`: Last update timestamp (`TIMESTAMPTZ`).

**Constraints and rules:**

- A unique constraint on `(event_id, endpoint_id)` prevents duplicate logical deliveries for the same event and endpoint.
- Composite foreign keys ensure that the referenced event and endpoint belong to the same tenant.
- The retry policy is copied from the endpoint when the delivery is created.
- Later changes to an endpoint's retry configuration do not modify existing deliveries.
- `attempt_count` is maintained as a denormalized counter for efficient reads. It must be updated atomically with the corresponding attempt record.

The retry policy snapshot contains the settings required to calculate future retries (`max_attempts`, `initial_delay_seconds`, `max_delay_seconds`, `backoff_multiplier`, plus optional jitter settings if added).

### 2.7 DeliveryAttempt (`delivery_attempts`)

Represents one actual HTTP execution for a delivery.

A delivery can have multiple attempts. Every retry creates a new attempt record rather than overwriting the previous attempt.

**Attributes:**

- `attempt_id`: Primary key (`UUID`, generated via `uuidv7()`).
- `delivery_id`: Foreign key referencing `deliveries`.
- `attempt_number`: Sequential attempt number for this delivery (`INTEGER`, `> 0`).
- `status`: Execution state (`VARCHAR(20)`, defaults to `'started'`).
- `response_status`: HTTP response status code, if received (`SMALLINT`, `100`–`599`).
- `response_body`: Bounded response body for debugging (`TEXT`).
- `error_message`: Failure information, if any (`TEXT`).
- `duration_ms`: Duration of the HTTP execution (`BIGINT`, `>= 0`).
- `attempted_at`: Execution start timestamp (`TIMESTAMPTZ`).
- `completed_at`: Nullable execution completion timestamp (`TIMESTAMPTZ`).

**Constraints and rules:**

- `(delivery_id, attempt_number)` must be unique.
- `attempt_number` must be positive (`> 0`).
- `response_status`, when present, must be between `100` and `599`.
- `duration_ms`, when present, cannot be negative.
- Response bodies must be size-limited and truncated when necessary.
- Sensitive response data should not be retained unnecessarily.
- Attempt history is retained for debugging and auditing.

### 2.8 Outbox (`outbox`)

Stores messages that must eventually be published to the message broker.

The outbox solves the database-and-message-broker dual-write problem. The event, its deliveries, and their initial outbox records are committed in one database transaction.

**Attributes:**

- `outbox_id`: Primary key (`UUID`, generated via `uuidv7()`).
- `delivery_id`: Foreign key referencing `deliveries`.
- `status`: Publication state (`VARCHAR(20)`: `'pending'`, `'processing'`, or `'published'`; defaults to `'pending'`).
- `available_at`: Timestamp when the record becomes eligible for publishing or retry (`TIMESTAMPTZ`).
- `publish_attempts`: Number of publish attempts made (`INTEGER`, `>= 0`, defaults to `0`).
- `locked_by`: Identifier of the publisher currently holding the lease (`TEXT`, nullable).
- `locked_until`: Lease expiration timestamp (`TIMESTAMPTZ`, nullable).
- `last_error`: Most recent publication failure message, if any (`TEXT`, nullable).
- `created_at`: Creation timestamp (`TIMESTAMPTZ`).
- `published_at`: Nullable timestamp indicating successful publication (`TIMESTAMPTZ`).

**Constraints and rules:**

- `status` must be one of `'pending'`, `'processing'`, or `'published'`.
- `publish_attempts` cannot be negative (`>= 0`).
- Lease invariant (`chk_outbox_lease`): `locked_by` and `locked_until` must both be non-null when `status = 'processing'`, and both must be null for any other status.
- Publication timestamp invariant (`chk_outbox_published_at`): `published_at` must be non-null when `status = 'published'`, and null for any other status.
- Multiple outbox records may reference the same delivery because retries can require new scheduled messages. Therefore, `delivery_id` must not be unique in this table.

## 3. Relationships

- One Tenant can own multiple API keys.
- One Tenant can own multiple endpoints.
- One Tenant can create multiple events.
- One Endpoint can have multiple subscriptions.
- One Event can generate multiple deliveries.
- One Endpoint can receive multiple deliveries.
- One Delivery can have multiple attempts.
- One Delivery can be associated with multiple outbox records over its lifecycle.

## 4. Database Constraints

The following constraints are implemented in the schema migrations (`001`–`008`).

| Table | Constraint | Purpose |
|---|---|---|
| `api_keys` | `UNIQUE (key_hash)` | Prevent duplicate API key hashes |
| `endpoints` | `UNIQUE (tenant_id, endpoint_id)` | Support tenant-scoped composite foreign keys |
| `subscriptions` | `PRIMARY KEY (endpoint_id, event_type)` | Prevent duplicate subscriptions |
| `events` | `UNIQUE (tenant_id, event_id)` | Support tenant-scoped composite foreign keys |
| `deliveries` | `UNIQUE (event_id, endpoint_id)` | Prevent duplicate logical deliveries |
| `delivery_attempts` | `UNIQUE (delivery_id, attempt_number)` | Prevent duplicate attempt numbers |

The additional unique constraints on `endpoints` and `events` are required because the `deliveries` table references them through composite foreign keys:

```sql
FOREIGN KEY (tenant_id, event_id)
REFERENCES events (tenant_id, event_id);

FOREIGN KEY (tenant_id, endpoint_id)
REFERENCES endpoints (tenant_id, endpoint_id);
```

These constraints ensure that a delivery cannot associate an event and endpoint from different tenants.

Additional check constraints enforced at the database level:

- `deliveries`: `attempt_count >= 0` and `status IN ('pending', 'processing', 'succeeded', 'failed', 'dead_lettered', 'cancelled')`.
- `delivery_attempts`: `attempt_number > 0`, `status IN ('started', 'succeeded', 'failed')`, `response_status IS NULL OR response_status BETWEEN 100 AND 599`, and `duration_ms IS NULL OR duration_ms >= 0`.
- `outbox`: `publish_attempts >= 0`, `status IN ('pending', 'processing', 'published')`, `chk_outbox_lease`, and `chk_outbox_published_at`.

All primary/foreign keys, timestamps, and required domain fields use `NOT NULL` where appropriate, and all foreign keys use `ON DELETE RESTRICT` to protect delivery history.

## 5. Delivery States

Initial proposed delivery states:

- `pending`: Waiting to be processed or retried.
- `processing`: Currently being handled by a worker.
- `succeeded`: Successfully delivered.
- `failed`: Delivery ended unsuccessfully according to the delivery lifecycle policy.
- `dead_lettered`: Delivery exhausted its retry allowance and requires explicit recovery or intervention.
- `cancelled`: Delivery was explicitly cancelled.

The exact transition rules and the distinction between `failed` and `dead_lettered` will be finalized during lifecycle implementation.

## 6. Attempt States

Initial proposed attempt states:

- `started`: The worker has started the HTTP execution.
- `succeeded`: The HTTP execution met the delivery success criteria.
- `failed`: The HTTP execution did not meet the success criteria.

An attempt left in the `started` state after a worker crash requires recovery handling. The implementation will need to detect abandoned executions and reconcile their delivery state.

## 7. Transactional Requirements

### Event acceptance

The following operations must happen in a single PostgreSQL transaction:

1. Insert the event.
2. Find active endpoints subscribed to the event type.
3. Create one delivery for each matching endpoint.
4. Create the corresponding outbox records.

If any of these operations fail, the transaction must roll back.

### Outbox publication

The outbox publisher reads unpublished records and publishes messages to the broker asynchronously.

The publisher must mark an outbox record as published only after receiving broker confirmation.

A crash after successful publication but before updating the database can cause the same message to be published again. Therefore, consumers must tolerate duplicate messages.

### Worker execution

HTTP requests must not execute inside long-lived database transactions.

The worker must:

1. Claim a delivery safely.
2. Create an attempt record and update the delivery state.
3. Commit the database transaction.
4. Execute the HTTP request outside the transaction.
5. Persist the attempt result and update the delivery state in a new transaction.

The implementation must ensure that concurrent workers cannot execute the same logical attempt unintentionally.

When a failed attempt is eligible for retry, the attempt result, delivery counter, next scheduled time, and corresponding outbox record must be updated consistently.

## 8. Indexing Strategy

Planned indexes (not yet added in migrations `001`–`008`) will support these query patterns:

- API key lookup by `key_hash` (covered by `UNIQUE (key_hash)`).
- Tenant resource lookup by `tenant_id`.
- Endpoint subscription lookup by `endpoint_id` and event-type fan-out lookup by `event_type`.
- Event history pagination by tenant and creation time.
- Delivery history by endpoint and creation time.
- Delivery attempt history by delivery and attempt number (covered by `UNIQUE (delivery_id, attempt_number)`).
- Pending delivery scheduling by `next_attempt_at`.
- Unpublished outbox retrieval by `status`, `available_at`, and `locked_until`.

Indexes will be refined using actual query patterns and `EXPLAIN ANALYZE`. Partial indexes may be used for frequently queried states, such as pending deliveries and pending/processing outbox records.

## 9. Data Retention and Deletion

Events, deliveries, and delivery attempts form the platform's delivery history.

Deleting an endpoint or subscription must not cascade-delete historical delivery records.

Endpoint deactivation and subscription removal affect future delivery creation. Historical records remain available for debugging and auditing.

Retention periods, archival, and eventual deletion policies will be decided separately.

## 10. Open Design Decisions

The following decisions remain open and will be resolved during implementation:

- Event type registration and validation.
- Jitter configuration and validation rules for `retry_policy` JSONB.
- Outbox publisher polling, backoff, and lease recovery strategy.
- Behavior of already-pending deliveries when an endpoint is disabled.
- Delivery cancellation semantics.
- Retention and archival policies.
- Dead-letter recovery workflow.
- Recovery of deliveries and attempts abandoned by crashed workers.
