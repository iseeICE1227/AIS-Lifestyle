"""Minimal read-only OpenStep parser for this project's portable structural checks.
Native validation still uses plutil and Xcode. Fail on unexpected syntax.
"""
import json
import re


def read_project(path):
    source = path.read_text()
    pattern = re.compile(r'(\s+|//[^\n]*|/\*.*?\*/)|("(?:\\.|[^"\\])*")|([{}();,=])|([^\s{}();,="]+)', re.S)
    tokens = []
    start = 0
    for match in pattern.finditer(source):
        if start != match.start():
            raise ValueError("Unrecognized project token")
        start = match.end()
        if not match.group(1):
            tokens.append(match.group(0))
    if start != len(source):
        raise ValueError("Unrecognized project suffix")
    stream = iter(tokens)

    def read(first):
        if first == '{':
            obj = {}
            for key in stream:
                if key == '}':
                    return obj
                key = read(key)
                if key in obj or next(stream) != '=':
                    raise ValueError("Invalid project key " + key)
                obj[key] = read(next(stream))
                if next(stream) != ';':
                    raise ValueError("Missing project separator")
            raise ValueError("Unclosed project dictionary")
        if first == '(':
            items = []
            for token in stream:
                if token == ')':
                    return items
                items.append(read(token))
                sep = next(stream)
                if sep == ')':
                    return items
                if sep != ',':
                    raise ValueError("Missing list separator")
            raise ValueError("Unclosed project list")
        return json.loads(first) if first.startswith('"') else first

    result = read(next(stream))
    if next(stream, None) is not None:
        raise ValueError("Trailing content")
    return result
