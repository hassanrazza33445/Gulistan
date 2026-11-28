# Gulistan by AJ — Store + Admin

| File | Kya hai |
|---|---|
| `index.html` | Customer app (store) |
| `admin.html` | Admin panel (mobile + desktop) |
| `config.js` | Supabase keys yahan daalein |
| `supabase/schema.sql` | Database (tables, security, products) |
| `assets/` | Product photos, logo, data files |

## 1. Demo mode (abhi)
`config.js` khali hai → sab kuch browser mein save hota hai.
Admin: `admin.html` · password **admin123**

## 2. Live karna (Supabase)
1. supabase.com → New project
2. SQL Editor → `supabase/schema.sql` paste → **Run**
3. Authentication → Users → **Add user** (email + password, Auto Confirm ✓)
4. SQL Editor mein chalayein:
   `insert into public.admins(email) values ('aapki@email.com');`
5. Project Settings → API → **Project URL** aur **anon public key** copy karke `config.js` mein paste karein

## 3. Upload (GitHub Pages / Vercel / Netlify)
Poora folder upload karein (sirf files nahi, `assets/` aur `supabase/` folder bhi).

## Naye features
- Stories, "Find your scrub" quiz, product zoom, Frequently bought together, bundle box
- Gift message, Rose Points (loyalty), verified reviews, recently viewed
- Admin: Orders board (drag & drop), bulk actions, courier + tracking, reviews approve, Rose Points settings

> Pehle se Supabase lagaya hua hai? `supabase/schema.sql` dobara Run kar dein — naye tables/columns add ho jayenge, purana data safe rahega.

## Baad mein badalna
- Products, prices, stock, photos → Admin → Products
- Delivery fee / free delivery → Admin → Delivery
- EasyPaisa / bank details → Admin → Payments
- Hero, announcement bar, stories → Admin → Storefront
- Rose Points → Admin → More → Rose Points
- WhatsApp number → Admin → Settings
