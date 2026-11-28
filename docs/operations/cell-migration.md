# Future customer cell migration

Customer movement between cells is a documented future runbook, not active automation. The environment-wide PostgreSQL database remains in place; the move changes compute placement and routing, not the customer database.

## Two-phase approach

1. **Prepare target:** add a shadow customer/product release in the target cell using the same approved immutable artifact and configuration. Do not route public traffic yet.
2. **Validate:** verify quota/capacity, internal mesh routes, database connectivity, observability, and customer-specific smoke tests.
3. **Cut over:** move the customer hostname from the source Cloud Run cohort to the target cell/product cohort. Ensure it exists in exactly one host list.
4. **Observe:** hold the source release during a defined rollback window and monitor errors, latency, saturation, and database connections.
5. **Rollback if needed:** restore the source cohort mapping. The public hostname does not change.
6. **Retire source:** remove the source customer-product release and baseline only after the observation/rollback window closes and no other products depend on it.

## Preconditions for future automation

- Deterministic uniqueness validation for customer placement.
- Target-cell capacity and compliance checks.
- Idempotent shadow deployment that cannot mutate shared database state unexpectedly.
- Host-rule transaction/validation preventing duplicate or missing routes.
- Audit trail, approval, rollback timer, and cleanup guard.

The initial repository should not be represented as performing these steps automatically.
The current credential-free checker rejects duplicate customer placement,
invalid cluster tuples, cells above 25 customers, and duplicate host-cohort
membership. Those are necessary preconditions, not an atomic migration
controller or proof of a successful cloud cutover.
