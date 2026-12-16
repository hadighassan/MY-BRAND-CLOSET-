#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";

const htmlFiles = ["index.html", "shop.html", "admin.html", "account.html", "checkout.html"];
let failures = 0;
function fail(message) {
  failures += 1;
  console.error("FAIL:", message);
}

for (const file of htmlFiles) {
  const source = fs.readFileSync(file, "utf8");
  const scriptBlocks = [...source.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/gi)]
    .filter((match) => match[2].trim().length > 0);
  for (let index = 0; index < scriptBlocks.length; index += 1) {
    try { new Function(scriptBlocks[index][2]); }
    catch (error) { fail(file + " inline script " + (index + 1) + ": " + error.message); }
  }
  const ids = [...source.matchAll(/\bid=["']([^"']+)["']/g)].map((match) => match[1]);
  const seen = new Set();
  for (const id of ids) {
    if (seen.has(id)) fail(file + " has duplicate id: " + id);
    seen.add(id);
  }
  console.log("Checked", file, "-", scriptBlocks.length, "inline script block(s)");
}

const migrationDir = path.join("supabase", "migrations");
for (const file of fs.readdirSync(migrationDir)) {
  if (!/^\d{14}_.+\.sql$/.test(file)) fail("Migration filename does not match timestamp convention: " + file);
}
const checkout = fs.readFileSync("checkout.html", "utf8");
const migrationFiles = fs.readdirSync(migrationDir).filter((file) => file.includes("secure_store_foundation_bilingual"));
const migration = migrationFiles.length ? fs.readFileSync(path.join(migrationDir, migrationFiles[0]), "utf8") : "";
if (!checkout.includes("p_locale:locale")) fail("Checkout does not pass selected locale to the RPC");
if (!migration.includes("p_locale text")) fail("Base migration does not declare the locale-aware order RPC");

const index = fs.readFileSync("index.html", "utf8");
const admin = fs.readFileSync("admin.html", "utf8");
if (/preview-locked|Coming Soon/i.test(index)) fail("Homepage must open the storefront, not a locked/Coming Soon page");
if (/noindex,nofollow/i.test(index)) fail("Public storefront must not be marked noindex");
if (!index.includes("submitProductReview") || !index.includes("submitAppReview")) fail("Product and app review submission flows are missing");
if (!admin.includes("async function loadReviews") || !admin.includes("reviewed_by")) fail("Admin review moderation is missing");
for (const field of ["originCountry", "productionDate", "conditionStatus"]) {
  if (!admin.includes('id="' + field + '"')) fail("Admin product field is missing: " + field);
}
if (admin.includes('id="isDemo"')) fail("Admin must not allow publishing demo products");
if (index.includes("preview-locked")) fail("Public homepage must not have an admin preview gate");

const config = fs.readFileSync("store-config.js", "utf8");
const configCode = config.replace(/\/\/.*$/gm, "").replace(/\/\*[\s\S]*?\*\//g, "");
if (/\b(?:service[_-]?role|secret[_-]?key)\s*:/i.test(configCode) || /sb_secret_[A-Za-z0-9_-]+/.test(configCode)) {
  fail("A service-role/secret-key setting appears in store-config.js");
}
if (failures > 0) {
  console.error("\n" + failures + " validation failure(s).");
  process.exit(1);
}
console.log("\nStatic validation passed.");
