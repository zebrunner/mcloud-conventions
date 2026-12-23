#!/usr/bin/env python3
"""The tracked files of the docker build context of the repository, a part of the key of the inputs of its image.

Run in the checkout by .github/workflows/docker-publish.yml (README.md#the-skipped-builds): `make push` builds the
context `.` with `Dockerfile`. Prints the entries of `git ls-files --stage -z` (the mode, the blob, the path) of the
files that BuildKit sends to the builder: the ones that `Dockerfile.dockerignore` or else `.dockerignore` does not
exclude, and `Dockerfile`, which the builder reads even when it is excluded. The patterns are read and matched as
BuildKit does (github.com/moby/patternmatcher and the walk of github.com/tonistiigi/fsutil): `*`, `?`, `[...]`, `**`,
the `\\` escapes, the exceptions `!`, the last matching pattern wins, a pattern of a directory takes all its files.
A pattern that BuildKit refuses fails the script (exit 1).
"""

from __future__ import annotations

import posixpath
import re
import subprocess
import sys

DOCKERFILE = "Dockerfile"
IGNORE_FILES = (f"{DOCKERFILE}.dockerignore", ".dockerignore")
# the characters of the regular expressions that have no meaning in a pattern
ESCAPED = set(".+()|{}$")
# the characters that make an exception more than a path (fsutil walks every excluded directory then)
PATTERN_CHARS = set("*[]?^\\")


class PatternError(Exception):
    """A pattern that BuildKit refuses."""


def clean(path: str) -> str:
    """filepath.Clean of Go: the shortest path of the same name."""
    if not path:
        return "."
    cleaned = posixpath.normpath(path)
    return "/" + cleaned.lstrip("/") if cleaned.startswith("//") else cleaned


def read_patterns(text: str) -> list[str]:
    """The patterns of an ignore file (ignorefile.ReadAll): no comments and blank lines, cleaned, relative."""
    patterns = []
    for number, line in enumerate(text.split("\n")):
        if number == 0:
            line = line.removeprefix("\ufeff")
        if line.startswith("#"):
            continue
        pattern = line.strip()
        if not pattern:
            continue
        invert = pattern.startswith("!")
        if invert:
            pattern = pattern[1:].strip()
        if pattern:
            pattern = clean(pattern)
            if len(pattern) > 1 and pattern.startswith("/"):
                pattern = pattern[1:]
        patterns.append("!" + pattern if invert else pattern)
    return patterns


class Pattern:
    """A pattern of the matcher (patternmatcher.Pattern): an exact, a prefix, a suffix or a regular expression match."""

    def __init__(self, text: str) -> None:
        self.exclusion = text.startswith("!")
        if self.exclusion:
            if len(text) == 1:
                raise PatternError('illegal exclusion pattern: "!"')
            text = text[1:]
        self.text = text
        self.kind, self.regexp = self.compile(text)

    @staticmethod
    def compile(pattern: str) -> tuple[str, re.Pattern[str] | None]:
        """The kind of the match and its regular expression (Pattern.compile)."""
        regex = ""
        kind = "exact"
        position = 0
        index = 0
        while position < len(pattern):
            char = pattern[position]
            position += 1
            if char == "*":
                if pattern[position : position + 1] == "*":
                    position += 1
                    # **/ is **
                    if pattern[position : position + 1] == "/":
                        position += 1
                    if position == len(pattern):
                        if kind == "exact":
                            kind = "prefix"
                        else:
                            regex += ".*"
                            kind = "regexp"
                    else:
                        regex += "(.*/)?"
                        kind = "regexp"
                    if index == 0:
                        kind = "suffix"
                else:
                    regex += "[^/]*"
                    kind = "regexp"
            elif char == "?":
                regex += "[^/]"
                kind = "regexp"
            elif char in ESCAPED:
                regex += "\\" + char
            elif char == "\\":
                if position == len(pattern):
                    raise PatternError(f"a trailing backslash: {pattern}")
                regex += "\\" + pattern[position]
                position += 1
                kind = "regexp"
            elif char in "[]":
                regex += char
                kind = "regexp"
            else:
                regex += char
            index += 1
        if kind != "regexp":
            return kind, None
        try:
            return kind, re.compile(regex)
        except re.error as error:
            raise PatternError(f"{pattern}: {error}") from error

    def match(self, path: str) -> bool:
        """Pattern.match: the whole path."""
        if self.kind == "exact":
            return path == self.text
        if self.kind == "prefix":
            return path.startswith(self.text[:-2])
        if self.kind == "suffix":
            suffix = self.text[2:]
            return path.endswith(suffix) or (suffix.startswith("/") and path == suffix[1:])
        return self.regexp is not None and self.regexp.fullmatch(path) is not None

    def prefix(self) -> str:
        """The pattern without its trailing /** or /* (patternWithoutTrailingGlob of fsutil)."""
        return self.text.removesuffix("/**").removesuffix("/*")


class Matcher:
    """The exclusion of the paths of the walk of the context (fsutil: MatchesUsingParentResults, the skipped dirs)."""

    def __init__(self, patterns: list[str]) -> None:
        self.patterns = [Pattern(clean(text.strip())) for text in patterns if text.strip()]
        self.exceptions = [pattern for pattern in self.patterns if pattern.exclusion]
        self.plain_exceptions = not any(PATTERN_CHARS & set(pattern.prefix()) for pattern in self.exceptions)
        # the walked directories: skipped with all their files, the patterns that matched them
        self.dirs: dict[str, tuple[bool, list[bool] | None]] = {}

    def matches(self, path: str, parent: list[bool] | None) -> tuple[bool, list[bool]]:
        """Is the path excluded, the patterns that matched it or its directory (for the paths in it)."""
        matched = False
        info = [False] * len(self.patterns)
        for i, pattern in enumerate(self.patterns):
            match = bool(parent) and parent[i]
            if not match:
                # an inclusion of a path excluded already, or an exception of a path not excluded, is not evaluated
                if pattern.exclusion != matched:
                    continue
                match = pattern.match(path)
                if not match and not parent:
                    dirs = posixpath.dirname(path).split("/") if "/" in path else []
                    match = any(pattern.match("/".join(dirs[: j + 1])) for j in range(len(dirs)))
            info[i] = match
            if match:
                matched = not pattern.exclusion
        return matched, info

    def directory(self, path: str) -> tuple[bool, list[bool] | None]:
        """A directory of the walk: is it skipped with all its files, the match info for its paths."""
        if path not in self.dirs:
            parent_path = posixpath.dirname(path)
            skipped, parent = self.directory(parent_path) if parent_path else (False, None)
            if not skipped:
                excluded, parent = self.matches(path, parent)
                # an excluded directory is not walked when no exception is a pattern and none is a path in it
                skipped = (
                    excluded
                    and self.plain_exceptions
                    and not any((pattern.prefix() + "/").startswith(path + "/") for pattern in self.exceptions)
                )
            self.dirs[path] = (skipped, parent)
        return self.dirs[path]

    def excluded(self, path: str) -> bool:
        """Is the file left out of the context."""
        if not self.patterns:
            return False
        parent_path = posixpath.dirname(path)
        skipped, parent = self.directory(parent_path) if parent_path else (False, None)
        return skipped or self.matches(path, parent)[0]


def main() -> int:
    text = ""
    for name in IGNORE_FILES:
        try:
            with open(name, encoding="utf-8", errors="surrogateescape") as file:
                text = file.read()
            break
        except FileNotFoundError:
            continue
    try:
        matcher = Matcher(read_patterns(text))
        entries = subprocess.run(["git", "ls-files", "--stage", "-z"], check=True, stdout=subprocess.PIPE).stdout
    except (PatternError, OSError, subprocess.CalledProcessError) as error:
        print(f"docker_context.py: {error}", file=sys.stderr)
        return 1
    for entry in entries.split(b"\0"):
        if not entry:
            continue
        path = entry.split(b"\t", 1)[1].decode("utf-8", errors="surrogateescape")
        if path == DOCKERFILE or not matcher.excluded(path):
            sys.stdout.buffer.write(entry + b"\0")
    return 0


if __name__ == "__main__":
    sys.exit(main())
