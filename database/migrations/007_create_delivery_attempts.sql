CREATE TABLE delivery_attempts (
  attempt_id UUID PRIMARY KEY DEFAULT uuidv7(),
  delivery_id UUID NOT NULL,
  attempt_number INTEGER NOT NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'started',
  response_status SMALLINT,
  response_body TEXT,
  error_message TEXT,
  duration_ms BIGINT,
  attempted_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  completed_at TIMESTAMPTZ,

  CONSTRAINT uq_delivery_attempt_number
    UNIQUE (delivery_id, attempt_number),

  CONSTRAINT chk_attempt_number
    CHECK (attempt_number > 0),

  CONSTRAINT chk_attempt_status
    CHECK (status IN ('started', 'succeeded', 'failed')),

  CONSTRAINT chk_response_status
    CHECK (
      response_status IS NULL
      OR response_status BETWEEN 100 AND 599
  ),

  CONSTRAINT chk_duration
    CHECK (duration_ms IS NULL OR duration_ms >= 0),

  CONSTRAINT fk_attempts_delivery
    FOREIGN KEY (delivery_id)
    REFERENCES deliveries(delivery_id)
    ON DELETE RESTRICT
);
