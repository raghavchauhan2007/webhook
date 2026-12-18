CREATE TABLE endpoints (
  endpoint_id UUID PRIMARY KEY DEFAULT uuidv7(),
  tenant_id UUID NOT NULL,
  url TEXT NOT NULL,
  description TEXT,
  signing_secret BYTEA NOT NULL,
  is_active BOOLEAN DEFAULT TRUE,

  retry_policy JSONB NOT NULL DEFAULT '{
    "max_attempts": 5,
    "initial_delay_seconds": 10,
    "max_delay_seconds": 3600,
    "backoff_multiplier": 2
  }'::jsonb,

  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

  CONSTRAINT uq_endpoints_tenant_endpoint
    UNIQUE (tenant_id, endpoint_id),

  CONSTRAINT fk_endpoints_tenants
    FOREIGN KEY (tenant_id)
    REFERENCES tenants(tenant_id)
    ON DELETE RESTRICT
);
