# Quidcoin explorer - small, read-only block explorer. Pure Windows PowerShell 5.1, no installs.
# Under development. Built with AI assistance. No guarantees.
#
#   Live site (for Tor and this laptop):  .\explorer.ps1
#        serves http://127.0.0.1:27380  (Tor maps your explorer onion to this port)
#   Public mirror (GitHub Pages):         .\explorer.ps1 -Mirror
#        every 15 minutes builds plain HTML pages and uploads them over Tor
#   Look at the mirror pages first:       .\explorer.ps1 -Preview
#        writes them to C:\Quidcoin\explorer\preview (open index.html), uploads nothing
#
# Text that people put in transactions is shown (add -HideText to hide it). You are publishing other people's text.
# Read-only: it only calls a fixed list of reading RPC commands on your node. No JavaScript in the pages.
param(
    [switch]$Mirror, [switch]$Preview, [switch]$Once, [switch]$ShowText, [switch]$HideText, [int]$ForkHeight = 3000,
    [string]$SiteUrl = "https://ninigem74-source.github.io/quidcoin-explorer/",   # your public copy (for the buttons on the onion site)
    [string]$DataDir = "C:\Quidcoin\data",
    [int]$RpcPort = 27332,
    [string]$Cookie = "",
    [int]$Port = 27380,
    [string]$Repo = "ninigem74-source/quidcoin-explorer",
    [string]$Branch = "gh-pages",
    [string]$TokenFile = "C:\Quidcoin\explorer\github-token.txt",
    [string]$Curl = "curl.exe",
    [string]$TorSocks = "127.0.0.1:9050",
    [int]$Minutes = 15,
    [int]$Blocks = 25,
    [string]$OutDir = "C:\Quidcoin\explorer\preview"
)
$ErrorActionPreference = "Stop"
$Inv = [System.Globalization.CultureInfo]::InvariantCulture
Add-Type -AssemblyName System.Numerics
[System.Net.ServicePointManager]::Expect100Continue = $false
if (-not $Cookie) { $Cookie = Join-Path $DataDir ".cookie" }
$script:Static = $false      # $true while building the mirror pages (links become file names)

# ---------- node RPC (reading commands only) ----------
$AllowedRpc = @("getblockchaininfo","getnetworkhashps","getmempoolinfo","getrawmempool","gettxoutsetinfo",
                "getblockhash","getblock","getblockheader","getblockstats","getconnectioncount","getcanaryinfo","getrawtransaction","getmempoolentry","scantxoutset")
function Rpc([string]$method, [object[]]$params = @()) {
    if ($AllowedRpc -notcontains $method) { throw "RPC $method not allowed" }
    if (Test-Path $Cookie) { $auth = [System.IO.File]::ReadAllText($Cookie).Trim() }
    else {   # no cookie: use rpcuser/rpcpassword from quidcoin.conf (setup-node.ps1 writes them there)
        $conf = Get-Content (Join-Path $DataDir "quidcoin.conf")
        $u = (@($conf | Where-Object { $_ -match '^\s*rpcuser\s*=' })[0] -split '=', 2)[1].Trim()
        $pw = (@($conf | Where-Object { $_ -match '^\s*rpcpassword\s*=' })[0] -split '=', 2)[1].Trim()
        $auth = "${u}:${pw}"
    }
    $body = @{ jsonrpc = "1.0"; id = "x"; method = $method; params = @($params) } | ConvertTo-Json -Compress -Depth 5
    $req = [System.Net.HttpWebRequest]::Create("http://127.0.0.1:$RpcPort/")
    $req.Method = "POST"; $req.ContentType = "application/json"; $req.Proxy = $null; $req.Timeout = 60000
    $req.Headers.Add("Authorization", "Basic " + [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes($auth)))
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
    $s = $req.GetRequestStream(); $s.Write($bytes, 0, $bytes.Length); $s.Close()
    try { $resp = $req.GetResponse() } catch [System.Net.WebException] {
        $resp = $_.Exception.Response
        if ($null -eq $resp) { throw "Node not reachable on port $RpcPort. Is quidcoind running?" }
    }
    $rd = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
    $text = $rd.ReadToEnd(); $rd.Close(); $resp.Close()
    $j = ConvertFrom-Json $text
    if ($null -ne $j.error) { throw ("Node says: " + $j.error.message) }
    return $j.result
}

# ---------- small helpers ----------
function Esc($s) { if ($null -eq $s) { return "" }; return [System.Net.WebUtility]::HtmlEncode([string]$s) }
function Amt($v) { if ($null -eq $v) { return "?" }; return ([decimal]$v).ToString("0.########", $Inv) + " QDC" }
function UTime($t) { return [DateTimeOffset]::FromUnixTimeSeconds([long]$t).UtcDateTime.ToString("yyyy-MM-dd HH:mm:ss 'UTC'", $Inv) }
function Num($v) { return ([double]$v).ToString("G6", $Inv) }
function HashRate($v) {
    $v = [double]$v; $u = @("H/s","kH/s","MH/s","GH/s","TH/s","PH/s"); $i = 0
    while ($v -ge 1000 -and $i -lt 5) { $v = $v / 1000; $i++ }
    return $v.ToString("0.##", $Inv) + " " + $u[$i]
}
function Bytes($n) { $n = [double]$n; if ($n -lt 1024) { return "$n B" }; if ($n -lt 1048576) { return ($n/1024).ToString("0.#",$Inv) + " KB" }; return ($n/1048576).ToString("0.##",$Inv) + " MB" }
function Short($h) { $h = [string]$h; if ($h.Length -le 20) { return $h }; return $h.Substring(0,10) + "..." + $h.Substring($h.Length-8) }
# Links: live site uses paths, the mirror uses file names (only the newest blocks exist there).
function LBlock($height, $hash) { if ($script:Static) { return "block-$height.html" }; return "/block/$hash" }
function LTx($txid, $blockhash, $height) {
    if ($script:Static) { if (HasPage $height) { return "block-$height.html#tx-$txid" }; return "" }
    if ($blockhash) { return "/tx/$txid" + "?b=$blockhash" }; return "/tx/$txid"
}
function LAddr($a) { if ($script:Static) { return "address-$a.html" }; return "/address/$a" }
function A($href, $text) { if (-not $href) { return (Esc $text) }; return "<a href=`"$(Esc $href)`">$(Esc $text)</a>" }

# Quidcoin symbol for the browser tab
$TabIcon = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 512 512'><circle cx='256' cy='256' r='252' fill='#D2BFFA'/><g transform='translate(256 256) scale(0.5) translate(-404 -530)' fill='none' stroke='#3A1D78' stroke-width='118' stroke-linecap='round' stroke-linejoin='round'><path d='M500 155 C590 155 648 225 648 312 C648 440 505 515 420 588 C365 634 292 634 237 590 C187 550 160 495 160 440 C160 350 240 288 320 233 C380 192 440 155 500 155 Z'/><path d='M370 468 L462 903'/></g></svg>"
$Css = @"
body{font-family:Segoe UI,Arial,sans-serif;margin:0;background:#11131f;color:#e8e8ee}
header{background:#1d1f31;padding:12px 16px;border-bottom:1px solid #2c2f4a}header a{color:#f2d27a;text-decoration:none;font-weight:bold;font-size:18px}
header a:first-child::before{content:"";display:inline-block;width:30px;height:30px;margin-right:9px;vertical-align:-9px;background:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 512 512'%3E%3Ccircle cx='256' cy='256' r='248' fill='%23A98BE8'/%3E%3Ccircle cx='256' cy='256' r='222' fill='%23D2BFFA'/%3E%3Cg transform='translate(256 256) scale(0.44) translate(-404 -530)' fill='none' stroke='%233A1D78' stroke-width='100' stroke-linecap='round' stroke-linejoin='round'%3E%3Cpath d='M500 155 C590 155 648 225 648 312 C648 440 505 515 420 588 C365 634 292 634 237 590 C187 550 160 495 160 440 C160 350 240 288 320 233 C380 192 440 155 500 155 Z'/%3E%3Cpath d='M370 468 L462 903'/%3E%3C/g%3E%3C/svg%3E") center/contain no-repeat}
main{max-width:1100px;margin:0 auto;padding:12px}a{color:#8ab4ff}
.note{font-size:13px;color:#9a9cb4}h2,h3{color:#fff;font-weight:600}
table{border-collapse:collapse;width:100%;background:#1d1f31;margin:8px 0 16px;border-radius:6px;overflow:hidden}
td,th{border-bottom:1px solid #2c2f4a;padding:7px 9px;text-align:left;font-size:14px;vertical-align:top}
th{background:#24273d;color:#b9bbd4;font-weight:600}.mono{font-family:Consolas,monospace;word-break:break-all}
.cards{display:flex;flex-wrap:wrap;gap:10px;margin:10px 0}.card{background:#1d1f31;border-radius:8px;padding:10px 14px;min-width:150px;flex:1;color:#9a9cb4;font-size:13px}
.card b{display:block;font-size:20px;color:#fff;margin:3px 0}
.chain{display:flex;gap:12px;overflow-x:auto;padding:14px 0 6px}.cube{min-width:118px;height:118px;padding:8px;box-sizing:border-box;border-radius:6px;
background:linear-gradient(160deg,#7d5ab6,#3c2b6b);color:#fff;font-size:13px;text-align:center;position:relative}
.cube a{color:#fff;font-weight:bold;font-size:15px;text-decoration:none}.cube .r{font-size:15px;color:#f2d27a;margin:6px 0 2px}
.cube.pend{background:repeating-linear-gradient(135deg,#3b3f5c,#3b3f5c 8px,#33364f 8px,#33364f 16px);border:1px dashed #6d71a0}
.chart{background:#1d1f31;border-radius:8px;padding:10px;margin:10px 0}.chart svg{width:100%;height:auto;display:block}
form input{padding:7px;width:70%;max-width:560px;background:#1d1f31;color:#fff;border:1px solid #3a3d5c;border-radius:4px}
.bar{height:6px;background:#2c2f4a;border-radius:3px;margin:6px 0}.bar i{display:block;height:6px;background:#3fb6c8;border-radius:3px}
.minis{display:flex;flex-wrap:wrap;gap:10px}.minis .chart{flex:1;min-width:260px}.chart .t{display:flex;justify-content:space-between;color:#7fd3e6;font-size:12px;letter-spacing:1px}.chart .t b{color:#fff;letter-spacing:0}
.tag{font-size:11px;padding:1px 6px;border-radius:9px;font-family:Segoe UI,Arial,sans-serif;white-space:nowrap}.tag.f{background:#21506b;color:#bfe9ff}.tag.v{background:#4b3a12;color:#f2d27a}.tag.t{background:#3d2b5e;color:#e2d2ff}.tag.s{background:#5b2d1d;color:#ffcfb8}.tag.r{background:#22314f;color:#bcd2ff}
details summary{cursor:pointer;color:#8ab4ff}details{margin:4px 0}.tag.x{background:#6b3d12;color:#ffe2b8;margin-left:4px}
.txt{white-space:pre-wrap;word-break:break-word;font-family:Segoe UI,Arial,sans-serif}.warn{background:#5a1d22;border:1px solid #e0565b;padding:10px;border-radius:6px;color:#fff;margin:10px 0}
.btn{display:inline-block;margin:4px 6px 4px 0;padding:8px 14px;background:#7d5ab6;color:#fff;border-radius:6px;text-decoration:none;font-weight:600}
button{padding:7px 12px;background:#7d5ab6;color:#fff;border:0;border-radius:4px}
"@

function Page([string]$title, [string]$body, [int]$refresh = 0) {
    $meta = ""; if ($refresh -gt 0) { $meta = "<meta http-equiv=`"refresh`" content=`"$refresh`">" }
    $homeLink = "/"; if ($script:Static) { $homeLink = "index.html" }
    $cssTag = "<style>$Css</style>"; if ($script:Static) { $cssTag = "<link rel=`"stylesheet`" href=`"style.css`">" }
    $iconHref = "data:image/svg+xml," + $TabIcon.Replace("#", "%23").Replace("<", "%3C").Replace(">", "%3E"); if ($script:Static) { $iconHref = "quidcoin.svg" }
    $cssTag = "<link rel=`"icon`" type=`"image/svg+xml`" href=`"$iconHref`">" + $cssTag
    $search = ""
    if ($script:Static) {   # address search on the GitHub copy (needs JavaScript; without it, open addresses from block pages)
        $search = "<form id=`"s`"><input id=`"q`" placeholder=`"qd1 address or block height`"> <button>Search</button></form>" +
                  "<script>document.getElementById('s').onsubmit=function(e){e.preventDefault();var q=document.getElementById('q').value.trim().toLowerCase();" +
                  "if(/^[0-9]+`$/.test(q)){location.href='block-'+q+'.html'}else if(/^qd1[02-9ac-hj-np-z]+`$/.test(q)){location.href='address-'+q+'.html'}else{alert('Type a qd1 address or a block height')}};</script>"
    }
    if (-not $script:Static) { $search = "<form action=`"/search`" method=`"get`"><input name=`"q`" placeholder=`"Block height, block hash, transaction id or qd1 address`"> <button>Search</button></form>" }
    $foot = "Under development. Built with AI assistance. No guarantees."
    if ($script:Static) { $foot += " This copy has every block and is refreshed after each new block (at most every 2 minutes). Live search and balances: onion site." }
    return "<!DOCTYPE html><html><head><meta charset=`"utf-8`"><meta name=`"viewport`" content=`"width=device-width,initial-scale=1`">$meta<title>$(Esc $title)</title>$cssTag</head><body><header><a href=`"$homeLink`">Quidcoin explorer</a></header><main>$search$body<p class=`"note`">$foot</p></main></body></html>"
}

# ---------- pages ----------
$script:SupplyCache = $null; $script:SupplyAt = [DateTime]::MinValue
function Ago($t) {
    $m = [int](([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$t) / 60)
    if ($m -lt 1) { return "just now" }; if ($m -lt 60) { return "$m min ago" }; if ($m -lt 2880) { return "$([int]($m / 60)) h ago" }; return "$([int]($m / 1440)) days ago"
}
function Fmt($v, $f) { return ([double]$v).ToString($f, $Inv) }
# Block 3000 update: version bit 0x100 = SHA-256d, otherwise RandomX. Each has its own difficulty.
function Algo($hd) { if ([int]$hd.height -ge $ForkHeight -and (([long]$hd.version) -band 0x100) -ne 0) { return "SHA-256d" }; return "RandomX" }
function BitsWork($bits) { $n = [Convert]::ToUInt32([string]$bits, 16); $e = [int]($n -shr 24); $m = [double]($n -band 0xffffff); if ($m -le 0) { return 0 }; return [Math]::Pow(2, 256) / ($m * [Math]::Pow(256, $e - 3)) }
function AType($a) { $a = [string]$a; if ($a.StartsWith("qd1r")) { return " <span class=`"tag f`">Fast</span>" }; if ($a.StartsWith("qd1z")) { return " <span class=`"tag v`">Vault</span>" }; return "" }
# OP_RETURN data: readable text, or hex if it is not text (for example a timestamp hash)
function OpData([string]$hexs) {
    $raw = New-Object System.Collections.Generic.List[byte]; $i = 2; $L = $hexs.Length
    while ($i + 2 -le $L) {
        $op = [Convert]::ToInt32($hexs.Substring($i, 2), 16); $i += 2; $len = 0
        if ($op -ge 1 -and $op -le 75) { $len = $op }
        elseif ($op -eq 76 -and $i + 2 -le $L) { $len = [Convert]::ToInt32($hexs.Substring($i, 2), 16); $i += 2 }
        elseif ($op -eq 77 -and $i + 4 -le $L) { $len = [Convert]::ToInt32($hexs.Substring($i + 2, 2) + $hexs.Substring($i, 2), 16); $i += 4 }
        elseif ($op -eq 78 -and $i + 8 -le $L) { $len = [Convert]::ToInt32($hexs.Substring($i + 6, 2) + $hexs.Substring($i + 4, 2) + $hexs.Substring($i + 2, 2) + $hexs.Substring($i, 2), 16); $i += 8 }
        else { continue }
        $end = [Math]::Min($L, $i + 2 * $len)
        for ($k = $i; $k + 2 -le $end; $k += 2) { $raw.Add([Convert]::ToByte($hexs.Substring($k, 2), 16)) }
        $i = $end
    }
    return ,$raw.ToArray()
}
function Hex($by) { return (@($by) | ForEach-Object { $_.ToString("x2") }) -join "" }
function IsText($by) {
    $n = @($by).Length; if ($n -eq 0) { return $false }
    $t = [System.Text.Encoding]::UTF8.GetString($by)
    if ($n -eq 32 -and ([regex]::Matches($t, "[\x00-\x1F\x7F\uFFFD]")).Count -gt 0) { return $false }
    return (([regex]::Matches($t, "[\x00-\x08\x0B\x0C\x0E-\x1F\x7F\uFFFD]")).Count -le [Math]::Max(1, $t.Length / 50))
}
$Caution = "Written by users of the chain, not checked by anyone. May contain abusive or offensive language."
function HiddenText([string]$txt, [int]$n) {
    $txt = $txt -replace "[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]", "."
    return "<details><summary>Show message ($n bytes)</summary><div class=`"note`">$Caution</div><div class=`"txt`">$(Esc $txt)</div></details>"
}
function DataHtml([string]$hexs) {
    if (-not $hexs.StartsWith("6a")) { return "data" }
    $by = OpData $hexs; $n = $by.Length; if ($n -eq 0) { return "data (empty)" }
    if ($HideText) { return "text/data ($n bytes, hidden)" }
    if ($n -eq 32) { $t32 = [System.Text.Encoding]::UTF8.GetString($by); if (([regex]::Matches($t32, "[\x00-\x1F\x7F\uFFFD]")).Count -gt 0) { return "<span class=`"tag t`">Fingerprint</span> <span class=`"mono`">$(Hex $by)</span>" } }
    $txt = [System.Text.Encoding]::UTF8.GetString($by)
    $bad = ([regex]::Matches($txt, "[\x00-\x08\x0B\x0C\x0E-\x1F\x7F\uFFFD]")).Count
    if ($bad -le [Math]::Max(1, $txt.Length / 50)) {
        $more = ""; if ($txt.Length -gt 1000000) { $txt = $txt.Substring(0, 1000000); $more = " ... (cut, $n bytes in all)" }
        return "<span class=`"tag t`">Text</span> " + (HiddenText $txt $n) + $more
    }
    if ($n -eq 32) { return "<span class=`"tag t`">Fingerprint</span> <span class=`"mono`">$(Hex $by)</span>" }
    $h = Hex $by[0..([Math]::Min($n, 64) - 1)]
    if ($n -gt 64) { $h += "..." }
    return "<span class=`"tag t`">Data</span> $n bytes: $h"
}
# Simple SVG charts, drawn on the server (no JavaScript).
function BarChart($vals, [double]$target, [string]$title) {
    $W = 900; $H = 170; $n = $vals.Count; if ($n -eq 0) { return "" }
    $cap = $target * 4; $bw = $W / $n
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<div class=`"chart`"><div class=`"note`">$title</div><svg viewBox=`"0 0 $W $($H + 4)`" xmlns=`"http://www.w3.org/2000/svg`">")
    for ($i = 0; $i -lt $n; $i++) {
        $v = [Math]::Max(0, [Math]::Min([double]$vals[$i], $cap)); $bh = [Math]::Max(1, $v / $cap * $H)
        $col = "#5b8def"; if ([double]$vals[$i] -gt $target * 2) { $col = "#e0565b" } elseif ([double]$vals[$i] -lt $target / 2) { $col = "#3fb68b" }
        [void]$sb.Append("<rect x=`"$(Fmt ($i * $bw) '0.#')`" y=`"$(Fmt ($H - $bh) '0.#')`" width=`"$(Fmt ([Math]::Max(1, $bw - 1)) '0.#')`" height=`"$(Fmt $bh '0.#')`" fill=`"$col`"/>")
    }
    $ty = $H - $target / $cap * $H
    [void]$sb.Append("<line x1=`"0`" x2=`"$W`" y1=`"$(Fmt $ty '0.#')`" y2=`"$(Fmt $ty '0.#')`" stroke=`"#f2d27a`" stroke-dasharray=`"6 4`"/><text x=`"4`" y=`"$(Fmt ($ty - 4) '0.#')`" fill=`"#f2d27a`" font-size=`"13`">target 5 min</text></svg></div>")
    return $sb.ToString()
}
function LineChart($vals, [string]$title) {
    $W = 900; $H = 150; $n = $vals.Count; if ($n -lt 2) { return "" }
    $min = [double]($vals | Measure-Object -Minimum).Minimum; $max = [double]($vals | Measure-Object -Maximum).Maximum
    if ($max -le $min) { $max = $min + 1 }
    $pts = for ($i = 0; $i -lt $n; $i++) { (Fmt ($i * $W / ($n - 1)) '0.#') + "," + (Fmt (5 + ($H - 10) * (1 - ([double]$vals[$i] - $min) / ($max - $min))) '0.#') }
    return "<div class=`"chart`"><div class=`"note`">$title (low $(Num $min), high $(Num $max))</div><svg viewBox=`"0 0 $W $H`" xmlns=`"http://www.w3.org/2000/svg`"><polyline fill=`"none`" stroke=`"#b48cff`" stroke-width=`"2`" points=`"$($pts -join ' ')`"/></svg></div>"
}

$script:HC = @{}
function Hdr($hash) { if (-not $script:HC.ContainsKey($hash)) { $script:HC[$hash] = Rpc "getblockheader" @($hash, $true) }; return $script:HC[$hash] }
function Work($hd) { return [double][System.Numerics.BigInteger]::Parse("0" + $hd.chainwork, [System.Globalization.NumberStyles]::AllowHexSpecifier) }
function MiniChart($vals, [string]$col, [string]$title, [string]$summary) {
    $W = 300; $H = 70; $n = $vals.Count; if ($n -lt 2) { return "" }
    $min = 0; $max = [double]($vals | Measure-Object -Maximum).Maximum; if ($max -le 0) { $max = 1 }
    $pts = for ($i = 0; $i -lt $n; $i++) { (Fmt ($i * $W / ($n - 1)) '0.#') + "," + (Fmt (4 + ($H - 8) * (1 - [double]$vals[$i] / $max)) '0.#') }
    $line = $pts -join ' '
    return "<div class=`"chart`"><div class=`"t`"><span>$title</span><b>$summary</b></div><svg viewBox=`"0 0 $W $H`" xmlns=`"http://www.w3.org/2000/svg`"><polygon fill=`"$col`" fill-opacity=`"0.18`" points=`"0,$H $line $W,$H`"/><polyline fill=`"none`" stroke=`"$col`" stroke-width=`"2`" points=`"$line`"/></svg></div>"
}
$script:SupplyCache = $null; $script:SupplyAt = [DateTime]::MinValue
$script:CanSum = $null; $script:CanList = $null; $script:CanAt = [DateTime]::MinValue
# Nodes announced on chain ("qdcnode:<address>"), last 30 days. Anyone can announce; nobody approves.
$NodeRe = '^qdcnode:(([a-z2-7]{56}\.onion)|(\d{1,3}(\.\d{1,3}){3})|(\[[0-9a-f:]{2,39}\]))(:\d{1,5})?$'
function MessagesBody {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<h2>All messages on chain</h2><p class=`"note`">Every text written into the chain, newest first, with its block. $Caution Click a message to show it.</p>")
    $all = @(); if (Test-Path $TxtFile) { $all = @([System.IO.File]::ReadAllLines($TxtFile) | Where-Object { $_ }) }
    if ($all.Count -eq 0) { [void]$sb.Append("<p>No messages yet.</p>"); return $sb.ToString() }
    [void]$sb.Append("<p>$($all.Count) messages.</p><table><tr><th>Block</th><th>Date</th><th>Message</th></tr>")
    for ($i = $all.Count - 1; $i -ge 0; $i--) {
        $p = $all[$i].Split('|'); if ($p.Count -lt 5) { continue }
        $hx = $p[3]; $by = New-Object byte[] ([int]($hx.Length / 2))
        for ($k = 0; $k -lt $by.Length; $k++) { $by[$k] = [Convert]::ToByte($hx.Substring($k * 2, 2), 16) }
        $more = ""; if ([int]$p[4] -gt $by.Length) { $more = " ..." }
        $bl = "/block/" + $p[0]; $tl = "/tx/" + $p[1] + "?h=" + $p[0]; if ($script:Static) { $bl = "block-$($p[0]).html"; $tl = "block-$($p[0]).html#tx-$($p[1])" }
        [void]$sb.Append("<tr><td><a href=`"$bl`">$($p[0])</a></td><td>$(UTime $p[2])</td><td>$(HiddenText ([System.Text.Encoding]::UTF8.GetString($by) + $more) ([int]$p[4])) <a class=`"note`" href=`"$tl`">full text in the transaction</a></td></tr>")
    }
    [void]$sb.Append("</table>")
    return $sb.ToString()
}
function NodesBody {
    $rows = @(); $seen = @{}
    if (Test-Path $TxtFile) {
        $all = [System.IO.File]::ReadAllLines($TxtFile); $cut = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - 30 * 86400
        for ($i = $all.Count - 1; $i -ge 0; $i--) {
            $p = $all[$i].Split('|'); if ($p.Count -lt 5 -or [long]$p[2] -lt $cut -or [int]$p[4] -gt 120) { continue }
            $hx = $p[3]; $by = New-Object byte[] ([int]($hx.Length / 2))
            for ($k = 0; $k -lt $by.Length; $k++) { $by[$k] = [Convert]::ToByte($hx.Substring($k * 2, 2), 16) }
            $t = [System.Text.Encoding]::ASCII.GetString($by).Trim().ToLower()
            if ($t -notmatch $NodeRe) { continue }
            $ad = $t.Substring(8); if ($ad -notmatch ':\d+$' -or $ad -match '^\[[^\]]*\]$') { $ad += ":27333" }
            if ($seen.ContainsKey($ad)) { continue }; $seen[$ad] = 1
            $bl = "/block/" + $p[0]; if ($script:Static) { $bl = "block-$($p[0]).html#tx-$($p[1])" }
            $rows += "<tr><td class=`"mono`">$(Esc $ad)</td><td><a href=`"$bl`">$($p[0])</a></td><td>$(UTime $p[2])</td><td class=`"mono`">addnode=$(Esc $ad)</td></tr>"
        }
    }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<h2>Nodes announced on chain</h2><p class=`"note`">Anyone can announce a node, and nobody approves it. These addresses were written into the chain by their owners in the last 30 days, and every node reads them by itself. They may be offline, and the list is not checked. A node can't steal coins or change the rules, because your node checks every block itself.</p>")
    if ($rows.Count -eq 0) { [void]$sb.Append("<p>No node announced in the last 30 days.</p>") }
    else { [void]$sb.Append("<table><tr><th>Node</th><th>Block</th><th>Announced</th><th>Line for quidcoin.conf</th></tr>" + ($rows -join "") + "</table>") }
    [void]$sb.Append("<h3>Become a seed (no permission needed)</h3><ol><li>Run a node that stays online. Since 0.4 it uses Tor by default, so it has an onion address.</li>" +
        "<li><b>Wallet:</b> File &gt; Network and sharing &gt; <b>Announce</b>. This writes qdcnode:&lt;your address&gt; into the chain for a small data fee (from block 5555 about 0.07 QDC).</li>" +
        "<li><b>Node with a wallet (command line):</b> quidcoin-cli getnetworkinfo shows your address under localaddresses. Then: quidcoin-cli senddata qdcnode:&lt;address&gt;:27333</li>" +
        "<li>Announce again about every 3 weeks, because nodes only use announcements from the last 30 days.</li></ol>" +
        "<p class=`"note`">A clearnet announcement publishes your IP address. Use Tor if you don't want that. A brand-new node needs one first peer (addnode) to download the chain; after that it learns the announced nodes by itself.</p>")
    return $sb.ToString()
}
# Update banner: shown until the update height is reached, then it disappears by itself.
$UpdateHeight = 9999
function UpdateBanner([int]$tip) {
    if ($tip -ge $UpdateHeight) { return "" }
    $left = $UpdateHeight - $tip
    return "<div class=`"warn`"><b>UPDATE BEFORE BLOCK $($UpdateHeight):</b> Latest version: 0.6.2. Please use this one: <a href=`"https://github.com/ninigem74-source/quidcoin#download-version-062`">download 0.6.2</a>. It is the fixed version of 0.6 and 0.6.1. On 0.5 or older you must update, or your node can stop following the chain at block $UpdateHeight. Coins, keys, supply and rewards do not change. " +
           "<b>$left blocks left</b> (about $(Fmt ($left * 5 / 60) '0.#') hours). Why and how: " +
           "<a href=`"https://github.com/ninigem74-source/quidcoin#block-9999-update-hard-fork`">GitHub</a> &middot; " +
           "<a href=`"https://bitcointalk.org/index.php?topic=5602219.msg67499244#msg67499244`">BitcoinTalk</a></div>"
}
# Visit count (onion site only): numbers per device type, nothing else is stored (no IP, no time, no page).
$VisitFile = Join-Path (Split-Path $TokenFile) "visits.txt"
$script:Visits = @{ Phone = 0; Computer = 0 }
if (Test-Path $VisitFile) { foreach ($l in [System.IO.File]::ReadAllLines($VisitFile)) { $p = $l.Split('='); if ($p.Count -eq 2) { $script:Visits[$p[0]] = [long]$p[1] } } }
function CountVisit([string]$ua) {
    $k = "Computer"; if ($ua -match 'Android|iPhone|iPad|Mobile') { $k = "Phone" }
    $script:Visits[$k] = [long]$script:Visits[$k] + 1
    try { [System.IO.File]::WriteAllLines($VisitFile, @("Phone=$($script:Visits.Phone)", "Computer=$($script:Visits.Computer)")) } catch {}
}
function IndexPage {
    $ci = Rpc "getblockchaininfo"; $tip = [int]$ci.blocks
    $mp = Rpc "getmempoolinfo"
    if ($null -eq $script:SupplyCache -or ([DateTime]::UtcNow - $script:SupplyAt).TotalSeconds -gt 120) {
        try { $script:SupplyCache = (Rpc "gettxoutsetinfo" @("none")).total_amount; $script:SupplyAt = [DateTime]::UtcNow } catch {}
    }
    # last 2017 headers (about 7 days) (oldest first) for the charts and average block time
    $hdrs = New-Object System.Collections.ArrayList; $hash = $ci.bestblockhash
    while ($hash -and $hdrs.Count -lt 2017) { $hd = Hdr $hash; [void]$hdrs.Insert(0, $hd); $hash = $hd.previousblockhash }
    $peers = "?"; try { $peers = Rpc "getconnectioncount" } catch {}
    $gaps = New-Object System.Collections.Generic.List[double]; for ($i = 1; $i -lt $hdrs.Count; $i++) { $gaps.Add(([double]$hdrs[$i].time - [double]$hdrs[$i - 1].time) / 60) }
    $avg = "?"; $k = [Math]::Min(60, $hdrs.Count - 1)
    if ($k -gt 0) { $avg = (Fmt ((([double]$hdrs[$hdrs.Count - 1].time - [double]$hdrs[$hdrs.Count - 1 - $k].time) / $k) / 60) '0.0') + " min" }
    $subsidy = $null; try { $subsidy = [double](Rpc "getblockstats" @($ci.bestblockhash, @("subsidy"))).subsidy / 1e8 } catch {}
    $sb = New-Object System.Text.StringBuilder
    $texts = @(); if (Test-Path $TxtFile) { $texts = @([System.IO.File]::ReadAllLines($TxtFile) | Where-Object { $_ }) }
    $fps = @(); if (Test-Path $FpFile) { $fps = @([System.IO.File]::ReadAllLines($FpFile) | Where-Object { $_ }) }
    $textH = @{}; foreach ($t in $texts) { $textH[[int]$t.Split('|')[0]] = 1 }
    # block "cubes": waiting transactions, then the newest blocks
    [void]$sb.Append("<div class=`"chain`"><div class=`"cube pend`">Next block<div class=`"r`">$($mp.size) tx</div>$(Bytes $mp.bytes)<br>waiting</div>")
    for ($i = $hdrs.Count - 1; $i -ge [Math]::Max(0, $hdrs.Count - 8); $i--) {
        $hd = $hdrs[$i]; $rw = ""
        try { $st = Rpc "getblockstats" @($hd.hash, @("subsidy", "totalfee")); $rw = Amt (([double]$st.subsidy + [double]$st.totalfee) / 1e8) } catch {}
        [void]$sb.Append("<div class=`"cube`">$(A (LBlock $hd.height $hd.hash) $hd.height)<div class=`"r`">$rw</div>$($hd.nTx) tx &middot; $(Algo $hd)$(if ($textH.ContainsKey([int]$hd.height)) { '<br><span class="tag x">Text</span>' })<br>$(Ago $hd.time)</div>")
    }
    [void]$sb.Append("</div>")
    $sup = "?"; $pct = ""
    if ($null -ne $script:SupplyCache) { $pv = [double]$script:SupplyCache / 111000000 * 100; $sup = Amt $script:SupplyCache; $pct = "<div class=`"bar`"><i style=`"width:$(Fmt ([Math]::Max(0.5, $pv)) '0.##')%`"></i></div>" + (Fmt $pv '0.####') + "% of 111,000,000 max supply" }
    $era = [Math]::Floor([Math]::Max(0, $tip - 500) / 1750000); $cut = [int](500 + 1750000 * ($era + 1)); $yrs = Fmt (($cut - $tip) * 5 / 60 / 24 / 365.25) '0.0'
    $rew = "?"; if ($null -ne $subsidy) { $rew = Amt $subsidy }
    [void]$sb.Append((UpdateBanner $tip))
    # real-life uses (static pages on the public copy; the onion site links to them there)
    $ub = ""; if (-not $script:Static) { $ub = $SiteUrl }
    $nl = "/nodes"; $ml = "/messages"; if ($script:Static) { $nl = "nodes.html"; $ml = "messages.html" }
    [void]$sb.Append("<p class=`"uses`"><a class=`"btn`" href=`"${ub}wallet/index.html`">Web wallet</a><a class=`"btn`" href=`"$ml`">All messages</a><a class=`"btn`" href=`"$nl`">Nodes and seeds</a><a class=`"btn`" href=`"${ub}tools/index.html`">Tools: stamp, draw, vote and more</a></p>")
    foreach ($wn in @($ci.warnings)) { if ($wn) { [void]$sb.Append("<div class=`"warn`"><b>Node warning:</b> $(Esc $wn)</div>") } }
    [void]$sb.Append("<div class=`"cards`">")
    [void]$sb.Append("<div class=`"card`">Block height<b>$tip</b>last block $(Ago $hdrs[$hdrs.Count - 1].time)</div>")
    $tipT = [double]$hdrs[$hdrs.Count - 1].time; $span = [Math]::Max(600, [Math]::Min(86400, $tipT - [double]$hdrs[0].time))
    foreach ($al in @("RandomX", "SHA-256d")) {
        $cnt = 0; $w = 0.0; $last = $null
        foreach ($hd in $hdrs) { if ((Algo $hd) -eq $al) { $last = $hd; if ([double]$hd.time -gt $tipT - $span) { $cnt++; $w += BitsWork $hd.bits } } }
        $per = "last " + (Fmt ($span / 3600) '0.#') + " h"
        if ($null -eq $last) { [void]$sb.Append("<div class=`"card`">$al<b>not yet</b>starts at block $ForkHeight</div>") }
        else { [void]$sb.Append("<div class=`"card`">$al hashrate<b>$(HashRate ($w / $span))</b>difficulty $(Num $last.difficulty) &middot; $cnt blocks, $per</div>") }
    }
    if ($tip -lt $ForkHeight) { $left = $ForkHeight - $tip; [void]$sb.Append("<div class=`"card`">Block $ForkHeight update<b>in $left blocks</b>about $(Fmt ($left * 5 / 60) '0.#') hours (RandomX + SHA-256d, Fast addresses, text)</div>") }
    if (([DateTime]::UtcNow - $script:CanAt).TotalMinutes -gt 10) {
        try {
            $cs = @(Rpc "getcanaryinfo"); $d = @($cs | ForEach-Object { "addr(" + $_.address + ")" })
            $script:CanSum = (Rpc "scantxoutset" @("start", $d)).total_amount; $script:CanList = $cs; $script:CanAt = [DateTime]::UtcNow
        } catch {}
    }
    if ($null -ne $script:CanList) {
        $nm = @($script:CanList | ForEach-Object { $c2 = ([string]$_.name).Substring(0, 2); if ($script:Static) { $c2 } else { A (LAddr $_.address) $c2 } }) -join " "
        [void]$sb.Append("<div class=`"card`">Canaries<b>$(Amt $script:CanSum)</b>$nm &middot; coins there move only if a signature is broken</div>")
    }
    [void]$sb.Append("<div class=`"card`">Average block time<b>$avg</b>last 60 blocks, target 5 min</div>")
    [void]$sb.Append("<div class=`"card`">Block reward<b>$rew</b>next cut (x 2/3) at block $cut, ~$yrs years</div>")
    [void]$sb.Append("<div class=`"card`">Coins mined<b>$sup</b>$pct</div>")
    [void]$sb.Append("<div class=`"card`">Mempool<b>$($mp.size) tx</b>$(Bytes $mp.bytes) waiting</div>")
    [void]$sb.Append("<div class=`"card`">Peers<b>$peers</b>connected to this node</div>")
    [void]$sb.Append("<div class=`"card`">Chain size<b>$(Bytes $ci.size_on_disk)</b>on disk</div>")
    [void]$sb.Append("</div>")
    if ($script:Static) { [void]$sb.Append("<p><b><a href=`"blocks-$(ListNo $tip).html`">All blocks &rarr;</a></b></p>") }
    # mini charts in groups of 24 blocks (about 2 hours each)
    $hrv = @(); $btv = @(); $txv = @(); $txs = 0
    for ($g = 0; $g + 24 -lt $hdrs.Count; $g += 24) {
        $a0 = $hdrs[$g]; $a1 = $hdrs[$g + 24]; $dt = [double]$a1.time - [double]$a0.time
        if ($dt -le 0) { $dt = 1 }
        $w = 0.0; for ($j = $g + 1; $j -le $g + 24; $j++) { $w += BitsWork $hdrs[$j].bits }
        $hrv += $w / $dt; $btv += $dt / 24 / 60
        $c = 0; for ($j = $g + 1; $j -le $g + 24; $j++) { $c += [int]$hdrs[$j].nTx - 1 }; $txv += $c; $txs += $c
    }
    if ($hrv.Count -ge 2) {
        $days = Fmt (([double]$hdrs[$hdrs.Count - 1].time - [double]$hdrs[0].time) / 86400) '0.#'
        $hra = HashRate (($hrv | Measure-Object -Average).Average); $bta = (Fmt (($btv | Measure-Object -Average).Average) '0.0') + " min avg"
        [void]$sb.Append("<div class=`"minis`">" + (MiniChart $hrv "#4f9cf9" "HASHRATE (ALL) &middot; $days DAYS" "$hra avg") + (MiniChart $btv "#3fd68b" "BLOCK TIME &middot; $days DAYS" $bta) + (MiniChart $txv "#3fb6c8" "TRANSACTIONS &middot; $days DAYS" "$txs total") + "</div>")
    }
    # mempool list (live site only, at most 50)
    if (-not $script:Static -and $mp.size -gt 0) {
        $ids = @(Rpc "getrawmempool") | Select-Object -First 50
        [void]$sb.Append("<h3>Waiting transactions</h3><table><tr><th>Transaction</th></tr>")
        foreach ($id in $ids) { [void]$sb.Append("<tr><td class=`"mono`">$(A (LTx $id $null $null) $id)</td></tr>") }
        [void]$sb.Append("</table>")
    }
    [void]$sb.Append("<h3>Latest blocks</h3><table><tr><th>Height</th><th>Mined</th><th>Algo</th><th>Interval</th><th>Transactions</th><th>Size</th><th>Hash</th></tr>")
    for ($i = $hdrs.Count - 1; $i -ge [Math]::Max(0, $hdrs.Count - $Blocks); $i--) {
        $hd = $hdrs[$i]; $iv = ""; if ($i -gt 0) { $iv = (Fmt $gaps[$i - 1] '0.0') + " min" }
        $sz = ""; try { $sz = Bytes (Rpc "getblock" @($hd.hash, 1)).size } catch {}
        [void]$sb.Append("<tr><td>$(A (LBlock $hd.height $hd.hash) $hd.height)</td><td>$(UTime $hd.time)<br><span class=`"note`">$(Ago $hd.time)</span></td><td>$(Algo $hd)</td><td>$iv</td><td>$($hd.nTx)</td><td>$sz</td><td class=`"mono`">$(A (LBlock $hd.height $hd.hash) (Short $hd.hash))</td></tr>")
    }
    if (-not $script:Static) { [void]$sb.Append("</table><p class=`"note`">Home page visits on this onion site: $($script:Visits.Phone) phone, $($script:Visits.Computer) computer (only these two numbers are kept).</p><table>") }
    [void]$sb.Append("</table><h3>Messages on chain</h3><p class=`"note`">$Caution Click to show. <a href=`"$ml`">All messages</a></p>")
    if ($texts.Count -eq 0) { [void]$sb.Append("<p class=`"note`">No messages yet.</p>") }
    else {
        [void]$sb.Append("<table><tr><th>Block</th><th>Date</th><th>Message</th></tr>")
        foreach ($t in ($texts | Select-Object -Last 15 | Sort-Object { [int]$_.Split('|')[0] } -Descending)) {
            $p = $t.Split('|'); $hx = $p[3]; $by = New-Object byte[] ([int]($hx.Length / 2))
            for ($k = 0; $k -lt $by.Length; $k++) { $by[$k] = [Convert]::ToByte($hx.Substring($k * 2, 2), 16) }
            $more = ""; if ([int]$p[4] -gt $by.Length) { $more = " ..." }
            $bl = "/block/" + $p[0]; $tl = "/tx/" + $p[1] + "?h=" + $p[0]; if ($script:Static) { $bl = "block-$($p[0]).html"; $tl = "block-$($p[0]).html#tx-$($p[1])" }
            [void]$sb.Append("<tr><td><a href=`"$bl`">$($p[0])</a></td><td>$(UTime $p[2])</td><td>$(HiddenText ([System.Text.Encoding]::UTF8.GetString($by) + $more) ([int]$p[4])) <a class=`"note`" href=`"$tl`">transaction</a></td></tr>")
        }
        [void]$sb.Append("</table>")
    }
    [void]$sb.Append("<h3>Search messages</h3>")
    if ($script:Static) {
        [void]$sb.Append("<form id=`"ts`"><input id=`"tq`" placeholder=`"word or phrase`"> <button>Search</button></form><div id=`"tr`" class=`"note`"></div>" +
            "<script>document.getElementById('ts').onsubmit=function(e){e.preventDefault();var q=document.getElementById('tq').value.trim().toLowerCase(),r=document.getElementById('tr');if(q.length<2){r.textContent='Type at least 2 letters.';return}r.textContent='Searching...';" +
            "fetch('texts.txt',{cache:'no-store'}).then(function(x){return x.text()}).then(function(t){var L=t.split('\n'),n=0;r.innerHTML='';for(var i=L.length-1;i>=0&&n<50;i--){var p=L[i].split('|');if(p.length<5)continue;" +
            "var b=new Uint8Array((p[3].match(/../g)||[]).map(function(h){return parseInt(h,16)}));var s=new TextDecoder().decode(b);if(s.toLowerCase().indexOf(q)<0)continue;n++;" +
            "var a=document.createElement('a');a.href='block-'+p[0]+'.html#tx-'+p[1];a.textContent='Block '+p[0]+', '+new Date(p[2]*1000).toUTCString();r.appendChild(a);r.appendChild(document.createElement('br'))}" +
            "if(!n)r.textContent='No message contains that.'}).catch(function(){r.textContent='Could not load the list. Try again.'})};</script>")
    } else {
        [void]$sb.Append("<form action=`"/textsearch`" method=`"get`"><input name=`"q`" placeholder=`"word or phrase`"> <button>Search</button></form>")
    }
    [void]$sb.Append("<h3>Timestamps</h3><p class=`"note`">File fingerprints (SHA-256) written into the chain. They prove a file existed at that time; the file itself stays private.</p>")
    if ($fps.Count -gt 0) {
        [void]$sb.Append("<table><tr><th>Fingerprint</th><th>Block</th><th>Date</th></tr>")
        foreach ($f in ($fps | Select-Object -Last 15 | Sort-Object { [int]$_.Split('|')[1] } -Descending)) {
            $p = $f.Split('|'); $bl = "/block/" + $p[1]; if ($script:Static) { $bl = "block-$($p[1]).html#tx-$($p[2])" }
            [void]$sb.Append("<tr><td class=`"mono`">$(Short $p[0])</td><td><a href=`"$bl`">$($p[1])</a></td><td>$(UTime $p[3])</td></tr>")
        }
        [void]$sb.Append("</table>")
    } else { [void]$sb.Append("<p class=`"note`">No timestamps yet.</p>") }
    [void]$sb.Append("<h3>Check a fingerprint</h3><p class=`"note`">Paste the SHA-256 of a file (64 characters; on Windows: Get-FileHash file) to see if and when it was written into the chain.</p>")
    if ($script:Static) {
        [void]$sb.Append("<form id=`"fp`"><input id=`"fq`" placeholder=`"SHA-256 fingerprint`"> <button>Check</button></form><p id=`"fr`"></p>" +
            "<script>document.getElementById('fp').onsubmit=function(e){e.preventDefault();var q=document.getElementById('fq').value.trim().toLowerCase(),r=document.getElementById('fr');" +
            "if(!/^[0-9a-f]{64}`$/.test(q)){r.textContent='Type 64 hex characters.';return}r.textContent='Checking...';" +
            "fetch('fingerprints.txt',{cache:'no-store'}).then(function(x){return x.text()}).then(function(t){var L=t.split('\n'),f=[];for(var i=0;i<L.length;i++){var p=L[i].split('|');if(p[0]===q)f.push(p)}" +
            "if(!f.length){r.textContent='Not found: this fingerprint is not in the chain (or is in a block newer than this copy).';return}" +
            "var p=f[0];r.innerHTML='';r.appendChild(document.createTextNode('Recorded in block '+p[1]+' at '+new Date(p[3]*1000).toUTCString()+'. '));var a=document.createElement('a');a.href='block-'+p[1]+'.html#tx-'+p[2];a.textContent='Open the transaction';r.appendChild(a)})" +
            ".catch(function(){r.textContent='Could not load the list. Try again.'})};</script>")
    } else {
        [void]$sb.Append("<form action=`"/fingerprint`" method=`"get`"><input name=`"h`" placeholder=`"SHA-256 fingerprint`"> <button>Check</button></form>")
    }
    [void]$sb.Append("<p class=`"note`">Updated $(UTime ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())).</p>")
    return (Page "Quidcoin explorer" $sb.ToString() 60)
}

function TxHtml($tx, $blockhash, $height) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<table id=`"tx-$(Esc $tx.txid)`"><tr><th colspan=`"2`" class=`"mono`">Transaction $(A (LTx $tx.txid $blockhash $height) $tx.txid)</th></tr>")
    $fee = ""; if ($null -ne $tx.fee) { $fee = " &middot; fee $(Amt $tx.fee)" }
    [void]$sb.Append("<tr><td colspan=`"2`" class=`"note`">Size $(Bytes $tx.size) &middot; weight $($tx.weight)$fee</td></tr>")
    [void]$sb.Append("<tr><td style=`"width:50%`"><b>From</b><br>")
    foreach ($i in @($tx.vin)) {
        if ($null -ne $i.coinbase) { [void]$sb.Append("New coins (block reward)<br>"); continue }
        $who = "previous output"
        if ($null -ne $i.prevout -and $null -ne $i.prevout.scriptPubKey.address) { $who = (A (LAddr $i.prevout.scriptPubKey.address) $i.prevout.scriptPubKey.address) + (AType $i.prevout.scriptPubKey.address) }
        $amt = ""; if ($null -ne $i.prevout) { $amt = " " + (Amt $i.prevout.value) }
        [void]$sb.Append("<span class=`"mono`">$who</span>$amt<br><span class=`"note mono`">$(A (LTx $i.txid $null $null) (Short $i.txid)):$($i.vout)</span><br>")
    }
    [void]$sb.Append("</td><td><b>To</b><br>")
    foreach ($o in @($tx.vout)) {
        $spk = $o.scriptPubKey
        if ($null -ne $spk.address) { $who = (A (LAddr $spk.address) $spk.address) + (AType $spk.address) }
        elseif ($spk.type -eq "nulldata") {
            if ($spk.hex.StartsWith("6a24aa21a9ed")) { $who = "data (witness commitment)" } else { $who = DataHtml $spk.hex }
        }
        else { $who = Esc $spk.type }
        [void]$sb.Append("<span class=`"mono`">$who</span> $(Amt $o.value)<br>")
    }
    [void]$sb.Append("</td></tr></table>")
    return $sb.ToString()
}

function BlockBody($b) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<h2>Block $($b.height)</h2><table>")
    [void]$sb.Append("<tr><th>Hash</th><td class=`"mono`">$(Esc $b.hash)</td></tr>")
    [void]$sb.Append("<tr><th>Time</th><td>$(UTime $b.time)</td></tr>")
    [void]$sb.Append("<tr><th>Transactions</th><td>$($b.nTx)</td></tr>")
    [void]$sb.Append("<tr><th>Size</th><td>$(Bytes $b.size) (weight $($b.weight))</td></tr>")
    $al = Algo $b; $tg = "r"; if ($al -eq "SHA-256d") { $tg = "s" }
    [void]$sb.Append("<tr><th>Mined with</th><td><span class=`"tag $tg`">$al</span></td></tr>")
    [void]$sb.Append("<tr><th>Difficulty ($al)</th><td>$(Num $b.difficulty)</td></tr>")
    if (-not $script:Static) { [void]$sb.Append("<tr><th>Confirmations</th><td>$($b.confirmations)</td></tr>") }
    try { $st = Rpc "getblockstats" @($b.hash, @("subsidy", "totalfee")); [void]$sb.Append("<tr><th>Reward</th><td>$(Amt ([double]$st.subsidy / 1e8)) + fees $(Amt ([double]$st.totalfee / 1e8))</td></tr>") } catch {}
    $cb = @($b.tx)[0]; $to = @(@($cb.vout) | Where-Object { $null -ne $_.scriptPubKey.address } | ForEach-Object { A (LAddr $_.scriptPubKey.address) $_.scriptPubKey.address })
    if ($to.Count -gt 0) { [void]$sb.Append("<tr><th>Mined to</th><td class=`"mono`">$($to -join '<br>')</td></tr>") }
    if ($b.previousblockhash) { try { $pt = (Rpc "getblockheader" @($b.previousblockhash, $true)).time; [void]$sb.Append("<tr><th>Time after previous block</th><td>$(Fmt (([double]$b.time - [double]$pt) / 60) '0.0') min</td></tr>") } catch {} }
    $prev = ""; if ($b.previousblockhash) { $prev = A (LBlock ($b.height - 1) $b.previousblockhash) $b.previousblockhash;  }
    $next = ""; if ($b.nextblockhash) { $next = A (LBlock ($b.height + 1) $b.nextblockhash) $b.nextblockhash }
    [void]$sb.Append("<tr><th>Previous</th><td class=`"mono`">$prev</td></tr><tr><th>Next</th><td class=`"mono`">$next</td></tr>")
    [void]$sb.Append("</table><h3>Transactions</h3>")
    $count = 0
    foreach ($tx in @($b.tx)) {
        if ($count -ge 200) { [void]$sb.Append("<p>... more transactions not shown.</p>"); break }
        [void]$sb.Append((TxHtml $tx $b.hash $b.height)); $count++
    }
    return $sb.ToString()
}

function GetBlock3($hash) { try { return Rpc "getblock" @($hash, 3) } catch { return Rpc "getblock" @($hash, 2) } }

function BlockPage($id) {
    if ($id -match '^\d{1,9}$') { $id = Rpc "getblockhash" @([int]$id) }
    $b = GetBlock3 $id
    return (Page "Block $($b.height)" (BlockBody $b))
}

function TxPage($txid, $blockhash) {
    $tx = $null; $height = $null
    if ($blockhash) {
        $b = GetBlock3 $blockhash; $height = $b.height
        foreach ($t in @($b.tx)) { if ($t.txid -eq $txid) { $tx = $t; break } }
    } else {
        try { $tx = Rpc "getrawtransaction" @($txid, 2) } catch { try { $tx = Rpc "getrawtransaction" @($txid, 1) } catch {} }
    }
    if ($null -eq $tx) { return (Page "Not found" "<p>Transaction not found. Open it from its block page, or start the node with -txindex=1 to look up any transaction.</p>") }
    $where = "Waiting in the mempool (not in a block yet)."
    if ($blockhash) { $where = "In block " + (A (LBlock $height $blockhash) $height) + "." }
    elseif ($tx.blockhash) { $where = "In block " + (A (LBlock 0 $tx.blockhash) (Short $tx.blockhash)) + "." }
    return (Page "Transaction" ("<h2>Transaction</h2><p>$where</p>" + (TxHtml $tx $blockhash $height)))
}

$script:LastScan = [DateTime]::MinValue
function AddressPage($addr) {
    if (([DateTime]::UtcNow - $script:LastScan).TotalSeconds -lt 10) { return (Page "Busy" "<p>An address was looked up a moment ago. Please wait 10 seconds and reload.</p>") }
    $script:LastScan = [DateTime]::UtcNow
    $r = Rpc "scantxoutset" @("start", @("addr($addr)"))
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<h2>Address</h2><p class=`"mono`">$(Esc $addr)</p><div class=`"cards`"><div class=`"card`">Balance<b>$(Amt $r.total_amount)</b></div><div class=`"card`">Unspent outputs<b>$(@($r.unspents).Count)</b></div></div>")
    [void]$sb.Append("<p class=`"note`">Shows coins the address holds now (not its full history). New mined coins can be spent after 500 blocks.</p>")
    [void]$sb.Append("<table><tr><th>Transaction</th><th>Block</th><th>Amount</th></tr>")
    foreach ($u in (@($r.unspents) | Sort-Object height -Descending | Select-Object -First 200)) {
        [void]$sb.Append("<tr><td class=`"mono`">$(A ('/tx/' + $u.txid + '?h=' + $u.height) (Short $u.txid)):$($u.vout)</td><td>$(A ('/block/' + $u.height) $u.height)</td><td>$(Amt $u.amount)</td></tr>")
    }
    [void]$sb.Append("</table>")
    return (Page "Address" $sb.ToString())
}

$AddrRe = '^(qd|qdrt)1[02-9ac-hj-np-z]{20,120}$'
function Route([string]$path) {
    $q = ""; $i = $path.IndexOf("?"); if ($i -ge 0) { $q = $path.Substring($i + 1); $path = $path.Substring(0, $i) }
    $qs = @{}
    foreach ($kv in $q.Split("&")) { $p = $kv.Split("=", 2); if ($p.Count -eq 2) { $qs[$p[0]] = [System.Uri]::UnescapeDataString($p[1].Replace("+", " ")).Trim() } }
    if ($path -eq "/" -or $path -eq "/index.html") { return IndexPage }
    if ($path -match '^/block/([0-9a-f]{64}|\d{1,9})$') { return BlockPage $Matches[1] }
    if ($path -match '^/tx/([0-9a-f]{64})$') {
        $txid = $Matches[1]; $b = $qs["b"]; if ($b -notmatch '^[0-9a-f]{64}$') { $b = $null }
        if (-not $b -and $qs["h"] -match '^\d{1,9}$') { try { $b = Rpc "getblockhash" @([int]$qs["h"]) } catch {} }   # block height given: no transaction index needed
        return TxPage $txid $b
    }
    if ($path -eq "/messages") { return (Page "Messages" (MessagesBody)) }
    if ($path -eq "/nodes") { return (Page "Nodes" (NodesBody)) }
    if ($path -eq "/textsearch") {
        $tq = ([string]$qs["q"]).ToLower().Trim()
        if ($tq.Length -lt 2 -or -not (Test-Path $TxtFile)) { return (Page "Search messages" "<p>Type at least 2 letters. (The message list is made by the GitHub uploader, -Mirror.)</p>") }
        $out = New-Object System.Text.StringBuilder; $n = 0
        $all = [System.IO.File]::ReadAllLines($TxtFile)
        for ($i = $all.Count - 1; $i -ge 0 -and $n -lt 50; $i--) {
            $p = $all[$i].Split('|'); if ($p.Count -lt 5) { continue }
            $hx = $p[3]; $by = New-Object byte[] ([int]($hx.Length / 2))
            for ($k = 0; $k -lt $by.Length; $k++) { $by[$k] = [Convert]::ToByte($hx.Substring($k * 2, 2), 16) }
            if (-not [System.Text.Encoding]::UTF8.GetString($by).ToLower().Contains($tq)) { continue }
            $n++; [void]$out.Append("<p><a href=`"/block/$($p[0])`">Block $($p[0])</a>, $(UTime $p[2])</p>")
        }
        if ($n -eq 0) { [void]$out.Append("<p>No message contains that.</p>") }
        return (Page "Search messages" ("<h2>Messages containing: $(Esc $tq)</h2><p class=`"note`">$Caution</p>" + $out.ToString()))
    }
    if ($path -eq "/fingerprint") {
        $fh = ([string]$qs["h"]).ToLower().Trim()
        if ($fh -notmatch '^[0-9a-f]{64}$') { return (Page "Fingerprint" "<p>Type the 64-character SHA-256 of the file.</p>") }
        if (-not (Test-Path $FpFile)) { return (Page "Fingerprint" "<p>The fingerprint list is made by the GitHub uploader (-Mirror). Start it once, then try again.</p>") }
        foreach ($line in [System.IO.File]::ReadAllLines($FpFile)) {
            $p = $line.Split('|')
            if ($p[0] -eq $fh) { return (Page "Fingerprint" "<h2>Fingerprint found</h2><p class=`"mono`">$fh</p><p>Recorded in block $(A ('/block/' + $p[1]) $p[1]) at $(UTime $p[3]). $(A ('/tx/' + $p[2] + '?h=' + $p[1]) 'Open the transaction')</p>") }
        }
        return (Page "Fingerprint" "<h2>Not found</h2><p class=`"mono`">$fh</p><p>This fingerprint is not in the chain (the list is updated by the GitHub uploader after each block).</p>")
    }
    if ($path -match '^/address/(.+)$') { $a = $Matches[1].ToLower(); if ($a -match $AddrRe) { return AddressPage $a } }
    if ($path -eq "/search") {
        $s = ([string]$qs["q"]).ToLower()
        if ($s -match '^\d{1,9}$') { return BlockPage $s }
        if ($s -match '^[0-9a-f]{64}$') { try { return BlockPage $s } catch { return TxPage $s $null } }
        if ($s -match $AddrRe) { return AddressPage $s }
        return (Page "Not found" "<p>Type a block height, a block hash, a transaction id or a qd1 address.</p>")
    }
    $script:Status = "404 Not Found"
    return (Page "Not found" "<p>Page not found.</p>")
}

# ---------- live web server (127.0.0.1 only) ----------
function Serve {
    $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
    $l.Start()
    Write-Host "Quidcoin explorer running: http://127.0.0.1:$Port  (Ctrl+C to stop)"
    $cache = ""; $cacheAt = [DateTime]::MinValue
    while ($true) {
        while (-not $l.Pending()) { Start-Sleep -Milliseconds 100 }
        $c = $l.AcceptTcpClient()
        try {
            $c.ReceiveTimeout = 5000; $c.SendTimeout = 10000
            $st = $c.GetStream()
            $buf = New-Object byte[] 8192; $got = 0
            while ($got -lt $buf.Length) {
                $n = $st.Read($buf, $got, $buf.Length - $got); if ($n -le 0) { break }; $got += $n
                if ([System.Text.Encoding]::ASCII.GetString($buf, 0, $got).Contains("`r`n`r`n")) { break }
            }
            $reqLines = [System.Text.Encoding]::ASCII.GetString($buf, 0, $got) -split "`r`n"
            $first = $reqLines[0]
            if ($first -match '^GET / ') { $ua = ""; foreach ($rl in $reqLines) { if ($rl -match '^User-Agent:\s*(.*)$') { $ua = $Matches[1] } }; CountVisit $ua }
            $parts = $first.Split(" ")
            $script:Status = "200 OK"
            if ($parts.Count -lt 2 -or ($parts[0] -ne "GET" -and $parts[0] -ne "HEAD")) { $script:Status = "405 Method Not Allowed"; $html = "Only GET." }
            else {
                try {
                    if ($parts[1] -eq "/" -and ([DateTime]::UtcNow - $cacheAt).TotalSeconds -lt 15) { $html = $cache }
                    else {
                        $html = Route $parts[1]
                        if ($parts[1] -eq "/") { $cache = $html; $cacheAt = [DateTime]::UtcNow }
                    }
                } catch {
                    $script:Status = "200 OK"
                    $m = $_.Exception.Message; if (-not $m.StartsWith("Node says")) { $m = "node not reachable or busy" }
                    $html = Page "Not found" ("<p>Not found: " + (Esc $m) + "</p>")
                }
            }
            $body = [System.Text.Encoding]::UTF8.GetBytes([string]$html)
            $hdr = "HTTP/1.0 $($script:Status)`r`nContent-Type: text/html; charset=utf-8`r`nContent-Length: $($body.Length)`r`n" +
                   "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; img-src data:; form-action 'self'`r`n" +
                   "X-Content-Type-Options: nosniff`r`nReferrer-Policy: no-referrer`r`nConnection: close`r`n`r`n"
            $hb = [System.Text.Encoding]::ASCII.GetBytes($hdr)
            $st.Write($hb, 0, $hb.Length)
            if ($parts[0] -ne "HEAD") { $st.Write($body, 0, $body.Length) }
            $st.Flush()
        } catch { } finally { $c.Close() }
    }
}

# ---------- mirror: build static pages (whole chain; later runs only add new blocks) ----------
$StateFile = Join-Path (Split-Path $TokenFile) "mirror-state.txt"
$AddrFile = Join-Path (Split-Path $TokenFile) "mirror-addresses.txt"
$TxtFile = Join-Path (Split-Path $TokenFile) "mirror-texts.txt"   # height|txid|time|hex of first 1000 bytes|size
$FpFile = Join-Path (Split-Path $TokenFile) "mirror-fingerprints.txt"   # sha256|height|txid|time  (32-byte data outputs)   # kind|address|height|txid|amount  (M mined, R received, S sent)
function AddrPage([string]$ad, $list) {
    $recv = 0.0; $sent = 0.0; $mined = 0
    $items = @($list | ForEach-Object { $p = $_.Split('|'); [pscustomobject]@{ k = $p[0]; h = [int]$p[2]; t = $p[3]; v = [double]::Parse($p[4], $Inv) } })
    foreach ($it in $items) { if ($it.k -eq "S") { $sent += $it.v } else { $recv += $it.v }; if ($it.k -eq "M") { $mined++ } }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<h2>Address</h2><p class=`"mono`">$(Esc $ad)$(AType $ad)</p><div class=`"cards`">")
    [void]$sb.Append("<div class=`"card`">Balance<b>$(Amt ($recv - $sent))</b>now</div><div class=`"card`">Received<b>$(Amt $recv)</b>in total</div>")
    [void]$sb.Append("<div class=`"card`">Blocks mined<b>$mined</b>block rewards</div><div class=`"card`">Sent<b>$(Amt $sent)</b>in total</div></div>")
    [void]$sb.Append("<p class=`"note`">New mined coins can be spent after 500 blocks.</p><table><tr><th>Block</th><th>What</th><th>Amount</th><th>Transaction</th></tr>")
    foreach ($it in (@($items | Sort-Object h -Descending) | Select-Object -First 1000)) {
        $what = "Received"; $sign = "+"; if ($it.k -eq "M") { $what = "Mined (block reward)" }; if ($it.k -eq "S") { $what = "Sent"; $sign = "-" }
        [void]$sb.Append("<tr><td><a href=`"block-$($it.h).html`">$($it.h)</a></td><td>$what</td><td>$sign$(Amt $it.v)</td><td class=`"mono`"><a href=`"block-$($it.h).html#tx-$($it.t)`">$(Short $it.t)</a></td></tr>")
    }
    [void]$sb.Append("</table>")
    return (Page "Address $ad" $sb.ToString())
}
function HasPage($h) { return ($null -ne $h -and [int]$h -ge 0 -and [int]$h -le $script:TipHeight) }
function ListNo($h) { return [int][Math]::Floor([double]$h / 100) }
function ListPage([int]$k, $rows) {
    $lo = $k * 100; $hi = [Math]::Min($lo + 99, $script:TipHeight)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<h2>Blocks $lo to $hi</h2><p>")
    if ($k -lt (ListNo $script:TipHeight)) { [void]$sb.Append("<a href=`"blocks-$($k + 1).html`">Newer blocks</a> &nbsp; ") }
    if ($k -gt 0) { [void]$sb.Append("<a href=`"blocks-$($k - 1).html`">Older blocks</a>") }
    [void]$sb.Append("</p><table><tr><th>Height</th><th>Time</th><th>Algo</th><th>Transactions</th><th>Size</th><th>Hash</th></tr>")
    for ($h = $hi; $h -ge $lo; $h--) { [void]$sb.Append($rows[$h]) }
    [void]$sb.Append("</table>")
    return (Page "Blocks $lo to $hi" $sb.ToString())
}
function Row($b) { return "<tr><td>$(A (LBlock $b.height $b.hash) $b.height)</td><td>$(UTime $b.time)</td><td>$(Algo $b)</td><td>$($b.nTx)</td><td>$(Bytes $b.size)</td><td class=`"mono`">$(A (LBlock $b.height $b.hash) (Short $b.hash))</td></tr>" }

function BuildMirror([int]$from) {
    $script:Static = $true
    try {
        $files = [ordered]@{}
        $ci = Rpc "getblockchaininfo"
        $tip = [int]$ci.blocks; $script:TipHeight = $tip
        if ($from -gt $tip) { $from = $tip }
        if ($from -lt 0) { $from = 0 }
        $rows = @{}
        $arows = New-Object System.Collections.Generic.List[string]; $touched = @{}
        $frows = New-Object System.Collections.Generic.List[string]
        $trows = New-Object System.Collections.Generic.List[string]
        if ($from -gt 0 -and (Test-Path $TxtFile)) {
            foreach ($line in [System.IO.File]::ReadAllLines($TxtFile)) { $p = $line.Split('|'); if ($p.Count -ge 5 -and [int]$p[0] -lt $from) { $trows.Add($line) } }
        }
        if ($from -gt 0 -and (Test-Path $FpFile)) {
            foreach ($line in [System.IO.File]::ReadAllLines($FpFile)) { $p = $line.Split('|'); if ($p.Count -ge 4 -and [int]$p[1] -lt $from) { $frows.Add($line) } }
        }
        if ($from -gt 0 -and (Test-Path $AddrFile)) {
            foreach ($line in [System.IO.File]::ReadAllLines($AddrFile)) { $p = $line.Split('|'); if ($p.Count -ge 5 -and [int]$p[2] -lt $from) { $arows.Add($line) } }
        }
        for ($h = $from; $h -le $tip; $h++) {
            $b = GetBlock3 (Rpc "getblockhash" @($h))
            $files["block-$h.html"] = Page "Block $h" (BlockBody $b)
            $rows[$h] = Row $b
            foreach ($tx in @($b.tx)) {   # remember which addresses this block touches
                $isCb = $false
                foreach ($vi in @($tx.vin)) {
                    if ($null -ne $vi.coinbase) { $isCb = $true }
                    elseif ($null -ne $vi.prevout -and $vi.prevout.scriptPubKey.address) {
                        $ad = [string]$vi.prevout.scriptPubKey.address; $arows.Add("S|$ad|$h|$($tx.txid)|$(Fmt $vi.prevout.value '0.########')"); $touched[$ad] = 1
                    }
                }
                foreach ($vo in @($tx.vout)) {
                    if ($vo.scriptPubKey.address) {
                        $ad = [string]$vo.scriptPubKey.address; $kind = "R"; if ($isCb) { $kind = "M" }
                        $arows.Add("$kind|$ad|$h|$($tx.txid)|$(Fmt $vo.value '0.########')"); $touched[$ad] = 1
                    }
                    elseif (-not $isCb -and $vo.scriptPubKey.type -eq "nulldata") {
                        $dd = OpData $vo.scriptPubKey.hex
                        if ($dd.Length -eq 32) { $frows.Add("$(Hex $dd)|$h|$($tx.txid)|$($b.time)") }
                        if (IsText $dd) { $trows.Add("$h|$($tx.txid)|$($b.time)|$(Hex $dd[0..([Math]::Min($dd.Length, 1000) - 1)])|$($dd.Length)") }
                    }
                }
            }
            if ($h % 200 -eq 0) { Write-Host "  built block $h of $tip" }
        }
        # keep the old index files until the upload worked (restored by RestoreIndex if it fails)
        foreach ($f in @($AddrFile, $FpFile, $TxtFile)) { if (Test-Path $f) { Copy-Item -Force $f "$f.bak" } }
        [System.IO.File]::WriteAllLines($AddrFile, $arows)
        [System.IO.File]::WriteAllLines($FpFile, $frows)
        [System.IO.File]::WriteAllLines($TxtFile, $trows)
        $files["texts.txt"] = ($trows -join "`n") + "`n"
        $files["nodes.html"] = Page "Nodes" (NodesBody)
        $files["messages.html"] = Page "Messages" (MessagesBody)
        $files["fingerprints.txt"] = ($frows -join "`n") + "`n"
        $by = @{}
        foreach ($r in $arows) { $ad = $r.Split('|')[1]; if ($touched.ContainsKey($ad)) { if (-not $by.ContainsKey($ad)) { $by[$ad] = New-Object System.Collections.Generic.List[string] }; $by[$ad].Add($r) } }
        foreach ($ad in @($by.Keys)) { $files["address-$ad.html"] = AddrPage $ad $by[$ad] }
        for ($k = (ListNo $from); $k -le (ListNo $tip); $k++) {
            $lo = $k * 100; $hi = [Math]::Min($lo + 99, $tip)
            for ($h = $lo; $h -le $hi; $h++) { if (-not $rows.ContainsKey($h)) { $rows[$h] = Row (Rpc "getblock" @((Rpc "getblockhash" @($h)), 1)) } }
            $files["blocks-$k.html"] = ListPage $k $rows
        }
        $files["index.html"] = IndexPage
        $files[".nojekyll"] = "`n"
        $files["style.css"] = $Css
        $files["quidcoin.svg"] = $TabIcon
        return @{ files = $files; tip = $tip; hash = $ci.bestblockhash }
    } finally { $script:Static = $false }
}

function PublishMirror($files) {
    if (-not (Test-Path $TokenFile)) { throw "No token file at $TokenFile" }
    $token = ([System.IO.File]::ReadAllText($TokenFile)).Trim()
    $tmp = Join-Path $env:TEMP "qexp"; New-Item -ItemType Directory -Force $tmp | Out-Null
    function Gh([string]$method, [string]$url, $obj) {
        $f = Join-Path $tmp "body.json"; $o = Join-Path $tmp "out.json"
        Remove-Item -Force -ErrorAction SilentlyContinue $o
        $ca = @("-s", "-o", $o, "-w", "%{http_code}", "--max-time", "300", "--ssl-no-revoke", "-X", $method,
                "-H", "Authorization: Bearer $token", "-H", "Accept: application/vnd.github+json", "-H", "User-Agent: quidcoin-explorer")
        if ($null -ne $obj) {
            [System.IO.File]::WriteAllText($f, ($obj | ConvertTo-Json -Depth 6 -Compress), (New-Object System.Text.UTF8Encoding $false))
            $ca += @("--data-binary", "@$f")
        }
        $ca += @("https://api.github.com/repos/$Repo/$url")
        if ($TorSocks) { $ca = @("--socks5-hostname", $TorSocks) + $ca }   # -TorSocks "" uploads without Tor (shows your IP to GitHub)
        $code = & $Curl @ca
        $out = ""; if (Test-Path $o) { $out = [System.IO.File]::ReadAllText($o) }
        return @{ code = [string]$code; json = $(if ($out) { try { ConvertFrom-Json $out } catch { $null } } else { $null }); text = $out }
    }
    # start from the site that is already there, so old block pages are kept
    $base = $null
    $r = Gh "GET" "git/ref/heads/$Branch" $null
    if ($r.code -eq "200") {
        $c = Gh "GET" "git/commits/$($r.json.object.sha)" $null
        if ($c.code -eq "200" -and $c.json.tree.sha) { $base = $c.json.tree.sha }
        else { throw "could not read the current site from GitHub ($($c.code)); nothing uploaded, will try again" }
    }
    elseif ($r.code -ne "404") { throw "could not read the current site from GitHub ($($r.code)); nothing uploaded, will try again" }
    # Never replace the whole site with only a few new pages: without the old site, rebuild everything.
    if (-not $base -and -not $files.Contains("block-0.html")) {
        Remove-Item -Force -ErrorAction SilentlyContinue $StateFile
        throw "the site is missing on GitHub; the next run rebuilds it from block 0"
    }
    $keys = @($files.Keys); $i = 0
    while ($i -lt $keys.Count) {   # upload in parts of 150 pages
        $tree = @()
        foreach ($k in $keys[$i..([Math]::Min($i + 149, $keys.Count - 1))]) { $tree += @{ path = $k; mode = "100644"; type = "blob"; content = [string]$files[$k] } }
        $body = @{ tree = $tree }; if ($base) { $body.base_tree = $base }
        $t = Gh "POST" "git/trees" $body
        if ($t.code -ne "201") { throw "GitHub tree failed ($($t.code)): $($t.text)" }
        $base = $t.json.sha; $i += 150
        if ($keys.Count -gt 150) { Write-Host "  uploaded $([Math]::Min($i, $keys.Count)) of $($keys.Count) pages" }
    }
    $r2 = Gh "POST" "git/commits" @{ message = "Explorer update"; tree = $base; parents = @() }
    if ($r2.code -ne "201") { throw "GitHub commit failed ($($r2.code)): $($r2.text)" }
    $r3 = Gh "PATCH" "git/refs/heads/$Branch" @{ sha = $r2.json.sha; force = $true }
    if ($r3.code -ne "200") {
        $r3 = Gh "POST" "git/refs" @{ ref = "refs/heads/$Branch"; sha = $r2.json.sha }
        if ($r3.code -ne "201") { throw "GitHub branch update failed ($($r3.code)): $($r3.text)" }
    }
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}

# Which block to start from: the last uploaded one (its "Next" link changes), or 100 back if the chain changed.
function RestoreIndex { foreach ($f in @($AddrFile, $FpFile, $TxtFile)) { if (Test-Path "$f.bak") { Copy-Item -Force "$f.bak" $f } } }
$MainGenesis = "d350adfc44d3cc5fb0279f41a798d7d1cf88165c440d15c3ae734a3f90bc75b7"
function MirrorStart {
    # Only ever read the real Quidcoin main chain (not a test node or a wallet's node that took the RPC port).
    $ci = Rpc "getblockchaininfo"
    if ($ci.chain -ne "main" -or (Rpc "getblockhash" @(0)) -ne $MainGenesis) { throw "the node on port $RpcPort is not the Quidcoin main chain; nothing changed" }
    if ($ci.initialblockdownload) { throw "the node is still syncing; nothing changed" }
    if ((Test-Path $StateFile)) {
        $sh = [int](([System.IO.File]::ReadAllText($StateFile)).Trim().Split(" ")[0])
        if ([int]$ci.blocks -lt $sh - 100) { throw "the node is at block $($ci.blocks), far behind the site (block $sh); is another node using port $($RpcPort)? Nothing changed" }
    }
    if (-not (Test-Path $StateFile) -or -not (Test-Path $AddrFile) -or -not (Test-Path $FpFile) -or -not (Test-Path $TxtFile)) { return 0 }
    $p = ([System.IO.File]::ReadAllText($StateFile)).Trim().Split(" ")
    $h = [int]$p[0]
    try { if ((Rpc "getblockhash" @($h)) -eq $p[1]) { return $h } } catch {}
    return [Math]::Max(0, $h - 100)
}

# ---------- main ----------
if ($Preview) {
    $m = BuildMirror 0; $files = $m.files
    New-Item -ItemType Directory -Force $OutDir | Out-Null
    foreach ($k in $files.Keys) { [System.IO.File]::WriteAllText((Join-Path $OutDir $k), [string]$files[$k], (New-Object System.Text.UTF8Encoding $false)) }
    Write-Host "Wrote $($files.Count) files to $OutDir . Open $OutDir\index.html in Chrome."
}
elseif ($Mirror) {
    while ($true) {
        try {
            $m = $null
            $m = BuildMirror (MirrorStart)
            try { PublishMirror $m.files } catch { RestoreIndex; throw }
            [System.IO.File]::WriteAllText($StateFile, "$($m.tip) $($m.hash)")
            Write-Host "$(Get-Date -Format HH:mm) mirror updated to block $($m.tip) ($($m.files.Count) pages)"
        }
        catch { Write-Host "$(Get-Date -Format HH:mm) mirror update failed: $($_.Exception.Message)" }
        if ($Once) { break }
        # wait for a new block, but upload at most every 2 minutes (GitHub Pages suggests about 10 site updates per hour; more may be delayed by GitHub)
        $t0 = Get-Date; $seen = $m.hash
        Start-Sleep -Seconds 120
        while (((Get-Date) - $t0).TotalMinutes -lt $Minutes) {
            try { if ((Rpc "getblockchaininfo").bestblockhash -ne $seen) { break } } catch {}
            Start-Sleep -Seconds 20
        }
    }
}
else { Serve }
