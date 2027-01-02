#!/usr/bin/env python3
# Quidcoin explorer (phone / Linux version). Python 3 standard library only.
# Under development. Built with AI assistance. No guarantees.
# Serves a read-only explorer on http://127.0.0.1:27380 ; Tor maps the explorer onion to it.
#   python3 explorer.py
# Read-only: it only calls a fixed list of reading RPC commands. No JavaScript in the pages.
# Text that people put in transactions is hidden (you would be publishing other people's text).
import base64, datetime, html, json, os, re, threading, time, urllib.error, urllib.parse, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DATADIR = os.environ.get("QDC_DATADIR", "/root/qdc/data")
RPCPORT = int(os.environ.get("QDC_RPCPORT", "27332"))
PORT = int(os.environ.get("QDC_EXPLORER_PORT", "27380"))
BLOCKS = 25
FORK = int(os.environ.get("QDC_FORK_HEIGHT", "3000"))        # from here: version bit 0x100 = SHA-256d
UPDATE_HEIGHT = int(os.environ.get("QDC_UPDATE_HEIGHT", "9999"))  # >0 shows an "update before block N" banner until N
SITE = os.environ.get("QDC_SITE_URL", "https://ninigem74-source.github.io/quidcoin-explorer/")  # public copy with the stamp/draw/uses pages
HIDE_TEXT = os.environ.get("QDC_HIDE_TEXT", "") == "1"
CAUTION = "Written by users of the chain, not checked by anyone. May contain abusive or offensive language."
ALLOWED = {"getblockchaininfo", "getnetworkhashps", "getmempoolinfo", "getrawmempool", "gettxoutsetinfo",
           "getblockhash", "getblock", "getblockheader", "getblockstats", "getconnectioncount", "getrawtransaction", "scantxoutset"}
ADDR_RE = re.compile(r"^(qd|qdrt)1[02-9ac-hj-np-z]{20,120}$")
HEX64 = re.compile(r"^[0-9a-f]{64}$")

class NodeError(Exception): pass

def auth():
    ck = os.path.join(DATADIR, ".cookie")
    if os.path.exists(ck):
        return open(ck).read().strip()
    u = p = ""
    for line in open(os.path.join(DATADIR, "quidcoin.conf")):
        k, _, v = line.strip().partition("=")
        if k.strip() == "rpcuser": u = v.strip()
        if k.strip() == "rpcpassword": p = v.strip()
    return u + ":" + p

_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
def rpc(method, *params):
    if method not in ALLOWED: raise NodeError("not allowed")
    body = json.dumps({"jsonrpc": "1.0", "id": "x", "method": method, "params": list(params)}).encode()
    req = urllib.request.Request("http://127.0.0.1:%d/" % RPCPORT, data=body, headers={
        "Content-Type": "application/json", "Authorization": "Basic " + base64.b64encode(auth().encode()).decode()})
    try:
        r = _opener.open(req, timeout=120).read()
    except urllib.error.HTTPError as e:
        r = e.read()
    except Exception:
        raise NodeError("node not reachable or busy")
    try: j = json.loads(r)
    except ValueError: raise NodeError("node not reachable or busy")
    if j.get("error"): raise NodeError("Node says: " + j["error"]["message"])
    return j["result"]

E = lambda s: html.escape("" if s is None else str(s))
def amt(v): return "?" if v is None else ("%.8f" % v).rstrip("0").rstrip(".") + " QDC"
def utime(t): return datetime.datetime.fromtimestamp(int(t), datetime.timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC")
def num(v): return "%.6g" % float(v)
def hashrate(v):
    v = float(v); u = ["H/s", "kH/s", "MH/s", "GH/s", "TH/s", "PH/s"]; i = 0
    while v >= 1000 and i < 5: v /= 1000; i += 1
    return ("%.2f" % v).rstrip("0").rstrip(".") + " " + u[i]
def nbytes(n):
    n = float(n)
    if n < 1024: return "%d B" % n
    if n < 1048576: return ("%.1f" % (n / 1024)).rstrip("0").rstrip(".") + " KB"
    return ("%.2f" % (n / 1048576)).rstrip("0").rstrip(".") + " MB"
def short(h): h = str(h); return h if len(h) <= 20 else h[:10] + "..." + h[-8:]
def algo(b): return "SHA-256d" if b["height"] >= FORK and int(b.get("version", 0)) & 0x100 else "RandomX"
def bitswork(bits):
    n = int(bits, 16); e = n >> 24; m = n & 0xffffff
    return 0 if m == 0 else 2 ** 256 / (m * 256 ** (e - 3))
def atype(ad):
    ad = str(ad)
    if ad.startswith("qd1r"): return ' <span class="tag f">Fast</span>'
    if ad.startswith("qd1z"): return ' <span class="tag v">Vault</span>'
    return ""
def opdata(hx):
    b = bytes.fromhex(hx); i = 1; out = b""
    while i < len(b):
        op = b[i]; i += 1
        if 1 <= op <= 75: n = op
        elif op == 76: n = b[i]; i += 1
        elif op == 77: n = int.from_bytes(b[i:i + 2], "little"); i += 2
        elif op == 78: n = int.from_bytes(b[i:i + 4], "little"); i += 4
        else: continue
        out += b[i:i + n]; i += n
    return out
def istext(d):
    t = d.decode("utf-8", "replace")
    bad = sum(1 for c in t if (ord(c) < 32 and c not in "\t\n\r") or ord(c) == 127 or c == "\ufffd")
    if len(d) == 32 and bad: return False
    return bool(d) and bad <= max(1, len(t) / 50)
def hidden_text(t, n):
    t = "".join(c if (ord(c) >= 32 or c in "\t\n\r") and ord(c) != 127 else "." for c in t)
    return '<details><summary>Show message (%d bytes)</summary><div class="note">%s</div><div class="txt">%s</div></details>' % (n, CAUTION, E(t))
def datahtml(hx):
    if hx.startswith("6a24aa21a9ed"): return "data (witness commitment)"
    if not hx.startswith("6a"): return "data"
    d = opdata(hx)
    if not d: return "data (empty)"
    if HIDE_TEXT: return "text/data (%d bytes, hidden)" % len(d)
    if istext(d): return '<span class="tag t">Text</span> ' + hidden_text(d.decode("utf-8", "replace")[:1000000], len(d))
    if len(d) == 32: return '<span class="tag t">Fingerprint</span> <span class="mono">%s</span>' % d.hex()
    return '<span class="tag t">Data</span> %d bytes: %s%s' % (len(d), d[:64].hex(), "..." if len(d) > 64 else "")
def a(href, text): return E(text) if not href else '<a href="%s">%s</a>' % (E(href), E(text))
def lblock(h): return "/block/%s" % h
def ltx(txid, bh=None): return "/tx/%s" % txid + ("?b=%s" % bh if bh else "")
def laddr(x): return "/address/%s" % x

CSS = """body{font-family:Segoe UI,Arial,sans-serif;margin:0;background:#f6f6f4;color:#222}
header{background:#2b2b2b;color:#f2d27a;padding:10px 16px}header a{color:#f2d27a;text-decoration:none;font-weight:bold}
header a:first-child::before{content:"";display:inline-block;width:30px;height:30px;margin-right:9px;vertical-align:-9px;background:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 512 512'%3E%3Ccircle cx='256' cy='256' r='248' fill='%23A98BE8'/%3E%3Ccircle cx='256' cy='256' r='222' fill='%23D2BFFA'/%3E%3Cg transform='translate(256 256) scale(0.44) translate(-404 -530)' fill='none' stroke='%233A1D78' stroke-width='100' stroke-linecap='round' stroke-linejoin='round'%3E%3Cpath d='M500 155 C590 155 648 225 648 312 C648 440 505 515 420 588 C365 634 292 634 237 590 C187 550 160 495 160 440 C160 350 240 288 320 233 C380 192 440 155 500 155 Z'/%3E%3Cpath d='M370 468 L462 903'/%3E%3C/g%3E%3C/svg%3E") center/contain no-repeat}
main{max-width:1000px;margin:0 auto;padding:12px}.note{font-size:13px;color:#666}
table{border-collapse:collapse;width:100%;background:#fff;margin:8px 0 16px}
td,th{border:1px solid #ddd;padding:5px 7px;text-align:left;font-size:14px;vertical-align:top}
th{background:#eee}.mono{font-family:Consolas,monospace;word-break:break-all}
.cards{display:flex;flex-wrap:wrap;gap:8px}.card{background:#fff;border:1px solid #ddd;padding:8px 12px;min-width:150px}
.card b{display:block;font-size:18px}a{color:#1a5fb4}form input{padding:5px;width:70%;max-width:520px}
.tag{font-size:11px;padding:1px 6px;border-radius:9px;white-space:nowrap}.tag.f{background:#cfe9ff}.tag.v{background:#f6e3a8}.tag.t{background:#e6dcff}
.txt{white-space:pre-wrap;word-break:break-word}.warn{background:#ffe1e1;border:1px solid #e0565b;padding:10px;margin:10px 0}
.btn{display:inline-block;margin:4px 6px 4px 0;padding:8px 14px;background:#7d5ab6;color:#fff;border-radius:6px;text-decoration:none}"""

def page(title, body, refresh=0):
    meta = '<meta http-equiv="refresh" content="%d">' % refresh if refresh else ""
    search = ('<form action="/search" method="get"><input name="q" placeholder="Block height, block hash, '
              'transaction id or qd1 address"> <button>Search</button></form>')
    return ('<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">%s'
            '<title>%s</title><style>%s</style></head><body><header><a href="/">Quidcoin explorer</a></header><main>%s%s'
            '<p class="note">Under development. Built with AI assistance. No guarantees.</p></main></body></html>') % (meta, E(title), CSS, search, body)

_supply = {"v": None, "t": 0}
def index_page():
    ci = rpc("getblockchaininfo")
    try: hr = hashrate(rpc("getnetworkhashps", 60))
    except NodeError: hr = "?"
    mp = rpc("getmempoolinfo")
    if time.time() - _supply["t"] > 120:
        try: _supply["v"] = rpc("gettxoutsetinfo", "none")["total_amount"]; _supply["t"] = time.time()
        except NodeError: pass
    o = []
    tip = ci["blocks"]
    if UPDATE_HEIGHT and tip < UPDATE_HEIGHT:
        o.append('<div class="warn"><b>UPDATE BEFORE BLOCK %d:</b> Latest version: 0.6.2. Please use this one: <a href="https://github.com/ninigem74-source/quidcoin#download-version-062">download 0.6.2</a>. It is the fixed version of 0.6 and 0.6.1. On 0.5 or older you must update, or your node can stop following the chain at block %d. Coins, keys, supply and rewards do not change. <b>%d blocks left.</b> Why and how: <a href="https://github.com/ninigem74-source/quidcoin#block-9999-update-hard-fork">GitHub</a> &middot; <a href="https://bitcointalk.org/index.php?topic=5602219.msg67499244#msg67499244">BitcoinTalk</a></div>' % (UPDATE_HEIGHT, UPDATE_HEIGHT, UPDATE_HEIGHT - tip))
    for w in (ci.get("warnings") or []):
        if w: o.append('<div class="warn"><b>Node warning:</b> %s</div>' % E(w))
    if SITE:
        o.append('<p><a class="btn" href="%swallet/index.html">Web wallet</a><a class="btn" href="/nodes">Nodes and seeds</a><a class="btn" href="%stools/index.html">Tools: stamp, draw, vote and more</a></p>' % (E(SITE), E(SITE)))
    try: peers = rpc("getconnectioncount")
    except NodeError: peers = "?"
    # per-algo hashrate from the last day of headers
    hd = rpc("getblockheader", ci["bestblockhash"]); hdrs = [hd]
    while hd.get("previousblockhash") and len(hdrs) < 600 and hdrs[0]["time"] - hd["time"] < 86400:
        hd = rpc("getblockheader", hd["previousblockhash"]); hdrs.append(hd)
    span = max(600, hdrs[0]["time"] - hdrs[-1]["time"])
    algos = ""
    for al in ("RandomX", "SHA-256d"):
        hs = [h for h in hdrs if algo(h) == al]
        if hs: algos += '<div class="card">%s hashrate<b>%s</b>difficulty %s &middot; %d blocks, last %.1f h</div>' % (al, hashrate(sum(bitswork(h["bits"]) for h in hs) / span), num(hs[0]["difficulty"]), len(hs), span / 3600)
        else: algos += '<div class="card">%s<b>not yet</b>starts at block %d</div>' % (al, FORK)
    o += ['<div class="cards">',
         '<div class="card">Height<b>%s</b></div>' % ci["blocks"],
         algos, '<div class="card">Peers<b>%s</b>connected to this node</div>' % peers,
         '<div class="card">Difficulty<b>%s</b></div>' % num(ci["difficulty"]),
         '<div class="card">Network hashrate<b>%s</b></div>' % hr,
         '<div class="card">Mempool<b>%s tx</b>%s</div>' % (mp["size"], nbytes(mp["bytes"])),
         '<div class="card">Coins in existence<b>%s</b></div>' % amt(_supply["v"]),
         '<div class="card">Chain size<b>%s</b></div>' % nbytes(ci.get("size_on_disk", 0)),
         '</div><p class="note">Hashrate is estimated from the last 60 blocks. Updated %s.</p>' % utime(time.time())]
    if mp["size"]:
        o.append("<h3>Waiting transactions</h3><table><tr><th>Transaction</th></tr>")
        for t in rpc("getrawmempool")[:50]: o.append('<tr><td class="mono">%s</td></tr>' % a(ltx(t), t))
        o.append("</table>")
    o.append('<h3>Latest blocks</h3><table><tr><th>Height</th><th>Time</th><th>Algo</th><th>Transactions</th><th>Size</th><th>Hash</th></tr>')
    h = ci["bestblockhash"]; n = 0
    while h and n < BLOCKS:
        b = rpc("getblock", h, 1)
        o.append('<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td class="mono">%s</td></tr>' % (
            a(lblock(b["hash"]), b["height"]), utime(b["time"]), algo(b), b["nTx"], nbytes(b["size"]), a(lblock(b["hash"]), short(b["hash"]))))
        h = b.get("previousblockhash"); n += 1
    o.append('</table><h3>Check a fingerprint</h3><p class="note">Paste the SHA-256 of a file to see if and when it was written into the chain.</p>'
             '<form action="/fingerprint" method="get"><input name="h" placeholder="SHA-256 fingerprint"> <button>Check</button></form>')
    return page("Quidcoin explorer", "".join(o), 60)

def txhtml(tx, bh=None):
    o = ['<table id="tx-%s"><tr><th colspan="2" class="mono">Transaction %s</th></tr>' % (E(tx["txid"]), a(ltx(tx["txid"], bh), tx["txid"]))]
    fee = " &middot; fee %s" % amt(tx["fee"]) if tx.get("fee") is not None else ""
    o.append('<tr><td colspan="2" class="note">Size %s &middot; weight %s%s</td></tr><tr><td style="width:50%%"><b>From</b><br>' % (nbytes(tx["size"]), tx["weight"], fee))
    for i in tx["vin"]:
        if "coinbase" in i: o.append("New coins (block reward)<br>"); continue
        pv = i.get("prevout"); who = "previous output"; am = ""
        if pv:
            ad = pv.get("scriptPubKey", {}).get("address")
            if ad: who = a(laddr(ad), ad) + atype(ad)
            am = " " + amt(pv.get("value"))
        o.append('<span class="mono">%s</span>%s<br><span class="note mono">%s:%s</span><br>' % (who, am, a(ltx(i["txid"]), short(i["txid"])), i["vout"]))
    o.append("</td><td><b>To</b><br>")
    for v in tx["vout"]:
        spk = v["scriptPubKey"]
        if spk.get("address"): who = a(laddr(spk["address"]), spk["address"]) + atype(spk["address"])
        elif spk.get("type") == "nulldata": who = datahtml(spk.get("hex", ""))
        else: who = E(spk.get("type"))
        o.append('<span class="mono">%s</span> %s<br>' % (who, amt(v["value"])))
    o.append("</td></tr></table>")
    return "".join(o)

def getblock3(h):
    try: return rpc("getblock", h, 3)
    except NodeError: return rpc("getblock", h, 2)

def block_page(ident):
    if ident.isdigit() and len(ident) <= 9: ident = rpc("getblockhash", int(ident))
    b = getblock3(ident)
    p = ['<h2>Block %d</h2><table>' % b["height"],
         '<tr><th>Hash</th><td class="mono">%s</td></tr>' % E(b["hash"]),
         '<tr><th>Time</th><td>%s</td></tr>' % utime(b["time"]),
         '<tr><th>Transactions</th><td>%s</td></tr>' % b["nTx"],
         '<tr><th>Size</th><td>%s (weight %s)</td></tr>' % (nbytes(b["size"]), b["weight"]),
         '<tr><th>Mined with</th><td>%s</td></tr>' % algo(b),
         '<tr><th>Difficulty (%s)</th><td>%s</td></tr>' % (algo(b), num(b["difficulty"])),
         '<tr><th>Confirmations</th><td>%s</td></tr>' % b["confirmations"],
         '<tr><th>Previous</th><td class="mono">%s</td></tr>' % (a(lblock(b["previousblockhash"]), b["previousblockhash"]) if b.get("previousblockhash") else ""),
         '<tr><th>Next</th><td class="mono">%s</td></tr></table><h3>Transactions</h3>' % (a(lblock(b["nextblockhash"]), b["nextblockhash"]) if b.get("nextblockhash") else "")]
    for k, tx in enumerate(b["tx"]):
        if k >= 200: p.append("<p>... more transactions not shown.</p>"); break
        p.append(txhtml(tx, b["hash"]))
    return page("Block %d" % b["height"], "".join(p))

def tx_page(txid, bh):
    tx = None; where = "Waiting in the mempool (not in a block yet)."
    if bh:
        b = getblock3(bh)
        tx = next((t for t in b["tx"] if t["txid"] == txid), None)
        where = "In block %s." % a(lblock(bh), b["height"])
    else:
        for verb in (2, 1):
            try: tx = rpc("getrawtransaction", txid, verb); break
            except NodeError: pass
        if tx and tx.get("blockhash"): where = "In block %s." % a(lblock(tx["blockhash"]), short(tx["blockhash"]))
    if not tx:
        return page("Not found", "<p>Transaction not found. Open it from its block page.</p>")
    return page("Transaction", "<h2>Transaction</h2><p>%s</p>%s" % (where, txhtml(tx, bh)))

_scan_lock = threading.Lock(); _last_scan = [0.0]
def address_page(ad):
    with _scan_lock:
        if time.time() - _last_scan[0] < 10:
            return page("Busy", "<p>An address was looked up a moment ago. Please wait 10 seconds and reload.</p>")
        _last_scan[0] = time.time()
        r = rpc("scantxoutset", "start", ["addr(%s)" % ad])
    us = sorted(r.get("unspents", []), key=lambda u: -u["height"])
    o = ['<h2>Address</h2><p class="mono">%s</p><div class="cards"><div class="card">Balance<b>%s</b></div>' % (E(ad), amt(r.get("total_amount"))),
         '<div class="card">Unspent outputs<b>%d</b></div></div>' % len(us),
         '<p class="note">Shows coins the address holds now (not its full history). New mined coins can be spent after 500 blocks.</p>',
         '<table><tr><th>Transaction</th><th>Block</th><th>Amount</th></tr>']
    for u in us[:200]:
        o.append('<tr><td class="mono">%s:%s</td><td>%s</td><td>%s</td></tr>' % (a("/tx/%s?h=%d" % (u["txid"], u["height"]), short(u["txid"])), u["vout"], a(lblock(u["height"]), u["height"]), amt(u["amount"])))
    o.append("</table>")
    return page("Address", "".join(o))

_fp = {"upto": -1, "map": {}, "nodes": {}}; _fp_lock = threading.Lock()
NODE_RE = re.compile(r"^qdcnode:(([a-z2-7]{56}\.onion)|(\d{1,3}(\.\d{1,3}){3})|(\[[0-9a-f:]{2,39}\]))(:\d{1,5})?$")
def nodes_page():
    fingerprint_lookup("")   # brings the index up to date
    cut = time.time() - 30 * 86400
    rows = sorted([(v, k) for k, v in _fp["nodes"].items() if v[2] >= cut], reverse=True)
    o = ['<h2>Nodes announced on chain</h2><p class="note">Anyone can announce a node, and nobody approves it. These addresses were written into the chain by their owners in the last 30 days, and every node reads them by itself. They may be offline, and the list is not checked. A node can\'t steal coins or change the rules, because your node checks every block itself.</p>']
    if not rows: o.append("<p>No node announced in the last 30 days.</p>")
    else:
        o.append("<table><tr><th>Node</th><th>Block</th><th>Announced</th><th>Line for quidcoin.conf</th></tr>")
        for (h, txid, t), ad in rows:
            o.append('<tr><td class="mono">%s</td><td>%s</td><td>%s</td><td class="mono">addnode=%s</td></tr>' % (E(ad), a(lblock(h), h), utime(t), E(ad)))
        o.append("</table>")
    o.append('<h3>Become a seed (no permission needed)</h3><ol><li>Run a node that stays online. Since 0.4 it uses Tor by default, so it has an onion address.</li>'
             '<li><b>Wallet:</b> File &gt; Network and sharing &gt; <b>Announce</b>. This writes qdcnode:&lt;your address&gt; into the chain for a small data fee (from block 5555 about 0.07 QDC).</li>'
             '<li><b>Node with a wallet (command line):</b> quidcoin-cli getnetworkinfo shows your address under localaddresses. Then: quidcoin-cli senddata qdcnode:&lt;address&gt;:27333</li>'
             '<li>Announce again about every 3 weeks, because nodes only use announcements from the last 30 days.</li></ol>'
             '<p class="note">A clearnet announcement publishes your IP address. Use Tor if you don\'t want that. A brand-new node needs one first peer (addnode) to download the chain; after that it learns the announced nodes by itself.</p>')
    return page("Nodes", "".join(o))
def fingerprint_lookup(h):
    # index every 32-byte data output once (from block FORK - 1000 on), then only new blocks
    with _fp_lock:
        tip = rpc("getblockchaininfo")["blocks"]
        start = max(_fp["upto"] + 1, 0)
        for ht in range(start, tip + 1):
            b = rpc("getblock", rpc("getblockhash", ht), 2)
            for tx in b["tx"][1:]:
                for v in tx["vout"]:
                    if v["scriptPubKey"].get("type") == "nulldata":
                        d = opdata(v["scriptPubKey"].get("hex", ""))
                        if len(d) == 32: _fp["map"].setdefault(d.hex(), (b["height"], tx["txid"], b["time"]))
                        try: t = d.decode("ascii").strip().lower()
                        except UnicodeDecodeError: t = ""
                        if len(d) <= 120 and NODE_RE.match(t):
                            ad = t[8:]
                            if not re.search(r":\d+$", ad) or re.match(r"^\[[^\]]*\]$", ad): ad += ":27333"
                            _fp["nodes"][ad] = (b["height"], tx["txid"], b["time"])
            _fp["upto"] = ht
        return _fp["map"].get(h)

def route(path):
    u = urllib.parse.urlsplit(path); p = u.path; qs = urllib.parse.parse_qs(u.query)
    if p in ("/", "/index.html"): return 200, index_page()
    m = re.match(r"^/block/([0-9a-f]{64}|\d{1,9})$", p)
    if m: return 200, block_page(m.group(1))
    m = re.match(r"^/tx/([0-9a-f]{64})$", p)
    if m:
        bh = (qs.get("b") or [""])[0]
        hq = (qs.get("h") or [""])[0]
        if not HEX64.match(bh) and re.match(r"^\d{1,9}$", hq):
            try: bh = rpc("getblockhash", int(hq))
            except NodeError: pass
        return 200, tx_page(m.group(1), bh if HEX64.match(bh) else None)
    if p == "/nodes": return 200, nodes_page()
    if p == "/fingerprint":
        h = (qs.get("h") or [""])[0].strip().lower()
        if not HEX64.match(h): return 200, page("Fingerprint", "<p>Type the 64-character SHA-256 of the file.</p>")
        hit = fingerprint_lookup(h)
        if not hit: return 200, page("Fingerprint", '<h2>Not found</h2><p class="mono">%s</p><p>This fingerprint is not in the chain.</p>' % h)
        return 200, page("Fingerprint", '<h2>Fingerprint found</h2><p class="mono">%s</p><p>Recorded in block %s at %s. %s</p>' % (h, a(lblock(hit[0]), hit[0]), utime(hit[2]), a("/tx/%s?h=%d" % (hit[1], hit[0]), "Open the transaction")))
    m = re.match(r"^/address/(.+)$", p)
    if m and ADDR_RE.match(m.group(1).lower()): return 200, address_page(m.group(1).lower())
    if p == "/search":
        s = (qs.get("q") or [""])[0].strip().lower()
        if re.match(r"^\d{1,9}$", s): return 200, block_page(s)
        if HEX64.match(s):
            try: return 200, block_page(s)
            except NodeError: return 200, tx_page(s, None)
        if ADDR_RE.match(s): return 200, address_page(s)
        return 200, page("Not found", "<p>Type a block height, a block hash, a transaction id or a qd1 address.</p>")
    return 404, page("Not found", "<p>Page not found.</p>")

_cache = {"t": 0, "html": ""}; _cache_lock = threading.Lock()
class Handler(BaseHTTPRequestHandler):
    server_version = "explorer"; sys_version = ""
    timeout = 10
    def log_message(self, *a): pass
    def do_HEAD(self): self.do_GET(head=True)
    def do_GET(self, head=False):
        try:
            if self.path == "/" and time.time() - _cache["t"] < 15:
                code, body = 200, _cache["html"]
            else:
                code, body = route(self.path)
                if self.path == "/" and code == 200:
                    with _cache_lock: _cache["t"] = time.time(); _cache["html"] = body
        except NodeError as e:
            code, body = 200, page("Not found", "<p>Not found: %s</p>" % E(e))
        except Exception:
            code, body = 200, page("Not found", "<p>Not found.</p>")
        data = body.encode("utf-8")
        try:
            self.send_response(code)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; img-src data:; form-action 'self'")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.send_header("Referrer-Policy", "no-referrer")
            self.end_headers()
            if not head: self.wfile.write(data)
        except Exception: pass

class Server(ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 32

if __name__ == "__main__":
    while True:   # never exit: restart the server if something goes wrong
        try:
            print("Quidcoin explorer on http://127.0.0.1:%d" % PORT, flush=True)
            Server(("127.0.0.1", PORT), Handler).serve_forever()
        except Exception as e:
            print("explorer error, restarting in 10 s:", e, flush=True); time.sleep(10)
