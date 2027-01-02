import * as P from "./proof.js";
import { $, esc, show, onClick, readJson, stampHtml, loadSigner, checkSig } from "./ui.js";
const out = $("res");
/** A sheet or notice kept in the files folder of this same site, if there is one. */
async function siteFile(name) { try { const r = await fetch("files/" + name, { cache: "no-store" }); return r.ok ? await r.json() : null; } catch { return null; } }
function signerHtml(address, ok, name) {
  const want = $("want").value.trim(); if (!ok) return `<div class="big no"><b>WRONG SIGNATURE.</b> Don't trust who this says it is from.</div>`;
  const cmp = want ? (want === address ? '<p class="ok">This is the official address you typed.</p>' : '<p class="bad">This is NOT the official address you typed. It may be a fake.</p>') : `<p class="warn">Compare this address with the one on the official website of "${esc(name)}". Anyone can type any name.</p>`;
  return `<div class="big ${want && want !== address ? "no" : ""}"><b>SIGNED</b> by address <span class="mono">${esc(address)}</span></div>${cmp}`;
}
async function sheetHtml(s, root) {
  const c = P.sheetCover(s); if (!c || (root && s.root !== root)) return '<p class="bad">The signed sheet does not belong to this proof.</p>';
  let h = `<table><tr><td>Issuer (typed)</td><td>${esc(c.issuer)}</td></tr><tr><td>Note</td><td>${esc(c.note)}</td></tr><tr><td>Items in the batch</td><td>${c.items.toLocaleString("en")}</td></tr>${c.previous ? `<tr><td>Batch before this</td><td class="mono"><a href="#${P.stampLink(c.previous, "earlier batch")}">${c.previous}</a></td></tr>` : ""}</table>`;
  if (s.signature) { await loadSigner(); h += signerHtml(s.address, checkSig(s.address, s.signature, P.batchSignText(s.root)), c.issuer); } else h += '<p class="warn">This sheet is not signed, so it does not show who made it.</p>';
  return h;
}
async function noticeHtml(n) {
  const p = P.parseNotice(n.text); if (!p) throw new Error("This notice is damaged."); const fp = P.shaText(n.text); await loadSigner(); const ok = checkSig(n.address, n.signature, P.noticeSignText(fp));
  return `${signerHtml(n.address, ok, p.from)}<div class="box"><h3>${esc(p.title)}</h3><p class="note">From (typed): ${esc(p.from)}. Date (typed): ${esc(p.date)}</p><div class="pre">${esc(p.body)}</div></div>${(await stampHtml(fp, "This notice")).html}`;
}
async function proofHtml(p, files, sheet) {
  const root = P.proofRoot(p); if (!root) return '<div class="big no"><b>NOT VALID.</b> This proof is damaged or was changed.</div>';
  let h = "", match = true;
  if (p.text !== undefined) h += `<p>This is the exact text that was listed. <b>Compare it with what you hold:</b></p><div class="box pre" id="rec">${esc(p.text)}</div>`;
  else if (files.length) { const f = files[0], got = await P.hashFile(f, (n) => show(out, `<p class="note">Reading the file: ${n}%</p>`)); match = got === p.sha256; h += match ? `<p class="ok">"${esc(f.name)}" is exactly the file in this proof.</p>` : `<div class="big no"><b>DIFFERENT FILE.</b> "${esc(f.name)}" is not the file in this proof. It was changed, or it is another file.</div>`; if (!match) return h; }
  else h += `<p>This proof is for a file called <b>${esc(p.name)}</b> (${Number(p.size).toLocaleString("en")} bytes).</p><p class="warn">Choose that file below and press Check, to see if it is really the same file.</p>`;
  const st = await stampHtml(root, p.text !== undefined ? "This text" : files.length ? "This file" : "The file in this proof"); h = st.html.split('<p class="note">')[0] + h;
  const s = sheet || (await siteFile(root + ".qdcsheet")); h += "<h2>Who made it?</h2>" + (s ? await sheetHtml(s, root) : '<p class="warn">Not shown here. The proof alone does not say who made it. Ask the issuer for their signed sheet (.qdcsheet) and choose it below.</p>');
  return h + `<p class="note">On your own node: <span class="mono">q findstamp ${root}</span></p>`;
}
let link = null; // proof from the address bar, kept while the person adds a file or sheet
async function run(files) {
  show(out, '<p class="note">Checking...</p>'); let proof = null, sheet = null, notice = null; const plain = [];
  for (const f of files) {
    if (/\.qdc(proof|sheet|notice)(\.|$)/i.test(f.name)) { const j = await readJson(f); if (j.type === "quidcoin-proof") proof = j; else if (j.type === "quidcoin-sheet") sheet = j; else if (j.type === "quidcoin-notice") notice = j; else throw new Error(`"${f.name}" is not a proof file.`); }
    else if (/\.qdc(batch)(\.|$)/i.test(f.name)) throw new Error("This is a whole batch. Open it on the batch page."); else if (/\.qdc(poll|vote|result)(\.|$)/i.test(f.name)) throw new Error("Open this file on the member vote page."); else if (/\.qdcsalt(\.|$)/i.test(f.name)) throw new Error("For a private stamp, use the page \"Check a file\"."); else plain.push(f);
  }
  if (plain.length > 1) throw new Error("Choose one file at a time.");
  if (notice) { if (link && link.type === "notice-link" && link.fp !== P.shaText(notice.text || "")) throw new Error("This is not the notice from the QR code."); return show(out, await noticeHtml(notice)); }
  proof = proof || (link && link.type === "quidcoin-proof" ? link : null); if (proof) return show(out, await proofHtml(proof, plain, sheet));
  if (sheet) return show(out, (P.sheetCover(sheet) ? (await stampHtml(sheet.root, "This batch")).html : "") + (await sheetHtml(sheet)));
  if (plain.length) { const fp = await P.hashFile(plain[0], (n) => show(out, `<p class="note">Reading the file: ${n}%</p>`)), same = link && link.type === "stamp" ? link.fp === fp : null;
    return show(out, (same === null ? "" : same ? '<p class="ok">This is exactly the file from the QR code.</p>' : '<div class="big no"><b>DIFFERENT FILE.</b> This is not the file from the QR code. It was changed, or it is another file.</div>') + (same === false ? "" : (await stampHtml(fp, `"${plain[0].name}"`)).html)); }
  if (link && link.type === "stamp") return show(out, (await stampHtml(link.fp, link.name ? `A file called "${link.name}"` : "This")).html + '<p class="warn">To see if your copy is the same, choose the file below and press Check.</p>');
  if (link) { const n = await siteFile(link.fp + ".qdcnotice"); if (n && P.shaText(n.text || "") === link.fp) return show(out, await noticeHtml(n)); return show(out, (await stampHtml(link.fp, "This notice")).html + '<p class="warn">The notice itself is not kept on this site. Choose the notice file (.qdcnotice) below to read and check it.</p>'); }
  throw new Error("Choose a file first.");
}
onClick($("go"), out, () => run([...$("f").files]));
async function fromLink() { link = null; if (location.hash.length < 2) return; $("f").value = ""; try { link = P.parseLink(location.hash); await run([]); } catch (e) { show(out, `<div class="big no">${esc(e.message === "bad link" || e instanceof TypeError || e.name === "InvalidCharacterError" ? "This link is damaged or incomplete. Scan the code again." : e.message)}</div>`); } }
window.addEventListener("hashchange", fromLink); fromLink();
