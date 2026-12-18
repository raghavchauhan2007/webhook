CREATE TABLE outbox (
  outbox_id UUID PRIMARY KEY DEFAULT uuidv7(),
  delivery_id UUID NOT NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'pending',
  available_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  publish_attempts INTEGER NOT NULL DEFAULT 0,
  locked_by TEXT,
  locked_until TIMESTAMPTZ,
  last_error TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  published_at TIMESTAMPTZ,

  CONSTRAINT chk_outbox_status
    CHECK (status IN ('pending', 'processing', 'published')),

  CONSTRAINT chk_outbox_publish_attempts
    CHECK (publish_attempts >= 0),

  CONSTRAINT chk_outbox_lease
    CHECK (
      (status = 'processing' AND locked_by IS NOT NULL AND locked_until IS NOT NULL)
    OR
      (status <> 'processing' AND locked_by IS NULL AND locked_until IS NULL)
    ),

  CONSTRAINT chk_outbox_published_at
    CHECK (
      (status = 'published' AND published_at IS NOT NULL)
    OR
      (status <> 'published' AND published_at IS NULL)
  ),

  CONSTRAINT fk_outbox_delivery
    FOREIGN KEY (delivery_id)
    REFERENCES deliveries(delivery_id)
    ON DELETE RESTRICT
);
