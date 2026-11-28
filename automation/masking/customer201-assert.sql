DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM customer_profile WHERE email NOT LIKE 'masked+%@example.invalid') THEN
    RAISE EXCEPTION 'masking verification failed';
  END IF;
END $$;
