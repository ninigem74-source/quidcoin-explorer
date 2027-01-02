import * as P from "./proof.js";
import { $, show, onClick, readJson, checkBase, qrFigure, stampHtml, stampSteps, download } from "./ui.js";
$("base").value = checkBase();
onClick($("go"), $("out"), async () => {
  const f = $("f").files[0]; if (!f) throw new Error("Choose a file first."); const base = $("base").value.trim().split("#")[0]; if (!/^https?:\/\/\S+$/.test(base)) throw new Error("The web address must start with https://");
  let link, fp, what, extra = "";
  if (/\.qdc(batch|sheet|salt|poll|vote)\b/i.test(f.name)) throw new Error("Choose the document itself, its .qdcproof or a .qdcnotice.");
  if (/\.qdcproof(\.|$)/i.test(f.name)) { const p = await readJson(f); fp = P.proofRoot(p); if (!fp) throw new Error("This proof is damaged."); link = P.proofLink(p); what = "This item"; }
  else if (/\.qdcnotice(\.|$)/i.test(f.name)) { const n = await readJson(f); if (!P.parseNotice(n.text)) throw new Error("This notice is damaged."); fp = P.shaText(n.text); link = P.noticeLink(fp); what = "This notice"; extra = `<p class="warn">A signature is too big for a QR code. The code finds the notice only if it is in the files folder of the site it opens. Otherwise the page asks for the notice file.</p>`; }
  else { fp = await P.hashFile(f, (n) => show($("out"), `<p class="note">Reading the file: ${n}%</p>`)); link = P.stampLink(fp, f.name); what = "This file"; }
  const st = await stampHtml(fp, what); show($("qrs"), qrFigure(base + "#" + link, $("cap").value, +$("mm").value)); $("png").hidden = $("print").hidden = false;
  show($("out"), st.html + (st.hits && !st.hits.length ? `<p>You can print the code now, but stamp it first or the check will say "not found":</p>${stampSteps(fp)}` : "") + extra);
});
$("print").onclick = () => window.print();
$("png").onclick = () => { const svg = $("qrs").querySelector("svg"), im = new Image(); im.onload = () => { const c = document.createElement("canvas"); c.width = c.height = 1200; const x = c.getContext("2d"); x.imageSmoothingEnabled = false; x.drawImage(im, 0, 0, 1200, 1200); c.toBlob((b) => download("check-code.png", b, "image/png")); }; const s = svg.cloneNode(true); s.setAttribute("width", 1200); s.setAttribute("height", 1200); im.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(new XMLSerializer().serializeToString(s)); };
