# workbuddy-netease-mail-mcp

**中文用户请看：[零基础安装指南](INSTALL.zh-CN.md)**（含获取授权码、一键安装、助手代装、常见问题排查）。

A Model Context Protocol server that gives an AI assistant read/search/send access to NetEase Mail (163, 126, yeah.net) over IMAP and SMTP.

Designed for the WorkBuddy NetEase Mail connector. Uses only the Python standard library; no third-party runtime dependencies. Distributed directly from this GitHub repo via `uvx` — no PyPI account or publishing needed.

## One-line install (WorkBuddy users)

**macOS / Linux** — paste into Terminal:
```bash
curl -fsSL https://raw.githubusercontent.com/kiki91211/workbuddy-netease-mail-mcp/main/install.sh | bash
```

**Windows** — paste into PowerShell:
```powershell
irm https://raw.githubusercontent.com/kiki91211/workbuddy-netease-mail-mcp/main/install.ps1 | iex
```

The installer will:
1. Install `uv` if missing.
2. Ask for your NetEase email address and app password (an app password, NOT your login password — generate it in NetEase Webmail → Settings → POP3/SMTP/IMAP).
3. Store the credentials in your OS secure store: macOS Keychain, Windows DPAPI, or Linux Secret Service (with a mode-600 file fallback). **No plaintext in config files.**
4. Register the `netease-mail` MCP server in `~/.workbuddy/mcp.json` and generate a launcher that reads credentials from the secure store at runtime.
5. Pre-warm the `uvx` cache.

Then restart WorkBuddy and trust the `netease-mail` connector if prompted. To change credentials later, just re-run the installer and enter the new app password.

## Tools

- `list_accounts` — show the connected account and its capabilities
- `search_messages` — search by folder, unread state, subject, sender and date
- `read_message` — read one message body and list its attachments
- `download_attachment` — save an attachment under the configured download root
- `send_message` — two-phase send: first call returns a preview and confirmation token, second call with the token actually sends

## Configuration (environment variables)

Credentials are read from environment variables (the launcher injects them from the OS secure store):

- `NETEASE_MAIL_EMAIL` (required) — full address, e.g. `name@163.com`
- `NETEASE_MAIL_AUTH_CODE` (required) — the app password
- `NETEASE_MAIL_IMAP_HOST` (optional) — defaults to `imap.<domain>`
- `NETEASE_MAIL_SMTP_HOST` (optional) — defaults to `smtp.<domain>`
- `NETEASE_MAIL_DOWNLOAD_DIR` (optional) — defaults to `~/Downloads/netease-mail`
- `NETEASE_MAIL_NAME` (optional) — display name used when sending

Enable IMAP/SMTP in NetEase Webmail before use.

## Run directly (without the installer)

```bash
uvx --from 'git+https://github.com/kiki91211/workbuddy-netease-mail-mcp@v1.0.0' \
  workbuddy-netease-mail-mcp
```

Set `NETEASE_MAIL_EMAIL` and `NETEASE_MAIL_AUTH_CODE` first. The server communicates over stdin/stdout using line-delimited JSON-RPC (MCP stdio transport).

## Privacy

All IMAP/SMTP connections are made directly from the user's machine to NetEase's servers. This package does not collect, transmit, or store mail content or credentials anywhere else. Credentials are held by the host's OS secure store (macOS Keychain / Windows DPAPI / Linux keyring) — never in this repository. Sending requires an explicit confirmation token, valid for five minutes.

## License

MIT

## Releasing (maintainers)

Distributed from GitHub, not PyPI. The installer pins a specific commit so `uvx` resolves deterministically.

To release a new version:

1. Bump `version` in `pyproject.toml` and `__version__` in `src/netease_mail_mcp/__init__.py`.
2. Commit and push to `main`.
3. Create a tag: `git tag v1.0.1 && git push origin v1.0.1`.
4. Get the tag's commit hash: `git rev-parse v1.0.1`.
5. Update the pinned commit hash in `install.sh` and `install.ps1` (both the `REPO_SPEC` and the wrapper heredoc) to the new hash.
6. Commit and push again.

The `.github/workflows/publish.yml` remains available if you later choose to publish to PyPI via Trusted Publishing, but it is not required for the uvx-based install.
