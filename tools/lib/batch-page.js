import * as P from "./proof.js";
import { $, esc, show, onClick, readJson } from "./ui.js";
import { openBatch } from "./batchview.js";
const pick = (a, b) => [...$(a).files, ...$(b).files], pathOf = (f) => f.webkitRelativePath || f.name;
async function previousRoot(input) { const f = input.files[0]; if (!f) return null; const j = await readJson(f); if (j.type === "quidcoin-batch") return P.Batch.fromJSON(j).root; if (P.sheetCover(j)) return j.root; throw new Error("The batch before this one must be a .qdcbatch or .qdcsheet file."); }
async function hashAll(files, out) { const o = []; for (let i = 0; i < files.length; i++) { const f = files[i]; if (i % 20 === 0 || f.size > 4e6) { show(out, `<p class="note">Reading file ${i + 1} of ${files.length}</p>`); await new Promise((r) => setTimeout(r)); } let h; try { h = await P.hashFile(f); } catch { throw new Error(`Could not read "${pathOf(f)}".`); } o.push({ name: pathOf(f), size: f.size, sha256: h }); } return o; }
const view = (b, base, saved) => { openBatch($("view"), b, base, saved); $("view").scrollIntoView({ behavior: "smooth" }); };
onClick($("go"), $("out"), async () => {
  const files = pick("files", "folder"); if (!files.length) throw new Error("Choose some files first.");
  const previous = await previousRoot($("prev")), items = await hashAll(files, $("out")); const note = P.oneLine($("note").value);
  show($("out"), ""); view(new P.Batch({ cover: { issuer: $("issuer").value, note, previous }, items }), note || "batch", false);
});
$("open").onchange = async () => { try { const f = $("open").files[0]; if (!f) return; const b = P.Batch.fromJSON(await readJson(f)); show($("oout"), '<p class="ok">Opened.</p>'); view(b, f.name.replace(/( \(\d+\))?\.qdcbatch.*$/, ""), true); } catch (e) { show($("oout"), `<p class="bad">${esc(e.message)}</p>`); } };
onClick($("cgo"), $("cout"), async () => {
  const bf = $("cb").files[0], files = pick("cf", "cd"); if (!bf || !files.length) throw new Error("Choose the batch file and the files.");
  const b = P.Batch.fromJSON(await readJson(bf)); if (b.items[0].text !== undefined) throw new Error("This batch holds records, not files."); const now = await hashAll(files, $("cout"));
  const byHash = new Map(), left = new Set(b.items.keys()), list = { changed: [], moved: [], extra: [] }; let same = 0;
  const take = (i) => left.delete(i); b.items.forEach((x, i) => { if (!byHash.has(x.sha256)) byHash.set(x.sha256, []); byHash.get(x.sha256).push(i); });
  const base = (s) => s.split("/").pop(), rest = [];
  for (const f of now) { const c = (byHash.get(f.sha256) || []).filter((i) => left.has(i)), e = c.find((i) => b.items[i].name === f.name) ?? c.find((i) => base(b.items[i].name) === base(f.name)) ?? c[0]; if (e === undefined) rest.push(f); else { take(e); same++; if (base(b.items[e].name) !== base(f.name)) list.moved.push(`${b.items[e].name} is now ${f.name}`); } }
  for (const f of rest) { const l = [...left], e = l.find((i) => b.items[i].name === f.name) ?? l.find((i) => base(b.items[i].name) === base(f.name)); if (e === undefined) list.extra.push(f.name); else { take(e); list.changed.push(f.name); } }
  const missing = [...left].map((i) => b.items[i].name), block = (t, a, c) => (a.length ? `<p class="${c}">${t}: ${a.length}</p><div class="mono note pre">${esc(a.slice(0, 200).join("\n"))}${a.length > 200 ? "\n..." : ""}</div>` : "");
  const good = !list.changed.length && !missing.length;
  show($("cout"), `<div class="big ${good ? "" : "no"}">${good ? `All ${same} files in the batch are here and unchanged.` : `${same} of ${b.items.length} files are here and unchanged.`}</div>${block("Changed", list.changed, "bad")}${block("Missing", missing, "bad")}${block("Not in the batch", list.extra, "warn")}${block("Same content, new name", list.moved, "warn")}<p class="mono note">Batch fingerprint ${b.root}</p><p><a class="btn alt" href="check.html#${P.stampLink(b.root, "batch " + bf.name)}">See when this batch was stamped</a></p>`);
});
