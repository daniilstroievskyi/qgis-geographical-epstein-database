-- P1 baseline and changed query: same complete USD/FedEx aggregate on Z1.
-- The runner sets z1.currency='USD' and z1.merchant='fedex' for both variants.
-- The only difference between variants is whether the existing composite
-- B-tree z1.financial_currency_merchant_btree is present.
WITH parameters AS (
    SELECT COALESCE(NULLIF(current_setting('z1.currency', true), ''), 'USD') AS currency,
           COALESCE(NULLIF(current_setting('z1.merchant', true), ''), 'fedex') AS merchant
)
SELECT t.currency, t.search_value AS merchant_search_value,
       count(*) AS transaction_records,
       count(*) FILTER (WHERE t.amount_state = 'valid') AS valid_amount_records,
       count(*) FILTER (WHERE t.amount_state = 'missing') AS missing_amount_records,
       count(*) FILTER (WHERE t.amount_state = 'invalid') AS invalid_amount_records,
       count(*) FILTER (WHERE t.amount_state = 'valid' AND t.amount < 0) AS negative_amount_records,
       count(*) FILTER (WHERE t.amount_state = 'valid' AND t.amount = 0) AS zero_amount_records,
       count(*) FILTER (WHERE t.amount_state = 'valid' AND t.amount > 0) AS positive_amount_records,
       sum(t.amount) FILTER (WHERE t.amount_state = 'valid' AND t.currency IS NOT NULL) AS amount_sum
FROM "z1".financial_transactions t
CROSS JOIN parameters p
WHERE t.currency = p.currency
  AND t.search_value = p.merchant
GROUP BY t.currency, t.search_value
ORDER BY t.currency NULLS FIRST, t.search_value NULLS FIRST;
