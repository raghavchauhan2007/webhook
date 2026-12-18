CREATE TABLE deliveries (
  delivery_id UUID PRIMARY KEY DEFAULT uuidv7(),
  tenant_id UUID NOT NULL,
  event_id UUID NOT NULL,
  endpoint_id UUID NOT NULL,
  status VARCHAR(30) NOT NULL DEFAULT 'pending',
  attempt_count INTEGER NOT NULL DEFAULT 0,
  retry_policy JSONB NOT NULL,
  next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

  CONSTRAINT uq_deliveries_event_endpoint
    UNIQUE (event_id, endpoint_id),

  CONSTRAINT chk_deliveries_status
    CHECK (status IN (
      'pending',
      'processing',
      'succeeded',
      'failed',
      'dead_lettered',
      'cancelled'
  )),

  CONSTRAINT chk_deliveries_attempt_count
    CHECK (attempt_count >= 0),

  CONSTRAINT fk_deliveries_event
    FOREIGN KEY (tenant_id, event_id)
    REFERENCES events(tenant_id, event_id)
    ON DELETE RESTRICT,

  CONSTRAINT fk_deliveries_endpoint
    FOREIGN KEY (tenant_id, endpoint_id)
    REFERENCES endpoints(tenant_id, endpoint_id)
    ON DELETE RESTRICT
);
