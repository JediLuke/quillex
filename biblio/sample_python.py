#!/usr/bin/env python3
"""Sample Python file for exercising Quillex highlighting and folding.

Nesting goes four levels deep in places, so `fold to level 1..5` has
something to actually do. Contains an em dash — and an ellipsis … on
purpose: Makeup emits :error tokens for characters it cannot lex, and
those used to take the whole lexing task down.
"""

from __future__ import annotations

import json
import math
from dataclasses import dataclass, field
from typing import Iterator

MAX_DEPTH = 12
GOLDEN_RATIO = 1.618_033_988_749
HEX_MASK = 0xDEADBEEF
OCTAL_PERMS = 0o755
BINARY_FLAGS = 0b1010_1010


@dataclass
class Node:
    """A node in a very ordinary tree."""

    name: str
    weight: float = 0.0
    children: list["Node"] = field(default_factory=list)

    def walk(self, depth: int = 0) -> Iterator[tuple[int, "Node"]]:
        """Yield every node, depth-first, with its depth."""
        yield depth, self
        for child in self.children:
            if depth < MAX_DEPTH:
                yield from child.walk(depth + 1)
            else:
                # Deliberately give up rather than recurse forever.
                continue

    def total_weight(self) -> float:
        total = self.weight
        for _, node in self.walk():
            if node is not self:
                total += node.weight
        return total


class Parser:
    """A toy parser, purely so there is something with nested blocks."""

    KEYWORDS = frozenset({"let", "in", "where", "case", "of"})

    def __init__(self, source: str, *, strict: bool = True) -> None:
        self.source = source
        self.strict = strict
        self.position = 0
        self.errors: list[str] = []

    def parse(self) -> Node | None:
        root = Node(name="root")
        try:
            for lineno, line in enumerate(self.source.splitlines(), start=1):
                stripped = line.strip()
                if not stripped or stripped.startswith("#"):
                    continue

                match stripped.split(maxsplit=1):
                    case [keyword, rest] if keyword in self.KEYWORDS:
                        node = Node(name=keyword, weight=len(rest))
                        root.children.append(node)
                    case [lone] if lone in self.KEYWORDS:
                        root.children.append(Node(name=lone))
                    case _:
                        if self.strict:
                            self.errors.append(f"line {lineno}: cannot parse {stripped!r}")
                        else:
                            root.children.append(Node(name="unknown", weight=0.5))
        except (ValueError, TypeError) as exc:
            self.errors.append(f"exploded: {exc}")
            return None
        finally:
            self.position = len(self.source)

        return root


def summarise(root: Node, *, as_json: bool = False) -> str:
    """Render a tree as text, or as JSON if you insist."""
    rows = []
    for depth, node in root.walk():
        indent = "  " * depth
        rows.append({
            "indent": indent,
            "name": node.name,
            "weight": round(node.weight * GOLDEN_RATIO, 4),
            "leaf": not node.children,
        })

    if as_json:
        return json.dumps(rows, indent=2, sort_keys=True)

    return "\n".join(
        f"{row['indent']}{row['name']:<12} {row['weight']:>10.4f}"
        for row in rows
    )


if __name__ == "__main__":
    sample = """
    let x
    where y
    case z
    this line will not parse
    """
    parser = Parser(sample, strict=False)
    tree = parser.parse()
    if tree is not None:
        print(summarise(tree))
        print(f"total weight: {tree.total_weight():.3f}")
        print(f"sqrt of that: {math.sqrt(abs(tree.total_weight())):.3f}")
    for err in parser.errors:
        print(f"warning: {err}")
