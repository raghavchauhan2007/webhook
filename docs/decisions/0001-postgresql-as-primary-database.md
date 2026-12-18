# ADR 0001: PostgreSQL as Primary Database

## Status

Accepted

## Context

The platform needs persistent storage for accounts,
API keys, endpoints, subscriptions, events, deliveries
and delivery attempts.

The data has clear relationships and requires strong
referential integrity.

The platform also needs transactions to ensure that
event acceptance and delivery scheduling remain consistent.

## Decision

Use PostgreSQL as the primary relational database.

Use JSONB for event payloads while keeping the surrounding
application data relational.

Initially, interact with PostgreSQL using raw SQL
through the Node.js pg driver.

An ORM will not be introduced during initial development.

## Alternatives Considered

### MongoDB

Provides flexible document storage but does not offer
an advantage significant enough to justify using it
for our strongly relational data model.

### SQLite

Useful for embedded applications and lightweight projects,
but PostgreSQL better matches our intended deployment
and concurrency requirements.

## Consequences

- Strong relational integrity.
- Transaction support.
- JSONB support for event payloads.
- Experience writing and optimizing SQL.
- Requires database administration and migration management.
