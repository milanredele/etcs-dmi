# A tour in five minutes

The repository holds two programs in Ada that talk over one wire: the
**DMI**, the driver's display ([dmi/](../../dmi/)), and the **on-board**,
the ETCS computer that supervises the train ([evc/](../../evc/)). The
messages between them are declared in one Ada package,
[common/dmi_protocol.ads](../../common/dmi_protocol.ads) (the on-board,
whose units are all SPARK, repeats the few it sends in
[evc/evc_dmi_port.ads](../../evc/evc_dmi_port.ads)). For the
browser both are compiled to WebAssembly ([test/wasm/](../../test/wasm/)),
which is what the demos of these pages run.

## The DMI's picture

The DMI draws its whole screen, 640 by 480 pixels, into a frame buffer of
colour indices ([dmi/display-screen.ads](../../dmi/display-screen.ads));
the page only copies it to a canvas. Its entry points are those of
[DMI_Core](../../dmi/dmi_core.ads): a message in, a tick of time, a
render. On the website the next demo shows the DMI told Full Supervision in
level 1 at 100 km/h of a permitted 120; the first picture is the one the
regression test compares, bit for bit, with
[test/golden/fs_csm_nos.sha256](../../test/golden/fs_csm_nos.sha256).

<!-- demo: dmi-frame scenario=fs-csm -->

The screen is cut into the areas A to G of the DMI specification; their
places are the table `Main_Layout` of [dmi/display.ads](../../dmi/display.ads).
On the website the next demo outlines them on the picture and names the
area under the pointer.

<!-- demo: touch-map scenario=fs-csm -->

## A mission

The on-board's core, [EVC_Core](../../evc/evc_core.ads), runs one cycle
at a time on the inputs of its ports (balises, radio, odometer, train
interface, DMI) and gives its outputs. On the bench it runs in a simulated
environment, [sim/sim_onboard_env.ads](../../sim/sim_onboard_env.ads),
with a line of balise groups ([sim/evc_track.ads](../../sim/evc_track.ads))
and an automatic driver. On the website the next demo runs that mission:
the driver's start of mission in level 1, Staff Responsible, then Full
Supervision once the first balise group is read; the strip under the DMI
plots the train's speed and the permitted speed that the on-board sends
the DMI, so a braking curve shows as the orange line coming down before
the end of the authority.

<!-- demo: mission preset=default -->

## The frames between the two

Every message travels as a frame of a type byte, a length of four bytes
and the payload ([common/dmi_protocol.ads](../../common/dmi_protocol.ads));
between two boxes each frame is wrapped in a frame of the link with a
sequence number and a CRC ([common/dmi_link_frame.ads](../../common/dmi_link_frame.ads)).
On the website the next demo lists the frames of a running mission, the
newest first, each decoded to its message and fields by a table that the
site's generator ([test/tools/site_docs.py](../../test/tools/site_docs.py))
reads out of the Ada specification.

<!-- demo: frames -->

## Try it

1. `gprbuild -P etcsdmi.gpr`, then `obj/dmi_test`: the DMI's pictures
   compared with their goldens; the last line is
   `checks: <n>  failures: 0`.
2. `test/wasm/build.sh`, then `test/wasm/site.sh obj/site`: the three
   WebAssembly modules and this site, assembled under `obj/site`.
3. `python3 -m http.server -d obj/site --bind 127.0.0.1 8000` and open
   `http://127.0.0.1:8000/docs/tour.html`: this page with its demos
   running; stop the server with Ctrl-C.
4. `node test/wasm/site_smoke.js`: the same demos run headless and
   checked against the goldens; one `pass:` line per check, and the
   last line `failures: 0`.

## Where next

- The whole bench, with the desk, the track and a wire that loses frames:
  [test/wasm/index.html](../../test/wasm/index.html), served as the
  website's test bench.
- How the project is planned and what is left: [doc/EVC-PLAN.md](../EVC-PLAN.md).
- The [contents](index.md#chapters) of this documentation.
