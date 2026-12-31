-- Upgrades an existing database to match schema.sql. Run once in the Supabase
-- SQL editor, BEFORE deploying the new backend.
--
-- The UNIQUE constraint fails if duplicate orders already exist. Check first:
--   SELECT stripe_session_id, COUNT(*) FROM orders
--   GROUP BY stripe_session_id HAVING COUNT(*) > 1;

BEGIN;

ALTER TABLE orders
    ADD CONSTRAINT orders_stripe_session_id_key UNIQUE (stripe_session_id);

-- Carts awaiting payment. Stripe metadata only holds this row's ID.
CREATE TABLE pending_checkouts (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    table_id    UUID REFERENCES tables(id) ON DELETE SET NULL,
    cart        JSONB NOT NULL,     -- server-priced snapshot
    created_at  TIMESTAMPTZ DEFAULT NOW()
);

-- ── Access control ──────────────────────────────────────────────────────────
-- Two layers, and both are needed:
--   1. GRANT       — may this role touch the table at all?
--   2. RLS policy  — which rows may it see? Policies are ignored unless row
--                    level security is ENABLED on the table.
--
-- Roles: anon = a customer (not logged in), authenticated = a logged-in user,
-- service_role = the backend (bypasses RLS, but still needs GRANTs).

ALTER TABLE menu_items        ENABLE ROW LEVEL SECURITY;
ALTER TABLE tables            ENABLE ROW LEVEL SECURITY;
ALTER TABLE orders            ENABLE ROW LEVEL SECURITY;
ALTER TABLE order_items       ENABLE ROW LEVEL SECURITY;
ALTER TABLE pending_checkouts ENABLE ROW LEVEL SECURITY;

-- Start from nothing: the browser can never write, only the backend can.
REVOKE ALL ON public.menu_items, public.tables, public.orders,
              public.order_items, public.pending_checkouts
    FROM anon, authenticated;

GRANT ALL ON public.menu_items, public.tables, public.orders,
             public.order_items, public.pending_checkouts
    TO service_role;

GRANT SELECT ON public.tables, public.menu_items TO anon, authenticated;
-- Staff need these for Realtime; the policies below check their role.
GRANT SELECT ON public.orders, public.order_items TO authenticated;

DROP POLICY IF EXISTS "Public can read tables" ON tables;
CREATE POLICY "Public can read tables"
    ON tables FOR SELECT USING (true);

DROP POLICY IF EXISTS "Public can read menu items" ON menu_items;
CREATE POLICY "Public can read menu items"
    ON menu_items FOR SELECT USING (true);

-- The role comes from app_metadata, which users cannot edit themselves.
DROP POLICY IF EXISTS "Staff can read orders" ON orders;
CREATE POLICY "Staff can read orders"
    ON orders FOR SELECT TO authenticated
    USING ((auth.jwt() -> 'app_metadata' ->> 'role') IN ('staff', 'admin'));

DROP POLICY IF EXISTS "Staff can read order items" ON order_items;
CREATE POLICY "Staff can read order items"
    ON order_items FOR SELECT TO authenticated
    USING ((auth.jwt() -> 'app_metadata' ->> 'role') IN ('staff', 'admin'));

-- ── Order creation ──────────────────────────────────────────────────────────
-- A function body runs in one transaction: the order and its items are both
-- written or neither is. ON CONFLICT makes repeat webhook deliveries a no-op.
CREATE OR REPLACE FUNCTION create_paid_order(
    p_stripe_session_id TEXT,
    p_table_id          UUID,
    p_total_amount      NUMERIC,
    p_items             JSONB
) RETURNS VOID
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
    v_order_id UUID;
BEGIN
    INSERT INTO orders (table_id, status, stripe_session_id, total_amount)
    VALUES (p_table_id, 'pending', p_stripe_session_id, p_total_amount)
    ON CONFLICT (stripe_session_id) DO NOTHING
    RETURNING id INTO v_order_id;

    IF v_order_id IS NULL THEN
        RETURN;  -- already recorded
    END IF;

    -- LEFT JOIN so that a menu item deleted while the customer was paying
    -- becomes NULL instead of failing the foreign key on every retry.
    INSERT INTO order_items (order_id, menu_item_id, item_name, quantity, price_at_order)
    SELECT v_order_id, m.id, i ->> 'name',
           (i ->> 'quantity')::INTEGER, (i ->> 'price')::NUMERIC
    FROM jsonb_array_elements(p_items) AS i
    LEFT JOIN menu_items m ON m.id = (i ->> 'menu_item_id')::UUID;
END;
$$;

-- Functions are executable by everyone by default; only the backend may call this.
REVOKE EXECUTE ON FUNCTION create_paid_order(TEXT, UUID, NUMERIC, JSONB)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION create_paid_order(TEXT, UUID, NUMERIC, JSONB)
    TO service_role;

COMMIT;
