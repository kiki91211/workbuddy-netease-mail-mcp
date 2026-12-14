#!/usr/bin/env python3
"""NetEase Mail MCP server (IMAP read + SMTP send), Python standard library only.

Credentials are supplied by the WorkBuddy token authorization form and arrive as
environment variables. Nothing secret is stored in this file or the plugin package.
"""

import base64
import binascii
import calendar
import email
import hashlib
import imaplib
import json
import os
import re
import secrets
import smtplib
import subprocess
import sys
import time
from datetime import datetime, timedelta, timezone
from email.header import decode_header, make_header
from email.message import EmailMessage
from email.utils import parsedate_to_datetime

DEFAULT_DOWNLOAD_ROOT = os.path.expanduser("~/Downloads/netease-mail")
CONFIRM_TTL_SECONDS = 300
MAX_FETCH_CHARS = 20000
MAX_SCAN = 3000
MAX_RESULTS = 500
MAX_ATTACHMENTS = 3
MAX_ATTACHMENT_BYTES = 10 * 1024 * 1024
MAX_TOTAL_ATTACHMENT_BYTES = 20 * 1024 * 1024

_pending = {}


def log(message):
    print("[netease-mail] " + str(message), file=sys.stderr, flush=True)


def get_config():
    address = (os.environ.get("NETEASE_MAIL_EMAIL") or "").strip()
    auth_code = os.environ.get("NETEASE_MAIL_AUTH_CODE") or ""
    if not address or not auth_code:
        raise ValueError(
            "NetEase Mail is not connected. Fill the email address and authorization "
            "code in the WorkBuddy connector authorization form."
        )
    domain = address.rsplit("@", 1)[-1].lower() if "@" in address else "163.com"
    imap_host = (os.environ.get("NETEASE_MAIL_IMAP_HOST") or "").strip() or "imap." + domain
    smtp_host = (os.environ.get("NETEASE_MAIL_SMTP_HOST") or "").strip() or "smtp." + domain
    download_root = (os.environ.get("NETEASE_MAIL_DOWNLOAD_DIR") or "").strip() or DEFAULT_DOWNLOAD_ROOT
    return {
        "email": address,
        "auth_code": auth_code,
        "imap_host": imap_host,
        "smtp_host": smtp_host,
        "download_root": os.path.expanduser(download_root),
        "display_name": (os.environ.get("NETEASE_MAIL_NAME") or "").strip() or address.split("@", 1)[0],
    }


def decode_header_value(raw):
    if not raw:
        return ""
    try:
        return str(make_header(decode_header(raw)))
    except (UnicodeError, TypeError, ValueError):
        return raw


def safe_filename(name):
    name = decode_header_value(name).replace("/", "_").replace("\\", "_")
    name = re.sub(r"[\x00-\x1f]", "_", name).strip(" .")
    return name[:180] or "attachment.bin"


def connect_imap(cfg):
    mail = imaplib.IMAP4_SSL(cfg["imap_host"], 993, timeout=30)
    # NetEase rejects SELECT with "Unsafe Login" unless IMAP ID is sent before LOGIN.
    imaplib.Commands["ID"] = ("NONAUTH", "AUTH", "SELECTED")
    typ, data = mail._simple_command(
        "ID", '("name" "WorkBuddy" "version" "1.0" "vendor" "WorkBuddy")'
    )
    if typ != "OK":
        raise RuntimeError("IMAP ID handshake failed: " + str(data))
    typ, data = mail.login(cfg["email"], cfg["auth_code"])
    if typ != "OK":
        raise RuntimeError("IMAP login failed: " + str(data))
    return mail


def close_imap(mail):
    try:
        mail.close()
    except Exception:
        pass
    try:
        mail.logout()
    except Exception:
        pass


def fetch_message(mail, seq):
    # NetEase returns empty data for UID FETCH, so use sequence numbers.
    typ, data = mail.fetch(str(seq), "(BODY.PEEK[])")
    if typ != "OK" or not data or data[0] is None:
        raise RuntimeError("message not found: " + str(seq))
    raw = data[0][1] if isinstance(data[0], tuple) else data[0]
    return email.message_from_bytes(raw)


def imap_date(value):
    if not value:
        return ""
    try:
        date = datetime.fromisoformat(str(value).replace("Z", "+00:00")).date()
    except (ValueError, TypeError):
        try:
            date = datetime.strptime(str(value)[:10], "%Y-%m-%d").date()
        except (ValueError, TypeError):
            raise ValueError("invalid date, use YYYY-MM-DD: " + str(value))
    return "{:02d}-{}-{:04d}".format(date.day, calendar.month_abbr[date.month], date.year)


def result_text(data):
    return {"content": [{"type": "text", "text": json.dumps(data, ensure_ascii=False)}], "isError": False}


def error_text(message, code=None, details=None):
    payload = {"error": {"message": str(message)}}
    if code is not None:
        payload["error"]["code"] = code
    if details is not None:
        payload["error"]["details"] = details
    return {"content": [{"type": "text", "text": json.dumps(payload, ensure_ascii=False)}], "isError": True}


def list_accounts(cfg, args):
    return {
        "accounts": [
            {
                "email": cfg["email"],
                "name": cfg["display_name"],
                "imap_host": cfg["imap_host"],
                "smtp_host": cfg["smtp_host"],
                "capabilities": ["mail:read", "mail:send", "attachment:download"],
            }
        ]
    }


def search_messages(cfg, args):
    folder = str(args.get("folder") or "INBOX")
    unread = bool(args.get("unread", False))
    subject_filter = str(args.get("subject") or "")
    from_filter = str(args.get("from") or args.get("from_contains") or "")
    limit = max(1, min(int(args.get("limit", 100)), MAX_RESULTS))
    max_scan = max(1, min(int(args.get("max_scan", 2000)), MAX_SCAN))

    criteria = "UNSEEN" if unread else "ALL"
    since = imap_date(args.get("after"))
    before = imap_date(args.get("before"))
    if since:
        criteria += " SINCE " + since
    if before:
        criteria += " BEFORE " + before

    mail = connect_imap(cfg)
    try:
        typ, _ = mail.select(folder, readonly=True)
        if typ != "OK":
            raise RuntimeError("cannot open folder: " + folder)
        typ, data = mail.search(None, criteria)
        if typ != "OK":
            raise RuntimeError("IMAP search failed for criteria: " + criteria)
        seqs = data[0].split() if data and data[0] else []
        seqs.reverse()
        scanned = seqs[:max_scan]
        truncated = len(seqs) > max_scan

        messages = []
        for seq in scanned:
            typ, chunk = mail.fetch(
                seq.decode(),
                "(BODY.PEEK[HEADER.FIELDS (DATE FROM SUBJECT)] FLAGS)",
            )
            if typ != "OK" or not chunk or chunk[0] is None:
                continue
            headers = email.message_from_bytes(chunk[0][1])
            subject = decode_header_value(headers.get("Subject"))
            sender = decode_header_value(headers.get("From"))
            if subject_filter and subject_filter.lower() not in subject.lower():
                continue
            if from_filter and from_filter.lower() not in sender.lower():
                continue
            flags_raw = ""
            if b"FLAGS" in chunk[0][0].upper():
                match = re.search(rb"FLAGS \(([^)]*)\)", chunk[0][0], re.I)
                flags_raw = match.group(1).decode("ascii", "ignore") if match else ""
            try:
                date_str = parsedate_to_datetime(headers.get("Date", "")).strftime("%Y-%m-%d %H:%M")
            except (TypeError, ValueError):
                date_str = headers.get("Date", "")
            messages.append(
                {
                    "id": seq.decode(),
                    "date": date_str,
                    "from": sender,
                    "subject": subject,
                    "flags": flags_raw.split(),
                }
            )
            if len(messages) >= limit:
                truncated = truncated or scanned[-1] != seq
                break
        return {"messages": messages, "truncated": truncated, "criteria": criteria}
    finally:
        close_imap(mail)


def read_message(cfg, args):
    seq = str(args.get("id") or "")
    if not seq or not seq.isdigit():
        raise ValueError("id is required and must be the numeric id from search_messages")
    mark_read = bool(args.get("mark_read", True))
    max_chars = max(1, min(int(args.get("max_chars", 8000)), MAX_FETCH_CHARS))

    mail = connect_imap(cfg)
    try:
        mail.select(args.get("folder") or "INBOX", readonly=not mark_read)
        msg = fetch_message(mail, seq)

        body = ""
        attachments = []
        index = 0
        for part in msg.walk():
            if part.get_content_maintype() == "multipart":
                continue
            filename = part.get_filename()
            if filename:
                payload = part.get_payload(decode=True) or b""
                attachments.append(
                    {
                        "index": index,
                        "filename": decode_header_value(filename),
                        "content_type": part.get_content_type(),
                        "size": len(payload),
                    }
                )
                index += 1
            elif part.get_content_type() == "text/plain" and not body:
                payload = part.get_payload(decode=True) or b""
                charset = part.get_content_charset() or "utf-8"
                body = payload.decode(charset, "replace")

        if mark_read:
            typ, _ = mail.store(seq, "+FLAGS", "(\\Seen)")
            if typ != "OK":
                raise RuntimeError("failed to mark message as read: " + seq)

        return {
            "id": seq,
            "subject": decode_header_value(msg.get("Subject")),
            "from": decode_header_value(msg.get("From")),
            "to": decode_header_value(msg.get("To")),
            "date": msg.get("Date", ""),
            "body": body[:max_chars],
            "truncated_body": len(body) > max_chars,
            "attachments": attachments,
        }
    finally:
        close_imap(mail)


def download_attachment(cfg, args):
    seq = str(args.get("id") or "")
    if not seq or not seq.isdigit():
        raise ValueError("id is required and must be the numeric id from search_messages")
    index = int(args.get("index", 0))
    dest_dir = str(args.get("dest_dir") or "")

    root = os.path.abspath(cfg["download_root"])
    target_dir = os.path.abspath(os.path.normpath(os.path.join(root, dest_dir)))
    if os.path.commonpath([root, target_dir]) != root:
        raise ValueError("dest_dir is outside the download root")
    os.makedirs(target_dir, exist_ok=True)

    mail = connect_imap(cfg)
    try:
        mail.select(args.get("folder") or "INBOX", readonly=True)
        msg = fetch_message(mail, seq)
        found = None
        idx = 0
        for part in msg.walk():
            if part.get_content_maintype() == "multipart":
                continue
            if part.get_filename():
                if idx == index:
                    found = part
                    break
                idx += 1
        if found is None:
            raise ValueError("attachment index out of range: " + str(index))

        payload = found.get_payload(decode=True) or b""
        if len(payload) > 50 * 1024 * 1024:
            raise ValueError("attachment exceeds 50 MB limit")
        filename = safe_filename(found.get_filename())
        stem, ext = os.path.splitext(filename)
        path = os.path.join(target_dir, filename)
        counter = 1
        while os.path.exists(path):
            path = os.path.join(target_dir, "{} ({}){}".format(stem, counter, ext))
            counter += 1
        with open(path, "wb") as handle:
            handle.write(payload)
        os.chmod(path, 0o600)
        if sys.platform == "darwin":
            try:
                subprocess.run(
                    ["xattr", "-w", "com.apple.quarantine", "0083;00000000;WorkBuddy", path],
                    check=False,
                    capture_output=True,
                )
            except OSError:
                pass
        return {
            "path": path,
            "saved_as": os.path.basename(path),
            "filename": filename,
            "size": len(payload),
            "sha256": hashlib.sha256(payload).hexdigest(),
            "content_type": found.get_content_type(),
        }
    finally:
        close_imap(mail)


def clean_addresses(items):
    if not isinstance(items, list) or not items:
        raise ValueError("at least one recipient is required in to")
    cleaned = []
    for item in items:
        address = item.get("email") if isinstance(item, dict) else item
        address = str(address or "").strip()
        if not re.fullmatch(r"[^@\s<>]+@[^@\s<>]+\.[^@\s<>]+", address):
            raise ValueError("invalid recipient address: " + address)
        cleaned.append((address, str(item.get("name") or "").strip() if isinstance(item, dict) else ""))
    return cleaned


def build_message(cfg, payload):
    to_list = clean_addresses(payload.get("to"))
    cc_list = clean_addresses(payload.get("cc")) if payload.get("cc") else []
    bcc_list = clean_addresses(payload.get("bcc")) if payload.get("bcc") else []
    subject = str(payload.get("subject") or "")
    body = str(payload.get("body") or "")
    if not subject:
        raise ValueError("subject is required")
    if not body:
        raise ValueError("body is required")
    if re.search(r"[\r\n]", subject):
        raise ValueError("subject must not contain line breaks")

    msg = EmailMessage()
    msg["From"] = "{} <{}>".format(cfg["display_name"], cfg["email"]) if cfg["display_name"] else cfg["email"]
    msg["To"] = ", ".join(addr for addr, _ in to_list)
    if cc_list:
        msg["Cc"] = ", ".join(addr for addr, _ in cc_list)
    msg["Subject"] = subject
    subtype = "html" if str(payload.get("body_format") or "PLAIN").upper() == "HTML" else "plain"
    msg.set_content(body, charset="utf-8", subtype=subtype)

    for attachment in payload.get("attachments") or []:
        filename = safe_filename(attachment.get("filename") or "attachment.bin")
        try:
            raw = base64.b64decode(str(attachment.get("content") or ""), validate=True)
        except (binascii.Error, ValueError):
            raise ValueError("attachment content must be valid Base64: " + filename)
        maintype, _, subtype_name = (attachment.get("content_type") or "application/octet-stream").partition("/")
        msg.add_attachment(raw, maintype=maintype or "application", subtype=subtype_name or "octet-stream", filename=filename)

    return msg, [addr for addr, _ in to_list + cc_list + bcc_list]


def send_message(cfg, args):
    token = str(args.get("confirmation_token") or "")
    if not token:
        to_list = clean_addresses(args.get("to"))
        attachments = args.get("attachments") or []
        if len(attachments) > MAX_ATTACHMENTS:
            raise ValueError("too many attachments, max " + str(MAX_ATTACHMENTS))
        total = 0
        for attachment in attachments:
            try:
                size = len(base64.b64decode(str(attachment.get("content") or ""), validate=True))
            except (binascii.Error, ValueError):
                raise ValueError("attachment content must be valid Base64")
            if size > MAX_ATTACHMENT_BYTES:
                raise ValueError("single attachment exceeds 10 MB")
            total += size
        if total > MAX_TOTAL_ATTACHMENT_BYTES:
            raise ValueError("total attachments exceed 20 MB")

        confirm_token = "ctk_" + secrets.token_urlsafe(24)
        expires = datetime.now(timezone.utc) + timedelta(seconds=CONFIRM_TTL_SECONDS)
        _pending[confirm_token] = {
            "args": dict(args),
            "expires": expires.timestamp(),
        }
        summary = {
            "from": cfg["email"],
            "to": [addr for addr, _ in to_list],
            "subject": str(args.get("subject") or ""),
            "attachment_count": len(attachments),
        }
        return error_text(
            "confirmation required",
            code=42801,
            details={
                "confirmation_token": confirm_token,
                "expires_at": expires.isoformat().replace("+00:00", "Z"),
                "operation_summary": summary,
            },
        )

    pending = _pending.pop(token, None)
    if pending is None or pending["expires"] < time.time():
        return error_text("confirmation token is invalid or expired; call send_message again to get a new one")

    payload = pending["args"]
    try:
        msg, recipients = build_message(cfg, payload)
    except ValueError as exc:
        return error_text(str(exc))
    with smtplib.SMTP_SSL(cfg["smtp_host"], 465, timeout=30) as smtp:
        smtp.login(cfg["email"], cfg["auth_code"])
        refused = smtp.send_message(msg, from_addr=cfg["email"], to_addrs=recipients)
    if refused:
        return error_text("SMTP refused some recipients: " + ", ".join(refused))
    return {
        "sent": True,
        "from": cfg["email"],
        "to": [addr for addr, _ in clean_addresses(payload.get("to"))],
        "subject": str(payload.get("subject") or ""),
    }


TOOLS = [
    {
        "name": "list_accounts",
        "description": "List the connected NetEase account and its capabilities. Call this first in a session.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "search_messages",
        "description": "Search mailbox messages by folder, unread state, subject, sender and date.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "folder": {"type": "string", "description": "Mailbox folder, default INBOX"},
                "unread": {"type": "boolean", "description": "Only unread messages"},
                "subject": {"type": "string", "description": "Subject substring filter"},
                "from": {"type": "string", "description": "Sender substring filter"},
                "after": {"type": "string", "description": "Start date YYYY-MM-DD"},
                "before": {"type": "string", "description": "End date YYYY-MM-DD (exclusive)"},
                "limit": {"type": "integer", "description": "Max results, default 100, max 500"},
                "max_scan": {"type": "integer", "description": "Max messages to scan, default 2000, max 3000"},
            },
        },
    },
    {
        "name": "read_message",
        "description": "Read one message body and its attachment list.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "id": {"type": "string", "description": "Message id from search_messages"},
                "folder": {"type": "string", "description": "Mailbox folder, default INBOX"},
                "mark_read": {"type": "boolean", "description": "Mark as read, default true"},
                "max_chars": {"type": "integer", "description": "Max body characters, default 8000"},
            },
            "required": ["id"],
        },
    },
    {
        "name": "download_attachment",
        "description": "Save one attachment under the configured download root.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "id": {"type": "string", "description": "Message id"},
                "index": {"type": "integer", "description": "Attachment index from read_message"},
                "dest_dir": {"type": "string", "description": "Subdirectory under the download root"},
                "folder": {"type": "string", "description": "Mailbox folder, default INBOX"},
            },
            "required": ["id", "index"],
        },
    },
    {
        "name": "send_message",
        "description": "Send an email. First call without confirmation_token to get a preview, then call again with the token after the user confirms.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "to": {
                    "type": "array",
                    "description": "Recipients, each {email, name?}",
                    "items": {
                        "type": "object",
                        "properties": {"email": {"type": "string"}, "name": {"type": "string"}},
                        "required": ["email"],
                    },
                },
                "cc": {"type": "array", "items": {"type": "object", "properties": {"email": {"type": "string"}}}},
                "bcc": {"type": "array", "items": {"type": "object", "properties": {"email": {"type": "string"}}}},
                "subject": {"type": "string"},
                "body": {"type": "string"},
                "body_format": {"type": "string", "description": "PLAIN (default) or HTML"},
                "confirmation_token": {"type": "string", "description": "Only include after the user confirms"},
                "attachments": {
                    "type": "array",
                    "description": "Max 3 files, 10 MB each, 20 MB total",
                    "items": {
                        "type": "object",
                        "properties": {
                            "filename": {"type": "string"},
                            "content_type": {"type": "string"},
                            "content": {"type": "string", "description": "Base64-encoded content"},
                        },
                        "required": ["filename", "content"],
                    },
                },
            },
            "required": ["to", "subject", "body"],
        },
    },
]

DISPATCH = {
    "list_accounts": list_accounts,
    "search_messages": search_messages,
    "read_message": read_message,
    "download_attachment": download_attachment,
    "send_message": send_message,
}


def handle(req):
    method = req.get("method")
    rid = req.get("id")
    if method == "initialize":
        return {
            "jsonrpc": "2.0",
            "id": rid,
            "result": {
                "protocolVersion": "2024-11-05",
                "capabilities": {"tools": {}},
                "serverInfo": {"name": "netease-mail", "version": "1.0.0"},
            },
        }
    if method in ("notifications/initialized", "notifications/cancelled"):
        return None
    if method == "ping":
        return {"jsonrpc": "2.0", "id": rid, "result": {}}
    if method == "tools/list":
        return {"jsonrpc": "2.0", "id": rid, "result": {"tools": TOOLS}}
    if method == "tools/call":
        params = req.get("params") or {}
        name = params.get("name")
        args = params.get("arguments") or {}
        if name not in DISPATCH:
            return {"jsonrpc": "2.0", "id": rid, "result": error_text("unknown tool: " + str(name))}
        try:
            cfg = get_config()
            data = DISPATCH[name](cfg, args)
            if "content" in data and "isError" in data:
                return {"jsonrpc": "2.0", "id": rid, "result": data}
            return {"jsonrpc": "2.0", "id": rid, "result": result_text(data)}
        except Exception as exc:
            log("{} failed: {}".format(name, exc))
            return {"jsonrpc": "2.0", "id": rid, "result": error_text("{} failed: {}".format(name, exc))}
    return {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "method not found: " + str(method)}}


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except (ValueError, TypeError):
            continue
        resp = handle(req)
        if resp is None:
            continue
        sys.stdout.write(json.dumps(resp, ensure_ascii=False) + "\n")
        sys.stdout.flush()


if __name__ == "__main__":
    main()
