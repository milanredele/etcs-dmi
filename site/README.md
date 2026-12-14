# The website

The project's website: a landing page, the developer documentation of
[doc/dev/](../doc/dev/) and the browser test bench of
[test/wasm/](../test/wasm/), with live demos that run the DMI and the
on-board compiled to WebAssembly. Plain HTML, CSS and JavaScript modules
written here, and a generator in Python's standard library: no framework,
no package manager, nothing fetched from another origin. Every link is
relative, so the site works under any path (GitHub Pages serves it under
`/etcs-dmi/`).

## Building and serving it

```sh
test/wasm/build.sh                 # the modules dmi.wasm, evc.wasm, onboard.wasm
test/wasm/site.sh obj/site         # the bench, then test/tools/site_docs.py obj/site
python3 -m http.server -d obj/site 8000
node test/wasm/site_smoke.js       # the assembled site and every demo, headless
```

`test/wasm/site.sh <out>` copies the bench where it has always been
(`<out>/test/wasm/`, with its modules and sounds) and runs
`test/tools/site_docs.py <out>`, which writes the landing page
(`<out>/index.html`), the style and the scripts, and one page per chapter
under `<out>/docs/`. The landing page's numbers are counted from the tree
at that moment: the coverage matrix's clauses by state
(`doc/SRS/tools/trace_subset026.py --summary`), the SUBSET-076 baseline's
outcomes (`test/s076/baseline.csv`), the golden frames (`test/golden/`),
each with the date of the last commit of its file.

`python3 test/tools/site_docs.py --check` (in `test/check.sh`) converts
every chapter without writing anything and fails on a construct outside
the subset, a link whose target does not exist in the tree (a file, a
chapter, an anchor), an unknown demo or a generated table that is not that
of today's sources; it runs `--selftest` too.

## The files

| File | What it is |
|------|------------|
| `index.html` | the landing page's template: `{{name}}` fields and demo lines filled by the generator |
| `page.html` | the template of a chapter's page |
| `style.css` | the look: the DMI's background and accents, light and dark |
| `js/demo.js` | starts every demo of a page when it scrolls into view; fetches and compiles each module once |
| `js/wasm.js` | the modules' imports and byte moves, for the browser and node alike |
| `js/screen.js` | the DMI's canvas, scaled by whole or half steps, the pointer as touches |
| `js/protocol.js` | a frame decoded to its message and fields |
| `js/demos/*.js` | one file per demo: its logic (usable without a page) and its `mount` |
| `js/generated/*.js` | the tables generated from the Ada sources: never edited by hand |

The generated tables come from `python3 test/tools/site_docs.py --tables`:
`protocol.js` from `common/dmi_protocol.ads` (each message's code, name,
direction and the fields its comment names up to the first repeated part),
`display.js` from `dmi/general_parameters.ads`, `dmi/display.ads` and
`dmi/display.adb` (the palette, the areas and the sub-areas), `demos.js`
from the table `DEMOS` of the generator. When one of those sources
changes, `--check` fails until `--tables` has been run and its output
committed.

## Writing a chapter

A chapter is a Markdown file of `doc/dev/`, listed by a link in
`doc/dev/index.md` (the order of that list is the order of the
navigation; an entry without a link is a chapter not written yet). The
generator takes a subset of Markdown and refuses anything else with the
file and the line:

- headings `#` to `####` (one `#` per chapter, the first line), each with
  an anchor as GitHub makes it;
- paragraphs, `*emphasis*`, `_emphasis_`, `**strong**`, `` `code` ``;
- fenced code with a language name (```` ```ada ````, ```` ```sh ````,
  ```` ```text ````);
- lists of two levels (`-` or `1.`, the second level indented by two
  spaces), one paragraph per item;
- tables with a separator row (a `|` inside a cell written `\|`);
- links and images: a link to a chapter (`tour.md#a-mission`) becomes a
  link to its page, a link to any other file or directory of the tree
  (`../../dmi/dmi_core.ads`) a link to it on GitHub at the default branch,
  an image of the tree is copied next to the pages; a target that is not
  in the tree (git's index) fails the check;
- block quotes of paragraphs;
- a demo line (below).

Not in the subset: raw HTML, rules, setext headings, indented code,
reference links and footnotes, bare URLs, strikethrough, a third list
level, blocks inside list items or quotes.

## Using a demo

A demo is one line of its own in a chapter, an HTML comment that GitHub
does not show:

```text
<!-- demo: mission preset=default -->
```

The sentence before it says what the reader of the website sees, so that
the reader on GitHub loses nothing but the motion. The generator turns the
line into a `<figure class="demo">` with a note; `js/demo.js` replaces the
note by the demo when it scrolls into view, or by a line saying why it
cannot start (no WebAssembly, a module missing).

| Demo | Keys | What it shows | Modules |
|------|------|---------------|---------|
| `dmi-frame` | `scenario=` (required) | the DMI's picture of a named situation, live: it ticks, a touch acts | `dmi.wasm` (`start-up` also `evc.wasm`) |
| `mission` | `preset=default\|features`, `size=normal\|small` | the DMI and the on-board on the bench's line with the automatic driver; a strip of the train's speed, the permitted and the target speed; pause, one cycle, pace | `dmi.wasm`, `onboard.wasm` |
| `frames` | `preset=default\|features` | the frames between the two during that mission, decoded, the newest first | `dmi.wasm`, `onboard.wasm` |
| `touch-map` | `scenario=` as `dmi-frame` (`fs-csm`, `start-up`, `no-mode`) | the DMI's picture with the areas A to G outlined, the sub-area under the pointer named | as `dmi-frame` |

The scenarios of `dmi-frame`, each starting at the state of a golden frame
of the regression runners (the hash `site_smoke.js` checks):

| Scenario | The situation | Golden |
|----------|---------------|--------|
| `fs-csm` | Full Supervision in level 1, 100 km/h of a permitted 120; live, the same state each cycle and the reader's clock | `fs_csm_nos` |
| `start-up` | the simplified on-board `EVC_Mock` at its start: the Driver ID window; live, the reader can go through the start of mission by touch | `mission_sb` |
| `no-mode` | a DMI that has heard nothing yet: no mode; live, the failure picture after a second | `start_no_mode` |
| `link-lost` | the on-board silent for a second: the failure picture of a lost link | `evc_link_lost` |
| `failure` | the DMI failed (`DMI_Core.Enter_Failure`) | `dmi_failure` |

## Adding a demo

1. Its logic in `js/demos/<name>.js` as a class that takes the compiled
   modules and works on their exports alone (no `document`), so that
   `test/wasm/site_smoke.js` runs it under node; and a function
   `mount(element, modules, data)` that builds it on the page (`data` the
   demo line's keys) and returns `{ frame(dt), fail(error) }`.
2. Its name, keys and values in `DEMOS` of `test/tools/site_docs.py`, then
   `python3 test/tools/site_docs.py --tables`; the modules it needs in
   `NEEDS` of `js/demo.js`.
3. A check of it in `test/wasm/site_smoke.js` against something the
   repository already trusts (a golden, the native run).
4. A line in the tables above.

A scenario of `dmi-frame` is an entry of `SCENARIOS` in
`js/demos/dmi-frame.js` (its start, its cycle, the golden of its start) and
of `DEMOS`. What the modules cannot do from the page's side needs a new
export in the wasm glue (`test/wasm/*_wasm.ads`), which the DMI's and the
on-board's own tests must then keep green (`smoke.js`, `onboard_smoke.js`).
