# Quidcoin explorer

Under development. Built with AI assistance. No guarantees.

Public copy (updated after each block): https://ninigem74-source.github.io/quidcoin-explorer/

## Run your own explorer from your own node

The explorer only reads from your own Quidcoin node (read-only RPC commands, no JavaScript on the live site). Nothing to install. Your node must be running.

**Windows (PowerShell)**: download `explorer.ps1`, then:

    powershell -ExecutionPolicy Bypass -File explorer.ps1 -DataDir C:\Quidcoin\data

Open http://127.0.0.1:27380 in your browser. It reads the node's `.cookie`, or `rpcuser`/`rpcpassword` from `quidcoin.conf`.

**Linux or phone (Termux/Debian)**: download `explorer.py` (simpler version), then:

    QDC_DATADIR=$HOME/.quidcoin python3 explorer.py

Open http://127.0.0.1:27380.

**Optional: your own onion explorer.** Add to your torrc and restart Tor:

    HiddenServiceDir <a folder for it>
    HiddenServicePort 80 127.0.0.1:27380

The address is in `<that folder>/hostname`; it opens in Tor Browser.

**Optional: your own public copy on GitHub Pages** (Windows): make your own repository and a fine-grained token with Contents read/write for that repository only, save the token in a file, then:

    powershell -ExecutionPolicy Bypass -File explorer.ps1 -Mirror -Repo <you>/<repo> -TokenFile <token file>

Uploads go over Tor (127.0.0.1:9050) by default. Turn on Pages for the `gh-pages` branch.

Text that people write into the chain is shown behind "Show message" with a caution; `-HideText` hides it completely.
