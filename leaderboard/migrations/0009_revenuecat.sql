-- Independent provider snapshots: never rebuild or overwrite earned/native rows.
CREATE TABLE commerce_revenuecat_snapshots (
  user_id TEXT NOT NULL,
  mode TEXT NOT NULL CHECK (mode IN ('test', 'live')),
  config_hash TEXT NOT NULL,
  request_seq INTEGER NOT NULL DEFAULT 0,
  accepted_at INTEGER NOT NULL DEFAULT 0,
  snapshot_hash TEXT NOT NULL DEFAULT '',
  product_ids_json TEXT NOT NULL DEFAULT '[]' CHECK (json_valid(product_ids_json)),
  PRIMARY KEY (user_id, mode)
);

-- Retain hashed transaction ownership even after entitlement revocation.
CREATE TABLE commerce_revenuecat_transactions (
  transaction_hash TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  product_id TEXT NOT NULL,
  mode TEXT NOT NULL CHECK (mode IN ('test', 'live'))
);

CREATE TRIGGER retired_revenuecat_snapshots_insert BEFORE INSERT ON commerce_revenuecat_snapshots
WHEN EXISTS(SELECT 1 FROM account_retirements WHERE user_id = NEW.user_id)
BEGIN SELECT RAISE(ABORT, 'account_retired'); END;
CREATE TRIGGER retired_revenuecat_snapshots_update BEFORE UPDATE ON commerce_revenuecat_snapshots
WHEN EXISTS(SELECT 1 FROM account_retirements WHERE user_id IN (OLD.user_id, NEW.user_id))
BEGIN SELECT RAISE(ABORT, 'account_retired'); END;
CREATE TRIGGER retired_revenuecat_transactions_insert BEFORE INSERT ON commerce_revenuecat_transactions
WHEN EXISTS(SELECT 1 FROM account_retirements WHERE user_id = NEW.user_id)
BEGIN SELECT RAISE(ABORT, 'account_retired'); END;
CREATE TRIGGER retired_revenuecat_transactions_update BEFORE UPDATE ON commerce_revenuecat_transactions
WHEN EXISTS(SELECT 1 FROM account_retirements WHERE user_id IN (OLD.user_id, NEW.user_id))
BEGIN SELECT RAISE(ABORT, 'account_retired'); END;
CREATE TRIGGER revenuecat_transaction_owner BEFORE INSERT ON commerce_revenuecat_transactions
WHEN EXISTS(SELECT 1 FROM commerce_revenuecat_transactions WHERE transaction_hash = NEW.transaction_hash
  AND (user_id <> NEW.user_id OR product_id <> NEW.product_id OR mode <> NEW.mode))
BEGIN SELECT RAISE(ABORT, 'revenuecat_transaction_conflict'); END;
