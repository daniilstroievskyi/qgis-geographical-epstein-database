-- name: financial_currency_merchant_btree
-- Q4_FILTER: composite B-tree for the USD/canonical merchant equality filters.
CREATE INDEX IF NOT EXISTS financial_currency_merchant_btree
ON "z1".financial_transactions USING btree (currency, search_value);
