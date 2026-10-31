from __future__ import annotations

import base64
import json
import re
import threading
import urllib.parse
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable


REPORT_SCREENSHOT_MAX_BYTES = 280 * 1024
REPORT_STATUSES = {"new", "reviewing", "accepted", "duplicate", "rejected", "resolved"}
REPORT_CATEGORIES = {"bug", "suggestion", "preference"}
IMAGE_SIGNATURES = {
    "image/jpeg": lambda value: value.startswith(b"\xff\xd8\xff"),
}
JPEG_START_OF_FRAME = {0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF}


class ReportAlreadyClaimedError(ValueError):
    """Raised when another authorized reviewer owns the report."""


def jpeg_dimensions(image: bytes) -> tuple[int, int] | None:
    offset = 2
    while offset + 3 < len(image):
        if image[offset] != 0xFF:
            offset += 1
            continue
        while offset < len(image) and image[offset] == 0xFF:
            offset += 1
        if offset >= len(image):
            return None
        marker = image[offset]
        offset += 1
        if marker in {0xD8, 0xD9, 0x01} or 0xD0 <= marker <= 0xD7:
            continue
        if offset + 2 > len(image):
            return None
        segment_length = int.from_bytes(image[offset : offset + 2], "big")
        if segment_length < 2 or offset + segment_length > len(image):
            return None
        if marker in JPEG_START_OF_FRAME:
            if segment_length < 7:
                return None
            height = int.from_bytes(image[offset + 3 : offset + 5], "big")
            width = int.from_bytes(image[offset + 5 : offset + 7], "big")
            return (width, height) if width and height else None
        offset += segment_length
    return None


def normalize_submission(payload: Any) -> dict[str, Any]:
    if not isinstance(payload, dict):
        raise ValueError("Complete the report form and try again.")
    if str(payload.get("contact") or "").strip():
        raise ValueError("The report could not be submitted.")

    category = str(payload.get("category") or "").strip().lower()
    if category not in REPORT_CATEGORIES:
        raise ValueError("Choose whether this is a bug, suggestion, or preference.")

    title = re.sub(r"\s+", " ", str(payload.get("title") or "")).strip()
    description = str(payload.get("description") or "").replace("\x00", "").strip()
    if not 8 <= len(title) <= 100:
        raise ValueError("Add a short title between 8 and 100 characters.")
    if not 20 <= len(description) <= 2400:
        raise ValueError("Describe what happened in 20 to 2,400 characters.")

    page_path = str(payload.get("pagePath") or "/").strip()
    parsed_page = urllib.parse.urlsplit(page_path)
    if (
        not page_path.startswith("/")
        or page_path.startswith("//")
        or parsed_page.scheme
        or parsed_page.netloc
        or len(page_path) > 180
    ):
        page_path = "/"
    else:
        page_path = parsed_page.path or "/"

    screenshot_data_url = str(payload.get("screenshot") or "").strip()
    screenshot_mime = ""
    screenshot_bytes = b""
    if screenshot_data_url:
        match = re.fullmatch(r"data:(image/jpeg);base64,([A-Za-z0-9+/=]+)", screenshot_data_url)
        if not match:
            raise ValueError("The screenshot must be compressed as a JPG image.")
        screenshot_mime = match.group(1)
        try:
            screenshot_bytes = base64.b64decode(match.group(2), validate=True)
        except (ValueError, base64.binascii.Error):
            raise ValueError("The screenshot file could not be read.") from None
        if not screenshot_bytes or len(screenshot_bytes) > REPORT_SCREENSHOT_MAX_BYTES:
            raise ValueError("Screenshots must be smaller than 280 KB after compression.")
        if not IMAGE_SIGNATURES[screenshot_mime](screenshot_bytes):
            raise ValueError("The screenshot content does not match its image type.")
        dimensions = jpeg_dimensions(screenshot_bytes)
        if not dimensions or max(dimensions) > 8000 or dimensions[0] * dimensions[1] > 20_000_000:
            raise ValueError("The screenshot has invalid or excessive image dimensions.")

    return {
        "category": category,
        "title": title,
        "description": description,
        "pagePath": page_path,
        "screenshotMime": screenshot_mime,
        "screenshotBytes": screenshot_bytes,
    }


def public_report(report: dict[str, Any], include_screenshot: bool = False) -> dict[str, Any]:
    result = {
        "id": str(report.get("id") or ""),
        "category": str(report.get("category") or "bug"),
        "title": str(report.get("title") or ""),
        "description": str(report.get("description") or ""),
        "pagePath": str(report.get("pagePath") or "/"),
        "submitterProfileId": str(report.get("submitterProfileId") or ""),
        "submitterName": str(report.get("submitterName") or "Listener"),
        "screenshotMime": str(report.get("screenshotMime") or ""),
        "hasScreenshot": bool(report.get("screenshotDataUrl") or report.get("screenshotBytes")),
        "status": str(report.get("status") or "new"),
        "adminNote": str(report.get("adminNote") or ""),
        "claimedBy": str(report.get("claimedBy") or ""),
        "claimedAt": str(report.get("claimedAt") or ""),
        "resolvedBy": str(report.get("resolvedBy") or ""),
        "createdAt": str(report.get("createdAt") or ""),
        "updatedAt": str(report.get("updatedAt") or ""),
    }
    if include_screenshot:
        result["screenshot"] = str(report.get("screenshotDataUrl") or "")
    return result


class UserReportStore:
    def __init__(self, local_path: Path):
        self.local_path = local_path
        self._lock = threading.RLock()

    def _read_local(self) -> list[dict[str, Any]]:
        try:
            value = json.loads(self.local_path.read_text(encoding="utf-8")) if self.local_path.exists() else []
        except (OSError, json.JSONDecodeError):
            return []
        return value if isinstance(value, list) else []

    def _write_local(self, reports: list[dict[str, Any]]) -> None:
        self.local_path.parent.mkdir(parents=True, exist_ok=True)
        temp_path = self.local_path.with_suffix(self.local_path.suffix + ".tmp")
        temp_path.write_text(json.dumps(reports, ensure_ascii=False), encoding="utf-8")
        temp_path.replace(self.local_path)

    @staticmethod
    def _database_rows(rows: list[Any]) -> list[dict[str, Any]]:
        return [public_report({
            "id": row[0], "category": row[1], "title": row[2], "description": row[3],
            "pagePath": row[4], "submitterProfileId": row[5] or "", "submitterName": row[6],
            "screenshotMime": row[7] or "", "screenshotDataUrl": "yes" if row[7] else "",
            "status": row[8], "adminNote": row[9], "createdAt": row[10].isoformat(),
            "updatedAt": row[11].isoformat(), "claimedBy": row[12] or "",
            "claimedAt": row[13].isoformat() if row[13] else "",
            "resolvedBy": row[14] if len(row) > 14 else "",
        }) for row in rows]

    def create(
        self,
        submission: dict[str, Any],
        profile_id: str,
        submitter_name: str,
        database_url: str,
        ensure_database: Callable[[], None],
    ) -> dict[str, Any]:
        now = datetime.now(timezone.utc).isoformat()
        report_id = str(uuid.uuid4())
        screenshot_bytes = submission["screenshotBytes"]
        report = {
            "id": report_id, "category": submission["category"], "title": submission["title"],
            "description": submission["description"], "pagePath": submission["pagePath"],
            "submitterProfileId": profile_id, "submitterName": (submitter_name or "Listener")[:60],
            "screenshotMime": submission["screenshotMime"],
            "screenshotDataUrl": f"data:{submission['screenshotMime']};base64,{base64.b64encode(screenshot_bytes).decode('ascii')}" if screenshot_bytes else "",
            "status": "new", "adminNote": "", "claimedBy": "", "claimedAt": "",
            "resolvedBy": "",
            "createdAt": now, "updatedAt": now,
        }
        if database_url:
            ensure_database()
            import psycopg

            with psycopg.connect(database_url, connect_timeout=5) as connection:
                connection.execute(
                    """INSERT INTO luma_user_reports (
                        id, category, title, description, page_path, submitter_profile_id,
                        submitter_name, screenshot_mime, screenshot_data
                    ) VALUES (%s::uuid, %s, %s, %s, %s, %s::uuid, %s, %s, %s)""",
                    (report_id, report["category"], report["title"], report["description"],
                     report["pagePath"], profile_id or None, report["submitterName"],
                     report["screenshotMime"] or None, screenshot_bytes or None),
                )
                connection.commit()
        else:
            with self._lock:
                reports = self._read_local()
                reports.append(report)
                self._write_local(reports)
        return public_report(report)

    def list(self, limit: int, status: str, database_url: str, ensure_database: Callable[[], None]) -> list[dict[str, Any]]:
        if status and status not in REPORT_STATUSES:
            raise ValueError("Invalid report status.")
        safe_limit = min(max(int(limit), 1), 100)
        if database_url:
            ensure_database()
            import psycopg

            base_query = """SELECT id::text, category, title, description, page_path, submitter_profile_id::text,
                                  submitter_name, screenshot_mime, status, admin_note, created_at, updated_at,
                                  claimed_by, claimed_at, resolved_by
                           FROM luma_user_reports"""
            with psycopg.connect(database_url, connect_timeout=5) as connection:
                if status:
                    rows = connection.execute(base_query + " WHERE status = %s ORDER BY created_at DESC LIMIT %s", (status, safe_limit)).fetchall()
                else:
                    rows = connection.execute(base_query + " ORDER BY created_at DESC LIMIT %s", (safe_limit,)).fetchall()
            return self._database_rows(rows)
        with self._lock:
            reports = self._read_local()
        selected = [item for item in reports if not status or item.get("status") == status]
        selected.sort(key=lambda item: str(item.get("createdAt") or ""), reverse=True)
        return [public_report(item) for item in selected[:safe_limit]]

    def get(self, report_id: str, database_url: str, ensure_database: Callable[[], None]) -> dict[str, Any] | None:
        try:
            canonical_id = str(uuid.UUID(report_id))
        except (ValueError, AttributeError, TypeError):
            return None
        if database_url:
            ensure_database()
            import psycopg

            with psycopg.connect(database_url, connect_timeout=5) as connection:
                row = connection.execute(
                    """SELECT id::text, category, title, description, page_path, submitter_profile_id::text,
                              submitter_name, screenshot_mime, screenshot_data, status, admin_note, created_at, updated_at,
                              claimed_by, claimed_at, resolved_by
                       FROM luma_user_reports WHERE id = %s::uuid""",
                    (canonical_id,),
                ).fetchone()
            if not row:
                return None
            screenshot = f"data:{row[7]};base64,{base64.b64encode(bytes(row[8])).decode('ascii')}" if row[8] else ""
            return public_report({
                "id": row[0], "category": row[1], "title": row[2], "description": row[3],
                "pagePath": row[4], "submitterProfileId": row[5] or "", "submitterName": row[6],
                "screenshotMime": row[7] or "", "screenshotDataUrl": screenshot, "status": row[9],
                "adminNote": row[10], "createdAt": row[11].isoformat(), "updatedAt": row[12].isoformat(),
                "claimedBy": row[13] or "", "claimedAt": row[14].isoformat() if row[14] else "",
                "resolvedBy": row[15] or "",
            }, include_screenshot=True)
        with self._lock:
            item = next((value for value in self._read_local() if value.get("id") == canonical_id), None)
        return public_report(item, include_screenshot=True) if item else None

    def claim(
        self,
        report_id: str,
        admin_email: str,
        database_url: str,
        ensure_database: Callable[[], None],
    ) -> dict[str, Any] | None:
        try:
            canonical_id = str(uuid.UUID(report_id))
        except (ValueError, AttributeError, TypeError):
            return None
        email = str(admin_email or "").strip().casefold()
        if not email:
            raise ValueError("Sign in with an authorized reviewer account.")
        if database_url:
            ensure_database()
            import psycopg

            with psycopg.connect(database_url, connect_timeout=5) as connection:
                row = connection.execute(
                    """UPDATE luma_user_reports
                       SET claimed_by = %s, claimed_at = now(),
                           status = CASE WHEN status = 'new' THEN 'reviewing' ELSE status END,
                           updated_at = now()
                       WHERE id = %s::uuid AND (claimed_by IS NULL OR claimed_by = '' OR claimed_by = %s)
                       RETURNING id::text, category, title, description, page_path, submitter_profile_id::text,
                                 submitter_name, screenshot_mime, status, admin_note, created_at, updated_at,
                                 claimed_by, claimed_at, resolved_by""",
                    (email, canonical_id, email),
                ).fetchone()
                if not row:
                    owner = connection.execute(
                        "SELECT claimed_by FROM luma_user_reports WHERE id = %s::uuid",
                        (canonical_id,),
                    ).fetchone()
                    if owner and owner[0]:
                        raise ReportAlreadyClaimedError(f"This report is already being handled by {owner[0]}.")
                connection.commit()
            return self._database_rows([row])[0] if row else None
        with self._lock:
            reports = self._read_local()
            item = next((value for value in reports if value.get("id") == canonical_id), None)
            if not item:
                return None
            owner = str(item.get("claimedBy") or "").casefold()
            if owner and owner != email:
                raise ReportAlreadyClaimedError(f"This report is already being handled by {item['claimedBy']}.")
            item["claimedBy"] = email
            item["claimedAt"] = datetime.now(timezone.utc).isoformat()
            if item.get("status") == "new":
                item["status"] = "reviewing"
            item["updatedAt"] = datetime.now(timezone.utc).isoformat()
            self._write_local(reports)
            return public_report(item)

    def release(
        self,
        report_id: str,
        admin_email: str,
        database_url: str,
        ensure_database: Callable[[], None],
    ) -> dict[str, Any] | None:
        try:
            canonical_id = str(uuid.UUID(report_id))
        except (ValueError, AttributeError, TypeError):
            return None
        email = str(admin_email or "").strip().casefold()
        if not email:
            raise ValueError("Sign in with an authorized reviewer account.")
        if database_url:
            ensure_database()
            import psycopg

            with psycopg.connect(database_url, connect_timeout=5) as connection:
                row = connection.execute(
                    """UPDATE luma_user_reports SET claimed_by = NULL, claimed_at = NULL, updated_at = now()
                       WHERE id = %s::uuid AND claimed_by = %s
                       RETURNING id::text, category, title, description, page_path, submitter_profile_id::text,
                                 submitter_name, screenshot_mime, status, admin_note, created_at, updated_at,
                                 claimed_by, claimed_at, resolved_by""",
                    (canonical_id, email),
                ).fetchone()
                if not row:
                    owner = connection.execute(
                        "SELECT claimed_by FROM luma_user_reports WHERE id = %s::uuid",
                        (canonical_id,),
                    ).fetchone()
                    if owner and owner[0]:
                        raise ReportAlreadyClaimedError(f"This report is assigned to {owner[0]}.")
                connection.commit()
            return self._database_rows([row])[0] if row else None
        with self._lock:
            reports = self._read_local()
            item = next((value for value in reports if value.get("id") == canonical_id), None)
            if not item:
                return None
            owner = str(item.get("claimedBy") or "").casefold()
            if owner and owner != email:
                raise ReportAlreadyClaimedError(f"This report is assigned to {item['claimedBy']}.")
            item["claimedBy"] = ""
            item["claimedAt"] = ""
            item["updatedAt"] = datetime.now(timezone.utc).isoformat()
            self._write_local(reports)
            return public_report(item)

    def update(
        self,
        report_id: str,
        status: str,
        admin_note: str,
        admin_email: str,
        database_url: str,
        ensure_database: Callable[[], None],
    ) -> dict[str, Any] | None:
        try:
            canonical_id = str(uuid.UUID(report_id))
        except (ValueError, AttributeError, TypeError):
            return None
        if status not in REPORT_STATUSES:
            raise ValueError("Choose a valid review status.")
        note = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", "", str(admin_note or "")).strip()[:500]
        email = str(admin_email or "").strip().casefold()
        if not email:
            raise ValueError("Sign in with an authorized reviewer account.")
        if database_url:
            ensure_database()
            import psycopg

            with psycopg.connect(database_url, connect_timeout=5) as connection:
                row = connection.execute(
                    """UPDATE luma_user_reports
                       SET status = %s, admin_note = %s,
                           resolved_by = CASE WHEN %s = 'resolved' THEN %s ELSE resolved_by END,
                           updated_at = now()
                       WHERE id = %s::uuid AND claimed_by = %s
                       RETURNING id::text, category, title, description, page_path, submitter_profile_id::text,
                                 submitter_name, screenshot_mime, status, admin_note, created_at, updated_at,
                                 claimed_by, claimed_at, resolved_by""",
                    (status, note, status, email, canonical_id, email),
                ).fetchone()
                if not row:
                    existing = connection.execute(
                        "SELECT claimed_by FROM luma_user_reports WHERE id = %s::uuid",
                        (canonical_id,),
                    ).fetchone()
                    if existing and existing[0]:
                        raise ReportAlreadyClaimedError(f"This report is assigned to {existing[0]}.")
                    if existing:
                        raise ReportAlreadyClaimedError("Take this report before saving a review.")
                connection.commit()
            return self._database_rows([row])[0] if row else None
        with self._lock:
            reports = self._read_local()
            item = next((value for value in reports if value.get("id") == canonical_id), None)
            if not item:
                return None
            owner = str(item.get("claimedBy") or "").casefold()
            if owner != email:
                if owner:
                    raise ReportAlreadyClaimedError(f"This report is assigned to {item['claimedBy']}.")
                raise ReportAlreadyClaimedError("Take this report before saving a review.")
            item["status"] = status
            item["adminNote"] = note
            item["resolvedBy"] = email if status == "resolved" else str(item.get("resolvedBy") or "")
            item["updatedAt"] = datetime.now(timezone.utc).isoformat()
            self._write_local(reports)
            return public_report(item)
