// Steps shown after a batch is made or opened: save, stamp, sign, hand out proofs and QR codes, check a folder.
import * as P from "./proof.js";
import { $, esc, show, onClick, download, saveJson, safeName, stampSteps, stampHtml, signForm, checkBase, qrFigure, zip } from "./ui.js";

export function openBatch(el, b, base, saved) {
  const n = b.items.length, isText = b.items[0].text !== undefined, file = safeName(base), info = b.info;
  el.innerHTML = `<h2>Your batch: ${n.toLocaleString("en")} ${isText ? "records" : "files"}</h2>
<div class="box"><table><tr><td>Issuer</td><td>${esc(info.issuer)}</td></tr><tr><td>Note</td><td>${esc(info.note)}</td></tr><tr><td>Batch before this</td><td class="mono">${info.previous || "none"}</td></tr><tr><td>Batch fingerprint</td><td class="mono">${b.root}</td></tr></table><div id="bst"></div><button class="alt" id="bchk">Is it stamped yet?</button></div>
<h2>Step 1. Save the batch file</h2><div class="box"><p>Keep <b>${esc(file)}.qdcbatch</b> safe, with a copy somewhere else. It can make every proof again. ${isText ? "It holds all your records in plain text, so don't publish it." : "It holds file names, not the files."} <b>If you lose it before giving out the proofs, nothing in this batch can be proved.</b></p><button id="bsave">Save the batch file</button> <span id="bsaved" class="note"></span></div>
<div id="brest" ${saved ? "" : "hidden"}>
<h2>Step 2. Stamp it, once</h2><div class="box"><p>One small stamp covers all ${n.toLocaleString("en")}.</p>${stampSteps(b.root)}</div>
<h2>Step 3. Sign it (optional)</h2><div class="box"><p>A stamp shows <b>when</b>. A signature also shows <b>which address</b> made the batch. Put that address on your official website or letterhead, so people can compare it.</p><div id="bsig"></div><div id="bsheet" hidden><p>Save the signed sheet and let people download it from your own website. It shows only the issuer line, the note and the count, never your ${isText ? "records" : "file names"}.</p><button id="bshs">Save the signed sheet</button> <button class="alt" id="bagain">Save the batch file again, now with the signature</button></div></div>
<h2>Step 4. Give out the proofs</h2><div class="box"><p>Each ${isText ? "record" : "file"} has its own small proof. A proof shows nothing about the others.</p>
<button id="bzip">Save all proofs (zip)</button> <button class="alt" id="bcsv">Save all QR links (CSV)</button><div id="bzo"></div>
<label>QR codes to print, from number <input type="number" id="qf" min="1" max="${n}" value="1"> to <input type="number" id="qt" min="1" max="${n}" value="${Math.min(n, 100)}"></label>
<label>Size on paper: <select id="qs"><option value="30">3 cm</option><option value="40" selected>4 cm</option><option value="60">6 cm</option></select></label>
<label><input type="checkbox" id="qc" checked> Print the ${isText ? "record" : "file name"} under each code</label>
<label>Web address the codes open: <input type="text" id="qb" class="mono" value="${esc(checkBase())}"></label>
<button id="qgo">Show QR codes</button> <button class="alt" id="qp" hidden>Print</button><div id="qo"></div><p class="note">The code holds the ${isText ? "record's text" : "file's name and fingerprint"}, so anyone who scans it can read that. Print one and test it with a phone before you print many.</p></div></div>
<div id="qrs" class="qrs print" hidden></div>`;
  const link = (i) => { const u = $("qb").value.trim().split("#")[0]; if (!/^https?:\/\/\S+$/.test(u)) throw new Error("The web address must start with https://"); return u + "#" + P.proofLink(b.proof(i)); };
  const save = () => saveJson(file + ".qdcbatch", b.toJSON());
  onClick($("bchk"), $("bst"), async () => show($("bst"), (await stampHtml(b.root, "This batch")).html));
  $("bsave").onclick = () => { save(); $("bsaved").textContent = "Saved to your Downloads. Check that it is there."; $("brest").hidden = false; };
  const signed = () => { $("bsheet").hidden = !b.signature; };
  signForm($("bsig"), P.batchSignText(b.root), (a, s) => { b.address = a; b.signature = s; signed(); }, b); signed();
  $("bshs").onclick = () => saveJson(b.root + ".qdcsheet", b.sheet()); $("bagain").onclick = save;
  const label = (i) => String(i + 1).padStart(String(n).length, "0");
  onClick($("bzip"), $("bzo"), async () => {
    const out = []; for (let i = 0; i < n; i++) { out.push([`${label(i)}-${safeName((isText ? b.items[i].text.split("\n")[0] : b.items[i].name.split("/").pop()))}.qdcproof`, JSON.stringify(b.proof(i), null, 1) + "\n"]); if (i % 500 === 499) { show($("bzo"), `<p class="note">${i + 1} of ${n}</p>`); await new Promise((r) => setTimeout(r)); } }
    download(file + "-proofs.zip", zip(out)); show($("bzo"), '<p class="ok">Saved. Give each person only their own proof.</p>');
  });
  onClick($("bcsv"), $("bzo"), async () => {
    const q = (s) => '"' + (/^[=+\-@\t]/.test(s) ? "'" : "") + s.replace(/"/g, '""') + '"'; const rows = ["number,item,link"]; for (let i = 0; i < n; i++) rows.push(`${i + 1},${q(isText ? b.items[i].text.replace(/\n/g, "; ") : b.items[i].name)},${q(link(i))}`);
    download(file + "-qr-links.csv", "\ufeff" + rows.join("\r\n") + "\r\n", "text/csv"); show($("bzo"), '<p class="ok">Saved. Label printers can use this list.</p>');
  });
  onClick($("qgo"), $("qo"), async () => {
    const f = +$("qf").value, t = +$("qt").value, mm = +$("qs").value; if (!(f >= 1 && t >= f && t <= n)) throw new Error("Choose numbers from 1 to " + n + "."); if (t - f >= 300) throw new Error("Show at most 300 at a time.");
    let h = "", longest = 0; for (let i = f - 1; i < t; i++) { const l = link(i); longest = Math.max(longest, l.length); h += qrFigure(l, $("qc").checked ? (isText ? b.items[i].text : b.items[i].name) : "", mm); }
    show($("qrs"), h); $("qp").hidden = false; const small = longest / (mm * mm) > 0.42;
    show($("qo"), small ? '<p class="warn">These codes are dense for this size. Choose a bigger size or shorter text, and test with a phone.</p>' : '<p class="ok">Ready below.</p>'); $("qrs").scrollIntoView({ behavior: "smooth" });
  });
  $("qp").onclick = () => window.print();
}
