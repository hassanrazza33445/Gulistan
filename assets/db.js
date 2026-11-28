/* Gulistan by AJ — data layer (Demo mode via localStorage, Live mode via Supabase) */
(function () {
  const CFG = window.GULISTAN_CONFIG || {};
  const SEED = window.GULISTAN_SEED;
  const LIVE = !!(CFG.SUPABASE_URL && CFG.SUPABASE_ANON_KEY);
  const KEY = "gl_db_v1";
  const TABLE_KEY = { products: "id", categories: "id", coupons: "code", orders: "id", settings: "key", reviews: "id" };
  let sb = null;
  const bc = "BroadcastChannel" in window ? new BroadcastChannel("gulistan") : null;

  /* ── helpers ─────────────────────────────────────────── */
  const clone = (o) => JSON.parse(JSON.stringify(o));
  const bySort = (a, b) => (a.sort ?? 0) - (b.sort ?? 0);
  const uid = () => (crypto.randomUUID ? crypto.randomUUID() : "id-" + Date.now() + "-" + Math.random().toString(16).slice(2));
  const digits = (s) => String(s || "").replace(/\D/g, "");

  function loadScript(src) {
    return new Promise((res, rej) => { const s = document.createElement("script"); s.src = src; s.onload = res; s.onerror = rej; document.head.appendChild(s); });
  }

  /* ── demo storage ────────────────────────────────────── */
  function demo() {
    let d;
    try { d = JSON.parse(localStorage.getItem(KEY) || "null"); } catch (e) { d = null; }
    if (!d) {
      d = { settings: clone(SEED.settings), categories: clone(SEED.categories), products: clone(SEED.products), coupons: clone(SEED.coupons), orders: [], reviews: [], seq: 10000 };
      try { localStorage.setItem(KEY, JSON.stringify(d)); } catch (e) {}
    }
    d.reviews = d.reviews || [];
    for (const k of Object.keys(SEED.settings)) if (d.settings[k] == null) d.settings[k] = clone(SEED.settings[k]);
    return d;
  }
  function demoSave(d, ping) {
    try { localStorage.setItem(KEY, JSON.stringify(d)); }
    catch (e) { throw new Error("Browser storage is full. Remove some images/orders or switch to Live mode."); }
    if (ping && bc) bc.postMessage(ping);
  }

  /* ── pricing (shared by app + demo backend) ──────────── */
  function couponResult(c, subtotal) {
    if (!c || !c.active) return { valid: false, message: "Invalid coupon code" };
    if (c.expires_at && new Date(c.expires_at) < new Date()) return { valid: false, message: "This coupon has expired" };
    if (c.max_uses != null && c.uses >= c.max_uses) return { valid: false, message: "Coupon limit reached" };
    if (subtotal < (c.min_order || 0)) return { valid: false, message: "Minimum order Rs " + c.min_order };
    const discount = c.type === "percent" ? Math.round(subtotal * c.value / 100) : Math.min(c.value, subtotal);
    return { valid: true, code: c.code, discount, type: c.type, value: c.value, message: c.type === "percent" ? c.value + "% off applied" : "Rs " + c.value + " off applied" };
  }
  function deliveryFee(settings, city, amount) {
    const d = (settings && settings.delivery) || {};
    let fee = d.fee ?? 250;
    if (d.cities && city && d.cities[city] != null) fee = Number(d.cities[city]);
    if (d.free_over > 0 && amount >= d.free_over) fee = 0;
    return fee;
  }

  const pkey = (p) => digits(p).slice(-10);
  function demoPoints(d, phone) {
    const k = pkey(phone); if (!k) return { balance: 0, pending: 0 };
    const mine = d.orders.filter((o) => pkey(o.phone) === k);
    const earned = mine.filter((o) => o.status === "delivered").reduce((a, o) => a + (o.points_earned || 0), 0);
    const used = mine.filter((o) => o.status !== "cancelled").reduce((a, o) => a + (o.points_used || 0), 0);
    const pending = mine.filter((o) => ["pending", "confirmed", "shipped"].includes(o.status)).reduce((a, o) => a + (o.points_earned || 0), 0);
    return { balance: earned - used, pending };
  }

  /* ── init ────────────────────────────────────────────── */
  const ready = (async () => {
    if (!LIVE) return;
    if (!window.supabase) await loadScript("https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2");
    sb = window.supabase.createClient(CFG.SUPABASE_URL, CFG.SUPABASE_ANON_KEY);
  })();

  async function q(promise) { const { data, error } = await promise; if (error) throw new Error(error.message); return data; }

  const hiddenOil = p => p.category_id === "hair-care" || ["herbal-oil","hair-oil","hair-combo"].includes(p.id);
  function cleanOilSettings(settings) {
    const st=clone(settings);
    if(st.hero?.subtitle)st.hero.subtitle=st.hero.subtitle.replaceAll("scrubs, hair oils and lip balms","scrubs and lip balms");
    if(st.store?.about)st.store.about=st.store.about.replaceAll("Every scrub, oil and balm","Every scrub and balm");
    if(st.stories)st.stories=st.stories.filter(x=>!(/hair-care|herbal-oil|hair-oil|hair-combo/.test((x.link||"")+" "+(x.image||""))||x.title==="Hair ritual"));
    return st;
  }
  function customerCategories(cats){return cats.filter(c=>c.id!=="hair-care").map(c=>c.id==="deals"&&/hair-combo|hair-oil|herbal-oil/.test(c.image||"")?{...c,image:"assets/scrub-bundle-400.webp"}:c);}
  /* ── STORE (customer) ────────────────────────────────── */
  async function loadStore() {
    await ready;
    if (!LIVE) {
      const d = demo();
      return { settings: cleanOilSettings(d.settings), categories: customerCategories(d.categories.filter((c) => c.active).sort(bySort)), products: d.products.filter((p) => p.active&&!hiddenOil(p)).sort(bySort),
        reviews: d.reviews.filter((r) => r.approved).sort((a, b) => b.created_at.localeCompare(a.created_at)) };
    }
    const [s, c, p, r] = await Promise.all([
      q(sb.from("settings").select("*")),
      q(sb.from("categories").select("*").eq("active", true).order("sort")),
      q(sb.from("products").select("*").eq("active", true).order("sort")),
      q(sb.from("reviews").select("id,product_id,name,city,rating,body,verified,created_at").eq("approved", true).order("created_at", { ascending: false }).limit(1000)).catch(() => [])
    ]);
    const settings = clone(SEED.settings); delete settings.admin;
    s.forEach((x) => (settings[x.key] = x.value));
    return { settings: cleanOilSettings(settings), categories: customerCategories(c), products: p.filter(x=>!hiddenOil(x)), reviews: r };
  }

  async function validateCoupon(code, subtotal) {
    await ready;
    if (!LIVE) { const c = demo().coupons.find((x) => x.code.toUpperCase() === String(code).trim().toUpperCase()); return couponResult(c, subtotal); }
    return q(sb.rpc("validate_coupon", { p_code: code, p_subtotal: subtotal }));
  }

  async function placeOrder(p) {
    await ready;
    if (LIVE) return q(sb.rpc("place_order", { p }));
    const d = demo();
    if(p.request_id){const previous=d.orders.find(o=>o.request_id===p.request_id);if(previous)return clone(previous);}
    if (!p.customer?.name?.trim() || !p.customer?.phone?.trim()) throw new Error("Name and phone are required");
    if (!p.items?.length) throw new Error("Your bag is empty");
    if(digits(p.customer.phone).length<10||!p.customer.city||String(p.customer.address||"").trim().length<6)throw new Error("Complete delivery details");
    const pay=d.settings.payments||{};if(!((p.payment_method==="cod"&&pay.cod!==false)||(p.payment_method==="easypaisa"&&pay.easypaisa?.enabled&&pay.easypaisa.number)||(p.payment_method==="bank"&&pay.bank?.enabled&&(pay.bank.account||pay.bank.iban))))throw new Error("Payment method unavailable");
    let subtotal = 0; const items = [];
    for (const it of p.items) {
      const prod = d.products.find((x) => x.id === it.product_id && x.active);
      if (!prod || hiddenOil(prod)) throw new Error("A product in your bag is no longer available");
      const qty = Math.max(1, Math.min(50, it.qty | 0));
      if (prod.stock != null && prod.stock < qty) throw new Error(prod.name + " is out of stock");
      let selections = [];
      if (prod.bundle) {
        let tot = 0;
        for (const s of it.selections || []) {
          if (!prod.bundle.options.includes(s.product_id)) throw new Error("Invalid bundle selection");
          const sp = d.products.find((x) => x.id === s.product_id && x.active);if(!sp||!Number.isInteger(s.qty)||s.qty<=0)throw new Error("Invalid bundle selection");if(sp.stock!=null&&sp.stock<s.qty*qty)throw new Error(sp.name+" is out of stock");if(sp.stock!=null)sp.stock-=s.qty*qty;tot += s.qty;
          selections.push({ product_id: s.product_id, name: sp ? sp.name : s.product_id, qty: s.qty });
        }
        if (tot !== prod.bundle.pick) throw new Error("Please pick " + prod.bundle.pick + " items for " + prod.name);
      }
      const line = prod.price * qty; subtotal += line;
      items.push({ product_id: prod.id, name: prod.name, size: prod.size, image: prod.images?.[0] || "", price: prod.price, qty, line_total: line, selections });
      if (prod.stock != null) prod.stock -= qty;
    }
    const gift = d.products.find((x) => x.id === "gift-bag");
    const gift_fee = p.gift_bag ? (gift ? gift.price : 50) : 0;
    let discount = 0, coupon = null;
    if (p.coupon) {
      const c = d.coupons.find((x) => x.code.toUpperCase() === p.coupon.trim().toUpperCase());
      const r = couponResult(c, subtotal);
      if (!r.valid) throw new Error(r.message);discount = r.discount; coupon = c.code; c.uses = (c.uses || 0) + 1;
    }
    let points_used = 0, points_discount = 0, points_earned = 0; const L = d.settings.loyalty || {};
    if (L.enabled) {
      const want = Math.max(0, p.points | 0);
      if (want > 0) {
        if (want < (L.min_redeem || 0)) throw new Error("Minimum " + L.min_redeem + " points to redeem");
        if (want > demoPoints(d, p.customer.phone).balance) throw new Error("Not enough points");
        points_used = want; points_discount = Math.min(subtotal - discount, want * (L.point_value || 1));
      }
      points_earned = Math.floor(((subtotal - discount - points_discount) / 100) * (L.earn_per_100 || 0));
    }
    const fee = deliveryFee(d.settings, p.customer.city, subtotal - discount - points_discount);
    d.seq = (d.seq || 10000) + 1;
    const now = new Date().toISOString();
    const o = {
      id: uid(), request_id:p.request_id||null, order_no: "GL-" + d.seq, customer_name: p.customer.name.trim(), phone: p.customer.phone.trim(), city: p.customer.city || "",
      address: p.customer.address || "", notes: p.customer.notes || "", items, subtotal, discount, coupon, gift_bag: !!p.gift_bag, gift_fee,
      delivery_fee: fee, total: subtotal - discount - points_discount + fee + gift_fee, payment_method: p.payment_method || "cod", receipt_url: p.receipt_url || null,
      gift_message: String(p.gift_message || "").slice(0, 300), courier: "", tracking_no: "", points_used, points_discount, points_earned,
      status: "pending", history: [{ status: "pending", at: now }], admin_note: "", created_at: now, updated_at: now
    };
    d.orders.unshift(o);
    demoSave(d, { type: "order", order: o });
    return clone(o);
  }

  async function trackOrder(no, phone) {
    await ready;
    if (LIVE) return q(sb.rpc("track_order", { p_order_no: no, p_phone: phone }));
    const ph = digits(phone).slice(-10);if(ph.length!==10)return null;
    return clone(demo().orders.find((o) => o.order_no.toUpperCase() === String(no).trim().toUpperCase() && pkey(o.phone)===ph) || null);
  }

  async function getPoints(phone) {
    await ready;
    if (!LIVE) return demoPoints(demo(), phone);
    return q(sb.rpc("get_points", { p_phone: phone }));
  }
  async function submitReview(p) {
    await ready;
    if (LIVE) return q(sb.rpc("submit_review", { p }));
    const d = demo(); const r = +p.rating;
    if (!(r >= 1 && r <= 5)) throw new Error("Please choose 1 to 5 stars");
    const o = d.orders.find((x) => x.order_no.toUpperCase() === String(p.order_no).trim().toUpperCase() && pkey(x.phone) === pkey(p.phone));
    if (!o) throw new Error("Order not found");
    if (o.status !== "delivered") throw new Error("You can review once your order is delivered");
    if (!o.items.some((i) => i.product_id === p.product_id)) throw new Error("This product is not in your order");
    d.reviews = d.reviews.filter((x) => !(x.order_no === o.order_no && x.product_id === p.product_id));
    d.reviews.unshift({ id: uid(), product_id: p.product_id, order_no: o.order_no, name: (p.name || o.customer_name.split(" ")[0]).slice(0, 60), city: o.city, rating: r, body: String(p.body || "").slice(0, 1000), verified: true, approved: false, created_at: new Date().toISOString() });
    demoSave(d, { type: "change", table: "reviews" }); return { ok: true };
  }

  /* ── images ──────────────────────────────────────────── */
  function compressImage(file, max = 1200, quality = 0.82) {
    return new Promise((res, rej) => {
      const img = new Image(); const url = URL.createObjectURL(file);
      img.onload = () => {
        const s = Math.min(1, max / Math.max(img.width, img.height));
        const c = document.createElement("canvas"); c.width = Math.round(img.width * s); c.height = Math.round(img.height * s);
        c.getContext("2d").drawImage(img, 0, 0, c.width, c.height); URL.revokeObjectURL(url);
        c.toBlob((b) => (b ? res(b) : rej(new Error("Image error"))), "image/webp", quality);
      };
      img.onerror = () => rej(new Error("Could not read image")); img.src = url;
    });
  }
  const blobToDataURL = (b) => new Promise((r) => { const fr = new FileReader(); fr.onload = () => r(fr.result); fr.readAsDataURL(b); });

  async function upload(bucket, file, max) {
    await ready;
    const blob = await compressImage(file, max);
    if (!LIVE) return blobToDataURL(blob);
    const path = new Date().toISOString().slice(0, 10) + "/" + uid() + ".webp";
    await q(sb.storage.from(bucket).upload(path, blob, { contentType: "image/webp", upsert: false }));
    return bucket==='receipts' ? path : sb.storage.from(bucket).getPublicUrl(path).data.publicUrl;
  }

  /* ── ADMIN ───────────────────────────────────────────── */
  async function receiptLink(path){await ready;if(!LIVE)return path;const prefix='/storage/v1/object/public/receipts/';if(path.includes(prefix))path=path.split(prefix)[1];const data=await q(sb.storage.from('receipts').createSignedUrl(path,120));return data.signedUrl;}
  async function signIn(email, password) {
    await ready;
    if (!LIVE) {
      const pw = demo().settings.admin?.demo_password || "admin123";
      if (password !== pw) throw new Error("Wrong password");
      sessionStorage.setItem("gl_admin", "1"); return { email: "demo@gulistan" };
    }
    const data = await q(sb.auth.signInWithPassword({ email, password }));
    const ok = await q(sb.rpc("is_admin"));
    if (!ok) { await sb.auth.signOut(); throw new Error("This account is not an admin"); }
    return data.user;
  }
  async function session() {
    await ready;
    if (!LIVE) return sessionStorage.getItem("gl_admin") ? { email: "demo@gulistan" } : null;
    const { data } = await sb.auth.getSession();
    if (!data.session) return null;
    const ok = await q(sb.rpc("is_admin")).catch(() => false);
    return ok ? data.session.user : null;
  }
  async function signOut() { await ready; if (!LIVE) sessionStorage.removeItem("gl_admin"); else await sb.auth.signOut(); }

  async function all(table) {
    await ready;
    if (!LIVE) {
      const d = demo();
      if (table === "settings") return d.settings;
      const rows = clone(d[table] || []);
      return table === "orders" || table === "reviews" ? rows : rows.sort(bySort);
    }
    if (table === "settings") { const rows = await q(sb.from("settings").select("*")); const s = clone(SEED.settings); delete s.admin; rows.forEach((r) => (s[r.key] = r.value)); return s; }
    let qq = sb.from(table).select("*");
    if (table === "orders") qq = qq.order("created_at", { ascending: false }).limit(2000);
    else if (table === "coupons" || table === "reviews") qq = qq.order("created_at", { ascending: false });
    else qq = qq.order("sort");
    return q(qq);
  }

  async function save(table, row) {
    await ready;
    const k = TABLE_KEY[table];
    if (!LIVE) {
      const d = demo(); const list = d[table]; const i = list.findIndex((r) => r[k] === row[k]);
      if (table === "orders" && i >= 0 && row.status && row.status !== list[i].status) row.history = [...(list[i].history || []), { status: row.status, at: new Date().toISOString() }];
      if (i >= 0) list[i] = { ...list[i], ...row, updated_at: new Date().toISOString() }; else list.push(row);
      demoSave(d, { type: "change", table }); return clone(i >= 0 ? list[i] : row);
    }
    const r = clone(row); delete r.created_at; if (table === "products") r.updated_at = new Date().toISOString();
    if (table === "orders") { delete r.history; delete r.order_no; const res = await q(sb.from("orders").update(r).eq("id", row.id).select().single()); return res; }
    return q(sb.from(table).upsert(r).select().single());
  }

  async function remove(table, key) {
    await ready;
    const k = TABLE_KEY[table];
    if (!LIVE) { const d = demo(); d[table] = d[table].filter((r) => r[k] !== key); demoSave(d, { type: "change", table }); return; }
    await q(sb.from(table).delete().eq(k, key));
  }

  async function saveSetting(key, value) {
    await ready;
    if (!LIVE) { const d = demo(); d.settings[key] = value; demoSave(d, { type: "change", table: "settings" }); return; }
    await q(sb.from("settings").upsert({ key, value, updated_at: new Date().toISOString() }));
  }

  function onOrders(cb) {
    if (!LIVE) {
      if (bc) bc.onmessage = (e) => e.data?.type === "order" && cb(e.data.order);
      window.addEventListener("storage", (e) => { if (e.key === KEY) cb(null); });
      return;
    }
    ready.then(() => sb.channel("orders-live").on("postgres_changes", { event: "INSERT", schema: "public", table: "orders" }, (p) => cb(p.new)).subscribe());
  }

  function resetDemo() { localStorage.removeItem(KEY); }

  window.DB = { LIVE, ready, receiptLink, loadStore, validateCoupon, placeOrder, trackOrder, getPoints, submitReview, uploadReceipt: (f) => upload("receipts", f, 1100), uploadMedia: (f) => upload("media", f, 1400),
    signIn, signOut, session, all, save, remove, saveSetting, onOrders, resetDemo, deliveryFee, couponResult, compressImage, uid };
})();
