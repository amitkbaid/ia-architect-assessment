-- Synthetic example. Replace with the customer-approved, reviewed masking rules.
UPDATE customer_profile SET email = concat('masked+', id, '@example.invalid');
