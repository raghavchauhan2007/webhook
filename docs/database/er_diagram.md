# Entity Relationship Diagram

This diagram represents the initial relational structure of the Webhook Delivery Platform.

```mermaid
erDiagram
    TENANT ||--o{ API_KEY : owns
    TENANT ||--o{ ENDPOINT : owns
    TENANT ||--o{ EVENT : creates

    ENDPOINT ||--o{ SUBSCRIPTION : has

    EVENT ||--o{ DELIVERY : produces
    ENDPOINT ||--o{ DELIVERY : receives

    DELIVERY ||--o{ DELIVERY_ATTEMPT : records
    DELIVERY ||--o{ OUTBOX : schedules

    TENANT {
        uuid tenant_id PK
        varchar name
        timestamptz created_at
    }

    API_KEY {
        uuid key_id PK
        uuid tenant_id FK
        varchar key_hash UK
        timestamptz created_at
        timestamptz revoked_at
    }

    ENDPOINT {
        uuid endpoint_id PK
        uuid tenant_id FK
        text url
        text description
        bytea signing_secret
        boolean is_active
        jsonb retry_policy
        timestamptz created_at
    }

    SUBSCRIPTION {
        uuid endpoint_id PK, FK
        varchar event_type PK
        timestamptz created_at
    }

    EVENT {
        uuid event_id PK
        uuid tenant_id FK
        varchar event_type
        jsonb payload
        timestamptz created_at
    }

    DELIVERY {
        uuid delivery_id PK
        uuid tenant_id FK
        uuid event_id FK
        uuid endpoint_id FK
        varchar status
        integer attempt_count
        jsonb retry_policy
        timestamptz next_attempt_at
        timestamptz created_at
        timestamptz updated_at
    }

    DELIVERY_ATTEMPT {
        uuid attempt_id PK
        uuid delivery_id FK
        integer attempt_number
        varchar status
        smallint response_status
        text response_body
        text error_message
        bigint duration_ms
        timestamptz attempted_at
        timestamptz completed_at
    }

    OUTBOX {
        uuid outbox_id PK
        uuid delivery_id FK
        varchar status
        timestamptz available_at
        integer publish_attempts
        text locked_by
        timestamptz locked_until
        text last_error
        timestamptz created_at
        timestamptz published_at
    }
```

## Important Relationship Notes

- A Tenant owns its API keys, endpoints, and events.
- An Endpoint's subscriptions determine which event types it receives.
- A Subscription belongs to the tenant that owns its Endpoint.
- One Event can generate multiple Deliveries.
- Each Delivery belongs to one Event and one Endpoint.
- The Delivery table uses composite foreign keys to ensure that its Event and Endpoint belong to the same Tenant.
- A Delivery can have multiple DeliveryAttempts.
- A Delivery can have multiple Outbox records over its lifecycle, particularly when retries require new scheduled messages.
- The retry policy is snapshotted into a Delivery when that Delivery is created.
