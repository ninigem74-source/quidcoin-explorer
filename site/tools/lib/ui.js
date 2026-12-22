// Shared page parts: explorer lookup, signatures, QR codes, downloads. No server, no third-party loads.
import * as P from "./proof.js";
import qrcode from "./qrcode.js";
import { decodeAddress, splitMessageSig, typeOfScript, messageHash, makeSigner } from "./quid-verify.js";

export const EXPLORER = "../"; // the explorer copy these pages sit in
export const $ = (id) => document.getElementById(id);
export const esc = (s) => String(s).replace(/[&<>"']/g, (c) => "&#" + c.charCodeAt(0) + ";");
export const utc = (t) => new Date(t * 1000).toISOString().replace("T", " ").slice(0, 16) + " UTC";
export const show = (el, html) => { el.innerHTML = html; el.hidden = false; };
export const cmd = (s) => `<code class="cmd">${esc(s)}</code>`;
/** Runs a button's work once at a time and shows errors in plain words. */
export const onClick = (btn, out, fn) => { btn.onclick = async () => { btn.disabled = true; try { await fn(); } catch (e) { show(out, `<p class="bad">${esc(e.message || e)}</p>`); } finally { btn.disabled = false; } }; };
export function download(name, data, type = "application/octet-stream") {
  const a = document.createElement("a"); a.href = URL.createObjectURL(new Blob([data], { type })); a.download = name; document.body.append(a); a.click(); setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 2000);
}
export const saveJson = (name, o) => download(name, JSON.stringify(o, null, 1) + "\n", "application/json");
export async function readJson(file) { if (file.size > 500e6) throw new Error("This file is too big."); try { return JSON.parse((await file.text()).replace(/^\ufeff/, "")); } catch { throw new Error(`"${file.name}" is not a proof file from these tools, or it is damaged.`); } }
export const safeName = (s) => (s || "").replace(/[\\/:*?"<>|\u0000-\u001f]+/g, "_").replace(/^\.+/, "_").slice(0, 100) || "file";

// ---------- the chain, as listed by this explorer ----------
let list = null, listAt = 0;
export async function stamps(fp) {
  if (!list || Date.now() - listAt > 5000) {
    let r; try { r = await fetch(EXPLORER + "fingerprints.txt", { cache: "no-store" }); } catch { r = { ok: false }; }
    if (!r.ok) throw new Error("Could not read this explorer's list of stamps. Try again in a minute, or check on your own node.");
    const m = new Map(); for (const l of (await r.text()).split("\n")) { const p = l.trim().split("|"); if (p.length >= 4 && P.isHex(p[0], 32)) { if (!m.has(p[0])) m.set(p[0], []); m.get(p[0]).push({ h: +p[1], tx: p[2], t: +p[3] }); } }
    for (const v of m.values()) v.sort((a, b) => a.h - b.h); list = m; listAt = Date.now();
  }
  return list.get(fp) || [];
}
/** what: "This file", "These words"... */
export async function stampHtml(fp, what) {
  let hits; const own = `<p class="note">Strongest check, on your own node: <span class="mono">q findstamp ${fp}</span></p>`;
  try { hits = await stamps(fp); } catch (e) { return { hits: null, html: `<div class="big mid">${esc(e.message)}</div>${own}` }; }
  if (!hits.length) return { hits, html: `<div class="big no">NOT FOUND in the chain. ${esc(what)} has no stamp (yet).</div><p class="note">A new stamp shows here a few minutes after it is in a block.</p>${own}` };
  const a = hits[0]; if (!/^[0-9a-f]{64}$/.test(a.tx) || !(a.h >= 0) || !(a.t > 0)) return { hits: null, html: '<div class="big mid">This explorer\'s list is damaged.</div>' };
  return { hits, html: `<div class="big"><b>STAMPED.</b> ${esc(what)} existed on ${utc(a.t)}, block <a href="${EXPLORER}block-${a.h}.html#tx-${a.tx}">${a.h}</a>.</div>${own}` };
}
export const stampSteps = (fp) => `<p class="note">Quidcoin Wallet: menu <b>Window &gt; Console</b>, paste this line, press Enter:</p>${cmd(`senddata ${fp} hex`)}<p class="note">Node in PowerShell:</p>${cmd(`q senddata ${fp} hex`)}<p class="note">The next block (about 5 minutes) holds the stamp. You pay only the small data fee, to miners.</p>`;

// ---------- signed messages (checked with the node's own signature code) ----------
let signer = null;
export async function loadSigner() { if (!signer) { const r = await fetch(new URL("quid.wasm", import.meta.url)); if (!r.ok) throw new Error("Could not load the signature checker. Reload the page."); signer = makeSigner(new Uint8Array(await r.arrayBuffer())); } return signer; }
export function goodAddress(a) { try { return !!typeOfScript(decodeAddress(a, "qd")); } catch { return false; } }
/** Call loadSigner() first. */
export function checkSig(address, signature, text) {
  try { const s = decodeAddress(address, "qd"), p = splitMessageSig(s, String(signature).replace(/\s+/g, "")); return !!p && signer.verify(typeOfScript(s), p.pk, p.sig, messageHash(text)); } catch { return false; }
}
/** A small form: the text to sign, then address + signature. Calls done(address, signature) only when the signature is right. */
export function signForm(el, text, done, saved = {}) {
  el.innerHTML = `<label>Your address (Fast addresses, qd1r, make a much smaller signature): <input type="text" class="mono" data-a spellcheck="false" autocomplete="off"></label>
<p>Sign exactly this line with that address:</p>${cmd(text)}
<p class="note">Quidcoin Wallet: <b>File &gt; Sign message</b>, paste the address and the line, then copy the signature. Node in PowerShell (copies the signature for you):</p><div data-c></div>
<label>Paste the signature here: <textarea class="mono" data-s spellcheck="false"></textarea></label><label>...or choose the signature file saved by the wallet: <input type="file" data-f></label><button data-b>Check and add the signature</button><div data-o></div>
<p class="note">Your key stays in your wallet. This page never asks for a key or for your 24 words.</p>`;
  const q = (k) => el.querySelector(`[data-${k}]`), a = q("a"), line = () => { q("c").innerHTML = cmd(`q signmessage "${goodAddress(a.value.trim()) ? a.value.trim() : "YOUR_ADDRESS"}" "${text}" | Set-Clipboard`); };
  a.value = saved.address || ""; q("s").value = saved.signature || ""; a.oninput = line; line();
  q("f").onchange = async () => { const f = q("f").files[0]; if (f) q("s").value = ((await f.text()).match(/[A-Za-z0-9+/=]{1000,}/) || [""])[0]; };
  onClick(q("b"), q("o"), async () => {
    const ad = a.value.trim(), sig = q("s").value.replace(/\s+/g, ""); if (!goodAddress(ad)) throw new Error("This is not a valid Quidcoin address (qd1r... or qd1z...).");
    await loadSigner(); if (!checkSig(ad, sig, text)) throw new Error("The signature does not match this address and this line. Copy all three again.");
    show(q("o"), '<p class="ok">The signature is right.</p>'); await done(ad, sig);
  });
}

// ---------- QR codes ----------
qrcode.stringToBytes = (s) => Array.from(P.utf8(s));
export const checkBase = () => new URL("check.html", location.href.split("#")[0]).href;
export function qrSvg(link) {
  if (link.length > 2300) throw new Error("This text is too long for a QR code. Use shorter text, or give the proof file instead.");
  const q = qrcode(0, link.length > 900 ? "L" : "M"); q.addData(link, "Byte"); q.make(); const n = q.getModuleCount(); let d = "";
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (q.isDark(y, x)) { let w = 1; while (x + w < n && q.isDark(y, x + w)) w++; d += `M${x + 4} ${y + 4}h${w}v1h-${w}z`; x += w - 1; }
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${n + 8} ${n + 8}" shape-rendering="crispEdges"><rect width="100%" height="100%" fill="#fff"/><path d="${d}" fill="#000"/></svg>`;
}
export const qrFigure = (link, caption, mm) => `<figure style="width:${mm}mm">${qrSvg(link)}<figcaption>${esc(caption)}</figcaption></figure>`;

// ---------- zip (stored, no compression) ----------
const CRC = new Uint32Array(256).map((_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1; return n; });
export function zip(files) {
  const parts = [], dir = []; let off = 0;
  for (const [name, text] of files) {
    const n = P.utf8(name), d = P.utf8(text); let c = -1; for (const x of d) c = CRC[(c ^ x) & 255] ^ (c >>> 8); c = (c ^ -1) >>> 0;
    const h = (central) => { const b = new Uint8Array(central ? 46 : 30), v = new DataView(b.buffer); let o = 4; v.setUint32(0, central ? 0x02014b50 : 0x04034b50, true); if (central) { v.setUint16(o, 20, true); o += 2; } v.setUint16(o, 20, true); v.setUint16(o + 2, 0x800, true); v.setUint16(o + 8, 0x21, true); v.setUint32(o + 10, c, true); v.setUint32(o + 14, d.length, true); v.setUint32(o + 18, d.length, true); v.setUint16(o + 22, n.length, true); if (central) v.setUint32(42, off, true); return b; };
    dir.push(h(true), n); parts.push(h(false), n, d); off += 30 + n.length + d.length;
  }
  if (files.length > 65535) throw new Error("Too many files for one zip.");
  let size = 0; for (const x of dir) size += x.length; const e = new Uint8Array(22), v = new DataView(e.buffer); v.setUint32(0, 0x06054b50, true); v.setUint16(8, files.length, true); v.setUint16(10, files.length, true); v.setUint32(12, size, true); v.setUint32(16, off, true);
  return new Blob([...parts, ...dir, e], { type: "application/zip" });
}
