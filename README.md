# Bar Ordering System

A QR-code table ordering system for a family bar. Customers scan a QR code at their table, browse the menu, and pay via Stripe Checkout from their phone — no queuing at the bar. On successful payment, the order appears live on the staff dashboard via Supabase Realtime.

## Stack

| Layer | Technology |
|---|---|
| Frontend | React 19 + Vite |
| Backend | Python + FastAPI |
| Database + Realtime | Supabase (PostgreSQL + Supabase Realtime) |
| Payments | Stripe Checkout (hosted) |
| Charts | Recharts |
| LLM | Claude Haiku (Anthropic) |
| Frontend deployment | Vercel |
| Backend deployment | Railway |

## How it works

### Customer flow
1. Scan a QR code at the table → `/table/:tableId`
2. Browse the menu by category, add items to cart (client-side state)
3. Optional: open the 💬 menu assistant to get personalised recommendations
4. Checkout → backend creates a Stripe Checkout session → customer pays on Stripe's hosted page
5. Stripe fires a webhook → backend verifies signature → order written to database
6. Order appears instantly on the staff dashboard via Supabase Realtime

Bar counter orders are handled traditionally — this system is for table service only.

### Staff flow
- `/staff` — live dashboard of active (pending/preparing) orders; status updates in real time
- `/history` — full order history, searchable by date range, status, and table number

### Admin flow (parents/owners)
- `/admin` — menu management: add/edit/delete items, toggle availability
- `/analytics` — revenue over time, busiest hours, top-selling items, average order value

## Project structure

```
bar-service/
├── frontend/
│   └── src/
│       ├── pages/
│       │   ├── MenuPage.jsx            # customer menu for a specific table
│       │   ├── CartPage.jsx            # cart review before checkout
│       │   ├── ConfirmationPage.jsx    # post-payment confirmation + polling
│       │   ├── StaffDashboard.jsx      # live active-order dashboard
│       │   ├── OrderHistory.jsx        # searchable full order history
│       │   ├── AdminPanel.jsx          # menu CRUD (admin only)
│       │   └── AnalyticsDashboard.jsx  # revenue + sales analytics (admin only)
│       ├── components/
│       │   ├── ProtectedRoute.jsx      # Supabase login for staff/admin routes
│       │   └── MenuAssistant.jsx       # floating LLM chat bubble on the menu page
│       ├── context/
│       │   └── CartContext.jsx         # cart state (React Context + useReducer)
│       ├── authFetch.js                # fetch with the login token attached
│       ├── supabaseClient.js
│       └── App.jsx
├── backend/
│   ├── main.py
│   ├── database.py                     # Supabase client singleton (service role)
│   ├── routes/
│   │   ├── orders.py                   # Stripe session, webhook, order history
│   │   ├── menu.py                     # menu CRUD
│   │   ├── analytics.py                # revenue + sales aggregation
│   │   └── assistant.py               # LLM menu assistant endpoint
│   ├── services/
│   │   ├── auth.py                     # server-side role checks
│   │   └── stripe_service.py
│   └── models/
│       └── models.py
└── supabase/
    ├── schema.sql
    └── migration_001_security.sql  # upgrades an existing database
```

## Local setup

### Backend

```bash
cd backend
python -m venv .venv
.venv\Scripts\activate      # Windows
source .venv/bin/activate   # Mac/Linux
pip install -r requirements.txt
cp .env.example .env        # fill in your credentials
uvicorn main:app --reload
```

### Frontend

```bash
cd frontend
npm install
cp .env.example .env        # fill in your credentials
npm run dev
```

### Database

Run `supabase/schema.sql` in the Supabase SQL editor to create all tables and RLS policies. For a database created from an earlier version, run `supabase/migration_001_security.sql` instead.

Then, in the Supabase dashboard:

1. **Authentication → Sign In / Providers:** turn off new user sign-ups.
2. **Authentication → Users:** add the staff and admin accounts.
3. Give each account a role in the SQL editor (use `staff` or `admin`):

```sql
UPDATE auth.users
SET raw_app_meta_data = raw_app_meta_data || '{"role": "admin"}'
WHERE email = 'owner@example.com';
```

## Environment variables

**`backend/.env`**
```
SUPABASE_URL=
SUPABASE_KEY=               # service role key (bypasses RLS — backend only)
STRIPE_SECRET_KEY=          # sk_test_... during development
STRIPE_WEBHOOK_SECRET=      # from Stripe dashboard webhook setup
FRONTEND_URL=http://localhost:5173
ANTHROPIC_API_KEY=          # for the LLM menu assistant
```

**`frontend/.env`**
```
VITE_SUPABASE_URL=
VITE_SUPABASE_KEY=          # anon key (subject to RLS)
VITE_API_URL=http://localhost:8000
```

## Routes

| Path | Access | Description |
|---|---|---|
| `/table/:tableId` | Public | Customer menu page |
| `/cart` | Public | Cart review + checkout |
| `/confirmation` | Public | Post-payment confirmation |
| `/staff` | Staff or admin login | Live active-order dashboard |
| `/history` | Staff or admin login | Full order history with filters |
| `/admin` | Admin login | Menu CRUD |
| `/analytics` | Admin login | Revenue + sales analytics |

## Build status

| Phase | Status |
|---|---|
| 1 — Project scaffolding | ✓ Done |
| 2 — Customer menu flow | ✓ Done |
| 3 — Stripe Checkout integration | ✓ Done |
| 4 — Staff dashboard | ✓ Done |
| 5 — Admin panel | ✓ Done |
| 6 — QR code generation | In progress |
| 7 — Analytics dashboard | ✓ Done |
| 8 — Order history / receipt view | ✓ Done |
| 9 — LLM menu assistant | ✓ Done |
| 10 — Polish and deployment | In progress |
