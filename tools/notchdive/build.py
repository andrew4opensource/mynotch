#!/usr/bin/env python3
import argparse
import json
import re
import sys
import time
import unicodedata
from hashlib import sha1
from pathlib import Path

import requests
import yaml

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
CACHE = HERE / ".cache"
OVERRIDES = HERE / "overrides"
REPORT = HERE / "report"
OUTPUT = ROOT / "Sources/MyNotch/Games/NotchDive/Prompts"

SPARQL_ENDPOINT = "https://query.wikidata.org/sparql"
PAGEVIEWS_URL = "https://wikimedia.org/api/rest_v1/metrics/pageviews/per-article/en.wikipedia/all-access/user/{title}/monthly/{start}/{end}"
USER_AGENT = "notchdive-pipeline/0.1 (offline trivia data build)"


def normalize(text):
    folded = unicodedata.normalize("NFKD", text)
    folded = "".join(c for c in folded if not unicodedata.combining(c)).lower()
    folded = folded.replace("'", "").replace("’", "")
    folded = re.sub(r"[^a-z0-9]+", " ", folded)
    return folded.strip()


def cached_get(url, params=None, headers=None):
    CACHE.mkdir(exist_ok=True)
    key = sha1(json.dumps([url, params], sort_keys=True).encode()).hexdigest()
    path = CACHE / f"{key}.json"
    if path.exists():
        return json.loads(path.read_text())
    merged = {"User-Agent": USER_AGENT}
    merged.update(headers or {})
    for attempt in range(6):
        try:
            response = requests.get(url, params=params, headers=merged, timeout=60)
        except requests.exceptions.RequestException:
            time.sleep(5 * (attempt + 1))
            continue
        if response.status_code == 404:
            return None
        if response.status_code == 429 or response.status_code >= 500:
            time.sleep(5 * (attempt + 1))
            continue
        response.raise_for_status()
        data = response.json()
        path.write_text(json.dumps(data))
        return data
    response.raise_for_status()


def sparql(query):
    data = cached_get(
        SPARQL_ENDPOINT,
        params={"query": query, "format": "json"},
        headers={"Accept": "application/sparql-results+json"},
    )
    return data["results"]["bindings"]


def article_views(title, config):
    url = PAGEVIEWS_URL.format(
        title=requests.utils.quote(title.replace(" ", "_"), safe=""),
        start=config["pageviews_from"],
        end=config["pageviews_to"],
    )
    cached = (CACHE / f"{sha1(json.dumps([url, None], sort_keys=True).encode()).hexdigest()}.json").exists()
    data = cached_get(url)
    if not cached:
        time.sleep(0.5)
    return sum(item["views"] for item in data["items"]) if data else None


def fetch_wikidata(spec, config):
    cls = spec["instance_of"]
    ended = "FILTER NOT EXISTS { ?item wdt:P576 [] }" if spec.get("exclude_ended") else ""
    items = sparql(
        f"""
        SELECT ?item ?label ?links ?title WHERE {{
          ?item wdt:P31 wd:{cls}; wikibase:sitelinks ?links.
          {ended}
          ?item rdfs:label ?label. FILTER(lang(?label) = "en")
          OPTIONAL {{ ?article schema:about ?item; schema:isPartOf <https://en.wikipedia.org/>; schema:name ?title }}
        }}"""
    )
    aliases = sparql(
        f"""
        SELECT ?item ?alias WHERE {{
          ?item wdt:P31 wd:{cls}.
          {ended}
          ?item skos:altLabel ?alias. FILTER(lang(?alias) = "en")
        }}"""
    )
    by_item = {}
    for row in items:
        by_item[row["item"]["value"]] = {
            "name": row["label"]["value"],
            "aliases": [],
            "popularity": float(row["links"]["value"]),
            "title": row.get("title", {}).get("value"),
        }
    for row in aliases:
        entry = by_item.get(row["item"]["value"])
        if entry:
            entry["aliases"].append(row["alias"]["value"])
    entries = list(by_item.values())
    if spec.get("popularity") == "pageviews":
        for entry in entries:
            views = article_views(entry["title"], config) if entry["title"] else None
            entry["popularity"] = views
            entry["missing"] = views is None
    return entries


def fetch_wordfreq(spec, _config):
    from wordfreq import zipf_frequency

    pattern = re.compile(spec["pattern"])
    words = (ROOT / spec["dictionary"]).read_text().split()
    return [
        {"name": w, "aliases": [], "popularity": zipf_frequency(w, "en")}
        for w in sorted(set(words))
        if pattern.match(w)
    ]


def fetch_pageviews(spec, config):
    entries = []
    for line in (HERE / spec["list"]).read_text().splitlines():
        if not line.strip():
            continue
        name, aliases, title = [part.strip() for part in line.split("|")]
        views = article_views(title, config)
        entries.append(
            {
                "name": name,
                "aliases": [a.strip() for a in aliases.split(";") if a.strip()],
                "popularity": views,
                "missing": views is None,
            }
        )
    return entries


SOURCES = {"wikidata": fetch_wikidata, "wordfreq": fetch_wordfreq, "pageviews": fetch_pageviews}


def apply_overrides(prompt_id, entries):
    path = OVERRIDES / f"{prompt_id}.json"
    if not path.exists():
        return entries, {}
    over = json.loads(path.read_text())
    removed = {normalize(n) for n in over.get("remove", [])}
    entries = [e for e in entries if normalize(e["name"]) not in removed]
    by_name = {normalize(e["name"]): e for e in entries}
    for name, aliases in over.get("aliases", {}).items():
        if normalize(name) in by_name:
            by_name[normalize(name)]["aliases"] = aliases
    for name, extra in over.get("add_aliases", {}).items():
        if normalize(name) in by_name:
            by_name[normalize(name)]["aliases"] += extra
    for name in over.get("drop_aliases", {}):
        if normalize(name) in by_name:
            drop = {normalize(a) for a in over["drop_aliases"][name]}
            by_name[normalize(name)]["aliases"] = [
                a for a in by_name[normalize(name)]["aliases"] if normalize(a) not in drop
            ]
    for add in over.get("add", []):
        entries.append(
            {
                "name": add["name"],
                "aliases": add.get("aliases", []),
                "popularity": add.get("popularity", 0),
                "manual": True,
            }
        )
    return entries, over


def build_prompt(spec, config):
    raw = SOURCES[spec["source"]](spec[spec["source"]], config)
    entries, over = apply_overrides(spec["id"], raw)
    issues = []

    missing = [e["name"] for e in entries if e.get("missing") or e["popularity"] is None]
    for name in missing:
        issues.append(("block", f"no popularity data for {name}"))
    entries = [e for e in entries if not (e.get("missing") or e["popularity"] is None)]

    entries.sort(key=lambda e: (-e["popularity"], e["name"].lower()))
    total_before_cap = len(entries)
    entries = entries[: config["cap"]]
    count = len(entries)
    if count < config["min_answers"]:
        issues.append(("block", f"only {count} answers, need {config['min_answers']}"))

    popularity_counts = {}
    for e in entries:
        popularity_counts[e["popularity"]] = popularity_counts.get(e["popularity"], 0) + 1
    tied = sum(c for c in popularity_counts.values() if c > 1)
    if tied > count * 0.25:
        issues.append(("warn", f"{tied} of {count} answers share a popularity value with another answer"))

    seen = {}
    for e in entries:
        keys = {normalize(e["name"])} | {normalize(a) for a in e["aliases"] if len(normalize(a)) > 2}
        for key in keys:
            owner = seen.get(key)
            if owner is not None and owner != e["name"]:
                issues.append(("block", f'"{key}" points to both {owner} and {e["name"]}'))
            seen.setdefault(key, e["name"])
        e["aliases"] = sorted(
            {a for a in e["aliases"] if len(normalize(a)) > 2 and normalize(a) != normalize(e["name"])}
        )

    depth_overrides = {normalize(k): v for k, v in over.get("depth", {}).items()}
    answers = []
    for rank, e in enumerate(entries):
        depth = round(rank / (count - 1) * 1000) if count > 1 else 0
        override = depth_overrides.get(normalize(e["name"]))
        if override is not None:
            depth = override
        answers.append({"name": e["name"], "aliases": e["aliases"], "depth": depth, "_rank": rank})

    answers.sort(key=lambda a: (a["depth"], a["_rank"]))
    for a in answers:
        del a["_rank"]

    document = {"id": spec["id"], "prompt": spec["prompt"], "type": spec["type"], "answers": answers}
    stats = {
        "id": spec["id"],
        "source_total": total_before_cap,
        "kept": count,
        "manual_additions": sum(1 for e in entries if e.get("manual")),
        "issues": issues,
        "answers": answers,
    }
    return document, stats


def write_report(stats):
    REPORT.mkdir(exist_ok=True)
    lines = [f"# {stats['id']}", f"source answers: {stats['source_total']}, kept: {stats['kept']}", ""]
    if stats["issues"]:
        lines += [f"[{level}] {text}" for level, text in stats["issues"]]
    else:
        lines.append("no issues")
    lines += ["", "depth  name  (aliases)"]
    for a in stats["answers"]:
        alias_text = f"  ({', '.join(a['aliases'][:4])})" if a["aliases"] else ""
        lines.append(f"{a['depth']:>5}  {a['name']}{alias_text}")
    (REPORT / f"{stats['id']}.txt").write_text("\n".join(lines) + "\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("ids", nargs="*")
    args = parser.parse_args()
    config = yaml.safe_load((HERE / "prompts.yaml").read_text())
    OUTPUT.mkdir(parents=True, exist_ok=True)
    blocking = 0
    for spec in config["prompts"]:
        if args.ids and spec["id"] not in args.ids:
            continue
        document, stats = build_prompt(spec, config)
        write_report(stats)
        (OUTPUT / f"{spec['id']}.json").write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n")
        flags = [i for i in stats["issues"] if i[0] == "block"]
        blocking += len(flags)
        print(f"{spec['id']}: {stats['kept']} answers, {len(flags)} blocking, {len(stats['issues']) - len(flags)} warnings")
    return 1 if blocking else 0


if __name__ == "__main__":
    sys.exit(main())
