# Supabase Setup for Web OS Community

## Quick Setup (3 steps only — new!)

### 1. Run SQL Migration
1. Go to Supabase Dashboard → **SQL Editor**
2. Copy and paste the contents of `supabase/migrations/20240101_webos_schema.sql`
3. Click **Run** - this creates:
   - ✅ `profiles` table (custom auth with pgcrypto password hashing)
   - ✅ `signup()` function (username + password → creates user)
   - ✅ `signin()` function (username + password → verifies & returns user)

### 2. Run WebCoin Migration
1. Go to Supabase Dashboard → **SQL Editor**
2. Copy and paste the contents of `supabase/migrations/20240101_webcoin_system.sql`
3. Click **Run** — this creates:
   - ✅ `user_coins` table (wallet with balance + daily login tracking)
   - ✅ `coin_transactions` table (full audit log)
   - ✅ `user_badges` table (unlockable profile badges)
   - ✅ 6 RPC functions (`earn_coins`, `spend_coins`, `get_user_coins`, `get_leaderboard`, `claim_daily_login`, `unlock_badge`)
   - ✅ 3 triggers (auto-award coins on rating insert, project approve/insert)

### 3. Update Credentials (if using your own project)
Open `supabase.js` and replace:
```js
const SUPABASE_URL = 'https://your-project-id.supabase.co';
const SUPABASE_ANON_KEY = 'your-anon-key';
```

## How It Works

### Account Creation Flow:
1. User enters **username** + **password**
2. Frontend calls `signup()` RPC function
3. Backend hashes password with `pgcrypto` (bcrypt)
4. User saved to `public.profiles` table with hashed password in `"Pass"`
5. Session stored in `localStorage`
6. ✅ Icon changes, profile shows on reload

### Login Flow:
1. User enters **username** + **password**
2. Frontend calls `signin()` RPC function
3. Backend verifies password with `crypt()`
4. Session restored from `localStorage`

### No Supabase Auth Used
- ❌ No email confirmation needed
- ❌ No Supabase Authentication settings needed
- ✅ Fully custom auth using `public.profiles` table
- ✅ Passwords hashed with `pgcrypto` (bcrypt)
- ✅ Sessions stored in browser `localStorage`

## Database Schema

### `profiles` table
| Column | Type | Description |
|--------|------|-------------|
| id | UUID | Primary key (auto-generated) |
| username | TEXT | Unique username (3-32 chars) |
| display_name | TEXT | Display name |
| Pass | TEXT | bcrypt hashed password |
| color | TEXT | Random color assigned on signup |
| avatar_url | TEXT | Avatar image URL (optional) |
| cover_url | TEXT | Cover image URL (optional) |
| github_url | TEXT | GitHub profile URL (optional) |
| bio | TEXT | User bio (max 160 chars) |
| is_admin | BOOLEAN | Admin flag (default false) |
| created_at | TIMESTAMPTZ | Auto-set |
| updated_at | TIMESTAMPTZ | Auto-set |

### `projects` owner fields
| Column | Type | Description |
|--------|------|-------------|
| submitter_id | UUID | Profile id of the account that submitted the project |
| submitter_username | TEXT | Username shown as the project owner in OS info |

## Troubleshooting

### "User not found" on login
- Check username spelling
- Run the migration in SQL Editor first

### "Username already taken"
- Choose a different username
- Usernames are unique

### "Failed to load Supabase"
- Check internet connection
- CDN must load: `@supabase/supabase-js@2`

### Need help?
- Check browser console (F12) for error messages
- Open an issue in the GitHub repository
