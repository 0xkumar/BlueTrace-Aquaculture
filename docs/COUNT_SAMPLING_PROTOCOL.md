# Count sampling protocol

The count schedule starts only after PL stocking creates the crop's stocking date.

| Crop stage | Farmer UI | Attention warning |
|---|---|---|
| Pond created, not stocked | Ready for stocking | No |
| DOC 1–29 | Count not due; first prompt at DOC 30 | No |
| DOC 30–44 | Count optional; voluntary entry enabled | No |
| DOC 45+ without a count | Count missing | Yes |
| DOC 45+ with a count older than the configured freshness limit | Count due | Yes |
| Fresh count | Data current | No |

The default count freshness limit remains the admin-configured 8 days. Before DOC 45,
an absent or old voluntary sample does not create an attention item. From DOC 45,
missing/stale samples pause current biomass estimates as before.

This protocol is centralized in `PondCountProtocol` for mobile pond cards and screens.
The `recalculate-pond-metrics` backend function returns `NOT_STOCKED`, `COUNT_NOT_DUE`,
`COUNT_OPTIONAL`, `MISSING_COUNT`, or `STALE_COUNT` using the same DOC boundaries.

Boundary tests cover DOC 29/30 and DOC 44/45. A count can still be entered voluntarily
before DOC 30, but the app does not ask for it.
