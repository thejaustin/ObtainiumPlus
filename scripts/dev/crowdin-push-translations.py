#!/usr/bin/env python3
"""Send translations people made in the repo to Crowdin.

Compares every plain string in assets/translations with Crowdin and makes only
the changes that are needed, so it can run after every merge:

  Crowdin has the same text             nothing to do
  Crowdin has nothing                   add the repo's text
  Crowdin has our own older upload      add the repo's text, remove the old upload
  Crowdin has text someone else wrote   leave it; the weekly sync brings it here
    ...unless that text is an older version of the repo's: add ours next to it

AI-written drafts (assets/translations/machine) that the first upload sent as
ordinary text are re-added marked as machine translations. New drafts are not
sent: a filled-in string looks finished, and people would skip it.

Crowdin shows the uploading account as the author and offers no way to change
that, so the people in docs/TRANSLATION_CREDITS.md are named, per language, in
the project description instead. Text around that block is kept.

Never sent: untranslated (English) text, AI-written drafts and plural entries.
Nothing is approved, and another person's translation is never removed.

"Our own" means uploaded by the account the token belongs to. "Older" means the
text was in the repo for that string before, so this needs the full git history.

Env: CROWDIN_PROJECT_ID, CROWDIN_PERSONAL_TOKEN.
Usage: crowdin-push-translations.py [--apply] [--add-languages eo,...] [--max N]
  Without --apply it only prints what it would do.
"""
import argparse, collections, glob, importlib.util, json, os, re, sys, time
import urllib.error, urllib.request

API = "https://api.crowdin.com/api/v2"
SKIP = {"en.json", "package.json", "package-lock.json"}
HERE = os.path.dirname(os.path.abspath(__file__))


CREDITS = "docs/TRANSLATION_CREDITS.md"
CREDITS_URL = "https://github.com/thejaustin/ObtainiumPlus/blob/main/" + CREDITS
START, END = "Translators from GitHub", "Full credits: " + CREDITS_URL


class CrowdinError(Exception):
    pass


def provenance():
    spec = importlib.util.spec_from_file_location("provenance", os.path.join(HERE, "translation-provenance.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def call(method, path, body=None):
    headers = {"Authorization": "Bearer " + os.environ["CROWDIN_PERSONAL_TOKEN"], "Content-Type": "application/json"}
    data = None if body is None else json.dumps(body).encode()
    for attempt in range(5):
        try:
            with urllib.request.urlopen(urllib.request.Request(API + path, data=data, headers=headers, method=method), timeout=60) as r:
                raw = r.read()
                return json.loads(raw) if raw else None
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503) and attempt < 4:
                time.sleep(2 ** attempt)
                continue
            raise CrowdinError(f"Crowdin {method} {path.split('?')[0]} failed: {e.code} {e.read().decode('utf-8', 'replace')[:400]}")


def pages(path):
    offset = 0
    while True:
        data = call("GET", f"{path}?limit=500&offset={offset}")["data"]
        yield from (d["data"] for d in data)
        if len(data) < 500:
            return
        offset += len(data)


def file_names(config="crowdin.yml"):
    """Crowdin language id -> locale file name, for ids listed in crowdin.yml."""
    text = open(config, encoding="utf-8").read().split("two_letters_code:", 1)[1]
    return dict(re.findall(r"^\s+([A-Za-z-]+):\s*([A-Za-z-]+)\s*$", text, re.M))


def plan(repo, crowdin, older, owner_id):
    """repo: key -> text to offer. crowdin: key -> {id, text, user_id} or missing.
    older: key -> texts the repo had before. Returns (add, remove, left)."""
    add, remove, left = [], [], []
    for key, text in repo.items():
        now = crowdin.get(key)
        if now is None:
            add.append((key, text))
        elif now["text"] == text:
            continue
        elif now["text"] in older.get(key, ()):
            add.append((key, text))
            if now["user_id"] == owner_id:
                remove.append((key, now["id"]))
        else:
            left.append(key)
    return add, remove, left


def unmarked_ai(machine, crowdin, owner_id):
    """AI drafts our account uploaded that Crowdin shows as written by a person."""
    return [(k, crowdin[k]["id"], text) for k, text in machine.items()
            if k in crowdin and crowdin[k]["text"] == text and crowdin[k]["user_id"] == owner_id and not crowdin[k].get("machine")]


def credits_block(markdown):
    """Names per language from the human table in TRANSLATION_CREDITS.md."""
    table = markdown.split("## Human translators", 1)[1].split("\n## ", 1)[0]
    by_lang = collections.defaultdict(list)
    for who, langs in re.findall(r"^\| (.+?) \| \d+ \| (.+?) \|$", table, re.M):
        name = re.sub(r"\[(.+?)\]\(.*?\)", r"\1", who)
        for lang in langs.split(", "):
            by_lang[lang].append(name)
    lines = [f"{lang}: {', '.join(names)}" for lang, names in sorted(by_lang.items())]
    return "\n".join([START + " (their work was uploaded here by the project owner):", *lines, END])


def with_credits(description, block):
    description = description or ""
    if START in description and END in description:
        head, rest = description.split(START, 1)
        return head + block + rest.split(END, 1)[1]
    return (description.rstrip() + "\n\n" + block).lstrip()


def load_machine(path):
    path = os.path.join(os.path.dirname(path), "machine", os.path.basename(path))
    return json.load(open(path, encoding="utf-8")) if os.path.exists(path) else {}


def recent_ai_commits(prov):
    """Commits by or with an AI since the AI drafts were moved to machine/.
    Older text was sorted then; what's left in the main files is from people,
    even where an AI-assisted merge brought it in."""
    log = ["log", "--since=2026-11-27T07:10:00Z", "--format=%H", "-i", "-E"]
    where = ["--", "assets/translations"]
    names = "(Claude|Antigravity|Qwen|Gemini)"
    return set((prov.git(*log, f"--grep=Co-authored-by:.*{names}", *where) + prov.git(*log, f"--author={names}", *where)).split())


def repo_strings(path, en, en_hist, prov, ai_commits):
    """(texts people wrote, key -> every other text the repo has had)."""
    loc = json.load(open(path, encoding="utf-8"))
    machine = load_machine(path)
    seen = prov.first_seen(path)
    older = collections.defaultdict(set)
    for (key, text) in seen:
        if text != loc.get(key):
            older[key].add(text)
    out = {}
    for key, source in en.items():
        text = loc.get(key)
        if not isinstance(source, str) or not isinstance(text, str) or not text.strip():
            continue
        if text == source or text in en_hist or text == machine.get(key):
            continue
        if seen.get((key, text), (None,))[0] in ai_commits:
            continue
        out[key] = text
    return out, older


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--add-languages", default="")
    ap.add_argument("--max", type=int, default=1000, help="stop before changing anything if more changes than this are needed")
    args = ap.parse_args()
    project = f"/projects/{os.environ['CROWDIN_PROJECT_ID']}"
    prov = provenance()
    if prov.git("rev-parse", "--is-shallow-repository").strip() == "true":
        raise SystemExit("Needs the full git history (fetch-depth: 0) to tell old text from new.")
    owner_id = call("GET", "/user")["data"]["id"]
    info = call("GET", project)["data"]
    langs = info["targetLanguageIds"]
    new = [l for l in args.add_languages.split(",") if l and l not in langs]
    if new:
        print(f"add languages: {', '.join(new)}")
        if args.apply:
            langs = call("PATCH", project, [{"op": "replace", "path": "/targetLanguageIds", "value": langs + new}])["data"]["targetLanguageIds"]

    en = json.load(open("assets/translations/en.json", encoding="utf-8"))
    en_hist = prov.english_history()
    ai_commits = recent_ai_commits(prov)
    ids = {s["identifier"]: s["id"] for s in pages(f"{project}/strings")}
    key_of = {v: k for k, v in ids.items()}
    plain = [k for k, v in en.items() if isinstance(v, str)]
    print(f"strings: {len(plain)} in en.json, {sum(k in ids for k in plain)} of them on Crowdin")

    names = file_names()
    todo, covered = [], set()
    for lang in sorted(set(langs) | set(new)):
        name = names.get(lang, lang)
        path = f"assets/translations/{name}.json"
        if not os.path.exists(path):
            print(f"{lang}: no {name}.json here, skipped")
            continue
        covered.add(os.path.basename(path))
        repo, older = repo_strings(path, en, en_hist, prov, ai_commits)
        repo = {k: v for k, v in repo.items() if k in ids}
        current = {}
        if lang in langs:
            for t in pages(f"{project}/languages/{lang}/translations"):
                key = key_of.get(t.get("stringId"))
                if key and t.get("text") is not None:
                    current[key] = {"id": t["translationId"], "text": t["text"], "user_id": (t.get("user") or {}).get("id"),
                                    "machine": bool(t.get("provider") or t.get("isPreTranslated"))}
        add, remove, left = plan(repo, current, older, owner_id)
        print(f"{lang}: {len(repo)} from people, {len(add)} to add, {len(remove)} old uploads to remove, {len(left)} newer on Crowdin")
        redo = [r for r in unmarked_ai(load_machine(path), current, owner_id) if r[0] not in dict(remove)]
        if redo:
            print(f"{lang}: {len(redo)} AI drafts to mark as machine-made")
        todo.append((lang, add, remove, redo))
    missing = {os.path.basename(p) for p in glob.glob("assets/translations/*.json")} - SKIP - covered
    if missing:
        print("::warning::Not on Crowdin: " + ", ".join(sorted(missing)))

    description = with_credits(info.get("description"), credits_block(open(CREDITS, encoding="utf-8").read()))
    new_description = description != (info.get("description") or "")
    print(f"description: {len(info.get('description') or '')} characters now, {'to be ' + str(len(description)) if new_description else 'up to date'}")
    total = sum(len(a) + len(r) + len(m) for _, a, r, m in todo) + new_description
    if not args.apply:
        print(f"dry run: {total} changes")
        return
    if total > args.max:
        raise SystemExit(f"{total} changes is more than --max {args.max}; nothing was changed. Check a dry run first.")
    for lang, add, remove, redo in todo:
        gone = dict(remove)
        for key, text in add:
            call("POST", f"{project}/translations", {"stringId": ids[key], "languageId": lang, "text": text})
            if key in gone:  # only after the new text is safely there
                call("DELETE", f"{project}/translations/{gone[key]}")
        for key, old_id, text in redo:
            body = {"stringId": ids[key], "languageId": lang, "text": text}
            call("DELETE", f"{project}/translations/{old_id}")  # the same text can't be there twice
            try:
                call("POST", f"{project}/translations", {**body, "provider": "ai", "isPreTranslated": True, "addToTm": False})
            except CrowdinError:
                call("POST", f"{project}/translations", body)  # put it back as it was
                raise
    if new_description:
        call("PATCH", project, [{"op": "replace", "path": "/description", "value": description}])
    print(f"done: {total} changes")


if __name__ == "__main__":
    try:
        sys.exit(main())
    except CrowdinError as e:
        sys.exit(str(e))
