# Database Schema Design

## 1. Overview

The Webhook Delivery Platform requires a relational database
to manage accounts, endpoints, events, subscriptions,
deliveries and delivery attempts.

PostgreSQL is the primary source of truth for the platform.

The database is responsible for:

- Storing accounts and authentication credentials.
- Managing webhook endpoints and subscriptions.
- Persisting incoming events.
- Tracking logical deliveries.
- Recording individual delivery attempts.
- Maintaining reliable queue publication through an outbox.

## 2. Entities

### 2.1 Account

Represents a customer or application using the platform.

Attributes:

- acc_id: Primary key.
- name: Account name.
- created_at: Creation timestamp.

An account owns its API keys, endpoints and events.

### 2.2 APIKey

Stores authentication credentials for an account.

Attributes:

- key_id: Primary key.
- acc_id: Foreign key referencing Account.
- key_hash: Hash of the API key.
- created_at: Creation timestamp.
- revoked_at: Nullable revocation timestamp.

Raw API keys must never be stored in the database.

Each API key can be revoked independently.

### 2.3 Endpoint

Represents a consumer URL that receives webhook events.

Attributes:

- endpoint_id: Primary key.
- acc_id: Foreign key referencing Account.
- url: Destination URL.
- description: Optional description.
- signing_secret: Encrypted signing secret.
- is_active: Endpoint activation state.
- max_attempts: Maximum delivery attempts.
- retry_policy: Retry configuration.
- created_at: Creation timestamp.

Each endpoint has an independent signing secret.

Disabling an endpoint prevents new deliveries from being
created for it. Existing delivery records are retained.

### 2.4 Subscription

Defines which event types an endpoint wants to receive.

Attributes:

- endpoint_id: Foreign key referencing Endpoint.
- event_type: Subscribed event type.
- created_at: Creation timestamp.

Composite primary key:

(endpoint_id, event_type)

An endpoint cannot subscribe to the same event type twice.

Subscriptions are scoped to the owning account.

Removing a subscription does not delete existing deliveries.

### 2.5 Event

Represents an event submitted by an account.

Attributes:

- event_id: Primary key.
- acc_id: Foreign key referencing Account.
- event_type: Event type.
- payload: JSONB event payload.
- created_at: Creation timestamp.

Events are immutable after acceptance.

Payloads are stored once and shared by all associated
deliveries through the event reference.

### 2.6 Delivery

Represents one logical delivery of an event to an endpoint.

Attributes:

- delivery_id: Primary key.
- acc_id: Account reference.
- event_id: Event reference.
- endpoint_id: Endpoint reference.
- status: Current delivery state.
- attempt_count: Number of attempts made.
- max_attempts: Snapshot of retry limit.
- next_attempt_at: Next scheduled execution.
- created_at: Creation timestamp.
- updated_at: Last update timestamp.

A unique constraint on (event_id, endpoint_id)
prevents duplicate logical deliveries.

Composite foreign keys ensure the event and endpoint
belong to the same account.

The retry configuration is snapshotted when the
delivery is created.

### 2.7 DeliveryAttempt

Represents one actual HTTP execution.

Attributes:

- attempt_id: Primary key.
- delivery_id: Foreign key referencing Delivery.
- attempt_number: Sequential attempt number.
- status: Execution state.
- response_status: HTTP response status.
- response_body: Bounded response body.
- error_message: Failure information.
- duration_ms: Request duration.
- attempted_at: Execution start timestamp.
- completed_at: Execution completion timestamp.

Every retry creates a new attempt record.

Attempt history is retained for debugging and auditing.

### 2.8 Outbox

Stores messages that must eventually be published
to the message broker.

Attributes (initial proposal):

- outbox_id: Primary key.
- delivery_id: Delivery reference.
- status: Publication state.
- created_at: Creation timestamp.
- published_at: Nullable publication timestamp.

Additional fields for scheduling, claiming and recovery
will be finalized during implementation.

Multiple outbox records may reference the same delivery
because retries can require new scheduled messages.

## 3. Business Rules

1. An account can own multiple API keys.
2. API keys can be revoked independently.
3. An account can own multiple endpoints.
4. Each endpoint has an independent signing secret.
5. An endpoint can subscribe to multiple event types.
6. An event can match multiple endpoints.
7. Each event-endpoint pair has at most one logical delivery.
8. A delivery can have multiple attempts.
9. Events and historical delivery records are retained.
10. An endpoint cannot receive new deliveries while inactive.
11. An event can only be delivered to endpoints owned
    by the same account.
12. Event payloads are immutable after acceptance.

## 4. Delivery States

Initial proposed states:

- pending
- processing
- succeeded
- failed
- dead_lettered
- cancelled

The exact distinction between failed and dead_lettered
will be finalized during lifecycle implementation.

## 5. Attempt States

Initial proposed states:

- started
- succeeded
- failed

An attempt left in started state after a worker crash
requires recovery handling.

## 6. Transactional Requirements

Event acceptance must atomically persist:

- The event.
- All matching deliveries.
- Their corresponding outbox records.

Queue publication happens asynchronously after commit.

Workers must tolerate duplicate queue messages.

HTTP requests must not execute inside long-lived
database transactions.

## 7. Indexing Strategy

Initial indexes will support:

- API key lookup.
- Account resource lookup.
- Event history pagination.
- Endpoint delivery history.
- Delivery attempt history.
- Pending delivery scheduling.
- Unpublished outbox retrieval.

Indexes will be refined using actual query patterns
and EXPLAIN ANALYZE.

## 8. Open Design Decisions

- Event type registration and validation.
- Exact retry policy representation.
- Outbox claiming and lease recovery.
- Pending delivery behavior when an endpoint is disabled.
- Retention and archival policies.
- Dead-letter recovery workflow.
