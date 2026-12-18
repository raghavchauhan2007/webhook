# Entity Relationship Diagram

This diagram represents the initial relational structure
of the Webhook Delivery Platform.

```mermaid
erDiagram
    ACCOUNT ||--o{ API_KEY : owns
    ACCOUNT ||--o{ ENDPOINT : owns
    ACCOUNT ||--o{ EVENT : creates

    ENDPOINT ||--o{ SUBSCRIPTION : has

    EVENT ||--o{ DELIVERY : produces
    ENDPOINT ||--o{ DELIVERY : receives

    DELIVERY ||--o{ DELIVERY_ATTEMPT : records
    DELIVERY ||--o{ OUTBOX : schedules

    ACCOUNT {
        bigint acc_id PK
        varchar name
        timestamptz created_at
    }

    API_KEY {
        bigint key_id PK
        bigint acc_id FK
        text key_hash
        timestamptz created_at
        timestamptz revoked_at
    }

    ENDPOINT {
        bigint endpoint_id PK
        bigint acc_id FK
        text url
        text signing_secret
        boolean is_active
        integer max_attempts
        jsonb retry_policy
        timestamptz created_at
    }

    SUBSCRIPTION {
        bigint endpoint_id PK, FK
        text event_type PK
        timestamptz created_at
    }

    EVENT {
        bigint event_id PK
        bigint acc_id FK
        text event_type
        jsonb payload
        timestamptz created_at
    }

    DELIVERY {
        bigint delivery_id PK
        bigint acc_id FK
        bigint event_id FK
        bigint endpoint_id FK
        text status
        integer attempt_count
        integer max_attempts
        timestamptz next_attempt_at
        timestamptz created_at
    }

    DELIVERY_ATTEMPT {
        bigint attempt_id PK
        bigint delivery_id FK
        integer attempt_number
        text status
        integer response_status
        text response_body
        text error_message
        integer duration_ms
        timestamptz attempted_at
    }

    OUTBOX {
        bigint outbox_id PK
        bigint delivery_id FK
        text status
        timestamptz created_at
        timestamptz published_at
    }
```

## Important Relationship Notes

- Account owns API keys, endpoints and events.
- Endpoint subscriptions determine event routing.
- One event can generate multiple deliveries.
- Each delivery belongs to one event and one endpoint.
- A delivery can have multiple attempts.
- Outbox records schedule asynchronous work.

The Delivery table enforces account-level ownership
through composite foreign keys.
