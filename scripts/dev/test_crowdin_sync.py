"""Rules of the two-way Crowdin sync. Run: python3 scripts/dev/test_crowdin_sync.py"""
import importlib.util, json, os, subprocess, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), os.path.join(HERE, name + ".py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


push = load("crowdin-push-translations")
ME, OTHER = 1, 2


def there(text, user=ME):
    return {"k": {"id": 9, "text": text, "user_id": user}}


class Push(unittest.TestCase):
    def plan(self, current, older=()):
        return push.plan({"k": "new"}, current, {"k": set(older)}, ME)

    def test_missing_is_added(self):
        self.assertEqual(self.plan({}), ([("k", "new")], [], []))

    def test_same_text_is_left_alone(self):
        self.assertEqual(self.plan(there("new")), ([], [], []))

    def test_our_old_upload_is_replaced(self):
        self.assertEqual(self.plan(there("old"), ["old"]), ([("k", "new")], [("k", 9)], []))

    def test_a_persons_newer_text_wins(self):
        self.assertEqual(self.plan(there("theirs", OTHER)), ([], [], ["k"]))

    def test_a_persons_old_text_is_never_removed(self):
        self.assertEqual(self.plan(there("old", OTHER), ["old"]), ([("k", "new")], [], []))

    def test_only_our_unmarked_ai_text_is_remarked(self):
        ai = {"k": "draft"}
        self.assertEqual(push.unmarked_ai(ai, there("draft"), ME), [("k", 9, "draft")])
        self.assertEqual(push.unmarked_ai(ai, there("draft", OTHER), ME), [])
        self.assertEqual(push.unmarked_ai(ai, there("by a person"), ME), [])
        marked = {"k": {**there("draft")["k"], "machine": True}}
        self.assertEqual(push.unmarked_ai(ai, marked, ME), [])

    def test_credits_keep_the_owners_description(self):
        md = "## Human translators\n\n| Contributor | Strings | Languages |\n|---|---|---|\n| [@a](https://x/a) | 3 | de, fr |\n| B C | 1 | fr |\n\n## By language\n\n| de | 9 | 0 | 0 |\n"
        block = push.credits_block(md)
        self.assertIn("de: @a\nfr: @a, B C\n", block)
        once = push.with_credits("My app.", block)
        self.assertTrue(once.startswith("My app.\n\n"))
        self.assertEqual(push.with_credits(once + "\nBye", block), once + "\nBye")

    def test_language_file_names(self):
        names = push.file_names(os.path.join(HERE, "..", "..", "crowdin.yml"))
        self.assertEqual((names["es-ES"], names["eo"], names["zh-TW"]), ("es", "en-EO", "zh-Hant-TW"))


class Merge(unittest.TestCase):
    def merge(self, downloaded):
        """The repo had "old", now has "new"; returns the text after a download."""
        with tempfile.TemporaryDirectory() as d:
            tr = os.path.join(d, "assets/translations")
            before = os.path.join(d, "before")
            os.makedirs(tr), os.makedirs(before)

            def write(folder, name, text):
                with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
                    json.dump({"k": text}, f, indent=2)

            def git(*a):
                subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", "-c", "core.hooksPath=/dev/null", *a], cwd=d, check=True, capture_output=True)

            git("init", "-q")
            write(tr, "en.json", "english")
            for text in ("old", "new"):
                write(tr, "de.json", text)
                git("add", "."), git("commit", "-qm", text)
            write(before, "de.json", "new")
            write(tr, "de.json", downloaded)
            subprocess.run([sys.executable, os.path.join(HERE, "merge-crowdin-json.py"), before], cwd=d, check=True, capture_output=True)
            return json.load(open(os.path.join(tr, "de.json"), encoding="utf-8"))["k"]

    def test_text_the_repo_moved_on_from_does_not_come_back(self):
        self.assertEqual(self.merge("old"), "new")

    def test_new_text_from_crowdin_is_taken(self):
        self.assertEqual(self.merge("better"), "better")

    def test_english_is_ignored(self):
        self.assertEqual(self.merge("english"), "new")


if __name__ == "__main__":
    unittest.main()
