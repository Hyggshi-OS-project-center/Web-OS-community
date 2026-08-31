-- ============================================================
-- WebCoin System — Supabase SQL Setup
-- Run this in your Supabase SQL Editor (Dashboard → SQL Editor)
-- ============================================================

-- 1. WALLET TABLE
CREATE TABLE IF NOT EXISTS user_coins (
  user_id   TEXT PRIMARY KEY,
  balance   INT  NOT NULL DEFAULT 0 CHECK (balance >= 0),
  total_earned INT NOT NULL DEFAULT 0
);

-- 2. TRANSACTION LOG
CREATE TABLE IF NOT EXISTS coin_transactions (
  id         BIGSERIAL PRIMARY KEY,
  user_id    TEXT        NOT NULL,
  amount     INT         NOT NULL,    -- positive = earn, negative = spend
  reason     TEXT        NOT NULL,
  metadata   JSONB       DEFAULT '{}',
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS coin_tx_user_idx ON coin_transactions (user_id, created_at DESC);

-- 3. DAILY LOGIN TRACKER (prevents double-claiming)
CREATE TABLE IF NOT EXISTS daily_logins (
  user_id    TEXT NOT NULL,
  login_date DATE NOT NULL DEFAULT CURRENT_DATE,
  PRIMARY KEY (user_id, login_date)
);

-- ============================================================
-- RPC: get_user_coins(p_user_id)
-- Returns { balance, total_earned }
-- ============================================================
CREATE OR REPLACE FUNCTION get_user_coins(p_user_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  v_balance      INT := 0;
  v_total_earned INT := 0;
BEGIN
  SELECT balance, total_earned
    INTO v_balance, v_total_earned
    FROM user_coins
   WHERE user_id = p_user_id;

  RETURN jsonb_build_object(
    'balance',      COALESCE(v_balance, 0),
    'total_earned', COALESCE(v_total_earned, 0)
  );
END;
$$;

-- ============================================================
-- RPC: earn_coins(p_user_id, p_amount, p_reason, p_metadata)
-- Returns { success, balance, total_earned }
-- ============================================================
CREATE OR REPLACE FUNCTION earn_coins(
  p_user_id  TEXT,
  p_amount   INT,
  p_reason   TEXT,
  p_metadata JSONB DEFAULT '{}'
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  v_balance      INT;
  v_total_earned INT;
BEGIN
  IF p_amount <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Amount must be positive');
  END IF;

  INSERT INTO user_coins (user_id, balance, total_earned)
       VALUES (p_user_id, p_amount, p_amount)
  ON CONFLICT (user_id)
  DO UPDATE SET
    balance      = user_coins.balance + p_amount,
    total_earned = user_coins.total_earned + p_amount
  RETURNING balance, total_earned
       INTO v_balance, v_total_earned;

  INSERT INTO coin_transactions (user_id, amount, reason, metadata)
       VALUES (p_user_id, p_amount, p_reason, p_metadata);

  RETURN jsonb_build_object(
    'success',      true,
    'balance',      v_balance,
    'total_earned', v_total_earned
  );
END;
$$;

-- ============================================================
-- RPC: spend_coins(p_user_id, p_amount, p_reason, p_metadata)
-- Returns { success, balance } or { success: false, balance }
-- ============================================================
CREATE OR REPLACE FUNCTION spend_coins(
  p_user_id  TEXT,
  p_amount   INT,
  p_reason   TEXT,
  p_metadata JSONB DEFAULT '{}'
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  v_current INT := 0;
  v_balance INT;
BEGIN
  IF p_amount <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Amount must be positive');
  END IF;

  SELECT balance INTO v_current
    FROM user_coins
   WHERE user_id = p_user_id;

  v_current := COALESCE(v_current, 0);

  IF v_current < p_amount THEN
    RETURN jsonb_build_object(
      'success', false,
      'balance', v_current,
      'error',   'Insufficient coins'
    );
  END IF;

  UPDATE user_coins
     SET balance = balance - p_amount
   WHERE user_id = p_user_id
  RETURNING balance INTO v_balance;

  INSERT INTO coin_transactions (user_id, amount, reason, metadata)
       VALUES (p_user_id, -p_amount, p_reason, p_metadata);

  RETURN jsonb_build_object('success', true, 'balance', v_balance);
END;
$$;

-- ============================================================
-- RPC: claim_daily_login(p_user_id)
-- Returns { success, balance, already_claimed }
-- ============================================================
CREATE OR REPLACE FUNCTION claim_daily_login(p_user_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  v_inserted BOOLEAN;
  v_balance  INT;
  v_earned   INT;
BEGIN
  INSERT INTO daily_logins (user_id, login_date)
       VALUES (p_user_id, CURRENT_DATE)
  ON CONFLICT DO NOTHING;

  GET DIAGNOSTICS v_inserted = ROW_COUNT;

  -- v_inserted is 1 if new row, 0 if already existed
  IF v_inserted = 0 THEN
    SELECT balance INTO v_balance FROM user_coins WHERE user_id = p_user_id;
    RETURN jsonb_build_object(
      'success',        false,
      'already_claimed', true,
      'balance',        COALESCE(v_balance, 0)
    );
  END IF;

  -- Award coins
  INSERT INTO user_coins (user_id, balance, total_earned)
       VALUES (p_user_id, 2, 2)
  ON CONFLICT (user_id)
  DO UPDATE SET
    balance      = user_coins.balance + 2,
    total_earned = user_coins.total_earned + 2
  RETURNING balance, total_earned INTO v_balance, v_earned;

  INSERT INTO coin_transactions (user_id, amount, reason)
       VALUES (p_user_id, 2, 'daily_login');

  RETURN jsonb_build_object('success', true, 'balance', v_balance);
END;
$$;

-- ============================================================
-- RPC: get_leaderboard(p_limit)
-- Returns array of { rank, username, balance }
-- ============================================================
CREATE OR REPLACE FUNCTION get_leaderboard(p_limit INT DEFAULT 10)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  v_rows JSONB;
BEGIN
  SELECT jsonb_agg(
    jsonb_build_object(
      'rank',     row_number() OVER (ORDER BY uc.balance DESC),
      'username', u.username,
      'balance',  uc.balance
    ) ORDER BY uc.balance DESC
  )
  INTO v_rows
  FROM user_coins uc
  JOIN users u ON u.id = uc.user_id  -- adjust "users" to your actual table name
  LIMIT p_limit;

  RETURN COALESCE(v_rows, '[]'::JSONB);
END;
$$;

-- NOTE: The JOIN above assumes your custom users table is named "users"
-- and has columns id (TEXT) and username (TEXT).
-- Update the table/column names if yours differ.

-- ============================================================
-- RPC: unlock_badge(p_user_id, p_badge)
-- Stores badge in users table (add badges JSONB column if needed)
-- ============================================================

-- First, ensure the users table has a badges column:
-- ALTER TABLE users ADD COLUMN IF NOT EXISTS badges JSONB DEFAULT '[]';

CREATE OR REPLACE FUNCTION unlock_badge(p_user_id TEXT, p_badge TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
  UPDATE users
     SET badges = COALESCE(badges, '[]'::JSONB) || to_jsonb(p_badge)
   WHERE id = p_user_id
     AND NOT (COALESCE(badges, '[]'::JSONB) @> to_jsonb(p_badge));

  RETURN jsonb_build_object('success', true, 'badge', p_badge);
END;
$$;

-- ============================================================
-- Row-Level Security (recommended)
-- ============================================================
ALTER TABLE user_coins       ENABLE ROW LEVEL SECURITY;
ALTER TABLE coin_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE daily_logins      ENABLE ROW LEVEL SECURITY;

-- All reads/writes go through SECURITY DEFINER RPCs, so
-- deny direct table access from the anon/authenticated roles:
CREATE POLICY "no_direct_access" ON user_coins        FOR ALL USING (false);
CREATE POLICY "no_direct_access" ON coin_transactions FOR ALL USING (false);
CREATE POLICY "no_direct_access" ON daily_logins      FOR ALL USING (false);