# Example workflows and test coverage

Run the [example app](../README.md#run-the-example) to try the three workflows.
The unit and widget suites cover the edge conditions that are hard to
reproduce by hand.

| ID | Use case | Evidence |
| --- | --- | --- |
| UC01 | Counter | Dashboard and reactive rebuild test |
| UC02 | Toggle | Dashboard metric and profile switches |
| UC03 | Form validation | Invalid email feedback in the sign-in widget test |
| UC04 | Login sealed state | Sign-in flow and async logout test |
| UC05 | Immutable profile | Dashboard replaces the profile snapshot when toggling notifications |
| UC06 | Cart collection | Shop/checkout widget test |
| UC07 | Product filtering | Shop widget test |
| UC08 | Autocomplete and races | Shop shows the first match, and controlled futures verify latest-wins |
| UC09 | Shared authentication | Dashboard reads the profile of the injected session |
| UC10 | Multi-screen checkout | Navigator route borrows the shop model from the shop screen |
| UC11 | Cross-VM dashboard | Dashboard reads the cart and messages from its injected session |
| UC12 | Chat | Two chat windows observe the same message source |
| UC13 | AI-style streaming | The chat app streams local reply tokens, with error and repeated cancellation tests |
| UC14 | Infinite list | Lazy list, paging near the end, and paging model test |
| UC15 | Multiple chat windows | Closing a window removes its draft and preserves the shared stream |
| UC16 | Navigation and disposal | Coverage/unmount, key change, and owned/borrowed widget tests |
| UC17 | Dynamic dependency | Metric toggle, widget tests, and seeded graph comparison |
| UC18 | Background isolate | Catalog computation through `compute` and native `Isolate.run` test |
| UC19 | Large immutable data | 10k-product demo and 10k-entry snapshot benchmark |
| UC20 | Session logout cleanup | Tests verify cancellation, state reset, and stale sign-in handling while both windows are mounted |

Flutter runs `compute` on a separate isolate on native targets and on the
current event loop on Web. The example uses simulated auth, payment, and token
sources so the flows can run locally.

## Chat stress test

From `example/`, run `flutter test test/chat_streaming_stress_test.dart`.
The test runs 40 cycles with two views, one shared session, and twelve batches
of two tokens per cycle. It closes and reopens one window mid-stream,
then logs out with a token queued and a sign-in request pending. It checks
that the subscription is canceled while the source is still open. Each
cycle checks rebuild counts, draft isolation, and disposal counts.
