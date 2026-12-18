# Database Schema Design

## 1. Overview

The Webhook Delivery Platform uses PostgreSQL as its primary database and source of truth.

The database is responsible for:

- Managing accounts and API credentials.
- Managing webhook endpoints and event subscriptions.
- Persisting incoming events.
- Creating and tracking logical deliveries.
- Recording individual HTTP delivery attempts.
- Persisting messages that must be published to the message broker through a transactional outbox.

The initial schema is designed around account-level tenant isolation. A delivery must never associate an event from one account with an endpoint belonging to another account.

## 2. Entities

### 2.1 Account

Represents a customer or application using the platform.

**Attributes:**

- `acc_id`: Primary key.
- `name`: Account name.
- `created_at`: Account creation timestamp.

An account owns its API keys, endpoints, and events.

### 2.2 APIKey

Stores authentication credentials associated with an account.

**Attributes:**

- `key_id`: Primary key.
- `acc_id`: Foreign key referencing Account.
- `key_hash`: Hash of the API key.
- `created_at`: Creation timestamp.
- `revoked_at`: Nullable timestamp indicating when the key was revoked.

**Rules:**

- Raw API keys must never be stored in the database.
- The raw key is shown to the user only when it is created.
- Each API key can be revoked independently.
- `key_hash` must be unique.

### 2.3 Endpoint

Represents a destination URL that receives webhook events.

**Attributes:**

- `endpoint_id`: Primary key.
- `acc_id`: Foreign key referencing Account.
- `url`: Destination URL.
- `description`: Optional endpoint description.
- `signing_secret`: Encrypted signing secret.
- `is_active`: Whether the endpoint is active.
- `max_attempts`: Maximum number of delivery attempts.
- `retry_policy`: Retry configuration.
- `created_at`: Creation timestamp.

Each endpoint has an independent signing secret.

The signing secret must be encrypted because the platform needs to retrieve it when generating webhook signatures. It must not be stored as plaintext.

Disabling an endpoint prevents new deliveries from being created for it. Existing delivery records are retained.

### 2.4 Subscription

Defines which event types an endpoint wants to receive.

**Attributes:**

- `endpoint_id`: Foreign key referencing Endpoint.
- `event_type`: Event type subscribed to.
- `created_at`: Subscription creation timestamp.

**Primary key:**

`(endpoint_id, event_type)`

This composite primary key prevents an endpoint from subscribing to the same event type more than once.

A subscription belongs to the account that owns its endpoint. An additional `acc_id` column is unnecessary because ownership is inherited through the endpoint relationship.

Removing a subscription prevents future matching deliveries from being created. It does not delete existing deliveries.

### 2.5 Event

Represents an event submitted by an account.

**Attributes:**

- `event_id`: Primary key.
- `acc_id`: Foreign key referencing Account.
- `event_type`: Type of event.
- `payload`: Event data stored as JSONB.
- `created_at`: Event creation timestamp.

Events are immutable after acceptance.

The event payload is stored once and shared by all associated deliveries through the event reference. This avoids duplicating the same payload for every endpoint.

### 2.6 Delivery

Represents one logical delivery of an event to one endpoint.

For example, if an event matches three endpoints, the platform creates three independent delivery records.

**Attributes:**

- `delivery_id`: Primary key.
- `acc_id`: Account reference.
- `event_id`: Event reference.
- `endpoint_id`: Endpoint reference.
- `status`: Current delivery state.
- `attempt_count`: Number of attempts made so far.
- `retry_policy`: Snapshot of the retry configuration used by this delivery.
- `next_attempt_at`: Timestamp when the next attempt becomes eligible.
- `created_at`: Creation timestamp.
- `updated_at`: Last update timestamp.

**Constraints and rules:**

- A unique constraint on `(event_id, endpoint_id)` prevents duplicate logical deliveries for the same event and endpoint.
- Composite foreign keys ensure that the referenced event and endpoint belong to the same account.
- The retry policy is copied from the endpoint when the delivery is created.
- Later changes to an endpoint's retry configuration do not modify existing deliveries.
- `attempt_count` is maintained as a denormalized counter for efficient reads. It must be updated atomically with the corresponding attempt record.

The retry policy snapshot should contain all settings required to calculate future retries, including:

- Maximum attempts.
- Backoff strategy.
- Initial delay.
- Maximum delay.
- Jitter configuration, if enabled.

The exact JSONB representation will be finalized during implementation.

### 2.7 DeliveryAttempt

Represents one actual HTTP execution for a delivery.

A delivery can have multiple attempts. Every retry creates a new attempt record rather than overwriting the previous attempt.

**Attributes:**

- `attempt_id`: Primary key.
- `delivery_id`: Foreign key referencing Delivery.
- `attempt_number`: Sequential attempt number for this delivery.
- `status`: Execution state.
- `response_status`: HTTP response status code, if received.
- `response_body`: Bounded response body for debugging.
- `error_message`: Failure information, if any.
- `duration_ms`: Duration of the HTTP execution.
- `attempted_at`: Execution start timestamp.
- `completed_at`: Nullable execution completion timestamp.

**Constraints and rules:**

- `(delivery_id, attempt_number)` must be unique.
- `duration_ms` cannot be negative.
- Response bodies must be size-limited and truncated when necessary.
- Sensitive response data should not be retained unnecessarily.
- Attempt history is retained for debugging and auditing.

### 2.8 Outbox

Stores messages that must eventually be published to the message broker.

The outbox solves the database-and-message-broker dual-write problem. The event, its deliveries, and their initial outbox records are committed in one database transaction.

**Attributes (initial proposal):**

- `outbox_id`: Primary key.
- `delivery_id`: Foreign key referencing Delivery.
- `status`: Publication state.
- `created_at`: Creation timestamp.
- `published_at`: Nullable timestamp indicating successful publication.

Additional fields for scheduling, claiming, leases, and recovery will be finalized during implementation.

Multiple outbox records may reference the same delivery because retries can require new scheduled messages. Therefore, `delivery_id` must not be unique in this table.

## 3. Relationships

- One Account can own multiple API keys.
- One Account can own multiple endpoints.
- One Account can create multiple events.
- One Endpoint can have multiple subscriptions.
- One Event can generate multiple deliveries.
- One Endpoint can receive multiple deliveries.
- One Delivery can have multiple attempts.
- One Delivery can be associated with multiple outbox records over its lifecycle.

## 4. Database Constraints

The following constraints are part of the initial schema design.

| Table | Constraint | Purpose |
|---|---|---|
| APIKey | `UNIQUE (key_hash)` | Prevent duplicate API key hashes |
| Endpoint | `UNIQUE (acc_id, endpoint_id)` | Support account-scoped composite foreign keys |
| Subscription | `PRIMARY KEY (endpoint_id, event_type)` | Prevent duplicate subscriptions |
| Event | `UNIQUE (acc_id, event_id)` | Support account-scoped composite foreign keys |
| Delivery | `UNIQUE (event_id, endpoint_id)` | Prevent duplicate logical deliveries |
| DeliveryAttempt | `UNIQUE (delivery_id, attempt_number)` | Prevent duplicate attempt numbers |

The additional unique constraints on Endpoint and Event are required because the Delivery table references them through composite foreign keys.

The Delivery table uses the following composite foreign keys:

```sql
FOREIGN KEY (acc_id, event_id)
REFERENCES events (acc_id, event_id);

FOREIGN KEY (acc_id, endpoint_id)
REFERENCES endpoints (acc_id, endpoint_id);
```

These constraints ensure that a delivery cannot associate an event and endpoint from different accounts.

Additional checks will be applied where appropriate:

- `attempt_count >= 0`
- `max_attempts > 0`
- `duration_ms >= 0`

Required fields will use `NOT NULL`. Status fields will be restricted to their supported values.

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

Initial indexes will support these query patterns:

- API key lookup by `key_hash`.
- Account resource lookup by `acc_id`.
- Endpoint subscription lookup by `endpoint_id`.
- Event history pagination by account and creation time.
- Delivery history by endpoint and creation time.
- Delivery attempt history by delivery and attempt number.
- Pending delivery scheduling by `next_attempt_at`.
- Unpublished outbox retrieval by publication state and creation time.

Indexes will be refined using actual query patterns and `EXPLAIN ANALYZE`. Partial indexes may be used for frequently queried states, such as pending deliveries and unpublished outbox records.

## 9. Data Retention and Deletion

Events, deliveries, and delivery attempts form the platform's delivery history.

Deleting an endpoint or subscription must not cascade-delete historical delivery records.

Endpoint deactivation and subscription removal affect future delivery creation. Historical records remain available for debugging and auditing.

Retention periods, archival, and eventual deletion policies will be decided separately.

## 10. Open Design Decisions

The following decisions remain open and will be resolved during implementation:

- Event type registration and validation.
- Exact retry policy JSONB representation.
- Outbox claiming, leasing, and recovery.
- Behavior of already-pending deliveries when an endpoint is disabled.
- Delivery cancellation semantics.
- Retention and archival policies.
- Dead-letter recovery workflow.
- Recovery of attempts abandoned by crashed workers.
