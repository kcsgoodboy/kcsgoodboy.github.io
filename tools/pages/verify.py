"""Check the deployed language switcher, page inventory and local media."""

from html.parser import HTMLParser
from pathlib import Path
import sys
from urllib.parse import unquote, urljoin, urlsplit

SITE = "https://kcsgoodboy.github.io/"
OUTPUT = Path(sys.argv[1] if len(sys.argv) > 1 else "_pages")
MEDIA = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".mp4", ".pdf"}
errors = []


class Links(HTMLParser):
    def __init__(self, page, check):
        super().__init__()
        self.page = page
        self.check = check
        self.switches = []

    def handle_starttag(self, tag, attributes):
        attrs = dict(attributes)
        switch = (attrs.get("id") or "").startswith("language-link-")
        if switch:
            self.switches.append(attrs.get("href"))
        if not self.check:
            return
        for key in ("src", "href", "poster", "data-demo", "content"):
            value = attrs.get(key)
            if not value:
                continue
            if key == "content" and "image" not in (attrs.get("property") or attrs.get("name") or ""):
                continue
            url = urlsplit(urljoin(SITE + str(self.page), value))
            if url.netloc != urlsplit(SITE).netloc:
                continue
            path = OUTPUT / unquote(url.path.lstrip("/"))
            if switch or "hreflang" in attrs or key == "data-demo" or path.suffix.lower() in MEDIA:
                if not path.exists():
                    errors.append(f"{self.page} -> {value}")


def inspect(root, page):
    parser = Links(page, root == OUTPUT)
    parser.feed((root / page).read_text(encoding="utf-8"))
    parser.close()
    return parser.switches


source = Path("_site")
pages = list(source.rglob("*.html"))
for file in pages:
    page = file.relative_to(source)
    original = inspect(source, page)
    # Only deployment links need to resolve, including repaired metadata.
    if original != inspect(OUTPUT, page):
        errors.append(f"Language switch changed on {page}")
if errors:
    raise SystemExit("\n".join(errors))
print(f"Verified {len(pages)} pages")
