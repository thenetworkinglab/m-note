# M-Note Feature Tour

M-Note renders **CommonMark** plus the GitHub extras: tables, task lists,
~~strikethrough~~, footnotes[^fn], autolinks like https://example.com and
callouts. Everything is parsed by M-Note itself, with no libraries and no network.

## Text

*Italic*, **bold**, ***both***, `inline code`, <kbd>⌘</kbd><kbd>S</kbd>, and a
[link with a title](https://commonmark.org "CommonMark"). Two trailing spaces  
make a hard line break.

> Block quotes can contain *formatting*,
> and even lists:
> - one
> - two

> [!TIP]
> Click a checkbox in the preview to toggle it in the source.

## Lists

1. First
2. Second
   - nested bullet
   - another
3. Third

- [x] Write a Markdown parser
- [x] Live preview
- [ ] Take over the world

## Table

| Command | Shortcut | Notes |
|:--------|:--------:|------:|
| Bold | ⌘B | wraps the selection |
| Link | ⌘K | `[text](url)` |
| Toggle view | ⌘1 / ⌘2 / ⌘3 | editor · split · preview |

## Code

```c
#include <stdio.h>

int main(void) {
    /* classic */
    printf("hello, world\n");
    return 0;
}
```

```python
def fib(n: int) -> int:
    """Return the nth Fibonacci number."""
    return n if n < 2 else fib(n - 1) + fib(n - 2)
```

```diff
- old line
+ new line
```

## Images

Relative paths resolve next to the file:

![sample image](images/sample.png)

---

<details>
<summary>Raw HTML works too</summary>

Including *Markdown* inside it.

</details>

[^fn]: Footnotes are collected at the bottom.
