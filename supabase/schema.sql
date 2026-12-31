-- Bar Ordering System — Database Schema
-- Run this in the Supabase SQL editor to set up the schema.

-- Menu items: what the bar sells
CREATE TABLE menu_items (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name        TEXT NOT NULL,
    description TEXT,
    price       NUMERIC(10, 2) NOT NULL,
    category    TEXT NOT NULL,
    available   BOOLEAN NOT NULL DEFAULT true,
    created_at  TIMESTAMPTZ DEFAULT NOW()
);

-- Tables: the physical tables in the bar, each with a QR code
CREATE TABLE tables (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    table_number TEXT NOT NULL UNIQUE,
    created_at   TIMESTAMPTZ DEFAULT NOW()
);

-- Orders: one row per completed payment.
-- Orders are only written here AFTER the Stripe webhook confirms payment —
-- never on session creation or customer redirect.
CREATE TABLE orders (
    id                       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    table_id                 UUID REFERENCES tables(id) ON DELETE SET NULL,
    status                   TEXT NOT NULL DEFAULT 'pending'
                                 CHECK (status IN ('pending', 'preparing', 'served', 'cancelled')),
    stripe_session_id TEXT UNIQUE,   -- one order per payment; used to poll for the order on the confirmation page
    -- Total is computed server-side from menu prices; never trusted from the client.
    total_amount             NUMERIC(10, 2) NOT NULL,
    created_at               TIMESTAMPTZ DEFAULT NOW()
);

-- Order items: line items for each order.
-- item_name and price_at_order are snapshots taken at checkout time so that
-- historical orders are unaffected by future menu edits or deletions.
CREATE TABLE order_items (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id        UUID REFERENCES orders(id) ON DELETE CASCADE NOT NULL,
    -- SET NULL (not CASCADE) so deleting a menu item doesn't wipe order history.
    menu_item_id    UUID REFERENCES menu_items(id) ON DELETE SET NULL,
    item_name       TEXT NOT NULL,      -- snapshot of menu_items.name at order time
    quantity        INTEGER NOT NULL CHECK (quantity > 0),
    price_at_order  NUMERIC(10, 2) NOT NULL  -- snapshot of menu_items.price at order time
);

-- Carts awaiting payment. Stripe metadata only holds this row's ID.
CREATE TABLE pending_checkouts (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    table_id    UUID REFERENCES tables(id) ON DELETE SET NULL,
    cart        JSONB NOT NULL,     -- server-priced snapshot
    created_at  TIMESTAMPTZ DEFAULT NOW()
);

-- Enable Realtime on orders so the staff dashboard receives live inserts.
-- In Supabase dashboard: Database → Replication → enable orders table.
-- (Cannot be done via SQL — must be toggled in the Supabase dashboard UI.)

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
