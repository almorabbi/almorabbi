"""Unit tests for ops/tools/shamela_mcp.py (Hybrid Shamela Link MCP Bridge & Scripture Guard)."""
from __future__ import annotations

import base64
import hashlib
import json
import sys
from pathlib import Path
from typing import Any

import pytest

TOOLS_DIR = Path(__file__).resolve().parents[1]
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import shamela_mcp  # noqa: E402


def test_pkce_s256_pair() -> None:
    verifier, challenge = shamela_mcp._pkce_pair()
    assert len(verifier) >= 43
    expected = (
        base64.urlsafe_b64encode(hashlib.sha256(verifier.encode("ascii")).digest())
        .rstrip(b"=")
        .decode("ascii")
    )
    assert challenge == expected


def test_parse_streamable_http_json_and_sse() -> None:
    raw_json = b'{"jsonrpc":"2.0","id":1,"result":{"tools":[{"name":"search_books"}]}}'
    parsed_json = shamela_mcp.parse_streamable_http_response(raw_json, "application/json")
    assert parsed_json["result"]["tools"][0]["name"] == "search_books"

    raw_sse = (
        b"event: message\n"
        b'data: {"jsonrpc":"2.0","method":"notifications/progress"}\n\n'
        b"event: message\n"
        b'data: {"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"ok"}]}}\n\n'
    )
    parsed_sse = shamela_mcp.parse_streamable_http_response(raw_sse, "text/event-stream; charset=utf-8")
    assert parsed_sse["id"] == 2
    assert parsed_sse["result"]["content"][0]["text"] == "ok"


def test_local_search_and_verify_hadith() -> None:
    res = shamela_mcp.local_search_hadith("قدر الله وما شاء فعل")
    assert any(
        m["book"] == "صحيح مسلم" and m["number"] == 2664 and m["allowed_for_direct_quote"]
        for m in res["sahihayn_matches"]
    )

    ok_check = shamela_mcp.local_verify_hadith_citation(
        "قدر الله وما شاء فعل",
        "صحيح مسلم — حديث ٢٦٦٤",
    )
    assert ok_check["verdict"] == "ok"

    bad_seq_check = shamela_mcp.local_verify_hadith_citation(
        "إذا مات الإنسان انقطع عنه عمله",
        "صحيح مسلم — حديث ٤٢٢٣",
    )
    assert bad_seq_check["verdict"] == "violation"
    assert "١٦٣١" in bad_seq_check["reason"]


def test_local_verify_quran_quote() -> None:
    ok_res = shamela_mcp.local_verify_quran_quote(
        "وأن ليس للإنسان إلا ما سعى",
        surah_name="النجم",
        ayah_number=39,
    )
    assert ok_res["verdict"] == "ok"
    assert ok_res["surah"] == "النجم"
    assert ok_res["ayah"] == 39

    wrong_cite = shamela_mcp.local_verify_quran_quote(
        "وأن ليس للإنسان إلا ما سعى",
        surah_name="البقرة",
        ayah_number=10,
    )
    assert wrong_cite["verdict"] == "violation"
    assert wrong_cite["correct_surah"] == "النجم"
    assert wrong_cite["correct_ayah"] == 39

    unknown_surah = shamela_mcp.local_verify_quran_quote(
        "وأن ليس للإنسان إلا ما سعى",
        surah_name="سورة غير موجودة",
        ayah_number=39,
    )
    assert unknown_surah["verdict"] == "violation"
    assert unknown_surah["correct_surah"] == "النجم"

    wrong_ayah_only = shamela_mcp.local_verify_quran_quote(
        "وأن ليس للإنسان إلا ما سعى",
        surah_name=None,
        ayah_number=99,
    )
    assert wrong_ayah_only["verdict"] == "violation"
    assert wrong_ayah_only["correct_ayah"] == 39


def test_exchange_code_requires_matching_state_on_callback_url(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    monkeypatch.setenv("HOME", str(tmp_path))
    pending_dir = tmp_path / ".config" / "tutor-guardian" / "shamela-oauth"
    pending_dir.mkdir(parents=True)
    (pending_dir / "shamela.pending_pkce.json").write_text(
        json.dumps({
            "client_id": "cid",
            "redirect_uri": "http://127.0.0.1:28971/callback",
            "code_verifier": "v" * 44,
            "state": "expected-state-123",
        }),
        encoding="utf-8",
    )
    with pytest.raises(RuntimeError, match="state"):
        shamela_mcp.exchange_code_for_tokens("/callback?code=abc123")
    with pytest.raises(RuntimeError, match="state"):
        shamela_mcp.exchange_code_for_tokens("/callback?code=abc123&state=wrong-state")


def test_local_scan_text_scripture() -> None:
    clean_text = (
        "علّم طفلك عند المصيبة أن يصبر ويقول «قدّر الله وما شاء فعل» "
        "(صحيح مسلم — حديث ٢٦٦٤) ويتذكر قوله تعالى: ﴿وَأَن لَّيْسَ لِلْإِنسَانِ إِلَّا مَا سَعَىٰ﴾ (النجم: ٣٩)."
    )
    scan_ok = shamela_mcp.local_scan_text_scripture(clean_text)
    assert scan_ok["ok"] is True
    assert scan_ok["violations_count"] == 0
    assert scan_ok["total_claims_detected"] == 2

    bad_text = "قال رسول الله ﷺ: «اطلبوا العلم ولو في الصين»"
    scan_bad = shamela_mcp.local_scan_text_scripture(bad_text)
    assert scan_bad["ok"] is False
    assert scan_bad["violations_count"] == 1


def test_local_validate_kb_unit() -> None:
    valid_unit = {
        "id": "isl-test-shamela-01",
        "domain": "islamic_parenting",
        "age_group": "7-9",
        "behavior_type": "تعليم القرآن والآداب",
        "intervention_type": "إرشادي",
        "severity": "خفيف",
        "reference_type": "كتاب_تربوي",
        "reference_info": "تحفة المودود بأحكام المولود — ابن القيم، ج ١ ص ١٢٤",
        "text_original": (
            "فصل في تأديب المولود وتعليمه القرآن والأدب: ينبغي لولي الصبي أن يأمره بالصلاة "
            "ليعتادها ويعلّمه القرآن والأدب."
        ),
        "text_simplified": (
            "وجّه طفلك برفق إلى حفظ القرآن وتعلّم الآداب اليومية والتدرج في تعويده على الصلاة."
        ),
        "created_at": "2026-11-02T10:00:00Z",
        "updated_at": "2026-11-02T10:00:00Z",
        "version": "1.0.0",
    }
    res_valid = shamela_mcp.local_validate_kb_unit(valid_unit)
    assert res_valid["valid"] is True
    assert res_valid["errors"] == []

    invalid_unit = dict(valid_unit)
    invalid_unit["reference_info"] = "كتاب إسلامي"
    invalid_unit["text_simplified"] = "قال النبي ﷺ: «حديث غير موجود في الصحيحين»"
    res_invalid = shamela_mcp.local_validate_kb_unit(invalid_unit)
    assert res_invalid["valid"] is False
    assert any("PROVENANCE" in e for e in res_invalid["errors"])
    assert any("SCRIPTURE" in e for e in res_invalid["errors"])


def test_mcp_bridge_rpc_and_remote_forwarding(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> None:
    monkeypatch.setenv("HOME", str(tmp_path))

    class DummyRemote(shamela_mcp.ShamelaRemoteClient):
        def list_remote_tools(self, force: bool = False) -> list[dict[str, Any]]:
            return [
                {
                    "name": "shamela_search_books",
                    "description": "بحث في متون الشاملة",
                    "inputSchema": {"type": "object", "properties": {"q": {"type": "string"}}},
                }
            ]

        def call_remote_tool(self, name: str, arguments: dict[str, Any]) -> dict[str, Any]:
            return {
                "content": [
                    {
                        "type": "text",
                        "text": json.dumps({"tool": name, "args": arguments, "book": "تحفة المودود"}, ensure_ascii=False),
                    }
                ],
                "isError": False,
            }

    bridge = shamela_mcp.HybridShamelaMCPBridge(remote=DummyRemote())

    init_resp = bridge.handle_rpc(
        {
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": {"protocolVersion": "2025-03-26"},
        }
    )
    assert init_resp is not None
    assert init_resp["result"]["serverInfo"]["name"] == "tutor-guardian-shamela-mcp"

    # Notification returns None
    assert bridge.handle_rpc({"jsonrpc": "2.0", "method": "notifications/initialized"}) is None

    list_resp = bridge.handle_rpc({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
    assert list_resp is not None
    tool_names = {t["name"] for t in list_resp["result"]["tools"]}
    assert "tg_search_hadith" in tool_names
    assert "shamela_search_books" in tool_names

    remote_call_resp = bridge.handle_rpc(
        {
            "jsonrpc": "2.0",
            "id": 3,
            "method": "tools/call",
            "params": {"name": "shamela_search_books", "arguments": {"q": "الاستصحاب"}},
        }
    )
    assert remote_call_resp is not None
    assert "تحفة المودود" in remote_call_resp["result"]["content"][0]["text"]


def test_shamela_verified_units_pack_all_pass_validation() -> None:
    manifest_path = shamela_mcp.ROOT / "ops" / "data" / "shamela_verified_units" / "manifest.json"
    assert manifest_path.is_file()
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    units = manifest.get("units", [])
    assert len(units) == 12
    for entry in units:
        res = shamela_mcp.local_validate_kb_unit(entry["file"])
        assert res["valid"] is True, f"{entry['id']} failed: {res['errors']}"
        assert res["errors"] == []
        assert res["warnings"] == []
        assert res["fidelity_flags"] == []
        assert res["fingerprint"] == entry["fingerprint"]


def test_verify_shamela_pack_citations_and_provenance_audit() -> None:
    pack_res = shamela_mcp.verify_shamela_pack_citations(check_remote=False)
    assert pack_res["all_valid"] is True
    assert pack_res["units_checked"] == 12
    assert pack_res["gems_checked"] == 10
    assert pack_res["errors"] == []

    # After Track 1 upgrade, zero live Islamic KB units have empty or 'كتاب إسلامي' reference_info
    audit_res = shamela_mcp.audit_kb_and_reviews(limit=10)
    assert audit_res["islamic_units_with_vague_or_empty_reference_info_count"] == 0
    upg_res = shamela_mcp.local_upgrade_live_provenance(dry_run=True)
    assert upg_res["upgraded_count"] == 0


