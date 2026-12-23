#!/usr/bin/env python3
"""The project's website from the repository: the landing page, the
developer documentation and the tables the live demos read.

    site_docs.py <out>       write the site's pages into <out> (the bench,
                             test/wasm/, is copied there by test/wasm/site.sh)
    site_docs.py --check     the documentation converts (every construct in
                             the subset, every link to a file, chapter or
                             anchor that exists, every demo known) and the
                             generated tables under site/js/generated/ are
                             those of today's Ada sources; the self-test too
    site_docs.py --tables    write the generated tables again
    site_docs.py --selftest  the converter on a fixture of every construct

The documentation is Markdown in two parts, doc/dev/ for developers and
doc/guide/ for the reader who wants to see ETCS at work, readable on GitHub
as it is; the chapters of a part and their order are the links of its
index.md. The
converter takes a subset of Markdown and refuses anything else with the
file and the line: headings (# to ####), paragraphs, emphasis (*a*, _a_,
**a**), inline code, fenced code with a language name, lists of two levels
(nested as GitHub nests them, an ordered one from its first number),
tables, links and images (no parenthesis in a target), block quotes, and
the demo line
"<!-- demo: NAME key=value ... -->" on a line of its own. A link to a
chapter becomes a link to its page, a link to any other file of the tree a
link to that file on GitHub at the default branch.

The tables (site/js/generated/): the protocol's messages with their fields
from common/dmi_protocol.ads, the DMI's palette and areas from
dmi/general_parameters.ads, dmi/display.ads and dmi/display.adb, its windows
and their buttons from dmi/dmi_windows.ad? and dmi/dmi_data_entry.ad?, and
the demos' names and keys of DEMOS below. Python's standard library only.
"""

import html
import os
import re
import shutil
import subprocess
import sys
import tempfile
from html.parser import HTMLParser

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
# The parts of the documentation: the directory of its chapters, the
# directory of its pages in the site, its name
PARTS = [('doc/dev', 'docs', 'Documentation'), ('doc/guide', 'guide', 'Guide')]
DOC_DIR = PARTS[0][0]
SITE_DIR = 'site'
GENERATED = 'site/js/generated'
GITHUB = 'https://github.com/milanredele/etcs-dmi'
BRANCH = 'master'

# The demos a chapter may name, with their keys and the values each key
# takes (None: any value); the first value of a list is the default, a key
# in REQUIRED must be given. site/js/demos/<name>.js brings each to life.
# The names of the demo "scenario" are the files of site/js/scenarios/.
SCENARIOS = sorted(f[:-3] for f in os.listdir(os.path.join(ROOT, SITE_DIR, 'js', 'scenarios'))
                   if f.endswith('.js'))
DEMOS = {
    'dmi-frame': {'scenario': ['fs-csm', 'start-up', 'no-mode', 'link-lost', 'failure']},
    'mission': {'preset': ['default', 'features'], 'size': ['normal', 'small']},
    'frames': {'preset': ['default', 'features']},
    'touch-map': {'scenario': ['fs-csm', 'start-up', 'no-mode']},
    'scenario': {'name': SCENARIOS},
}
REQUIRED = {'dmi-frame': ['scenario'], 'scenario': ['name']}


class Refusal(Exception):
    """A construct outside the subset, a dangling link or an unknown demo:
    the file and the line"""

    def __init__(self, where, line, text):
        super().__init__(f'{where}:{line}: {text}')


# ---------------------------------------------------------------------------
# The tree: the files a link may name (git's index, else the file system)
# ---------------------------------------------------------------------------

class Tree:
    def __init__(self, root=ROOT, files=None):
        self.root = root
        if files is None:
            files = self._listed(root)
        self.files = set(files) if files is not None else None
        self.dirs = set()
        if self.files is not None:
            for f in self.files:
                d = os.path.dirname(f)
                while d:
                    self.dirs.add(d)
                    d = os.path.dirname(d)

    @staticmethod
    def _listed(root):
        try:
            out = subprocess.run(['git', '-C', root, 'ls-files', '-z'], capture_output=True,
                                 check=True).stdout.decode()
        except (OSError, subprocess.CalledProcessError):
            return None
        return [f for f in out.split('\0') if f]

    def kind(self, path):
        """'file', 'dir' or None for a path relative to the root"""
        if self.files is None:
            full = os.path.join(self.root, path)
            return 'file' if os.path.isfile(full) else 'dir' if os.path.isdir(full) else None
        if path in self.files:
            return 'file'
        if path == '' or path in self.dirs:
            return 'dir'
        return None


# ---------------------------------------------------------------------------
# Markdown, the subset
# ---------------------------------------------------------------------------

FENCE = re.compile(r'^```([A-Za-z0-9_+-]*)\s*$')
DEMO = re.compile(r'^<!--\s*demo:\s*(\S+)((?:\s+[a-z-]+=\S+)*)\s*-->\s*$')
HEADING = re.compile(r'^(#{1,6})\s+(.+?)\s*#*\s*$')
RULE = re.compile(r'^\s*([-*_=])(\s*\1){2,}\s*$')
ITEM = re.compile(r'^( *)([-*+]|\d{1,3}[.)])\s+(.*)$')
TABLE_SEP = re.compile(r'^\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)*\|?\s*$')
REFDEF = re.compile(r'^\s*\[[^\]]+\]:\s')


def slugify(text):
    """GitHub's anchor of a heading: lower case, punctuation dropped,
    spaces to hyphens"""
    s = re.sub(r'<[^>]+>', '', text).strip().lower()
    s = re.sub(r'[^\w\- ]', '', s)
    return s.replace(' ', '-')


def plain(text):
    """A heading's text without its inline marks, for the anchor and the
    table of contents"""
    text = re.sub(r'`([^`]*)`', r'\1', text)
    text = re.sub(r'!?\[([^\]]*)\]\([^)]*\)', r'\1', text)
    return re.sub(r'(\*\*|\*|(?<!\w)_|_(?!\w))', '', text)


class Page:
    """One Markdown file converted: its title, its headings (level, text,
    anchor), its HTML, the images it names and the links it makes (for the
    check of the anchors of other chapters, made after all are read)"""

    def __init__(self, path):
        self.path = path
        self.title = None
        self.headings = []
        self.html = ''
        self.images = []
        self.links = []    # (line, chapter path, anchor)
        self.demos = []


class Converter:
    """The converter of one chapter. resolve(path, line, url) gives the href
    of a link or refuses it."""

    def __init__(self, path, text, resolve, image):
        self.path = path
        self.lines = text.split('\n')
        self.resolve = resolve
        self.image = image
        self.page = Page(path)
        self.slugs = {}

    def refuse(self, n, text):
        raise Refusal(self.path, n, text)

    # -- inline ------------------------------------------------------------

    def inline(self, text, n):
        if text.rstrip().endswith('\\'):
            self.refuse(n, 'a hard line break (trailing backslash) is outside the subset')
        codes = []

        def keep(s):
            codes.append(s)
            return f'\x00{len(codes) - 1}\x00'

        def code(m):
            return keep('<code>' + html.escape(m.group(2).strip(' ') or m.group(2), quote=False)
                        + '</code>')

        text = re.sub(r'(`+)(.+?)\1', code, text)
        if '`' in text:
            self.refuse(n, 'an unclosed inline code span')
        if re.search(r'<[A-Za-z/!]', text):
            self.refuse(n, 'inline HTML or an autolink <...> is outside the subset')
        if re.search(r'\]\[|\[\^', text):
            self.refuse(n, 'a reference link or footnote is outside the subset')
        if '~~' in text:
            self.refuse(n, 'strikethrough is outside the subset')
        if re.search(r'\]\([^)\s]*\(', text):
            self.refuse(n, 'a parenthesis in a link or image target is outside the subset '
                           '(write it as %28 and %29)')

        def img(m):
            target, src = self.image(self.path, n, m.group(2))
            self.page.images.append((target, src))
            return keep(f'<img src="{html.escape(src)}" alt="{html.escape(m.group(1))}">')

        text = re.sub(r'!\[([^\]]*)\]\(([^)\s]+)\)', img, text)

        def link(m):
            href = self.resolve(self, n, m.group(2))
            inner = self.marks(html.escape(m.group(1), quote=False), n)
            return keep(f'<a href="{html.escape(href)}">{self.restore(inner, codes)}</a>')

        text = re.sub(r'\[((?:[^\]`]|\x00\d+\x00)+)\]\(([^)\s]+)\)', link, text)
        if re.search(r'\]\(|\bhttps?://', text):
            self.refuse(n, 'a bare URL or a broken link: write [text](url)')
        text = self.marks(html.escape(text, quote=False), n)
        return self.restore(text, codes)

    @staticmethod
    def restore(text, codes):
        while '\x00' in text:
            text = re.sub(r'\x00(\d+)\x00', lambda m: codes[int(m.group(1))], text)
        return text

    def marks(self, text, n):
        text = re.sub(r'\*\*(\S(?:.*?\S)?)\*\*', r'<strong>\1</strong>', text)
        text = re.sub(r'(?<![\w*])\*(\S(?:.*?\S)?)\*(?![\w*])', r'<em>\1</em>', text)
        text = re.sub(r'(?<![\w])_(\S(?:.*?\S)?)_(?![\w])', r'<em>\1</em>', text)
        if re.search(r'(?<![\w\\])\*(?!\s)|(?<!\s)\*(?![\w])', re.sub(r'<[^>]+>', '', text)):
            self.refuse(n, 'an unbalanced * (emphasis is *a*, **a**)')
        return text

    # -- blocks ------------------------------------------------------------

    def heading(self, n, level, text):
        if level > 4:
            self.refuse(n, f'a heading of level {level}: the subset has # to ####')
        if level == 1:
            if self.page.title is not None:
                self.refuse(n, 'a second level 1 heading')
            self.page.title = plain(text)
        slug = slugify(plain(text))
        count = self.slugs.get(slug, 0)
        self.slugs[slug] = count + 1
        if count:
            slug = f'{slug}-{count}'
        self.page.headings.append((level, plain(text), slug))
        body = self.inline(text, n)
        return (f'<h{level} id="{slug}">{body}'
                f' <a class="anchor" href="#{slug}" aria-label="Link to this section">#</a>'
                f'</h{level}>')

    def demo(self, n, m):
        name, args = m.group(1), m.group(2).split()
        if name not in DEMOS:
            self.refuse(n, f'an unknown demo "{name}" (known: {", ".join(sorted(DEMOS))})')
        keys = {}
        for a in args:
            k, v = a.split('=', 1)
            allowed = DEMOS[name].get(k, False)
            if allowed is False:
                self.refuse(n, f'demo {name}: an unknown key "{k}"')
            if allowed is not None and v not in allowed:
                self.refuse(n, f'demo {name}: {k}={v} is not one of {", ".join(allowed)}')
            keys[k] = v
        for k in REQUIRED.get(name, []):
            if k not in keys:
                self.refuse(n, f'demo {name}: the key {k} is required')
        for k, allowed in DEMOS[name].items():
            if k not in keys and allowed:
                keys[k] = allowed[0]
        self.page.demos.append((name, keys))
        return demo_element(name, keys)

    def table(self, n, rows):
        def cells(line):
            s = line.strip()
            if s.startswith('|'):
                s = s[1:]
            if s.endswith('|'):
                s = s[:-1]
            return [c.strip() for c in re.split(r'(?<!\\)\|', s)]
        head, sep, body = cells(rows[0][1]), cells(rows[1][1]), rows[2:]
        if len(sep) != len(head):
            self.refuse(rows[1][0], 'the separator row of a table has another column count')
        align = ['right' if c.endswith(':') and not c.startswith(':') else
                 'center' if c.startswith(':') and c.endswith(':') else '' for c in sep]

        def row(tag, k, vals):
            if len(vals) != len(head):
                self.refuse(k, f'a table row of {len(vals)} cells under {len(head)} headings')
            out = []
            for a, v in zip(align, vals):
                style = f' style="text-align:{a}"' if a else ''
                out.append(f'<{tag}{style}>{self.inline(v.replace(chr(92) + "|", "|"), k)}</{tag}>')
            return '<tr>' + ''.join(out) + '</tr>'
        return ('<div class="table"><table><thead>' + row('th', rows[0][0], head) + '</thead><tbody>'
                + ''.join(row('td', k, cells(v)) for k, v in body) + '</tbody></table></div>')

    def is_block_start(self, line):
        return bool(FENCE.match(line) or HEADING.match(line) or ITEM.match(line)
                    or line.startswith('>') or line.startswith('|') or line.startswith('<'))

    def list_block(self, i):
        """A list from line i, two levels, nested as GitHub nests them: an
        item that begins at or after the text of the item before it (its
        column after the marker and its spaces) is under that one, a third
        level is refused; an ordered list starts at its first number."""
        out = []
        stack = []     # (ordered, the column of the open item's text)
        lines = self.lines
        while i < len(lines):
            line = lines[i]
            n = i + 1
            m = ITEM.match(line)
            if m:
                indent = len(m.group(1))
                ordered = m.group(2)[0].isdigit()
                level = 0
                while level < len(stack) and indent >= stack[level][1]:
                    level += 1
                if level >= 2:
                    self.refuse(n, 'a list of a third level is outside the subset')
                while len(stack) > level + 1:
                    out.append('</li>' + ('</ol>' if stack.pop()[0] else '</ul>'))
                if len(stack) == level + 1 and stack[-1][0] != ordered:
                    out.append('</li>' + ('</ol>' if stack.pop()[0] else '</ul>'))
                if len(stack) == level + 1:
                    out.append('</li><li>')
                    stack[-1] = (ordered, m.start(3))
                else:
                    stack.append((ordered, m.start(3)))
                    first = int(m.group(2)[:-1]) if ordered else 1
                    out.append(('<ol><li>' if first == 1 else f'<ol start="{first}"><li>')
                               if ordered else '<ul><li>')
                text = [m.group(3)]
                i += 1
                while i < len(lines) and lines[i].strip() and not ITEM.match(lines[i]) \
                        and not self.is_block_start(lines[i].lstrip()):
                    text.append(lines[i].strip())
                    i += 1
                if i < len(lines) and lines[i].strip() and not ITEM.match(lines[i]):
                    self.refuse(i + 1, 'a block inside a list item is outside the subset')
                out.append(self.inline(' '.join(text), n))
                continue
            if not line.strip():
                j = i + 1
                if j < len(lines) and ITEM.match(lines[j]):
                    i = j
                    continue
                if j < len(lines) and lines[j].startswith('  ') and lines[j].strip():
                    self.refuse(j + 1, 'a paragraph inside a list item is outside the subset')
            break
        while stack:
            out.append('</li>' + ('</ol>' if stack.pop()[0] else '</ul>'))
        return ''.join(out), i

    def convert(self):
        out = []
        lines = self.lines
        i = 0
        para = []

        def flush():
            if para:
                out.append('<p>' + self.inline(' '.join(t for _, t in para), para[0][0]) + '</p>')
                para.clear()

        while i < len(lines):
            line = lines[i].rstrip()
            n = i + 1
            if not line.strip():
                flush()
                i += 1
                continue
            if line.startswith('```'):
                flush()
                m = FENCE.match(line)
                if not m or not m.group(1):
                    self.refuse(n, 'a fenced code block needs a language name (```ada, ```sh, ```text)')
                body = []
                i += 1
                while i < len(lines) and not lines[i].rstrip() == '```':
                    body.append(lines[i])
                    i += 1
                if i == len(lines):
                    self.refuse(n, 'an unclosed fenced code block')
                out.append(f'<pre><code class="language-{m.group(1)}">'
                           + html.escape('\n'.join(body), quote=False) + '</code></pre>')
                i += 1
                continue
            m = DEMO.match(line)
            if m:
                flush()
                out.append(self.demo(n, m))
                i += 1
                continue
            if line.lstrip().startswith('<'):
                self.refuse(n, 'raw HTML (or a comment other than a demo line) is outside the subset')
            if RULE.match(line):
                self.refuse(n, 'a rule or a setext heading underline is outside the subset')
            if REFDEF.match(line):
                self.refuse(n, 'a link reference definition is outside the subset')
            m = HEADING.match(line)
            if m:
                flush()
                out.append(self.heading(n, len(m.group(1)), m.group(2)))
                i += 1
                continue
            if line.startswith('>'):
                flush()
                paras, cur = [], []
                while i < len(lines) and lines[i].startswith('>'):
                    t = lines[i][1:].strip()
                    if not t:
                        if cur:
                            paras.append(cur)
                        cur = []
                    elif self.is_block_start(t) or RULE.match(t):
                        self.refuse(i + 1, 'a block inside a block quote is outside the subset')
                    else:
                        cur.append((i + 1, t))
                    i += 1
                if cur:
                    paras.append(cur)
                out.append('<blockquote>' + ''.join(
                    '<p>' + self.inline(' '.join(t for _, t in p), p[0][0]) + '</p>' for p in paras)
                    + '</blockquote>')
                continue
            if line.startswith('|'):
                flush()
                if i + 1 >= len(lines) or not TABLE_SEP.match(lines[i + 1]):
                    self.refuse(n, 'a table needs a separator row under its first')
                rows = []
                while i < len(lines) and lines[i].startswith('|'):
                    rows.append((i + 1, lines[i]))
                    i += 1
                out.append(self.table(n, rows))
                continue
            if ITEM.match(line) and not para:
                html_list, i = self.list_block(i)
                out.append(html_list)
                continue
            if line.startswith('    ') and not para:
                self.refuse(n, 'an indented code block is outside the subset (use a fence)')
            if para and (ITEM.match(line) or line.startswith('>')):
                flush()
                continue
            para.append((n, line.strip()))
            i += 1
        flush()
        if self.page.title is None:
            self.refuse(1, 'a chapter begins with a level 1 heading')
        self.page.html = '\n'.join(out)
        return self.page


def demo_element(name, keys):
    """The element a demo line becomes: demo.js brings it to life; without
    it (no script, no WebAssembly) its note stays and says so"""
    data = ''.join(f' data-{k}="{html.escape(v)}"' for k, v in sorted(keys.items()))
    return (f'<figure class="demo" data-demo="{name}"{data}>'
            f'<p class="demo-note">A live demo ({html.escape(name)}) runs here: the DMI and the'
            f' on-board compiled to WebAssembly. It needs JavaScript and WebAssembly.</p></figure>')


# ---------------------------------------------------------------------------
# A part of the documentation: the chapters of its index.md
# ---------------------------------------------------------------------------

class Docs:
    def __init__(self, tree, root=ROOT, part=PARTS[0]):
        self.tree = tree
        self.root = root
        self.dir, self.out, self.name = part
        self.others = []       # the other parts, whose chapters a link may name
        index = os.path.join(root, self.dir, 'index.md')
        with open(index, encoding='utf-8') as f:
            self.index_text = f.read()
        self.chapters = []     # (file name, title) linked from the index, in order
        self.planned = []      # titles of the chapters not written yet
        # the list under the heading "Chapters" (without one, every list)
        listed = re.split(r'^## Chapters\s*$', self.index_text, maxsplit=1, flags=re.M)[-1]
        for line in listed.split('\n'):
            m = ITEM.match(line)
            if not m or len(m.group(1)) >= 2:
                continue
            link = re.match(r'\[([^\]]+)\]\(([A-Za-z0-9_-]+\.md)\)', m.group(3))
            if link:
                self.chapters.append((link.group(2), link.group(1)))
            else:
                self.planned.append(re.split(r'\s+[-:]\s+', m.group(3))[0])
        self.pages = {}

    def chapter_files(self):
        return ['index.md'] + [c for c, _ in self.chapters]

    def resolve(self, conv, n, url):
        if re.match(r'^[a-z]+:', url):
            if not url.startswith(('https:', 'http:', 'mailto:')):
                conv.refuse(n, f'a link of scheme {url.split(":")[0]}')
            return url
        path, _, anchor = url.partition('#')
        if not path:
            conv.page.links.append((n, conv.path, anchor))
            return '#' + anchor
        target = os.path.normpath(os.path.join(os.path.dirname(conv.path), path))
        if target.startswith('..'):
            conv.refuse(n, f'a link out of the repository: {url}')
        for part in [self] + self.others:
            rel = os.path.relpath(target, part.dir)
            if os.path.dirname(rel) == '' and rel in part.chapter_files():
                conv.page.links.append((n, target, anchor))
                return ('' if part is self else f'../{part.out}/') + rel[:-3] + '.html' \
                    + ('#' + anchor if anchor else '')
        kind = self.tree.kind(target)
        if kind is None:
            conv.refuse(n, f'a link to {url}: no such file or directory in the tree ({target})')
        for part in [self] + self.others:
            if target.endswith('.md') and target.startswith(part.dir + '/') and kind == 'file':
                conv.refuse(n, f'a link to {url}: a chapter not listed in {part.dir}/index.md')
        return f'{GITHUB}/{"blob" if kind == "file" else "tree"}/{BRANCH}/{target}' \
               + ('#' + anchor if anchor else '')

    def image(self, path, n, url):
        if re.match(r'^[a-z]+:', url):
            raise Refusal(path, n, 'an image from another origin: images come from the tree')
        target = os.path.normpath(os.path.join(os.path.dirname(path), url))
        if self.tree.kind(target) != 'file':
            raise Refusal(path, n, f'an image {url}: no such file in the tree')
        return target, 'media/' + target.replace('/', '_')

    def convert_all(self):
        for name in self.chapter_files():
            path = f'{self.dir}/{name}'
            full = os.path.join(self.root, path)
            if not os.path.isfile(full):
                raise Refusal(f'{self.dir}/index.md', 1, f'the chapter {name} does not exist')
            with open(full, encoding='utf-8') as f:
                text = f.read()
            self.pages[path] = Converter(path, text, self.resolve, self.image).convert()
        if not self.others:
            check_anchors(self.pages)
        return self.pages

    def nav(self, current):
        items = []
        for name, title in [('index.md', 'Contents')] + self.chapters:
            href = name[:-3] + '.html'
            cur = ' aria-current="page"' if name == current else ''
            items.append(f'<li><a href="{href}"{cur}>{html.escape(title)}</a></li>')
        for title in self.planned:
            items.append(f'<li class="planned">{html.escape(plain(title))}</li>')
        return '<ol>' + ''.join(items) + '</ol>'


def check_anchors(pages):
    for page in pages.values():
        for n, target, anchor in page.links:
            if anchor and anchor not in {s for _, _, s in pages[target].headings}:
                raise Refusal(page.path, n, f'no heading of anchor #{anchor} in {target}')


def all_parts(tree, root=ROOT):
    """Every part converted, the links between them checked too"""
    parts = [Docs(tree, root, part) for part in PARTS]
    for part in parts:
        part.others = [p for p in parts if p is not part]
    pages = {}
    for part in parts:
        pages.update(part.convert_all())
    check_anchors(pages)
    return parts


def toc(page):
    entries = [(lvl, text, slug) for lvl, text, slug in page.headings if lvl in (2, 3)]
    if len(entries) < 2:
        return ''
    out = ['<nav class="toc" aria-label="On this page"><h2>On this page</h2><ul>']
    for lvl, text, slug in entries:
        cls = ' class="sub"' if lvl == 3 else ''
        out.append(f'<li{cls}><a href="#{slug}">{html.escape(text)}</a></li>')
    out.append('</ul></nav>')
    return ''.join(out)


# ---------------------------------------------------------------------------
# The landing page's numbers, read from the tree at build time
# ---------------------------------------------------------------------------

def commit_date(path, root=ROOT):
    try:
        out = subprocess.run(['git', '-C', root, 'log', '-1', '--format=%cs %h', '--', path],
                             capture_output=True, check=True, text=True).stdout.split()
    except (OSError, subprocess.CalledProcessError):
        out = []
    return (out[0], out[1]) if len(out) == 2 else ('(no commit)', '')


def status(root=ROOT):
    """(label, value, source path, date, commit) of each number"""
    rows = []
    matrix = 'doc/TRACE-SUBSET-026.csv'
    out = subprocess.run([sys.executable, os.path.join(root, 'doc/SRS/tools/trace_subset026.py'),
                          '--summary'], capture_output=True, text=True, cwd=root).stdout
    total = re.search(r'^(\d+) on-board clauses', out, re.M)
    per = re.search(r'^per status:\s*(.+)$', out, re.M)
    if not total or not per:
        raise SystemExit('site_docs.py: trace_subset026.py --summary gave no counts')
    states = dict((k.strip(), int(v)) for k, v in (p.split(':') for p in per.group(1).split(',')))
    date, commit = commit_date(matrix, root)
    rows.append(('SUBSET-026 on-board clauses in the coverage matrix', total.group(1), matrix, date, commit))
    for state in ('done', 'deferred', 'n/a', 'partial', 'todo'):
        if state in states:
            rows.append((f'&nbsp;&nbsp;of them {state}', str(states[state]), matrix, date, commit))
    baseline = 'test/s076/baseline.csv'
    counts = {'passed': 0, 'failed': 0, 'blocked': 0}
    corrected = 0
    with open(os.path.join(root, baseline), encoding='utf-8') as f:
        for line in f:
            p = line.rstrip('\n').split(',')
            if len(p) >= 4 and p[0].startswith('Subset-076-') and p[1] in counts:
                counts[p[1]] += 1
                if p[1] == 'passed' and p[3] != '-':
                    corrected += 1
    date, commit = commit_date(baseline, root)
    rows.append(('SUBSET-076 test sequences replayed against the on-board', str(sum(counts.values())),
                 baseline, date, commit))
    rows.append(('&nbsp;&nbsp;passed', f'{counts["passed"]} ({corrected} with a correction)',
                 baseline, date, commit))
    rows.append(('&nbsp;&nbsp;failed at a step', str(counts['failed']), baseline, date, commit))
    rows.append(('&nbsp;&nbsp;blocked at a step (a reason the runner names, the steps after it not run)',
                 str(counts['blocked']),
                 baseline, date, commit))
    dmi = sorted(f for f in os.listdir(os.path.join(root, 'test/golden')) if f.endswith('.sha256'))
    evc = sorted(f for f in os.listdir(os.path.join(root, 'test/golden/evc')) if f.endswith('.sha256'))
    date, commit = commit_date('test/golden', root)
    rows.append(('golden frames of the DMI (pictures compared bit for bit)', str(len(dmi)),
                 'test/golden', date, commit))
    rows.append(('golden runs of the on-board (its outputs compared byte for byte)', str(len(evc)),
                 'test/golden/evc', date, commit))
    return rows


def status_html(root=ROOT):
    out = ['<div class="table"><table class="status"><tbody>']
    for label, value, path, date, commit in status(root):
        kind = 'tree' if os.path.isdir(os.path.join(root, path)) else 'blob'
        src = f'{GITHUB}/{kind}/{BRANCH}/{path}'
        out.append(f'<tr><th scope="row">{label}</th><td>{html.escape(value)}</td>'
                   f'<td><a href="{src}">{html.escape(os.path.basename(path))}</a>, '
                   f'<time>{html.escape(date)}</time></td></tr>')
    out.append('</tbody></table></div>')
    return ''.join(out)


# ---------------------------------------------------------------------------
# The generated tables: the protocol, the display, the demos
# ---------------------------------------------------------------------------

def ada_comment_blocks(text):
    """(line index, declaration, the comment lines after it)"""
    lines = text.split('\n')
    for i, line in enumerate(lines):
        j = i + 1
        block = []
        while j < len(lines) and lines[j].strip().startswith('--'):
            block.append(lines[j].strip()[2:].strip())
            j += 1
        yield i, line, block


def protocol_table(root=ROOT):
    with open(os.path.join(root, 'common/dmi_protocol.ads'), encoding='utf-8') as f:
        text = f.read()
    messages = []
    direction = ''
    lengths = dict((m.group(1).lower(), int(m.group(2))) for m in
                   re.finditer(r'^\s*(\w+)_Length\s*:\s*constant\s*:=\s*(\d+)\s*;', text, re.M))
    for _, line, block in ada_comment_blocks(text):
        d = re.match(r'^\s*--\s+([A-Za-z ]+->[A-Za-z ]+?)\s*(?:[:(].*)?$', line)
        if d:
            direction = d.group(1).strip()
            continue
        m = re.match(r'^\s*MSG_([A-Z0-9_]+)\s*:\s*constant\s+Msg_Type_T\s*:=\s*16#([0-9A-Fa-f]+)#\s*;', line)
        if not m:
            continue
        body = ' '.join(block)
        # the fixed part: up to a repeated part ("per entry:") or the
        # variants of a kind ("then:"), and no further than the length
        body = re.split(r'\bper [A-Za-z]+:|\bthen:', body)[0]
        found = re.findall(r'\b([a-z][a-z0-9_]*)\s+([ui](?:8|16|32))\b', body)
        name = m.group(1)
        fields, size = [], 0
        for field, kind in found:
            size += int(kind[1:]) // 8
            if lengths.get(name.lower()) is not None and size > lengths[name.lower()]:
                break
            fields.append((field, kind))
        messages.append({'code': int(m.group(2), 16), 'name': 'MSG_' + name, 'direction': direction,
                         'length': lengths.get(name.lower()), 'fields': fields})
    out = ['// Generated by test/tools/site_docs.py --tables from common/dmi_protocol.ads:',
           '// do not edit (site_docs.py --check fails until it is generated again).',
           '// Each message: its code, its name, the direction of the section that',
           '// declares it, its fixed payload length when the specification gives one,',
           '// and the fields its comment names (name, type) up to the first',
           '// repeated part ("per entry"): the frames demo decodes these, the rest',
           '// of a payload is shown as bytes.',
           'export const MESSAGES = {']
    for msg in messages:
        fields = ', '.join(f"['{n}', '{t}']" for n, t in msg['fields'])
        length = 'null' if msg['length'] is None else str(msg['length'])
        out.append(f"  0x{msg['code']:02X}: {{ name: '{msg['name']}', direction: '{msg['direction']}', "
                   f"length: {length}, fields: [{fields}] }},")
    out.append('};')
    return '\n'.join(out) + '\n'


def arith(expr):
    """An integer expression of the Ada sources: digits, + - * and
    parentheses only"""
    if not re.fullmatch(r'[\d\s+\-*()]+', expr):
        raise SystemExit(f'site_docs.py: an expression it cannot read: {expr}')
    return int(eval(expr, {'__builtins__': {}}, {}))    # nosec: digits and operators only


def strip_ada_comments(text):
    return re.sub(r'--[^\n]*', '', text)


def display_table(root=ROOT):
    with open(os.path.join(root, 'dmi/general_parameters.ads'), encoding='utf-8') as f:
        gp = strip_ada_comments(f.read())
    colors = re.search(r'type\s+Color\s+is\s*\(([^)]*)\)', gp).group(1)
    names = [c.strip() for c in colors.split(',')]
    rgb_block = re.search(r'RGB_Colors\s*:\s*constant\s+RGB_Colors_T\s*:=(.*?);', gp, re.S).group(1)
    rgb = dict((m.group(1), (int(m.group(2)), int(m.group(3)), int(m.group(4)))) for m in
               re.finditer(r'(\w+)\s*=>\s*\((\d+),\s*(\d+),\s*(\d+)\)', rgb_block))
    res = re.search(r'Display_Resolution\s*:\s*constant[^;]*Width\s*=>\s*(\d+)[^;]*Height\s*=>\s*(\d+)', gp, re.S)
    background = re.search(r'Background_Color\s*:\s*constant\s+Color\s*:=\s*(\w+)', gp).group(1)
    area = r'(\w+)\s*=>\s*\(\(\s*([^,()]+(?:\([^)]*\)[^,()]*)*),\s*([^()]+?)\s*\),\s*([^,]+?),\s*([^,)]+?)\s*\)'
    with open(os.path.join(root, 'dmi/display.ads'), encoding='utf-8') as f:
        ads = strip_ada_comments(f.read())
    main_block = re.search(r'Main_Layout\s*:\s*constant\s+Layout_T[^:]*:=(.*?);', ads, re.S).group(1)
    main = {}
    for m in re.finditer(area, main_block):
        main[m.group(1)] = [arith(m.group(k)) for k in range(2, 6)]
    with open(os.path.join(root, 'dmi/display.adb'), encoding='utf-8') as f:
        adb = strip_ada_comments(f.read())
    rel_block = re.search(r'Relative_Layout\s*:\s*constant\s+Layout_T[^:]*:=(.*?);', adb, re.S).group(1)
    subs = []
    for m in re.finditer(area, rel_block):
        x, y, w, h = [arith(m.group(k)) for k in range(2, 6)]
        parent = main[m.group(1)[0]]
        subs.append((m.group(1), parent[0] + x, parent[1] + y, w, h))
    out = ['// Generated by test/tools/site_docs.py --tables from dmi/general_parameters.ads,',
           '// dmi/display.ads and dmi/display.adb: do not edit (site_docs.py --check',
           '// fails until it is generated again). The DMI\'s colours by their index in',
           '// its frame buffer (General_Parameters.Color), its resolution, its areas',
           '// (Display.Main_Layout) and their sub-areas (Display.Relative_Layout put',
           '// at their area\'s place): x, y, width, height in pixels.',
           f"export const WIDTH = {int(res.group(1))};",
           f"export const HEIGHT = {int(res.group(2))};",
           f"export const BACKGROUND = {names.index(background)};",
           'export const PALETTE = ['
           + ', '.join(f"['{n}', {rgb[n][0]}, {rgb[n][1]}, {rgb[n][2]}]" for n in names) + '];',
           'export const AREAS = {']
    for k, v in main.items():
        out.append(f"  {k}: [{v[0]}, {v[1]}, {v[2]}, {v[3]}],")
    out.append('};')
    out.append('export const SUB_AREAS = {')
    for k, x, y, w, h in subs:
        out.append(f"  {k}: [{x}, {y}, {w}, {h}],")
    out.append('};')
    return '\n'.join(out) + '\n'


def windows_table(root=ROOT):
    """The windows of the DMI and the places of their buttons, from the
    formulas of dmi/dmi_windows.adb and dmi/dmi_data_entry.adb: each formula
    is read by its own shape, so that a formula written another way stops
    the generator instead of giving a wrong place"""
    def source(path):
        with open(os.path.join(root, path), encoding='utf-8') as f:
            return re.sub(r'\s+', ' ', strip_ada_comments(f.read()))

    def numbers(text, what, pattern):
        shape = r'(\d+)'.join(re.escape(part) for part in pattern.split('N#'))
        m = re.search(shape, text)
        if not m:
            raise SystemExit(f'site_docs.py: {what} is not written as the generator reads it')
        return [int(v) for v in m.groups()]

    ads, win = source('dmi/dmi_windows.ads'), source('dmi/dmi_windows.adb')
    entry, entry_ads = source('dmi/dmi_data_entry.adb'), source('dmi/dmi_data_entry.ads')
    display = display_table(root)
    x0, y0 = [int(v) for v in re.search(r'^  D: \[(\d+), (\d+),', display, re.M).groups()]
    gy = int(re.search(r'^  Z: \[\d+, \d+, \d+, (\d+)\]', display, re.M).group(1))
    for text, what, origin in ((win, 'Origin of dmi_windows.adb', ' Origin'),
                               (entry, 'Column_Origin of dmi_data_entry.adb', 'Column_Origin')):
        numbers(text, what, f'{origin} : constant Position_T := Get_Area (D).Position;')
    numbers(entry, 'Grid_Origin', 'Grid_Origin : constant Position_T := (0, Get_Area (Z).Height);')
    width, = numbers(entry, 'Column_Width', 'Column_Width : constant := N#;')
    grid_w, grid_h = numbers(entry, 'the grid', 'Grid_Width : constant := N#; Grid_Height : constant := N#;')
    fields, = numbers(entry_ads, 'Max_Fields', 'Max_Fields : constant := N#;')
    names = [n.strip()[2:] for n in
             re.search(r'type Window_ID_T is \(([^)]*)\)', ads).group(1).split(',')]

    buttons = {}
    cols, dx, top, rows, dy, w, h = numbers(
        win, 'Menu_Button_Area',
        '((Origin + (((Index - 1) mod N#) * N#, N# + ((Index - 1) / N#) * N#), N#, N#))')
    for i in range(12):
        buttons[f'menu {i + 1}'] = (x0 + i % cols * dx, y0 + top + i // rows * dy, w, h)
    x, y, w, h = numbers(win, 'Close_Button_Area',
                         'Close_Button_Area return Display.Area_T is ((Origin + (N#, N#), N#, N#))')
    buttons['close'] = (x0 + x, y0 + y, w, h)
    cols, dx, top, rows, dy, w, h = numbers(
        entry, 'Key_Area',
        '((Column_Origin + (((Index - 1) mod N#) * N#, N# + ((Index - 1) / N#) * N#), N#, N#))')
    for i in range(12):
        buttons[f'key {i + 1}'] = (x0 + i % cols * dx, y0 + top + i // rows * dy, w, h)
    half, step, validation = numbers(
        entry, 'Field_Top',
        'when Half_Grid => N#, when Total_Grid => (Index - 1) * N#, when Validation => N#)')
    dx, w, h, h1 = numbers(
        entry, 'Data_Area',
        '(if Has_Label_Area then (Column_Origin + (N#, Field_Top (Index)), N#, N#) '
        'else (Column_Origin + (0, Field_Top (Index)), Column_Width, N#))')
    buttons['field'] = (x0, y0 + half, width, h1)
    for i in range(fields):
        buttons[f'field {i + 1}'] = (x0 + dx, y0 + i * step, w, h)
    buttons['validation field'] = (x0, y0 + validation, width, h1)
    y, = numbers(entry, 'Question_Area', 'Question_Area : constant Area_T := (Grid_Origin + (0, N#),')
    w, h = numbers(entry, "the sensitive area of 'Yes'", 'return (Question_Area.Position, N#, N#);')
    buttons['entry complete'] = (0, gy + y, w, h)
    prev, nxt, y, w, h = numbers(
        entry, 'Nav_Area',
        '((Column_Origin + ((if Index = Prev_Button then N# else N#), N#), N#, N#))')
    buttons['previous'] = (x0 + prev, y0 + y, w, h)
    buttons['next'] = (x0 + nxt, y0 + y, w, h)
    buttons['window'] = (x0, y0, width, grid_h)
    buttons['whole window'] = (0, gy, grid_w, grid_h)

    menus = {}
    body = re.search(r'function Static_Menu_Def (.*?) end Static_Menu_Def;', win).group(1)
    for m in re.finditer(r'when W_(\w+) => return \((.*?)(?=when W_|when others)', body):
        items = {}
        for part in re.split(r'(?=\b\d+ => )', m.group(2)):
            k = re.match(r'(\d+) => ', part)
            label = re.findall(r'\b(?:B \(TX\.|Symbol_Button \()(\w+)', part)
            if k and label:
                items[label[-1]] = int(k.group(1))
        menus[m.group(1)] = items
    if menus.get('Main', {}).get('Start') != 1:
        raise SystemExit('site_docs.py: the menus of Static_Menu_Def are not written as the generator reads them')

    codes = source('dmi/supplementary_driving_info.ads')
    modes = [m.strip()[2:] for m in
             re.search(r'type Mode_T is \(([^)]*)\)', codes).group(1).split(',')]
    levels = [v.strip() for v in
              re.search(r'type Level_T is \(([^)]*)\)', codes).group(1).split(',')]

    out = ['// Generated by test/tools/site_docs.py --tables from dmi/dmi_windows.ads,',
           '// dmi/dmi_windows.adb, dmi/dmi_data_entry.ads, dmi/dmi_data_entry.adb and',
           '// dmi/supplementary_driving_info.ads (the modes and the levels by their codes',
           '// in MSG_MODE_LEVEL): do not edit (site_docs.py --check fails until it is',
           '// generated again). The',
           '// windows in the order of DMI_Windows.Window_ID_T (dmi_window_top gives the',
           '// position), the places of the buttons of a menu (menu n), of a keyboard',
           '// (key n) and of the input fields: "field" the one of a half grid window,',
           '// "field n" those of a total grid window, "validation field" that of a',
           '// validation window; x, y, width, height in pixels. MENUS: the button of',
           '// each label of a menu window (DMI_Texts).',
           'export const MODES = [' + ', '.join(repr(n) for n in modes) + '];',
           'export const LEVELS = [' + ', '.join(repr(n) for n in levels) + '];',
           'export const WINDOWS = [' + ', '.join(repr(n) for n in names) + '];',
           'export const BUTTONS = {']
    out += [f"  '{k}': [{v[0]}, {v[1]}, {v[2]}, {v[3]}]," for k, v in buttons.items()]
    out += ['};', 'export const MENUS = {']
    for name, items in menus.items():
        out.append(f"  {name}: {{ " + ', '.join(f'{k}: {v}' for k, v in items.items()) + ' },')
    out.append('};')
    return '\n'.join(out) + '\n'


def demos_table():
    out = ['// Generated by test/tools/site_docs.py --tables from its table DEMOS: do',
           '// not edit. The demos a chapter may name, with the values of their keys',
           '// (the first the default).',
           'export const DEMOS = {']
    for name, keys in DEMOS.items():
        ks = ', '.join(f"'{k}': [{', '.join(repr(v) for v in vals)}]" for k, vals in keys.items())
        out.append(f"  '{name}': {{ {ks} }},")
    out.append('};')
    return '\n'.join(out) + '\n'


def tables(root=ROOT):
    return {'protocol.js': protocol_table(root), 'display.js': display_table(root),
            'windows.js': windows_table(root), 'demos.js': demos_table()}


# ---------------------------------------------------------------------------
# The site
# ---------------------------------------------------------------------------

STATIC = ['style.css', 'js']


def fill(template, values):
    def sub(m):
        if m.group(1) not in values:
            raise SystemExit(f'site_docs.py: a template names {{{{{m.group(1)}}}}}, which is not known')
        return values[m.group(1)]
    return re.sub(r'\{\{(\w+)\}\}', sub, template)


def demo_lines(text, where):
    """The demo lines of a page template, replaced as in a chapter"""
    out = []
    for n, line in enumerate(text.split('\n'), 1):
        m = DEMO.match(line.strip())
        if m:
            conv = Converter(where, '', None, None)
            line = conv.demo(n, m)
        out.append(line)
    return '\n'.join(out)


def build(out, root=ROOT):
    tree = Tree(root)
    parts = all_parts(tree, root)
    check_tables(root)
    with open(os.path.join(root, SITE_DIR, 'page.html'), encoding='utf-8') as f:
        page_template = f.read()
    with open(os.path.join(root, SITE_DIR, 'index.html'), encoding='utf-8') as f:
        landing = f.read()
    date, commit = commit_date('.', root)
    common = {'github': GITHUB, 'commit': commit, 'date': date,
              'source': f'{GITHUB}/tree/{BRANCH}'}
    os.makedirs(out, exist_ok=True)
    for name in STATIC:
        src = os.path.join(root, SITE_DIR, name)
        dst = os.path.join(out, name)
        if os.path.isdir(src):
            shutil.copytree(src, dst, dirs_exist_ok=True)
        else:
            shutil.copy(src, dst)
    values = dict(common, root='', status=status_html(root))
    with open(os.path.join(out, 'index.html'), 'w', encoding='utf-8') as f:
        f.write(demo_lines(fill(landing, values), f'{SITE_DIR}/index.html'))
    for part in parts:
        os.makedirs(os.path.join(out, part.out, 'media'), exist_ok=True)
        for path, page in part.pages.items():
            name = os.path.basename(path)[:-3]
            values = dict(common, root='../', title=html.escape(page.title), content=page.html,
                          part=html.escape(part.name), nav=part.nav(os.path.basename(path)),
                          toc=toc(page), edit=f'{GITHUB}/blob/{BRANCH}/{path}')
            with open(os.path.join(out, part.out, name + '.html'), 'w', encoding='utf-8') as f:
                f.write(fill(page_template, values))
            for target, img in page.images:
                shutil.copy(os.path.join(root, target), os.path.join(out, part.out, img))
    print('site_docs.py: ' + ', '.join(f'{len(p.pages)} pages of {p.dir}' for p in parts)
          + f', the landing page, into {out}')


def check_tables(root=ROOT):
    bad = []
    for name, text in tables(root).items():
        path = os.path.join(root, GENERATED, name)
        try:
            with open(path, encoding='utf-8') as f:
                if f.read() == text:
                    continue
        except OSError:
            pass
        bad.append(f'{GENERATED}/{name}')
    if bad:
        raise SystemExit('site_docs.py: generated tables not those of the sources: '
                         + ', '.join(bad) + ' (run test/tools/site_docs.py --tables)')


def write_tables(root=ROOT):
    os.makedirs(os.path.join(root, GENERATED), exist_ok=True)
    for name, text in tables(root).items():
        with open(os.path.join(root, GENERATED, name), 'w', encoding='utf-8') as f:
            f.write(text)
        print(f'site_docs.py: wrote {GENERATED}/{name}')


# ---------------------------------------------------------------------------
# The assembled site: every page well formed, every relative link resolved
# ---------------------------------------------------------------------------

VOID = {'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'source',
        'track', 'wbr'}


class _Lint(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.stack, self.errors, self.refs, self.ids = [], [], [], set()

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if 'id' in a:
            self.ids.add(a['id'])
        for k in ('href', 'src'):
            if a.get(k):
                self.refs.append((self.getpos()[0], a[k]))
        if tag not in VOID:
            self.stack.append((tag, self.getpos()[0]))

    def handle_startendtag(self, tag, attrs):
        if tag not in VOID:
            self.errors.append(f'{self.getpos()[0]}: <{tag}/> is not a void element')
        self.handle_starttag(tag, attrs)
        if tag not in VOID:
            self.stack.pop()

    def handle_endtag(self, tag):
        if not self.stack or self.stack[-1][0] != tag:
            open_tag = self.stack[-1] if self.stack else None
            self.errors.append(f'{self.getpos()[0]}: </{tag}> closes {open_tag}')
        else:
            self.stack.pop()


def lint(out):
    """The problems of an assembled site: a page not well formed, a
    relative link or source whose file does not exist, an anchor not on
    its page"""
    problems, pages = [], {}
    for d, _, files in os.walk(out):
        for f in files:
            if f.endswith('.html'):
                path = os.path.join(d, f)
                p = _Lint()
                with open(path, encoding='utf-8') as fh:
                    p.feed(fh.read())
                p.close()
                pages[os.path.normpath(path)] = p
                rel = os.path.relpath(path, out)
                problems += [f'{rel}:{e}' for e in p.errors]
                problems += [f'{rel}: <{t}> of line {n} not closed' for t, n in p.stack]
    links = 0
    for path, p in pages.items():
        rel = os.path.relpath(path, out)
        for n, ref in p.refs:
            if re.match(r'^[a-z]+:', ref) or ref.startswith('//'):
                continue
            links += 1
            target, _, anchor = ref.partition('#')
            full = os.path.normpath(os.path.join(os.path.dirname(path), target)) if target else path
            if os.path.isdir(full):
                full = os.path.join(full, 'index.html')
            if not os.path.isfile(full):
                problems.append(f'{rel}:{n}: {ref}: no such file in the site')
            elif anchor and full in pages and anchor not in pages[full].ids:
                problems.append(f'{rel}:{n}: {ref}: no such anchor')
    return problems, len(pages), links


# ---------------------------------------------------------------------------
# The self-test: every construct of the subset, and refusals
# ---------------------------------------------------------------------------

FIXTURE = '''# Title with `code`

A paragraph with *emphasis*, _emphasis_, **strong**, `inline <code>` and
a [chapter](other.md#a-section), a [file](../../dmi/display.ads), a
[directory](../../dmi/), an [anchor](#second-level) and [a site](https://example.org/x).
An identifier EVC_Core.Modes keeps its underscores.

## Second level

### Third level

#### Fourth level

- one
- two with `code`
  - nested
  - nested two
- three
  continued

1. first
2. second

| Column | Right |
|--------|------:|
| a      | `b\\|c` |

> A quote
> on two lines.
>
> Its second paragraph.

```ada
X : Integer := 1 < 2;
```

![a picture](../../doc/images/bench.png)

<!-- demo: dmi-frame scenario=fs-csm -->
'''

OTHER = '''# Other

## A section
'''

REFUSED = [
    ('<div>raw</div>\n', 'raw HTML'),
    ('A <b>bold</b> word.\n', 'inline HTML'),
    ('---\n', 'a rule'),
    ('Title\n=====\n', 'a rule or a setext'),
    ('```\nno language\n```\n', 'language name'),
    ('    indented code\n', 'indented code'),
    ('- a\n  - b\n      - c\n', 'third level'),
    ('[x][ref]\n', 'reference link'),
    ('[x]: https://example.org\n', 'reference definition'),
    ('See https://example.org here.\n', 'bare URL'),
    ('##### Five\n', 'level 5'),
    ('[gone](../../no/such/file.ads)\n', 'no such file'),
    ('[gone](other.md#no-such)\n', 'no heading of anchor'),
    ('<!-- demo: no-such-demo -->\n', 'unknown demo'),
    ('<!-- demo: dmi-frame -->\n', 'is required'),
    ('<!-- demo: mission preset=elsewhere -->\n', 'is not one of'),
    ('<!-- demo: scenario name=no-such-scenario -->\n', 'is not one of'),
    ('<!-- demo: scenario -->\n', 'is required'),
    ('<!-- a comment -->\n', 'raw HTML'),
    ('~~struck~~\n', 'strikethrough'),
    ('| a | b |\n| c | d |\n', 'separator row'),
    ('[x](other(1).md)\n', 'parenthesis in a link'),
    ('[x](https://example.org/a(1).html)\n', 'parenthesis in a link'),
    ('![x](../images/a(1).png)\n', 'parenthesis in a link'),
    ('- a\n  - b\n    - c\n', 'third level'),
    ('1. a\n   - b\n     - c\n', 'third level'),
    ('- a\n    - b\n        - c\n', 'third level'),
]

# Lists as GitHub reads them: an item is under the one before when it
# begins at or after that one's text; an ordered list keeps its first number
LISTS = [
    ('3. three\n4. four\n', '<ol start="3"><li>three</li><li>four</li></ol>'),
    ('0. zero\n', '<ol start="0"><li>zero</li></ol>'),
    ('1. a\n   - b\n', '<ol><li>a<ul><li>b</li></ul></li></ol>'),
    ('- a\n    - b\n- c\n', '<ul><li>a<ul><li>b</li></ul></li><li>c</li></ul>'),
    ('10. a\n    - b\n', '<ol start="10"><li>a<ul><li>b</li></ul></li></ol>'),
]


def selftest():
    files = ['dmi/display.ads', 'doc/images/bench.png', 'doc/dev/index.md', 'doc/dev/fixture.md',
             'doc/dev/other.md']
    tree = Tree('/nonexistent', files)
    failures = 0

    def run(text):
        with tempfile.TemporaryDirectory() as d:
            os.makedirs(os.path.join(d, DOC_DIR))
            with open(os.path.join(d, DOC_DIR, 'index.md'), 'w') as f:
                f.write('# Contents\n\n- [Fixture](fixture.md)\n- [Other](other.md)\n- Planned - later\n')
            with open(os.path.join(d, DOC_DIR, 'fixture.md'), 'w') as f:
                f.write(text)
            with open(os.path.join(d, DOC_DIR, 'other.md'), 'w') as f:
                f.write(OTHER)
            docs = Docs(tree, d)
            return docs, docs.convert_all()['doc/dev/fixture.md']

    docs, page = run(FIXTURE)
    expect = [
        '<h1 id="title-with-code">Title with <code>code</code>',
        '<em>emphasis</em>, <em>emphasis</em>, <strong>strong</strong>, <code>inline &lt;code&gt;</code>',
        '<a href="other.html#a-section">chapter</a>',
        f'<a href="{GITHUB}/blob/{BRANCH}/dmi/display.ads">file</a>',
        f'<a href="{GITHUB}/tree/{BRANCH}/dmi">directory</a>',
        '<a href="#second-level">anchor</a>', '<a href="https://example.org/x">a site</a>',
        'EVC_Core.Modes keeps', '<h2 id="second-level">', '<h3 id="third-level">',
        '<h4 id="fourth-level">',
        '<ul><li>one</li><li>two with <code>code</code><ul><li>nested</li><li>nested two</li></ul>'
        '</li><li>three continued</li></ul>',
        '<ol><li>first</li><li>second</li></ol>',
        '<th>Column</th><th style="text-align:right">Right</th>', '<td style="text-align:right"><code>b|c</code></td>',
        '<blockquote><p>A quote on two lines.</p><p>Its second paragraph.</p></blockquote>',
        '<pre><code class="language-ada">X : Integer := 1 &lt; 2;</code></pre>',
        '<img src="media/doc_images_bench.png" alt="a picture">',
        '<figure class="demo" data-demo="dmi-frame" data-scenario="fs-csm">',
    ]
    for e in expect:
        if e not in page.html:
            failures += 1
            print(f'FAIL: the fixture lacks {e!r}')
    if page.title != 'Title with code' or [s for _, _, s in page.headings][:2] != ['title-with-code', 'second-level']:
        failures += 1
        print(f'FAIL: the title or the anchors: {page.title!r} {page.headings}')
    if docs.chapters != [('fixture.md', 'Fixture'), ('other.md', 'Other')] or docs.planned != ['Planned']:
        failures += 1
        print(f'FAIL: the chapters of the index: {docs.chapters} {docs.planned}')
    for text, why in REFUSED:
        try:
            run('# T\n\n' + text)
        except Refusal as e:
            if why not in str(e) or 'doc/dev/fixture.md:3' not in str(e) and 'doc/dev/fixture.md:4' not in str(e) \
                    and 'doc/dev/fixture.md:5' not in str(e):
                failures += 1
                print(f'FAIL: {text!r} refused for another reason: {e}')
        else:
            failures += 1
            print(f'FAIL: {text!r} passed, expected a refusal ({why})')
    for text, want in LISTS:
        try:
            got = run('# T\n\n' + text)[1].html
        except Refusal as e:
            got = str(e)
        if want not in got:
            failures += 1
            print(f'FAIL: {text!r} gives {got!r}, expected {want!r}')
    checks = len(expect) + 2 + len(REFUSED) + len(LISTS)
    print(f'site_docs.py --selftest: {checks - failures} of {checks} checks passed')
    return failures == 0


def main(argv):
    if not argv or argv[0] in ('-h', '--help'):
        print(__doc__)
        return 0 if argv else 2
    try:
        if argv[0] == '--selftest':
            return 0 if selftest() else 1
        if argv[0] == '--tables':
            write_tables()
            return 0
        if argv[0] == '--lint' and len(argv) == 2:
            problems, pages, links = lint(argv[1])
            for p in problems:
                print(f'site_docs.py --lint: {p}')
            print(f'site_docs.py --lint: {pages} pages, {links} relative links, '
                  f'{len(problems)} problems')
            return 1 if problems else 0
        if argv[0] == '--check':
            ok = selftest()
            check_tables()
            pages = [p for part in all_parts(Tree()) for p in part.pages.values()]
            demos = [d for p in pages for d in p.demos]
            told = {keys['name'] for name, keys in demos if name == 'scenario'}
            for name in SCENARIOS:
                if name not in told:
                    print(f'site_docs.py --check: no chapter tells the scenario {name}')
                    ok = False
            print(f'site_docs.py --check: {len(pages)} pages, {len(demos)} demos, the tables current')
            return 0 if ok else 1
        build(argv[0])
        return 0
    except Refusal as e:
        print(f'site_docs.py: {e}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
