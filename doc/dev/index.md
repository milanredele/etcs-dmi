# Developer documentation

This is the documentation for a developer who wants to read, build or
change the code of this repository: the DMI (the train driver's cab
display) and the ETCS on-board computer that drives it, both in Ada. It
says how the code is and why; it cites the specifications rather than
repeating them, and it is not the plan ([doc/EVC-PLAN.md](../EVC-PLAN.md)
holds the history and what is left).

Each chapter is a Markdown file of [doc/dev/](./) that reads on GitHub as it
is; the project's website shows the same chapters with live demos, the
DMI and the on-board running in the page as WebAssembly. How a chapter is
written and how it uses a demo: [site/README.md](../../site/README.md).

## Chapters

1. [A tour in five minutes](tour.md): the DMI's picture, a mission, the frames between the two
2. [Building](building.md): the toolchains, the project files, the whole check
3. [Architecture](architecture.md): the two products, the wire, the shape of both cores
4. [The DMI](dmi.md): one frame from a message to pixels
5. [The on-board](onboard.md): one cycle from the ports to the outputs
6. [The protocol](protocol.md): the DMI-on-board protocol and the link under it
7. [Testing](testing.md): the goldens, the runners, the fuzzers, the sequences
8. [Proof](proof.md): what SPARK is, what is proved and what is not
9. [Targets](targets.md): the boards, the emulators, the stack
10. [Traceability](traceability.md): clauses, tags and the coverage matrix
11. [Glossary](glossary.md): the terms of ETCS and of the project
