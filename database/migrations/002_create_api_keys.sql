CREATE TABLE api_keys (
  key_id UUID PRIMARY KEY DEFAULT uuidv7(),
  tenant_id UUID NOT NULL,
  key_hash VARCHAR(64) NOT NULL UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  revoked_at TIMESTAMPTZ,

  CONSTRAINT fk_api_keys_tenant
    FOREIGN KEY(tenant_id)
    REFERENCES tenants(tenant_id)
    ON DELETE RESTRICT
);
