/* My Brand Closet customer account and checkout layer.
   Uses only the Supabase publishable key. All order totals/prices are recalculated by the database RPC. */
(() => {
  'use strict';
  const SUPABASE_URL = "https://wfuieusgmzjyidiobuqi.supabase.co";
  const SUPABASE_KEY = "sb_publishable_KZiocMzI0GeSu9-aigdlcg_uFbPKY-E";
  if (!window.supabase?.createClient) {
    console.error("Supabase client library did not load.");
    return;
  }
  const client = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY, {
    auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true }
  });
  const $ = (id) => document.getElementById(id);
  const safeText = (value) => String(value ?? "");
  let accountLayer;
  let busy = false;

  function ensureLayer() {
    if (accountLayer) return accountLayer;
    accountLayer = document.createElement("div");
    accountLayer.id = "accountLayer";
    accountLayer.className = "overlay";
    accountLayer.style.zIndex = "100";
    accountLayer.innerHTML = '<section class="panel" style="max-width:520px;position:relative"><button type="button" class="close" id="accountClose" aria-label="Close">×</button><div id="accountBody"></div></section>';
    document.body.appendChild(accountLayer);
    accountLayer.addEventListener("click", e => { if (e.target === accountLayer) closeAccount(); });
    $("accountClose").addEventListener("click", closeAccount);
    return accountLayer;
  }
  function showAccount(html) {
    ensureLayer();
    $("accountBody").innerHTML = html;
    accountLayer.classList.add("show");
  }
  function closeAccount() { if (accountLayer) accountLayer.classList.remove("show"); }
  function setMessage(text, good=false) {
    const el = $("accountMessage");
    if (el) { el.textContent = text; el.style.color = good ? "#28734b" : "#9b3d36"; }
  }
  function authView(mode="login") {
    const signup = mode === "signup";
    showAccount(`
      <div class="eyebrow">MY BRAND CLOSET</div>
      <h2 style="font:normal 30px Georgia,serif">${signup ? "Create your account" : "Welcome back"}</h2>
      <p class="small">${signup ? "Create an account to save your details and track orders." : "Sign in to manage your account and orders."}</p>
      <form id="authForm">
        ${signup ? '<label>Full name</label><input id="authName" autocomplete="name" required maxlength="100" placeholder="Your full name">' : ""}
        <label>Email</label><input id="authEmail" type="email" autocomplete="email" required maxlength="254" placeholder="you@example.com">
        <label>Password</label><input id="authPassword" type="password" autocomplete="${signup ? "new-password" : "current-password"}" required minlength="8" maxlength="128" placeholder="At least 8 characters">
        <button class="primary" id="authSubmit" type="submit" style="width:100%">${signup ? "CREATE ACCOUNT" : "SIGN IN"}</button>
      </form>
      <div id="accountMessage" role="status" aria-live="polite" style="margin-top:12px"></div>
      <p class="small">${signup ? "Already registered?" : "New to My Brand Closet?"} <button type="button" id="authSwitch" style="background:none;color:#ad8b63;padding:4px">${signup ? "Sign in" : "Create account"}</button></p>
    `);
    $("authSwitch").addEventListener("click", () => authView(signup ? "login" : "signup"));
    $("authForm").addEventListener("submit", async e => {
      e.preventDefault();
      if (busy) return;
      busy = true; $("authSubmit").disabled = true; setMessage("Please wait…");
      const email = $("authEmail").value.trim();
      const password = $("authPassword").value;
      try {
        if (signup) {
          const full_name = $("authName").value.trim();
          const { data, error } = await client.auth.signUp({ email, password, options: { data: { full_name } } });
          if (error) throw error;
          if (data.session) {
            setMessage("Account created and signed in.", true);
            await accountView();
          } else {
            verifyView(email, "signup");
          }
        } else {
          const { error } = await client.auth.signInWithPassword({ email, password });
          if (error) throw error;
          await accountView();
        }
      } catch (err) { setMessage(err.message || "Unable to complete authentication."); }
      finally { busy = false; if ($("authSubmit")) $("authSubmit").disabled = false; }
    });
  }
  function verifyView(email, type) {
    showAccount(`
      <div class="eyebrow">EMAIL VERIFICATION</div><h2 style="font:normal 30px Georgia,serif">Check your email</h2>
      <p>We sent a confirmation code to <b id="verifyEmail"></b>. Enter the code to activate your account.</p>
      <form id="verifyForm"><label>Verification code</label><input id="verifyToken" inputmode="numeric" autocomplete="one-time-code" required maxlength="10" placeholder="Enter email code"><button class="primary" type="submit" style="width:100%">VERIFY EMAIL</button></form>
      <div id="accountMessage" role="status" aria-live="polite"></div>
      <button id="resendCode" type="button" class="secondary">Resend code</button>
    `);
    $("verifyEmail").textContent = email;
    $("verifyForm").addEventListener("submit", async e => {
      e.preventDefault(); const token = $("verifyToken").value.trim();
      const { error } = await client.auth.verifyOtp({ email, token, type });
      if (error) setMessage(error.message); else await accountView();
    });
    $("resendCode").addEventListener("click", async () => {
      const { error } = await client.auth.resend({ type: "signup", email });
      setMessage(error ? error.message : "A new code was sent.", !error);
    });
  }
  async function accountView() {
    const { data: { user }, error } = await client.auth.getUser();
    if (error || !user) return authView("login");
    const { data: profile } = await client.from("profiles").select("full_name,phone,role").eq("id", user.id).maybeSingle();
    const { data: orders, error: orderError } = await client.from("orders").select("id,status,total,currency,created_at").order("created_at", { ascending: false }).limit(20);
    showAccount(`
      <div class="eyebrow">MY BRAND CLOSET</div><h2 style="font:normal 30px Georgia,serif">My account</h2>
      <p id="accountGreeting"></p><p class="small" id="accountEmail"></p>
      <h3>My recent orders</h3><div id="myOrders"></div>
      <button id="signOut" class="secondary" type="button">SIGN OUT</button>
    `);
    $("accountGreeting").textContent = profile?.full_name || "Welcome";
    $("accountEmail").textContent = user.email || "";
    const list = $("myOrders");
    if (orderError) list.textContent = "Could not load orders: " + orderError.message;
    else if (!orders?.length) list.textContent = "You have no orders yet.";
    else orders.forEach(order => {
      const row = document.createElement("div"); row.className = "product";
      const info = document.createElement("div"); info.className = "info";
      const title = document.createElement("b"); title.textContent = "Order " + order.id.slice(0,8).toUpperCase();
      const meta = document.createElement("div"); meta.className = "small";
      meta.textContent = new Date(order.created_at).toLocaleDateString() + " · " + order.status + " · " + Number(order.total).toFixed(2) + " " + order.currency;
      info.append(title,meta); row.append(info); list.append(row);
    });
    $("signOut").addEventListener("click", async () => { await client.auth.signOut(); closeAccount(); });
  }
  async function loadLiveProducts() {
    const { data, error } = await client.from("products")
      .select("id,name,description,price_jod,price_usd,image_url,stock,categories(name)")
      .eq("is_active", true).order("created_at", { ascending: false });
    if (error) { console.warn("Live products unavailable; showing preview catalog.", error.message); return; }
    if (!data?.length) return;
    products = data.map(p => ({
      id: p.id, name: p.name, description: p.description || "",
      price: Number(p.price_jod), priceJod: Number(p.price_jod), priceUsd: Number(p.price_usd),
      icon: "👜", image_url: p.image_url, stock: Number(p.stock ?? 0),
      category: p.categories?.name || "All", color: ""
    }));
    renderProducts();
  }
  function addAccountButton() {
    const nav = document.querySelector("header .nav");
    if (!nav || $("accountButton")) return;
    const button = document.createElement("button");
    button.id = "accountButton"; button.type = "button";
    button.textContent = "Account"; button.setAttribute("aria-label","Open customer account");
    button.style.cssText = "background:none;border:0;color:inherit;cursor:pointer;padding:8px";
    button.addEventListener("click", async () => {
      const { data: { session } } = await client.auth.getSession();
      if (session) await accountView(); else authView("login");
    });
    nav.insertBefore(button, nav.querySelector(".actions"));
  }
  function addCheckoutView() {
    const originalOpenDrawer = window.openDrawer;
    if (typeof originalOpenDrawer === "function") {
      window.openDrawer = function(type) {
        originalOpenDrawer(type);
        if (type !== "cart") return;
        const content = $("drawerContent");
        if (!content || !cart?.length) return;
        const button = content.querySelector("button.primary");
        if (button) {
          button.textContent = "CHECKOUT";
          button.onclick = async () => {
            const { data: { session } } = await client.auth.getSession();
            if (!session) { authView("login"); return; }
            checkoutView();
          };
        }
      };
    }
  }
  function checkoutView() {
    showAccount(`
      <div class="eyebrow">SECURE CHECKOUT</div><h2 style="font:normal 30px Georgia,serif">Delivery details</h2>
      <form id="checkoutForm">
        <label>Full name</label><input id="shipName" required maxlength="100" autocomplete="name">
        <label>Phone</label><input id="shipPhone" required maxlength="30" autocomplete="tel">
        <label>Delivery address</label><textarea id="shipAddress" required maxlength="500" rows="3"></textarea>
        <label>Notes (optional)</label><textarea id="shipNotes" maxlength="500" rows="2"></textarea>
        <p><b>Payment:</b> Cash on delivery</p>
        <button class="primary" id="placeOrder" type="submit" style="width:100%">PLACE ORDER</button>
      </form><div id="accountMessage" role="status" aria-live="polite"></div>
    `);
    $("checkoutForm").addEventListener("submit", async e => {
      e.preventDefault(); if (busy) return;
      const payload = cart.map(item => ({ product_id: String(item.id), quantity: Number(item.qty) }));
      if (payload.some(x => !/^[0-9a-f-]{36}$/i.test(x.product_id))) {
        setMessage("These are preview products, not live database products yet. Add real products in the admin panel before placing an order."); return;
      }
      busy = true; $("placeOrder").disabled = true; setMessage("Submitting your order…");
      try {
        const currency = $("currency")?.value === "USD" ? "USD" : "JOD";
        const { data, error } = await client.rpc("place_store_order", {
          p_items: payload, p_currency: currency,
          p_shipping_name: $("shipName").value.trim(),
          p_shipping_phone: $("shipPhone").value.trim(),
          p_shipping_address: $("shipAddress").value.trim(),
          p_notes: $("shipNotes").value.trim() || null
        });
        if (error) throw error;
        cart = []; localStorage.removeItem("mbc-cart-v1"); renderProducts(); closeAccount(); closeDrawer();
        showAccount('<h2 style="font:normal 30px Georgia,serif">Thank you for your order!</h2><p id="orderSuccess"></p><button class="primary" id="orderDone">CONTINUE SHOPPING</button>');
        $("orderSuccess").textContent = "Your order reference is " + data + ". Payment is cash on delivery.";
        $("orderDone").addEventListener("click", closeAccount);
      } catch (err) { setMessage(err.message || "Order failed. Please try again."); }
      finally { busy = false; if ($("placeOrder")) $("placeOrder").disabled = false; }
    });
  }
  function persistCart() {
    try { localStorage.setItem("mbc-cart-v1", JSON.stringify(cart)); } catch (_) {}
  }
  const originalAddCart = window.addCart;
  if (typeof originalAddCart === "function") {
    window.addCart = function(id) { originalAddCart(id); persistCart(); };
  }
  try {
    const saved = JSON.parse(localStorage.getItem("mbc-cart-v1") || "[]");
    if (Array.isArray(saved)) cart = saved.filter(x => x && Number.isInteger(x.qty) && x.qty > 0 && x.qty <= 20);
  } catch (_) {}
  addAccountButton();
  addCheckoutView();
  client.auth.onAuthStateChange((event) => {
    if (event === "SIGNED_OUT" && accountLayer) closeAccount();
  });
  loadLiveProducts();
  renderProducts();
})();
