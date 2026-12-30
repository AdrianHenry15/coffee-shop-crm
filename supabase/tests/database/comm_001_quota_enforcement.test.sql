BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(16);

INSERT INTO public.organizations (id, name, slug)
VALUES (
    '00000000-0000-4000-8000-000000009301',
    'Commercial Quota Regression',
    'comm-quota-regression'
);

INSERT INTO public.customers (id, organization_id, name)
VALUES (
    '00000000-0000-4000-8000-000000009302',
    '00000000-0000-4000-8000-000000009301',
    'Quota Test Customer'
);

-- Previous-month usage must not affect current capacity.

INSERT INTO private.subscription_monthly_usage (
    organization_id, resource, period_start, used
)
SELECT
    '00000000-0000-4000-8000-000000009301',
    resource,
    (private.subscription_usage_month() - interval '1 month')::date,
    1000
FROM unnest(ARRAY['estimates', 'jobs']) AS resource;

-- Estimate enforcement.

INSERT INTO public.estimates (organization_id, customer_id)
SELECT
    '00000000-0000-4000-8000-000000009301',
    '00000000-0000-4000-8000-000000009302'
FROM generate_series(1, 5);

SELECT is(
    (SELECT used FROM private.subscription_monthly_usage
     WHERE organization_id = '00000000-0000-4000-8000-000000009301'
       AND resource = 'estimates'
       AND period_start = private.subscription_usage_month()),
    5::bigint,
    'Current month estimates are counted independently'
);

SELECT throws_ok(
    $$
    INSERT INTO public.estimates (organization_id, customer_id)
    VALUES (
        '00000000-0000-4000-8000-000000009301',
        '00000000-0000-4000-8000-000000009302'
    )
    $$,
    'P0001',
    'Subscription limit reached for estimates',
    'Sixth monthly estimate is rejected'
);

SELECT lives_ok(
    $$
    INSERT INTO public.estimates (id, organization_id, customer_id)
    SELECT id, organization_id, customer_id
    FROM public.estimates
    WHERE organization_id = '00000000-0000-4000-8000-000000009301'
    LIMIT 1
    ON CONFLICT (id) DO NOTHING
    $$,
    'Duplicate estimate does not consume capacity'
);

SELECT is(
    (SELECT used FROM private.subscription_monthly_usage
     WHERE organization_id = '00000000-0000-4000-8000-000000009301'
       AND resource = 'estimates'
       AND period_start = private.subscription_usage_month()),
    5::bigint,
    'Duplicate estimate leaves usage unchanged'
);

DELETE FROM public.estimates
WHERE organization_id = '00000000-0000-4000-8000-000000009301';

SELECT is(
    (SELECT used FROM private.subscription_monthly_usage
     WHERE organization_id = '00000000-0000-4000-8000-000000009301'
       AND resource = 'estimates'
       AND period_start = private.subscription_usage_month()),
    5::bigint,
    'Deleting estimates does not restore capacity'
);

SELECT throws_ok(
    $$
    INSERT INTO public.estimates (organization_id, customer_id)
    VALUES (
        '00000000-0000-4000-8000-000000009301',
        '00000000-0000-4000-8000-000000009302'
    )
    $$,
    'P0001',
    'Subscription limit reached for estimates',
    'Estimate quota remains enforced after deletion'
);

-- Job enforcement.

INSERT INTO public.jobs (organization_id, customer_id, title)
SELECT
    '00000000-0000-4000-8000-000000009301',
    '00000000-0000-4000-8000-000000009302',
    'Quota Job ' || n
FROM generate_series(1, 10) AS n;

SELECT is(
    (SELECT used FROM private.subscription_monthly_usage
     WHERE organization_id = '00000000-0000-4000-8000-000000009301'
       AND resource = 'jobs'
       AND period_start = private.subscription_usage_month()),
    10::bigint,
    'Current month jobs are counted independently'
);

SELECT throws_ok(
    $$
    INSERT INTO public.jobs (organization_id, customer_id, title)
    VALUES (
        '00000000-0000-4000-8000-000000009301',
        '00000000-0000-4000-8000-000000009302',
        'Excess Job'
    )
    $$,
    'P0001',
    'Subscription limit reached for jobs',
    'Eleventh monthly job is rejected'
);

SELECT lives_ok(
    $$
    INSERT INTO public.jobs (id, organization_id, customer_id, title)
    SELECT id, organization_id, customer_id, title
    FROM public.jobs
    WHERE organization_id = '00000000-0000-4000-8000-000000009301'
    LIMIT 1
    ON CONFLICT (id) DO NOTHING
    $$,
    'Duplicate job does not consume capacity'
);

SELECT is(
    (SELECT used FROM private.subscription_monthly_usage
     WHERE organization_id = '00000000-0000-4000-8000-000000009301'
       AND resource = 'jobs'
       AND period_start = private.subscription_usage_month()),
    10::bigint,
    'Duplicate job leaves usage unchanged'
);

DELETE FROM public.jobs
WHERE organization_id = '00000000-0000-4000-8000-000000009301';

SELECT is(
    (SELECT used FROM private.subscription_monthly_usage
     WHERE organization_id = '00000000-0000-4000-8000-000000009301'
       AND resource = 'jobs'
       AND period_start = private.subscription_usage_month()),
    10::bigint,
    'Deleting jobs does not restore capacity'
);

SELECT throws_ok(
    $$
    INSERT INTO public.jobs (organization_id, customer_id, title)
    VALUES (
        '00000000-0000-4000-8000-000000009301',
        '00000000-0000-4000-8000-000000009302',
        'Excess Job After Deletion'
    )
    $$,
    'P0001',
    'Subscription limit reached for jobs',
    'Job quota remains enforced after deletion'
);

-- Active lead enforcement.

INSERT INTO public.leads (organization_id, name)
SELECT
    '00000000-0000-4000-8000-000000009301',
    'Quota Lead ' || n
FROM generate_series(1, 25) AS n;

SELECT throws_ok(
    $$
    INSERT INTO public.leads (organization_id, name)
    VALUES (
        '00000000-0000-4000-8000-000000009301',
        'Excess Lead'
    )
    $$,
    'P0001',
    'Subscription limit reached for leads',
    'Twenty-sixth active lead is rejected'
);

UPDATE public.leads
SET status = 'lost'
WHERE organization_id = '00000000-0000-4000-8000-000000009301'
  AND name = 'Quota Lead 1';

SELECT lives_ok(
    $$
    INSERT INTO public.leads (organization_id, name)
    VALUES (
        '00000000-0000-4000-8000-000000009301',
        'Replacement Lead'
    )
    $$,
    'Marking a lead lost releases active capacity'
);

SELECT throws_ok(
    $$
    UPDATE public.leads
    SET status = 'new'
    WHERE organization_id = '00000000-0000-4000-8000-000000009301'
      AND name = 'Quota Lead 1'
    $$,
    'P0001',
    'Subscription limit reached for leads',
    'Reactivation at capacity is rejected'
);

UPDATE public.leads
SET status = 'lost'
WHERE organization_id = '00000000-0000-4000-8000-000000009301'
  AND name = 'Replacement Lead';

SELECT lives_ok(
    $$
    UPDATE public.leads
    SET status = 'new'
    WHERE organization_id = '00000000-0000-4000-8000-000000009301'
      AND name = 'Quota Lead 1'
    $$,
    'Reactivation succeeds when capacity is available'
);

SELECT * FROM finish();

ROLLBACK;