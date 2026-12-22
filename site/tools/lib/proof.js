// Quidcoin proof formats: batch, proof, sheet, notice, poll, vote. MIT licence.
// Everything here is plain SHA-256, so anyone can write their own checker. The rules are on index.html#rules.

// ---------- SHA-256 (streaming, any file size) ----------
const K = new Uint32Array([0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2]);
export class Sha {
  constructor() { this.h = new Uint32Array([0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19]); this.buf = new Uint8Array(64); this.n = 0; this.len = 0; this.w = new Uint32Array(64); }
  block(b, o) {
    const w = this.w, H = this.h; let i, t1, t2;
    for (i = 0; i < 16; i++) w[i] = (b[o+4*i] << 24) | (b[o+4*i+1] << 16) | (b[o+4*i+2] << 8) | b[o+4*i+3];
    for (i = 16; i < 64; i++) { const x = w[i-15], y = w[i-2]; w[i] = (((x>>>7)|(x<<25))^((x>>>18)|(x<<14))^(x>>>3)) + w[i-16] + (((y>>>17)|(y<<15))^((y>>>19)|(y<<13))^(y>>>10)) + w[i-7] | 0; }
    let a = H[0], bb = H[1], c = H[2], d = H[3], e = H[4], f = H[5], g = H[6], k = H[7];
    for (i = 0; i < 64; i++) {
      t1 = k + (((e>>>6)|(e<<26))^((e>>>11)|(e<<21))^((e>>>25)|(e<<7))) + ((e&f)^(~e&g)) + K[i] + w[i] | 0;
      t2 = (((a>>>2)|(a<<30))^((a>>>13)|(a<<19))^((a>>>22)|(a<<10))) + ((a&bb)^(a&c)^(bb&c)) | 0;
      k = g; g = f; f = e; e = d + t1 | 0; d = c; c = bb; bb = a; a = t1 + t2 | 0;
    }
    H[0] += a; H[1] += bb; H[2] += c; H[3] += d; H[4] += e; H[5] += f; H[6] += g; H[7] += k;
  }
  update(d) {
    let i = 0; const L = d.length; this.len += L;
    if (this.n) { while (this.n < 64 && i < L) this.buf[this.n++] = d[i++]; if (this.n < 64) return this; this.block(this.buf, 0); this.n = 0; }
    for (; i + 64 <= L; i += 64) this.block(d, i);
    while (i < L) this.buf[this.n++] = d[i++];
    return this;
  }
  digest() {
    const bits = this.len * 8, p = new Uint8Array(((this.n + 9 + 63) >> 6) * 64 - this.n), v = new DataView(p.buffer);
    p[0] = 0x80; v.setUint32(p.length - 8, Math.floor(bits / 4294967296)); v.setUint32(p.length - 4, bits >>> 0);
    this.update(p); const out = new Uint8Array(32), o = new DataView(out.buffer);
    for (let i = 0; i < 8; i++) o.setUint32(4 * i, this.h[i]);
    return out;
  }
}
const enc = new TextEncoder();
export const utf8 = (s) => enc.encode(s);
export const sha = (...parts) => { const s = new Sha(); for (const p of parts) s.update(p); return s.digest(); };
export const shaText = (t) => hex(sha(utf8(t)));
export async function hashFile(file, progress) {
  const s = new Sha(), C = 4 << 20;
  for (let o = 0; o < file.size; o += C) { s.update(new Uint8Array(await file.slice(o, o + C).arrayBuffer())); if (progress && file.size > C) progress(Math.min(100, Math.round((o + C) * 100 / file.size))); }
  return hex(s.digest());
}

// ---------- small encoders ----------
export const hex = (b) => Array.from(b, (x) => x.toString(16).padStart(2, "0")).join("");
export const isHex = (s, bytes) => typeof s === "string" && s.length === bytes * 2 && /^[0-9a-f]*$/.test(s);
export const unhex = (s) => { const b = new Uint8Array(s.length / 2); for (let i = 0; i < b.length; i++) b[i] = parseInt(s.substr(2 * i, 2), 16); return b; };
export const b64u = (b) => { let s = ""; for (const x of b) s += String.fromCharCode(x); return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, ""); };
export const unb64u = (s) => { if (!/^[A-Za-z0-9_-]*$/.test(s)) throw new Error("bad link"); const t = atob(s.replace(/-/g, "+").replace(/_/g, "/")); return Uint8Array.from(t, (c) => c.charCodeAt(0)); };
export const randomHex = (n) => { const b = new Uint8Array(n); crypto.getRandomValues(b); return hex(b); };
/** One clean line: no line breaks or control characters. */
export const oneLine = (s) => String(s || "").replace(/[\u0000-\u001f\u007f\u2028\u2029]+/g, " ").trim();
/** Same text on every computer: \n line ends, no spaces at line ends, no empty lines at the end. */
export const cleanText = (s) => String(s || "").replace(/\r\n?/g, "\n").split("\n").map((l) => l.replace(/\s+$/, "")).join("\n").replace(/\n+$/, "").normalize("NFC");

// ---------- hash tree (the RFC 6962 shape) ----------
const T0 = Uint8Array.of(0), T1 = Uint8Array.of(1);
const leafHash = (saltHex, contentHex) => sha(T0, unhex(saltHex), unhex(contentHex));
const nodeHash = (l, r) => sha(T1, l, r);
export function buildTree(leaves) {
  const levels = [leaves];
  while (levels[levels.length - 1].length > 1) {
    const a = levels[levels.length - 1], up = [];
    for (let i = 0; i < a.length; i += 2) up.push(i + 1 < a.length ? nodeHash(a[i], a[i + 1]) : a[i]);
    levels.push(up);
  }
  return levels;
}
export function treePath(levels, i) {
  const out = [];
  for (let k = 0; k < levels.length - 1; k++, i >>= 1) { const s = i ^ 1; if (s < levels[k].length) out.push(hex(levels[k][s])); }
  return out;
}
export function rootFromPath(leaf, index, count, path) {
  if (!Number.isInteger(index) || !Number.isInteger(count) || index < 0 || index >= count || count > 0x7fffffff) return null;
  let h = leaf, i = index, w = count, p = 0;
  while (w > 1) {
    if ((i ^ 1) < w) { if (p >= path.length || !isHex(path[p], 32)) return null; const s = unhex(path[p++]); h = i & 1 ? nodeHash(s, h) : nodeHash(h, s); }
    i >>= 1; w = (w + 1) >> 1;
  }
  return p === path.length ? hex(h) : null;
}

// ---------- batch ----------
export const coverText = (c) => `Quidcoin batch v1\nissuer: ${oneLine(c.issuer) || "not stated"}\nnote: ${oneLine(c.note) || "none"}\nitems: ${c.items}\nprevious: ${c.previous || "none"}`;
export function parseCover(t) {
  const m = /^Quidcoin batch v1\nissuer: ([^\n]*)\nnote: ([^\n]*)\nitems: (\d+)\nprevious: (none|[0-9a-f]{64})$/.exec(t || "");
  return m && { issuer: m[1], note: m[2], items: +m[3], previous: m[4] === "none" ? null : m[4] };
}
export const batchSignText = (root) => "Quidcoin batch v1 " + root;
export const contentOf = (it) => (it.text !== undefined ? shaText(it.text) : it.sha256);
export class Batch {
  /** items: [{name,size,sha256}] or [{text}]. Salts are added when missing. */
  constructor({ cover, coverSalt, items, address, signature }) {
    if (!items.length) throw new Error("The batch is empty.");
    this.items = items.map((x) => ({ ...x, salt: x.salt || randomHex(16) }));
    this.cover = typeof cover === "string" ? cover : coverText({ ...cover, items: items.length });
    this.coverSalt = coverSalt || randomHex(16); this.address = address || ""; this.signature = signature || "";
    const c = parseCover(this.cover); if (!c || c.items !== items.length) throw new Error("The batch file is damaged (cover).");
    for (const it of this.items) if (!isHex(it.salt, 16) || !isHex(contentOf(it), 32)) throw new Error("The batch file is damaged (item).");
    const leaves = [leafHash(this.coverSalt, shaText(this.cover))]; for (const it of this.items) leaves.push(leafHash(it.salt, contentOf(it)));
    this.levels = buildTree(leaves); this.root = hex(this.levels[this.levels.length - 1][0]); this.count = leaves.length;
  }
  get info() { return parseCover(this.cover); }
  toJSON() { return { type: "quidcoin-batch", v: 1, root: this.root, cover: this.cover, coverSalt: this.coverSalt, items: this.items, ...(this.signature ? { address: this.address, signature: this.signature } : {}) }; }
  static fromJSON(j) { if (j.type !== "quidcoin-batch" || !Array.isArray(j.items)) throw new Error("This is not a batch file."); const b = new Batch(j); if (b.root !== j.root) throw new Error("The batch file was changed or is damaged: its fingerprint does not match."); return b; }
  proof(i) { const it = this.items[i]; return { type: "quidcoin-proof", v: 1, root: this.root, ...(it.text !== undefined ? { text: it.text } : { name: it.name, size: it.size, sha256: it.sha256 }), salt: it.salt, index: i + 1, count: this.count, path: treePath(this.levels, i + 1) }; }
  sheet() { return { type: "quidcoin-sheet", v: 1, root: this.root, cover: this.cover, salt: this.coverSalt, count: this.count, path: treePath(this.levels, 0), address: this.address, signature: this.signature }; }
}
/** The batch fingerprint a proof leads to, or null when the proof is damaged. */
export function proofRoot(p) {
  if (!p || !isHex(p.salt, 16) || !Array.isArray(p.path) || !(p.index >= 1) || !isHex(contentOf(p), 32)) return null;
  const r = rootFromPath(leafHash(p.salt, contentOf(p)), p.index, p.count, p.path);
  return r && (p.root === undefined || p.root === r) ? r : null;
}
/** The cover of a sheet when it really belongs to the batch, else null. The signature is checked separately. */
export function sheetCover(s) {
  if (!s || s.type !== "quidcoin-sheet" || !isHex(s.salt, 16) || !Array.isArray(s.path) || typeof s.cover !== "string") return null;
  const c = parseCover(s.cover); if (!c || c.items + 1 !== s.count) return null;
  return rootFromPath(leafHash(s.salt, shaText(s.cover)), 0, s.count, s.path) === s.root ? c : null;
}

// ---------- links for QR codes: everything after # stays in the browser ----------
const joinPath = (p) => { const b = new Uint8Array(p.length * 32); p.forEach((h, i) => b.set(unhex(h), 32 * i)); return b64u(b); };
const splitPath = (s) => { const b = unb64u(s), o = []; if (b.length % 32) throw new Error("bad link"); for (let i = 0; i < b.length; i += 32) o.push(hex(b.slice(i, i + 32))); return o; };
export function proofLink(p) {
  const head = p.text !== undefined ? ["t1", b64u(utf8(p.text))] : ["f1", b64u(utf8(p.name)), b64u(unhex(p.sha256)), p.size];
  return [...head, b64u(unhex(p.salt)), p.index, p.count, joinPath(p.path)].join(".");
}
export const stampLink = (fp, name) => ["s1", b64u(unhex(fp)), b64u(utf8(name || ""))].join(".");
export const noticeLink = (fp) => ["n1", b64u(unhex(fp))].join(".");
export function parseLink(h) {
  const a = String(h).replace(/^#/, "").split("."), dec = new TextDecoder("utf-8", { fatal: true }), num = (x) => { if (!/^\d{1,16}$/.test(x)) throw new Error("bad link"); return +x; };
  const fp = (x) => { const r = hex(unb64u(x)); if (!isHex(r, 32)) throw new Error("bad link"); return r; };
  const tail = (t) => ({ type: "quidcoin-proof", v: 1, salt: hex(unb64u(t[0])), index: num(t[1]), count: num(t[2]), path: splitPath(t[3]) });
  if (a[0] === "t1" && a.length === 6) return { text: dec.decode(unb64u(a[1])), ...tail(a.slice(2)) };
  if (a[0] === "f1" && a.length === 8) return { name: dec.decode(unb64u(a[1])), sha256: fp(a[2]), size: num(a[3]), ...tail(a.slice(4)) };
  if (a[0] === "s1" && a.length === 3) return { type: "stamp", fp: fp(a[1]), name: dec.decode(unb64u(a[2])) };
  if (a[0] === "n1" && a.length === 2) return { type: "notice-link", fp: fp(a[1]) };
  throw new Error("bad link");
}

// ---------- signed notice ----------
export const noticeText = (n) => cleanText(`Quidcoin notice v1\nfrom: ${oneLine(n.from)}\ndate: ${oneLine(n.date)}\ntitle: ${oneLine(n.title)}\n\n${cleanText(n.body)}`);
export function parseNotice(t) { const m = /^Quidcoin notice v1\nfrom: ([^\n]*)\ndate: ([^\n]*)\ntitle: ([^\n]*)(?:\n\n([\s\S]*))?$/.exec(t || ""); return m && { from: m[1], date: m[2], title: m[3], body: m[4] || "" }; }
export const noticeSignText = (fp) => "Quidcoin notice v1 " + fp;

// ---------- vote ----------
export function pollText(p) {
  const opts = p.options.map(oneLine).filter(Boolean), mem = [...new Set(p.members)].sort();
  if (!oneLine(p.title)) throw new Error("Write the question."); if (opts.length < 2) throw new Error("Give at least 2 choices."); if (new Set(opts).size !== opts.length) throw new Error("Two choices are the same.");
  if (!mem.length) throw new Error("Add the members' addresses.");
  return `Quidcoin poll v1\nquestion: ${oneLine(p.title)}\ncloses: ${oneLine(p.closes) || "not stated"}\n${opts.map((o, i) => `choice ${i + 1}: ${o}`).join("\n")}\nmembers: ${mem.length}\n${mem.join("\n")}`;
}
export function parsePoll(t) {
  const L = String(t || "").split("\n"); if (L[0] !== "Quidcoin poll v1" || !/^question: ./.test(L[1] || "") || !/^closes: /.test(L[2] || "")) return null;
  const options = []; let i = 3; for (; i < L.length; i++) { const m = /^choice (\d+): (.+)$/.exec(L[i]); if (!m) break; if (+m[1] !== options.length + 1) return null; options.push(m[2]); }
  const m = /^members: (\d+)$/.exec(L[i] || ""), members = L.slice(i + 1); if (!m || +m[1] !== members.length || new Set(members).size !== members.length || options.length < 2) return null;
  return { title: L[1].slice(10), closes: L[2].slice(8), options, members };
}
export const voteSignText = (pollId, choice) => `Quidcoin vote v1 ${pollId} ${choice}`;
/** votes: [{address, choice, signature}], check(address, signature, text) -> true/false. One vote per listed member. */
export function countVotes(poll, pollId, votes, check) {
  const members = new Set(poll.members), seen = new Map(), refused = [];
  for (const v of votes) {
    const why = !v || !members.has(v.address) ? "not on the member list" : v.poll !== undefined && v.poll !== pollId ? "for a different vote" : !Number.isInteger(v.choice) || v.choice < 1 || v.choice > poll.options.length ? "no such choice" : !check(v.address, v.signature, voteSignText(pollId, v.choice)) ? "signature is wrong" : "";
    if (why) { refused.push({ address: String((v && v.address) || "?"), why }); continue; }
    if (!seen.has(v.address)) seen.set(v.address, new Map()); seen.get(v.address).set(v.choice, v);
  }
  const totals = poll.options.map(() => 0), counted = [];
  for (const [address, c] of seen) { if (c.size > 1) { refused.push({ address, why: "signed two different choices, so neither is counted" }); continue; } const v = [...c.values()][0]; totals[v.choice - 1]++; counted.push(v); }
  counted.sort((a, b) => (a.address < b.address ? -1 : 1));
  return { totals, counted, refused, missing: poll.members.filter((m) => !seen.has(m)) };
}

// ---------- rows (paste from a spreadsheet, or CSV) ----------
export function parseRows(t) {
  t = String(t).replace(/^\ufeff/, "").replace(/\r\n?/g, "\n"); const sep = t.split("\n")[0].includes("\t") ? "\t" : ",", rows = []; let row = [], f = "", q = false;
  for (let i = 0; i < t.length; i++) {
    const c = t[i];
    if (q) { if (c === '"') { if (t[i + 1] === '"') { f += '"'; i++; } else q = false; } else f += c; }
    else if (c === '"' && f === "") q = true; else if (c === sep) { row.push(f); f = ""; } else if (c === "\n") { row.push(f); rows.push(row); row = []; f = ""; } else f += c;
  }
  row.push(f); rows.push(row); return rows.map((r) => r.map(oneLine)).filter((r) => r.some(Boolean));
}
/** First row = column names. Each later row becomes "Name: value" lines. */
export function rowsToTexts(rows) { const [h, ...rest] = rows; return rest.map((r) => h.map((n, i) => (r[i] ? `${n || "column " + (i + 1)}: ${r[i]}` : "")).filter(Boolean).join("\n")).filter(Boolean).map((t) => t.normalize("NFC")); }
