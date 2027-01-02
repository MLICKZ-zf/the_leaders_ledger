"""The Leader's Ledger: prepare a reviewed initial cube import, not a deployment.

Python 3.11+, standard library only. No Supabase connection or secrets.
Network calls: two public Archidekt deck reads and batched Scryfall collection lookups.
"""
import argparse
import collections
import csv
import hashlib
import json
import pathlib
import re
import sys
import time
import urllib.request
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCES = {"leader": (24967657, 90), "regular": (25430177, 900)}
BASIC_NAMES = ["Plains", "Island", "Swamp", "Mountain", "Forest"]
NS = uuid.UUID("06c803e0-a6aa-4f90-99c6-68fd869e2f11")
MASK = {"W": 1, "U": 2, "B": 4, "R": 8, "G": 16}
APPROVED = {
    "82959ca2-cd96-4cca-9ce0-afb8db209860": {"allow_leader": True, "reason": "Approved Bushi Tenderfoot flip-card leader exception"},
    "39b67a4d-6a87-41f0-a86f-b66671ccc20d": {"allow_leader": True, "allow_leader_mv": True, "prohibit_color_modifiers": True, "reason": "Approved Reaper leader-only MV exception; no color modifiers"},
    "ec0d964e-ca2c-4252-8551-cf1916576653": {"allow_deck_mv": True, "reason": "Approved Cogwork Librarian draft and deck registration exception"},
}
AGENT = "TheLeadersLedger/0.1 (https://github.com/MLICKZ-zf/the_leaders_ledger)"

def require(condition, message):
    if not condition:
        raise ValueError(message)

def ident(value):
    return str(uuid.UUID(str(value)))

def stable(key):
    return str(uuid.uuid5(NS, key))

def mask(colors):
    require(isinstance(colors, list) and len(set(colors)) == len(colors), "Invalid color list")
    return sum(MASK[c] for c in colors)

def request_json(url, payload=None):
    headers = {"User-Agent": AGENT, "Accept": "application/json"}
    data = None
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"
    request = urllib.request.Request(url, data=data, headers=headers)
    with urllib.request.urlopen(request, timeout=90) as response:
        return json.load(response)

def canonical(value):
    return json.dumps(value, sort_keys=True, ensure_ascii=False, separators=(",", ":"), allow_nan=False)

def digest(value):
    return hashlib.sha256(canonical(value).encode("utf-8")).hexdigest()

def parse_deck(deck, deck_id, expected, section):
    require(deck.get("id") == deck_id, f"Unexpected Archidekt deck ID for {section}")
    entries = deck["cards"]
    require(isinstance(entries, list) and len(entries) == expected,
            f"{section}: expected {expected} rows, received {len(entries)}; review all categories and quantities")
    result = []
    for item in entries:
        require(item.get("quantity") == 1, f"{section}: non-singleton quantity: {item.get('card')}")
        card = item["card"]
        names = item.get("categories", [])
        require(isinstance(names, list) and all(isinstance(c,str) for c in names),
                "Archidekt category representation changed; review source")
        result.append({"section": section, "printing_id": ident(card["uid"]),
                       "source_name": card["oracleCard"]["name"], "categories": sorted(names)})
    require(len({x["printing_id"] for x in result}) == expected, f"{section}: duplicate printing")
    return result

def scryfall_collection(identifiers):
    found = []
    for i in range(0, len(identifiers), 75):
        time.sleep(0.15)
        response = request_json("https://api.scryfall.com/cards/collection",
                                {"identifiers": identifiers[i:i+75]})
        require(not response.get("not_found"), f"Scryfall missing identifiers: {response.get('not_found')}")
        require(len(response["data"]) == len(identifiers[i:i+75]), "Unexpected Scryfall batch count")
        found.extend(response["data"])
    return found

def types(card):
    # Deck construction uses the front face for DFCs; a split card's
    # combined mana value comes from Scryfall, not parsed mana symbols.
    face = card.get("card_faces", [{}])[0] if card.get("card_faces") else {}
    type_line = card.get("type_line") or face.get("type_line", "")
    front = type_line.split(" // ")[0].split(" — ")[0]
    tokens = set(front.split())
    return type_line, tokens

def normalize_official(card, source, issues):
    oid = ident(card["oracle_id"])
    pid = ident(card["id"])
    cid = stable("oracle:" + oid)
    type_line, tokens = types(card)
    require(bool(type_line), f"Missing type: {card['name']}")
    land = "Land" in tokens
    leader = "Legendary" in tokens and "Creature" in tokens and not land
    basic = land and "Basic" in tokens
    mana_value = card["cmc"]
    require(isinstance(mana_value, (int, float)) and 0 <= mana_value < 1000, "Invalid mana value")
    section = source["section"]
    exception = dict(APPROVED.get(oid, {}))
    if section == "leader" and "Legendary" in tokens and ("Vehicle" in type_line.split(" // ")[0].split(" — ")[-1].split() or "Spacecraft" in type_line.split(" // ")[0].split(" — ")[-1].split()) and card.get("power") is not None and card.get("toughness") is not None and mana_value <= 3:
        exception = {"allow_leader": True, "reason": "Approved legendary Vehicle/Spacecraft with printed power and toughness"}
    leader_allowed = (leader or exception.get("allow_leader", False)) and (mana_value <= 3 or exception.get("allow_leader_mv", False))
    mv_allowed = land or mana_value <= 3 or (section == "leader" and exception.get("allow_leader_mv", False)) or (section == "regular" and exception.get("allow_deck_mv", False))
    for condition, message in [
        ("paper" in card.get("games", []), "Not a paper printing"),
        (section != "leader" or leader_allowed, "Ineligible leader under current legendary-creature rule"),
        (section != "regular" or not leader, "Legendary creature in regular pool"),
        (section == "basic" or not basic, "Draftable basic land"),
        (section != "basic" or basic, "Supplied land is not basic"),
        (mv_allowed, "Mana value exceeds 3")]:
        if not condition:
            issues.append(f"{message}: {card['name']} | {section} | {type_line} | MV {mana_value}")
    faces = card.get("card_faces", [])
    require(isinstance(faces, list), "Invalid card faces")
    require("colors" in card or bool(faces), f"Missing printed colors: {card['name']}")
    colors = card.get("colors")
    if colors is None:
        colors = sorted({c for f in faces for c in f.get("colors", [])})
    # Keep face metadata rather than silently reducing a two-faced card to one side.
    face_records = [{k: f[k] for k in ("name","mana_cost","type_line","oracle_text","colors",
                     "color_indicator","power","toughness","loyalty","defense","image_uris")
                     if k in f} for f in faces]
    original_name = source.get("source_name", card["name"])
    image_uri = card.get("image_uris", {}).get("normal") or (faces[0].get("image_uris", {}).get("normal") if faces else None)
    return {"id": cid, "revision_id": stable(cid+":revision:1"), "printing_id": stable("printing:"+pid),
            "oracle_id": oid, "scryfall_printing_id": pid, "custom_key": None, "source": "scryfall",
            "name": card["name"], "source_name": original_name, "section": section,
            "categories": source.get("categories", []),
            "mana_cost": card.get("mana_cost") or (faces[0].get("mana_cost", "") if faces else ""),
            "mana_value": mana_value, "colors_mask": mask(colors),
            "identity_mask": mask(card["color_identity"]), "type_line": type_line,
            "oracle_text": card.get("oracle_text", "") or "\n//\n".join(f.get("oracle_text", "") for f in faces),
            "layout": card.get("layout", "normal"), "faces": face_records,
            "leader_eligible": leader and mana_value <= 3, "is_land": land, "supplied_basic": section == "basic",
            "set_code": card["set"], "collector_number": card["collector_number"], "image_uri": image_uri,
            "custom": None, "exception": exception or None}

def custom_cards():
    records = []
    for color, name, word in [
        ("W","Pure-White Spirit","WHITE"), ("U","Icy-Blue Mind","BLUE"),
        ("B","Pitch-Black Heart","BLACK"), ("R","Crimson-Red Blood","RED"),
        ("G","Verdant-Green Skin","GREEN")]:
        records.append((name, "Custom — Color Modifier", "color_modifier", MASK[color], 1, 0, False,
                        f"Add one {word} pip to your leader's casting cost.\n(This cannot make your leader's mana value > 3 cmc.)",
                        "Draft face down. Adds one actual colored mana pip, including an existing color. Effective identity is the union of original identity and added colors. Does not occupy a registered deck slot."))
    enhancements = [
        ("Seeing Double","Instant",
         "Draft Seeing Double face up.\nYou may cast Seeing Double for free as long as you have not cast your leader this game.\nLeader spells you control can not be countered.\nYou may pay your leader's cost twice as you cast it. If you do, create a token that is a copy of it, except the token isn't legendary, then exile Seeing Double.\nWard — Pay 3 life.",
         "Only in conjunction with the initial leader cast; cannot be used on subsequent casts if declined. Counter protection is limited to resolution and the initial leader cast. Ward is intentional on this instant."),
        ("Leader's Aura","Enchantment",
         "Draft Leader's Aura face up.\nAt the beginning of the game you may cast Leader's Aura for free.\nMono-colored leaders you control get +1/+0 for your devotion to said leader's identity.\nWard — Pay 3 life.",
         "Benefit is lost if the effective leader identity is not monocolored."),
        ("Leader's Medallion","Artifact",
         "Draft Leader's Medallion face up.\nAt the beginning of the game you may cast Leader's Medallion for free.\nLeader spells you cast cost {1} less to cast.\nWard — Pay 3 life.",
         "Generic cost reduction does not reduce mana value for registration."),
        ("Leader's Cloak","Artifact — Equipment",
         "Draft Leader's Cloak face up.\nAt the beginning of the game you may cast Leader's Cloak for free.\nThe leader this card is equipped to cannot be targeted by spells or abilities.\nEquip to leader {2}.\nWard — Pay 3 life.",
         "Only the leader is an eligible equip target under the custom wording."),
        ("Leader's Mutation","Enchantment",
         "Draft Leader's Mutation face up.\nAt the beginning of the game you may cast Leader's Mutation for free.\nYour leader costs {1} less to cast for each time it has been cast from the command zone this game.\nWard — Pay 3 life.",
         "Generic cost reduction does not reduce mana value for registration.")]
    for name, typ, original, interpretation in enhancements:
        records.append((name,typ,"enhancement",0,0,1,True,original,interpretation))
    result = []
    for name, typ, kind, color, mv, slots, face_up, original, interpretation in records:
        key = re.sub(r"[^a-z0-9]+","-",name.lower()).strip("-")
        cid = stable("custom:"+key)
        result.append({"id":cid,"revision_id":stable(cid+":revision:1"),"printing_id":None,
                       "oracle_id":None,"scryfall_printing_id":None,"custom_key":key,"source":"custom",
                       "name":name,"source_name":name,"section":"leader","categories":[],
                       "mana_cost":"","mana_value":0,"colors_mask":0,"identity_mask":0,"type_line":typ,
                       "oracle_text":original,"layout":"custom","faces":[],"leader_eligible":False,
                       "is_land":False,"supplied_basic":False,"set_code":None,"collector_number":None,"image_uri":None,
                       "custom":{"kind":kind,"added_color_mask":color,"added_mana_value":mv,
                                 "deck_slot_cost":slots,"draft_face_up":face_up,"original_text":original,
                                 "interpretation":interpretation+" Applied cards begin in the command zone and remain fixed throughout competition. No custom sideboarding."}})
    return result

def dollar(value):
    # SQL data, never executable SQL. Pick a delimiter absent from the payload.
    tag = "$ledger_" + hashlib.sha256(value.encode("utf-8")).hexdigest()[:16] + "$"
    require(tag not in value, "Unexpected SQL delimiter collision")
    return tag + value + tag

def generate_sql(manifest, checksum):
    rows = manifest["cards"]
    payload = dollar(canonical(rows))
    manifest_id = dollar(checksum)
    rules = stable("initial-ruleset:1.0.0")
    version = stable("initial-cube:1.0.0")
    # Import intentionally fails if catalog already contains data. A later delta
    # importer must reuse existing identity/printing rows and append revisions.
    return f"""-- Leader's Ledger Module 2B initial draft import.
-- Review manifest and report first. DEV only. Does not publish.
-- Manifest SHA-256: {checksum}
begin;
set local standard_conforming_strings = on;
do $guard$
begin
  if exists(select 1 from ledger.cards) or exists(select 1 from ledger.ruleset_versions)
    or exists(select 1 from ledger.cube_versions) then
    raise exception 'Initial catalog is not empty. Stop: do not rerun or delete catalog data.';
  end if;
end $guard$;
create temp table ledger_import on commit drop as
select * from jsonb_to_recordset({payload}::jsonb) as t(
 id uuid, revision_id uuid, printing_id uuid, oracle_id uuid, scryfall_printing_id uuid,
 custom_key text, source text, name text, section text, mana_cost text, mana_value numeric,
 colors_mask smallint, identity_mask smallint, type_line text, oracle_text text, layout text,
 faces jsonb, leader_eligible boolean, is_land boolean, supplied_basic boolean,
 set_code text, collector_number text, image_uri text, custom jsonb, exception jsonb);
do $counts$
begin
 if (select count(*) from ledger_import where source='scryfall' and section='leader') <> 90
 or (select count(*) from ledger_import where section='regular') <> 900
 or (select count(*) from ledger_import where source='custom' and section='leader') <> 10
 or (select count(*) from ledger_import where section='basic') <> {sum(x["section"]=="basic" for x in rows)}
 or (select count(*) from ledger_import) <> {len(rows)}
 or (select count(distinct id) from ledger_import) <> {len(rows)} then
   raise exception 'Manifest count or singleton validation failed';
 end if;
end $counts$;
insert into ledger.cards(id,source,oracle_id,custom_key,canonical_name)
 select id,source,oracle_id,custom_key,name from ledger_import;
insert into ledger.card_revisions(id,card_id,revision_no,name,mana_cost,mana_value,colors_mask,identity_mask,type_line,oracle_text,layout,faces,leader_eligible,is_land,supplied_basic)
 select revision_id,id,1,name,mana_cost,mana_value,colors_mask,identity_mask,type_line,oracle_text,layout,faces,leader_eligible,is_land,supplied_basic from ledger_import;
insert into ledger.card_printings(id,card_id,scryfall_printing_id,set_code,collector_number,image_uri)
 select printing_id,id,scryfall_printing_id,set_code,collector_number,image_uri from ledger_import where source='scryfall';
insert into ledger.custom_card_rules(card_revision_id,card_id,kind,added_color_mask,added_mana_value,deck_slot_cost,draft_face_up,original_text,interpretation)
 select revision_id,id,custom->>'kind',(custom->>'added_color_mask')::smallint,(custom->>'added_mana_value')::smallint,
 (custom->>'deck_slot_cost')::smallint,(custom->>'draft_face_up')::boolean,custom->>'original_text',custom->>'interpretation'
 from ledger_import where source='custom';
insert into ledger.ruleset_versions(id,version_label,validation_revision)
 values('{rules}','1.0.0','registration-v1-planned');
insert into ledger.card_rule_exceptions(ruleset_id,card_id,allow_leader,allow_leader_mv,allow_deck_mv,prohibit_color_modifiers,reason)
 select '{rules}',id,coalesce((exception->>'allow_leader')::boolean,false),
 coalesce((exception->>'allow_leader_mv')::boolean,false),
 coalesce((exception->>'allow_deck_mv')::boolean,false),
 coalesce((exception->>'prohibit_color_modifiers')::boolean,false),exception->>'reason'
 from ledger_import where exception is not null and exception <> 'null'::jsonb;
insert into ledger.cube_versions(id,ruleset_id,version_label,manifest_digest,notes)
 values('{version}','{rules}','1.0.0',{manifest_id},'Initial imported draft; review before publication.');
insert into ledger.cube_version_cards(cube_version_id,card_id,card_revision_id,printing_id,section)
 select '{version}',id,revision_id,printing_id,section from ledger_import where section in ('leader','regular');
insert into ledger.basic_land_options(cube_version_id,card_id,card_revision_id)
 select '{version}',id,revision_id from ledger_import where section='basic';
insert into ledger.card_imports(cube_version_id,source_uri,digest,status,review_details)
 values
 ('{version}','https://archidekt.com/decks/24967657/tiny_leaders_cube_leaders',{manifest_id},'pending','{{"scope":"combined manifest SHA-256"}}'),
 ('{version}','https://archidekt.com/decks/25430177/tiny_leaders_cube_cards',{manifest_id},'pending','{{"scope":"combined manifest SHA-256"}}'),
 ('{version}','https://api.scryfall.com/cards/collection',{manifest_id},'pending','{{"scope":"combined manifest SHA-256"}}'),
 ('{version}','custom-cards:photo-transcription',{manifest_id},'pending','{{"scope":"combined manifest SHA-256"}}');
commit;
select v.version_label,v.status,
 count(*) filter(where m.section='leader' and c.source='scryfall') as official_leaders,
 count(*) filter(where m.section='leader' and c.source='custom') as custom_leaders,
 count(*) filter(where m.section='regular') as regular_cards,
 (select count(*) from ledger.basic_land_options b where b.cube_version_id=v.id) as basic_options
 from ledger.cube_versions v join ledger.cube_version_cards m on m.cube_version_id=v.id
 join ledger.cards c on c.id=m.card_id where v.id='{version}'
 group by v.id,v.version_label,v.status;
"""

def write_outputs(out, rows, sources, warnings, issues):
    rows = sorted(rows, key=lambda x: (x["section"], x["name"], x["id"]))
    duplicates = collections.Counter(x["id"] for x in rows)
    for row in rows:
        if duplicates[row["id"]] > 1:
            issues.append(f"Duplicate card identity: {row['name']} | {row['section']}")
    counts = collections.Counter((x["section"], x["source"]) for x in rows)
    require(counts[("leader","scryfall")]==90 and counts[("leader","custom")]==10
            and counts[("regular","scryfall")]==900, "Unexpected final inventory")
    manifest = {"format": 1, "sources": sources, "cards": rows}
    checksum = digest(manifest)
    (out/"manifest.json").write_bytes(canonical(manifest).encode("utf-8"))
    (out/"manifest.sha256").write_text(checksum+"  manifest.json\n", encoding="utf-8")
    fields = ["section","name","source_name","source","mana_cost","mana_value","colors_mask","identity_mask",
              "type_line","categories","set_code","collector_number","oracle_id","scryfall_printing_id","custom_key"]
    with (out/"inventory.csv").open("w",encoding="utf-8-sig",newline="") as fp:
        writer=csv.DictWriter(fp,fieldnames=fields,extrasaction="ignore")
        writer.writeheader()
        for row in rows:
            writer.writerow({**row,"categories":"; ".join(row["categories"])})
    regular_lands = sum(x["is_land"] and x["section"]=="regular" for x in rows)
    report = ["# Initial cube import review", "", ("STATUS: BLOCKED — RULE REVIEW REQUIRED" if issues else "STATUS: PREPARED — NOT PUBLISHED"), "",
              f"Official leaders: {counts[('leader','scryfall')]}",
              f"Custom leader cards: {counts[('leader','custom')]}",
              f"Regular cards: {counts[('regular','scryfall')]} ({regular_lands} front-face lands)",
              f"Total draftable cards: {sum(x['section']!='basic' for x in rows)}",
              f"Separately supplied basic options: {counts[('basic','scryfall')]}",
              "Basic names: "+", ".join(x["name"] for x in rows if x["section"]=="basic"),
              f"Manifest SHA-256: {checksum}", "",
              "Review inventory.csv, including original category labels and exact printings.",
              "Review custom card transcriptions in manifest.json; custom MV 0 and empty mana cost are storage placeholders, not printed costs.",
              "The five ordinary basics are approved. Wastes and snow basics are excluded.",
              "Publication and actual deck validator are separate gates.", "", "## Notices"]
    report += warnings or ["No name mismatch notices."]
    report += ["", "## Approved exceptions"] + [x["name"]+": "+x["exception"]["reason"] for x in rows if x.get("exception")]
    report += ["", "## Rule review issues"] + (issues or ["None."])
    (out/"review.txt").write_text("\n".join(report)+"\n",encoding="utf-8")
    if not issues:
        (out/"initial_cube_draft.sql").write_text(generate_sql(manifest,checksum),encoding="utf-8")
    print("\n".join(report))

def run(out, include_wastes=False):
    out.mkdir(parents=True,exist_ok=True)
    for filename in ("manifest.json","manifest.sha256","inventory.csv","review.txt","initial_cube_draft.sql"):
        (out/filename).unlink(missing_ok=True)
    entries, sources = [], {}
    for section,(deck_id,expected) in SOURCES.items():
        url=f"https://archidekt.com/api/decks/{deck_id}/"
        data=request_json(url)
        entries += parse_deck(data,deck_id,expected,section)
        sources[section]={"url":url,"deck_id":deck_id,"expected":expected}
    ids=[x["printing_id"] for x in entries]
    require(len(set(ids))==len(ids),"Duplicate printing across Archidekt decks")
    fetched=scryfall_collection([{"id":x} for x in ids])
    by_id={ident(c["id"]):c for c in fetched}
    require(set(by_id)==set(ids),"Scryfall printing IDs did not exactly match Archidekt")
    issues=[]
    rows=[normalize_official(by_id[x["printing_id"]],x,issues) for x in entries]
    warnings=[f"Name difference: {x['source_name']} -> {x['name']}" for x in rows if x["source_name"]!=x["name"]]
    require(not include_wastes, "Wastes is not approved in ruleset 1.0.0")
    basic_names=BASIC_NAMES
    basic_cards=scryfall_collection([{"name":n} for n in basic_names])
    require({c["name"] for c in basic_cards}==set(basic_names),"Basic land name lookup mismatch")
    rows += [normalize_official(c,{"section":"basic"},issues) for c in basic_cards]
    rows += custom_cards()
    write_outputs(out,rows,sources,warnings,issues)

def self_test():
    assert mask(["W","G"])==17
    customs=custom_cards()
    assert len(customs)==10 and len({c["id"] for c in customs})==10
    assert sum(c["custom"]["deck_slot_cost"] for c in customs)==5
    assert sum(c["custom"]["added_mana_value"] for c in customs)==5
    assert "a'b" in dollar("a'b")
    assert types({"type_line":"Instant // Land"})[1]=={"Instant"}
    assert types({"type_line":"Legendary Creature — Human"})[1]=={"Legendary","Creature"}
    print("PASS: importer self-test (synthetic, no network)")

if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--out",type=pathlib.Path,default=ROOT/"import-output")
    parser.add_argument("--include-wastes",action="store_true")
    parser.add_argument("--self-test",action="store_true")
    args=parser.parse_args()
    if args.self_test:
        self_test()
    else:
        try:
            run(args.out,args.include_wastes)
        except Exception as exc:
            args.out.mkdir(parents=True,exist_ok=True)
            (args.out/"initial_cube_draft.sql").unlink(missing_ok=True)
            (args.out/"review.txt").write_text("STATUS: BLOCKED — DO NOT IMPORT\n"+str(exc)+"\n",encoding="utf-8")
            print(f"Import blocked: {exc}",file=sys.stderr)
            sys.exit(1)
