#!/usr/bin/env python3
"""Extract the latest activity cards for each home-page language."""

from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parent.parent
OUTPUT_DIR = PROJECT_ROOT / "contents" / "generated"
LIMIT = 3


def extract_activity_cards(path: Path, limit: int = LIMIT) -> list[str]:
    """Extract the first complete activity card blocks from a Quarto file.

    Raise ``ValueError`` when the file contains fewer than ``limit`` cards.
    """
    lines = path.read_text(encoding="utf-8").splitlines(keepends=True)
    cards: list[str] = []
    index = 0

    while index < len(lines) and len(cards) < limit:
        if not lines[index].startswith("::: {.activity-card"):
            index += 1
            continue

        card = [lines[index]]
        depth = 1
        index += 1

        while index < len(lines) and depth:
            line = lines[index]
            if line.startswith("::: {"):
                depth += 1
            elif line.strip() == ":::":
                depth -= 1

            card.append(line)
            index += 1

        if depth == 0:
            cards.append("".join(card).rstrip())

    if len(cards) < limit:
        message = (
            f"Expected {limit} activity cards in {path}, "
            f"found {len(cards)}"
        )
        raise ValueError(message)

    return cards


def write_recent_activity(source_name: str, output_name: str) -> None:
    """Generate an include fragment from a language-specific activity file.

    Do nothing when the source file is absent from a temporary build tree.
    """
    source_path = PROJECT_ROOT / source_name
    if not source_path.exists():
        return

    cards = extract_activity_cards(source_path)
    setup = """```{r}
#| label: recent-activity-setup
#| include: false
library(distilltools)
```
"""
    content = setup + "\n" + "\n\n".join(cards) + "\n"
    (OUTPUT_DIR / output_name).write_text(content, encoding="utf-8")


def main() -> None:
    """Generate recent-activity include fragments for both languages."""
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    write_recent_activity("activities.qmd", "recent-activities-en.txt")
    write_recent_activity("activities.ko.qmd", "recent-activities-ko.txt")


if __name__ == "__main__":
    main()
