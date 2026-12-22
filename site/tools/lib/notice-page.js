import * as P from "./proof.js";
import { $, show, onClick, saveJson, safeName, signForm, stampSteps } from "./ui.js";
const d = new Date(); $("date").value = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
let notice = null; const hide = () => { $("sign").hidden = $("done").hidden = true; notice = null; };
for (const k of ["from", "date", "title", "body"]) $(k).addEventListener("input", hide); // an edit needs a new signature
onClick($("go"), $("out"), async () => {
  hide(); if (!P.oneLine($("from").value) || !P.oneLine($("title").value) || !P.cleanText($("body").value)) throw new Error("Fill in the name, title and message.");
  const text = P.noticeText({ from: $("from").value, date: $("date").value, title: $("title").value, body: $("body").value }), fp = P.shaText(text); show($("out"), ""); $("sign").hidden = false;
  signForm($("sf"), P.noticeSignText(fp), (address, signature) => { notice = { type: "quidcoin-notice", v: 1, text, address, signature }; $("done").hidden = false; show($("st"), stampSteps(fp)); $("save").onclick = () => saveJson(safeName(P.oneLine($("title").value)) + ".qdcnotice", notice); });
  $("sign").scrollIntoView({ behavior: "smooth" });
});
