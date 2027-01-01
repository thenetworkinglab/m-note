// M-Note — Markdown engine.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

/// The syntax reminder behind the Markdown Guide button: what you type, and what you get.
public enum MarkdownGuide {
    public static let title = "Markdown Guide"

    public static let text = #"""
## Text

| You type | You get |
|:---------|:--------|
| `**bold**` | **bold** |
| `*italic*` | *italic* |
| `***both***` | ***both*** |
| `~~crossed out~~` | ~~crossed out~~ |
| `<u>underlined</u>` | <u>underlined</u> |
| `` `code` `` | `code` |
| `H<sub>2</sub>O` | H<sub>2</sub>O |
| `<kbd>Esc</kbd>` | <kbd>Esc</kbd> |
| `\*just stars\*` | \*just stars\* |

A backslash before a symbol stops it being used as formatting.

## Headings

```text
# Biggest
## Second level
### Third level
```

There are six levels, and headings make up the outline. Leave a space after the `#`.

## Paragraphs

Leave an empty line between paragraphs. To start a new line inside one, end the line
with a backslash or two spaces:

```text
Roses are red,\
violets are blue.
```

Roses are red,\
violets are blue.

## Lists

```text
- Apples
- Pears
  - Two spaces in makes a sub-list

1. First
2. Second
```

- Apples
- Pears
  - Two spaces in makes a sub-list

1. First
2. Second

## Task lists

```text
- [ ] Still to do
- [x] Done
```

- [ ] Still to do
- [x] Done

In your own documents, tap or click a box to tick it.

## Links

```text
[Link text](https://example.com)
[Another file](notes/other.md)
[A heading in this file](#tables)
<https://example.com>
```

[Link text](https://example.com)

To link to a heading, write it in lower case with dashes for spaces.

## Images

```text
![Description](picture.png)
![From the web](https://example.com/picture.png)
```

The path starts from the folder the document is in.

## Quotes

```text
> Someone said this,
> over two lines.
```

> Someone said this,
> over two lines.

## Note boxes

```text
> [!NOTE]
> Something worth knowing.
```

> [!NOTE]
> Something worth knowing.

Also `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]` and `[!CAUTION]`.

## Code blocks

Put three backticks before and after. Naming the language adds colours:

````text
```python
def hello():
    print("Hello")
```
````

```python
def hello():
    print("Hello")
```

## Tables

```text
| Item   | Where  | Price |
|:-------|:------:|------:|
| Apples | Market |  1.20 |
| Bread  | Bakery |  3.50 |
```

| Item   | Where  | Price |
|:-------|:------:|------:|
| Apples | Market |  1.20 |
| Bread  | Bakery |  3.50 |

The colons set left, centre and right. The columns don't have to line up.

## Dividing line

```text
---
```

---

Leave an empty line above it, or the text above becomes a heading.

## Footnotes

```text
A claim that needs backing up.[^1]

[^1]: The source goes here.
```

A claim that needs backing up.[^1]

[^1]: The source goes here.

## Folding sections

```text
<details>
<summary>Click to open</summary>

Hidden until you want it.

</details>
```

<details>
<summary>Click to open</summary>

Hidden until you want it.

</details>
"""#
}
