CREATE TABLE subscriptions (
  endpoint_id UUID NOT NULL,
  event_type VARCHAR(255) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT pk_subscriptions
    PRIMARY KEY (endpoint_id, event_type),

  CONSTRAINT fk_subscriptions_endpoint
    FOREIGN KEY (endpoint_id)
    REFERENCES endpoints(endpoint_id)
    ON DELETE RESTRICT
);
