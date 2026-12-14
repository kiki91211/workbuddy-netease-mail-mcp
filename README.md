# workbuddy-netease-mail-mcp

A Model Context Protocol server that gives an AI assistant read/search/send access to NetEase Mail (163, 126, yeah.net) over IMAP and SMTP.

Designed for the WorkBuddy NetEase Mail connector. Uses only the Python standard library; no third-party runtime dependencies.

## Tools

- `list_accounts` — show the connected account and its capabilities
- `search_messages` — search by folder, unread state, subject, sender and date
- `read_message` — read one message body and list its attachments
- `download_attachment` — save an attachment under the configured download root
- `send_message` — two-phase send: first call returns a preview and confirmation token, second call with the token actually sends

## Configuration

Credentials are read from environment variables, supplied by the host application's encrypted authorization form:

- `NETEASE_MAIL_EMAIL` (required) — full address, e.g. `name@163.com`
- `NETEASE_MAIL_AUTH_CODE` (required) — the app password generated in NetEase Webmail under Settings → POP3/SMTP/IMAP; this is NOT the login password
- `NETEASE_MAIL_IMAP_HOST` (optional) — defaults to `imap.<domain>`
- `NETEASE_MAIL_SMTP_HOST` (optional) — defaults to `smtp.<domain>`
- `NETEASE_MAIL_DOWNLOAD_DIR` (optional) — defaults to `~/Downloads/netease-mail`
- `NETEASE_MAIL_NAME` (optional) — display name used when sending

Enable IMAP/SMTP in NetEase Webmail before use. No credentials are stored in this package.

## Run

```bash
uvx workbuddy-netease-mail-mcp
```

The server communicates over stdin/stdout using line-delimited JSON-RPC (MCP stdio transport).

## Privacy

All IMAP/SMTP connections are made directly from the user's machine to NetEase's servers. This package does not collect, transmit, or store mail content or credentials anywhere else. Sending requires an explicit confirmation token, valid for five minutes.

## License

MIT

## Releasing (maintainers)

Publishing uses PyPI Trusted Publishing (OIDC). No PyPI API token is stored in GitHub.

One-time setup:

1. Enable two-factor authentication on PyPI.
2. Create a GitHub repository (suggested name: `workbuddy-netease-mail-mcp`) and push this directory to its default branch.
3. On PyPI, open <https://pypi.org/manage/account/publishing/> and add a **pending publisher**:
   - PyPI Project Name: `workbuddy-netease-mail-mcp`
   - Owner: your GitHub user or organization
   - Repository name: the repository from step 2
   - Workflow filename: `publish.yml`
   - Environment name: `pypi`
4. In the GitHub repository, create an environment named `pypi` under Settings → Environments (add required reviewers if desired).

To release:

1. Bump `version` in `pyproject.toml` (and `__version__` in `src/netease_mail_mcp/__init__.py`).
2. Commit and push.
3. Tag and push the tag: `git tag v1.0.0 && git push origin v1.0.0`.

The tag must match the version in `pyproject.toml`; the workflow checks this before building. The `Publish to PyPI` action then builds the sdist and wheel and uploads them with OIDC.
