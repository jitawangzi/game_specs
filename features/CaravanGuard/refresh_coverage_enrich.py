"""Add deterministic QA metadata to 05 and enrich SyncCoverage output.

Usage: python refresh_coverage_enrich.py annotate
       pwsh ...workflow-state.ps1 -Operation SyncCoverage -Path .../05_test_coverage.json
       python refresh_coverage_enrich.py enrich

This never creates coverage from scratch and never writes executionEvidence.
"""

import json
import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parent
PLAN = ROOT / "05_test_plan.md"
COVERAGE = ROOT / "05_test_coverage.json"
META_RE = re.compile(r"<!--\s*meta:\s*(\{.*?\})\s*-->", re.S)
QA_RE = re.compile(r"\n<!-- qa:\s*(\{.*\})\s*-->")

# Each concise assertion is target|operator|expected[|coldReloadEntity].  The
# explicit values are copied into 05 as qa metadata before SyncCoverage runs.
# Existing behavior cases remain distinct from the new match implementation.
SPECS = {
    "TC-PVP-LEGACY-ARENA": ("ARENA_CHALLENGE_OPPONENT.result|EQ|1", "arena persistence rank and daily count|UNCHANGED|legacy baseline", "arena daily counter|EQ|response remaining count|arena_player", "battle log count|INCREASES_BY|1"),
    "TC-PVP-LEGACY-STARCRAFT": ("SC_BATTLE.result|EQ|1", "StarCraft atked Redis-first|EQ|1", "StarCraft energy|EQ|defEnergy after fight|starcraft_player", "replay record count|INCREASES_BY|1"),
    "TC-CARAVAN-PVP-FUNCTIONAL": ("fight.code|EQ|20923", "defender live read count|EQ|0", None, "reward grant count|EQ|0"),
    "TC-CARAVAN-SNAPSHOT-IMMUTABLE": ("CARAVAN_ROB_OPPONENT.result|EQ|1", "combat defense power|EQ|start frozen power", "car.sp and car.ds|UNCHANGED|start escort snapshot|caravan_car", "defender Player update calls|EQ|0"),
    "TC-CARAVAN-ROB-RECOVERY": ("CARAVAN_ROB_OPPONENT.result|EQ|1", "car.rc|INCREASES_BY|1", "car.rrw|DECREASES_BY|floor(original*0.15) bounded by ceil(original*0.55)|caravan_car", "attacker reward grants|EQ|one success grant"),
    "TC-CARAVAN-REWARD-BOUNDARY": ("repeat CLAIM.code|EQ|20924", "car.status|EQ|4", "claim reward amount|UNCHANGED|amount after first claim|player", "addClaimRewards retry calls|EQ|0"),
    "TC-CARAVAN-CLAIM-RECOVERY": ("CLAIM.result|EQ|1", "car.status|EQ|4", "slot.ss and slot.cid|EQ|EMPTY and null|caravan_player", "shared index membership|EQ|absent"),
    "TC-CARAVAN-DELETE-FENCE": ("delete gate code|EQ|20927", "DELETING for live player|EQ|aborted", "car status|UNCHANGED|RUNNING or FINISHED|caravan_car", "reward grants during fence|EQ|0"),
    "TC-CARAVAN-MATCH-BOUNDED": ("GET_OPPONENTS.result|EQ|1", "actual ZSet IDs returned|LTE|B including duplicates", None, "request Mongo rebuild calls|EQ|0"),
    "TC-CARAVAN-PROTOCOL-JOURNEY": ("CLAIM.result|EQ|1", "car.status|EQ|SETTLED", "slot.ss and slot.cid|EQ|EMPTY and null|caravan_player", "guild train entries|EQ|0"),
    "TC-CARAVAN-START-TEAM-EXCLUSIVE": ("second START.code|EQ|20928", "second car.tid|EQ|2 after legal retry", "first car.tid|EQ|1|caravan_car", "escort count on rejected start|UNCHANGED|count after first start"),
    "TC-CARAVAN-MATCH-LEGACY-STATE": ("ROB.result and CLAIM.result|EQ|1 and 1", "car.status|EQ|SETTLED", "player.trc and slot.ss|EQ|1 and EMPTY|FakeCaravanMongoOperations caravan_player", "car.sp and car.ds|UNCHANGED|frozen start snapshot"),
    "TC-CARAVAN-MATCH-GUILD-UNCHANGED": ("GET_OPPONENTS.guild_train containsKey|EQ|false", "GET_OPPONENTS.guild_train get|EQ|null", "caravan player model|NOT_EMPTY|fresh fake DAO read|FakeCaravanMongoOperations caravan_player", "guild car IDs in opponents|EQ|0"),
    "TC-CARAVAN-MATCH-QUOTAS": ("opponents length|EQ|12 when all five qualities ample", "distinct displayed car IDs|EQ|displayed length", "targetOpponentCarIds|EQ|final displayed IDs only|caravan_player", "quality 5 and 6 counts|EQ|2 each when ample"),
    "TC-CARAVAN-MATCH-TTL-REFILL": ("GET_OPPONENTS result at t129/t130|EQ|success", "candidate.et|EQ|ct+600 after refill", None, "index refill reads at t129/t130|EQ|0 and 1"),
    "TC-CARAVAN-MATCH-WITNESS": ("undisplayed ROB.code|EQ|20923", "witness.ids|EQ|final display IDs", "player.toc|EQ|final display IDs|caravan_player", "reward grants on rejected ROB|EQ|0"),
    "TC-CARAVAN-MATCH-GLOBAL-PERSONAL": ("first attacker filtered car IDs|NOT_CONTAINS|self guild cooldown and DELETING", "shared index personal-only car membership|UNCHANGED|before first attacker refresh", "car.sp and car.ds|UNCHANGED|before refresh|caravan_car", "second attacker eligible car count|GT|0"),
    "TC-CARAVAN-MATCH-REBUILD-VERSION": ("management status.st|EQ|READY after complete page scan", "page size and versions|LTE|200 and 2", None, "stale token or gn progress commits|EQ|0"),
    "TC-CARAVAN-MATCH-LARGE-SNAPSHOT": ("GET_OPPONENTS.result|EQ|1", "unique loaded cars|LTE|30+B", None, "request Mongo rebuild queries|EQ|0"),
    "TC-CARAVAN-MATCH-SAVE-RETRY": ("savePlayerModel required Redis failure result|EQ|false", "Redis lastToDB on Mongo failure|EQ|0", "Mongo model count after retry|EQ|one business increment|caravan_player", "Mongo calls on initial Redis failure|EQ|0"),
    "TC-CARAVAN-MATCH-DELETING-BOUNDS": ("DELETING owner shown|EQ|false", "shared index membership for DELETING|UNCHANGED|before refresh", "car.sp and car.ds|UNCHANGED|before refresh|caravan_car", "recover and MySQL owner loop calls|EQ|0"),
    "TC-CARAVAN-MATCH-RELEASE-EPOCH": ("GET_OPPONENTS before READY.code|EQ|30401", "release gn and rg|EQ|prepared epoch only after completed formal scan", None, "old worker committed pages|EQ|0"),
    "TC-CARAVAN-MATCH-HIGH-RESERVE": ("GET_OPPONENTS.result|EQ|1", "reserved IDs at stage zero|EQ|12 when SR and SSR absent", None, "all-stage ID reads|LTE|B including duplicates"),
    "TC-CARAVAN-START-METADATA-FAILURE": ("START.result|EQ|1", "car.status|EQ|RUNNING", "player.tec and slot.cid|EQ|previous+1 and same carId|caravan_player", "start rollback deletes|EQ|0"),
    "TC-CARAVAN-MATCH-READY-RECOVERY-BOUNDARY": ("lost progress GET_OPPONENTS.code|EQ|30401", "formal READY partial index GET_OPPONENTS.result|EQ|1", None, "request rebuild DAO queries|EQ|0"),
    "TC-CARAVAN-MATCH-CONFIG": ("enabled 1 without READY code|EQ|30401", "default match values|EQ|candidate30 ttl600 display12 budget120 and 40 layers", None, "old five-layer table selected in new mode|EQ|false"),
    "TC-CARAVAN-MATCH-INDEX-LIFECYCLE": ("START.result|EQ|1", "RUNNING car new index version membership|EQ|two versions at most", "car.sp and car.ds|UNCHANGED|start snapshot|caravan_car", "index membership after settled|EQ|absent"),
    "TC-CARAVAN-MATCH-FAULTS": ("refresh failure.code|EQ|5001", "witness authorization on failed refresh|EQ|false", "player.toc after required save failure|UNCHANGED|previous authorized list|caravan_player", "reward grants on rejected attack|EQ|0"),
    "TC-CARAVAN-TARGET-FORMATION": ("DETAIL.power and FORMATION.power|EQ|frozen car.sp", "formation.team_id|EQ|2", "car.sp and car.ds|UNCHANGED|start snapshot|caravan_car", "live owner mutations reflected in target defense|EQ|false"),
    "TC-CARAVAN-START-ROLLBACK": ("failed START.code|EQ|5001", "car exists after required player save failure|EQ|true", "player.tec|UNCHANGED|before rejected start; failed start consumes no escort count|caravan_player", "old and new derived index membership of failed car|EQ|absent after cleanup"),
    "TC-CARAVAN-LEGACY-PREPARE-QUALITY": ("REFRESH.result|EQ|1", "car.gc|INCREASES_BY|1", "car.q and car.rws|EQ|configured roll and regenerated 8 to 12 slots|caravan_car", "Player refresh material|DECREASES_BY|configured cost"),
    "TC-CARAVAN-LEGACY-ROB-LIMIT": ("ROB after N successes.code|EQ|20923", "car.rc|EQ|configured max robbed count", "car.rrw|GTE|ceil(original*0.55)|caravan_car", "battle defeat reward grant|EQ|0"),
    "TC-CARAVAN-LEGACY-CLAIM-DELETE": ("repeat CLAIM.code|EQ|20924", "car.status|EQ|SETTLED", "slot.ss and slot.cid|EQ|EMPTY and null|caravan_player", "duplicate reward grants|EQ|0"),
    "TC-CARAVAN-GUILD-MODEL-BOUNDARY": ("guild write protocol success count|EQ|0", "guild occupancy records per guild|LTE|1", None, "guild cars in personal opponents|EQ|0"),
    "TC-CARAVAN-LEGACY-UNLOCK-SLOT": ("GET_INFO empty slots length|EQ|0", "new player unlockedSlots|EQ|2", "slot 1 and 2 status|EQ|EMPTY and EMPTY|caravan_player", "material on rejected unlock|UNCHANGED|before unlock"),
}


def assertion(kind, value):
    if value is None:
        return {"target": kind, "operator": "N_A", "expected": "This isolated case does not exercise this assertion layer"}
    parts = value.split("|")
    if len(parts) not in (3, 4):
        raise ValueError(value)
    item = {"target": parts[0], "operator": parts[1], "expected": parts[2]}
    if len(parts) == 4:
        item["coldReloadEntity"] = parts[3]
    return item


def annotate():
    raw = PLAN.read_text(encoding="utf-8")
    # Loader-plan cases have complete, multi-layer qa metadata in 05. Preserve
    # these explicit assertions rather than reducing them to the legacy tuple.
    existing_qa = {obj["id"]: obj for obj in
                   (json.loads(x) for x in re.findall(r"<!-- qa:\s*(\{.*\})\s*-->", raw))}
    raw = QA_RE.sub("", raw)
    found = set()

    def insert(match):
        meta = json.loads(match.group(1))
        cid = meta["id"]
        if cid not in SPECS and cid not in existing_qa:
            raise ValueError("No explicit QA assertions for " + cid)
        found.add(cid)
        # Corrected and implementation-backed cases retain their richer explicit
        # assertions in 05, including exact fixture/storage and fallback limits.
        if cid in ("TC-CARAVAN-START-ROLLBACK", "TC-CARAVAN-MATCH-CONFIG", "TC-CARAVAN-MATCH-REBUILD-VERSION", "TC-CARAVAN-MATCH-RELEASE-EPOCH", "TC-CARAVAN-MATCH-READY-RECOVERY-BOUNDARY", "TC-CARAVAN-MATCH-SAVE-RETRY", "TC-CARAVAN-START-METADATA-FAILURE", "TC-CARAVAN-MATCH-FAULTS", "TC-CARAVAN-PVP-FUNCTIONAL", "TC-CARAVAN-ROB-RECOVERY", "TC-CARAVAN-REWARD-BOUNDARY", "TC-CARAVAN-DELETE-FENCE", "TC-CARAVAN-START-TEAM-EXCLUSIVE", "TC-CARAVAN-MATCH-DELETING-BOUNDS", "TC-CARAVAN-LEGACY-ROB-LIMIT", "TC-CARAVAN-LEGACY-CLAIM-DELETE", "TC-CARAVAN-LEGACY-UNLOCK-SLOT") and cid in existing_qa:
            qa = existing_qa[cid]
        elif cid in SPECS:
            qa = {"id": cid}
            for kind, value in zip(("protocol", "serverState", "persistenceColdReload", "sideEffects"), SPECS[cid]):
                if value is not None:
                    qa[kind] = [assertion(kind, value)]
            if "LEGACY" in cid or "PVP" in cid:
                qa["regression"] = [assertion("regression", "protected old behavior|UNCHANGED|baseline behavior before match change")]
        else:
            qa = existing_qa[cid]
        return match.group(0) + "\n<!-- qa: " + json.dumps(qa, ensure_ascii=False, separators=(",", ":")) + " -->"

    raw = META_RE.sub(insert, raw)
    if not set(SPECS).issubset(found):
        raise ValueError("Unmatched QA IDs: " + str(set(SPECS) - found))
    PLAN.write_text(raw, encoding="utf-8", newline="")
    print("annotated", len(found), "cases in", PLAN)


def enrich():
    raw = PLAN.read_text(encoding="utf-8")
    meta_matches = list(META_RE.finditer(raw))
    metas = [json.loads(m.group(1)) for m in meta_matches]
    qa = {obj["id"]: obj for obj in (json.loads(x) for x in re.findall(r"<!-- qa:\s*(\{.*\})\s*-->", raw))}
    coverage = json.loads(COVERAGE.read_text(encoding="utf-8-sig"))
    if len(metas) != len(coverage["cases"]) or set(qa) != {m["id"] for m in metas}:
        raise ValueError("05/SyncCoverage case set differs from explicit QA metadata")
    by_id = {m["id"]: m for m in metas}
    gwts = {}
    for index, match in enumerate(meta_matches):
        cid = metas[index]["id"]
        end = meta_matches[index + 1].start() if index + 1 < len(meta_matches) else len(raw)
        body = raw[match.end():end]
        parsed = {}
        for field, label in (("setup", "Given"), ("trigger", "When"), ("cleanup", "Cleanup")):
            hit = re.search(r"(?m)^- " + label + r":\s*(.+)$", body)
            if hit is None:
                raise ValueError("Missing explicit " + label + " for " + cid)
            parsed[field] = [hit.group(1).strip()]
        gwts[cid] = parsed
    for case in coverage["cases"]:
        meta = by_id[case["id"]]
        for src, dst in (("testTypes", "testTypes"), ("entryPointIds", "entryPointIds"),
                         ("variantKeys", "variantKeys"), ("facetIds", "facetIds"),
                         ("invariantIds", "invariantIds")):
            if src in meta:
                case[dst] = meta[src]
        if "bypassesPriorQuery" in meta:
            case["bypassesPriorQuery"] = meta["bypassesPriorQuery"]
        if "status" in meta:
            case["status"] = meta["status"]
        case.update(gwts[case["id"]])
        case["assertions"] = {k: v for k, v in qa[case["id"]].items() if k != "id"}
        if case["status"] not in ("PLANNED", "IMPLEMENTED"):
            raise ValueError("Unexpected status from SyncCoverage: " + case["id"])
        if "executionEvidence" in case:
            raise ValueError("Per-case execution evidence is forbidden at PLAN")
    if "executionEvidence" in coverage:
        raise ValueError("Do not retain old execution evidence after SyncCoverage")
    COVERAGE.write_text(json.dumps(coverage, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("enriched", len(coverage["cases"]), "SyncCoverage cases from 05 metadata")


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in ("annotate", "enrich"):
        raise SystemExit(__doc__)
    {"annotate": annotate, "enrich": enrich}[sys.argv[1]]()
