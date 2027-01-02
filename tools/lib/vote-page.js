import * as P from "./proof.js";
import { $, esc, show, onClick, saveJson, safeName, readJson, download, signForm, stampSteps, stampHtml, goodAddress, loadSigner, checkSig } from "./ui.js";
const tab = (t) => { for (const b of document.querySelectorAll("[data-t]")) { $(b.dataset.t).hidden = b.dataset.t !== t; b.className = b.dataset.t === t ? "" : "alt"; } };
for (const b of document.querySelectorAll("[data-t]")) b.onclick = () => tab(b.dataset.t); tab("t1");
async function readPoll(f) { if (!f) throw new Error("Choose the vote file (.qdcpoll)."); const j = await readJson(f), poll = j.type === "quidcoin-poll" && P.parsePoll(j.text); if (!poll) throw new Error("This is not a vote file, or it is damaged."); return { text: j.text, poll, id: P.shaText(j.text) }; }
const pollHtml = (p, id) => `<table><tr><td>Question</td><td><b>${esc(p.title)}</b></td></tr><tr><td>Last day</td><td>${esc(p.closes)}</td></tr><tr><td>Members</td><td>${p.members.length}</td></tr><tr><td>Vote fingerprint</td><td class="mono">${id}</td></tr></table>`;
onClick($("mk"), $("o1"), async () => {
  const members = $("mem").value.split(/[\s,;]+/).filter(Boolean), bad = members.filter((m) => !goodAddress(m)); if (bad.length) throw new Error(`Not a valid address: ${bad[0].slice(0, 90)}${bad.length > 1 ? ` (and ${bad.length - 1} more)` : ""}`);
  const text = P.pollText({ title: $("q").value, options: $("opts").value.split("\n"), closes: $("closes").value, members }), id = P.shaText(text), poll = P.parsePoll(text);
  show($("o1"), `${pollHtml(poll, id)}${poll.members.length < members.length ? `<p class="warn">${members.length - poll.members.length} repeated addresses were removed.</p>` : ""}<p><b>1.</b> Save this file and send it to every member.</p><button id="ps">Save the vote file</button><p><b>2.</b> Stamp it before voting starts. Then nobody can change the question or the member list.</p>${stampSteps(id)}`);
  $("ps").onclick = () => saveJson(safeName(poll.title) + ".qdcpoll", { type: "quidcoin-poll", v: 1, text });
});
let cur = null;
$("p2").onchange = async () => { $("ballot").hidden = true; $("sf").innerHTML = ""; try { cur = await readPoll($("p2").files[0]); show($("o2"), pollHtml(cur.poll, cur.id) + (await stampHtml(cur.id, "This vote file")).html); $("ch").innerHTML = '<option value="">choose...</option>' + cur.poll.options.map((o, i) => `<option value="${i + 1}">${i + 1}. ${esc(o)}</option>`).join(""); $("ballot").hidden = false; } catch (e) { show($("o2"), `<p class="bad">${esc(e.message)}</p>`); } };
$("ch").onchange = () => { $("sf").innerHTML = ""; };
$("chg").onclick = () => {
  const c = +$("ch").value, p = cur; if (!c) { $("sf").innerHTML = '<p class="bad">Choose first.</p>'; return; }
  $("sf").innerHTML = `<p>You are voting: <b>${c}. ${esc(p.poll.options[c - 1])}</b></p><div id="sff"></div>`;
  signForm($("sff"), P.voteSignText(p.id, c), async (address, signature) => {
    if (!p.poll.members.includes(address)) throw new Error("The signature is right, but this address is not on the member list."); if ($("vs")) $("vs").parentElement.remove();
    $("sff").insertAdjacentHTML("beforeend", '<div><p>Save your vote and send it to the organiser. Keep a copy.</p><button id="vs">Save my vote</button></div>'); $("vs").onclick = () => saveJson(`vote-${address.slice(0, 12)}.qdcvote`, { type: "quidcoin-vote", v: 1, poll: p.id, address, choice: c, signature });
  });
};
function resultHtml(p, r) {
  const max = Math.max(1, ...r.totals), top = Math.max(...r.totals), win = p.poll.options.filter((_, i) => r.totals[i] === top);
  return `${pollHtml(p.poll, p.id)}<table>${p.poll.options.map((o, i) => `<tr><td>${esc(o)}</td><td><b>${r.totals[i]}</b><div class="bar" style="width:${Math.round((r.totals[i] / max) * 100)}%"></div></td></tr>`).join("")}</table>
<p><b>${r.counted.length}</b> of ${p.poll.members.length} members voted. ${top ? (win.length > 1 ? `Tie: ${esc(win.join(", "))}.` : `Most votes: <b>${esc(win[0])}</b>.`) : ""}</p>${r.refused.length ? `<p class="bad">Not counted: ${r.refused.length}</p><div class="mono note pre">${esc(r.refused.map((x) => `${x.address.slice(0, 80)}: ${x.why}`).join("\n"))}</div>` : ""}
<details><summary>Every counted vote</summary><div class="mono note pre">${esc(r.counted.map((v) => `${v.address}  ${p.poll.options[v.choice - 1]}`).join("\n"))}</div></details>${r.missing.length ? `<details><summary>Members with no valid vote: ${r.missing.length}</summary><div class="mono note pre">${esc(r.missing.join("\n"))}</div></details>` : ""}`;
}
onClick($("cnt"), $("o3"), async () => {
  const p = await readPoll($("p3").files[0]), votes = [], broken = []; if (!$("v3").files.length) throw new Error("Choose the votes you received.");
  for (const f of $("v3").files) { try { const v = await readJson(f); if (v.type !== "quidcoin-vote") throw 0; votes.push({ poll: v.poll, address: v.address, choice: v.choice, signature: v.signature }); } catch { broken.push({ address: f.name, why: "not a vote file" }); } }
  await loadSigner(); const r = P.countVotes(p.poll, p.id, votes, checkSig); r.refused.push(...broken);
  const text = JSON.stringify({ type: "quidcoin-result", v: 1, poll: p.text, votes: votes.filter((v) => p.poll.members.includes(v.address)) }, null, 1) + "\n", fp = P.shaText(text);
  show($("o3"), `${resultHtml(p, r)}<p><b>Save the result and give it to all members</b>, so they can check it.</p><button id="rs">Save the result file</button><p>Then stamp it, so it can't be changed later:</p>${stampSteps(fp)}`);
  $("rs").onclick = () => { download(safeName(p.poll.title) + ".qdcresult", text, "application/json"); };
});
onClick($("chk"), $("o4"), async () => {
  const f = $("r4").files[0]; if (!f) throw new Error("Choose the result file."); const j = await readJson(f), poll = j.type === "quidcoin-result" && Array.isArray(j.votes) && P.parsePoll(j.poll); if (!poll) throw new Error("This is not a result file, or it is damaged.");
  const p = { poll, id: P.shaText(j.poll) }; await loadSigner(); const r = P.countVotes(poll, p.id, j.votes, checkSig);
  show($("o4"), `${resultHtml(p, r)}<label>Is my vote in? Paste your address: <input type="text" class="mono" id="me"></label><div id="meo"></div><h3>The vote file (question and member list)</h3>${(await stampHtml(p.id, "The vote file")).html}<h3>This result file</h3>${(await stampHtml(await P.hashFile(f), "This result file")).html}`);
  $("me").oninput = () => { const a = $("me").value.trim(), v = r.counted.find((x) => x.address === a); show($("meo"), !a ? "" : v ? `<p class="ok">Yes. Counted as: ${esc(poll.options[v.choice - 1])}</p>` : `<p class="bad">${poll.members.includes(a) ? "This member has no counted vote here." : "This address is not on the member list."}</p>`); };
});
