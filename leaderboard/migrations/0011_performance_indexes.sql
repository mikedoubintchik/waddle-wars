-- Covering indexes for top-N leaderboard scans (eliminates full-partition scan + temp B-tree).
CREATE INDEX IF NOT EXISTS idx_scores_board_desc
  ON scores (mode, course, value DESC, created_at ASC, user_id ASC, name);
CREATE INDEX IF NOT EXISTS idx_scores_board_asc
  ON scores (mode, course, value ASC, created_at ASC, user_id ASC, name);

-- Native auth expiry/revocation and subject retirement lookup indexes.
CREATE INDEX IF NOT EXISTS idx_native_auth_req_expires
  ON commerce_native_auth_requests (expires_at);
CREATE INDEX IF NOT EXISTS idx_native_auth_req_user
  ON commerce_native_auth_requests (user_id);
CREATE INDEX IF NOT EXISTS idx_native_auth_sess_active
  ON commerce_native_auth_sessions (revoked, expires_at);
CREATE INDEX IF NOT EXISTS idx_native_auth_sess_user
  ON commerce_native_auth_sessions (user_id);

-- Partial index for pending Clerk account deletion retries.
CREATE INDEX IF NOT EXISTS idx_retirements_pending
  ON account_retirements (retired_at, user_id)
  WHERE clerk_deleted_at IS NULL;
