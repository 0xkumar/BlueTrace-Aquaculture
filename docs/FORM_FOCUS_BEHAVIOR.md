# Operational form focus

The form focus fix following 1.5.99 is a source change pending the next APK.
It changes no pond selection layout or database behavior.

On Android and iOS, Flutter normally retains a text input's focus on outside
touches. Opening a picker can then restore that input after the picker closes,
reopening the keyboard and scrolling back to a completed field. Replacing a
dropdown after selection can expose the same earlier input in focus history.

`RecordFormFocus` overrides the text input outside-touch action for operational
forms, clearing the completed input's focus before the next control opens.
Normal input-to-input editing retains Flutter's text field tap regions and
keyboard behavior. Picker methods also clear focus before opening their routes,
including when activated from the keyboard.

Start Cycle uses keyboard Next on Total Stocking PL to open Select Batch.
Its previous-feed and manual dialog inputs use Done. Entered values survive
picker selection and cancellation.

The shared behavior covers Start Cycle, Feed, Treatment, Feeding Tray, Sampling,
Harvest, Water, Microbiology and Manage Item including PL Purchase. Tests first
reproduced the issue in Start Cycle Batch, PL price units and Sampling Date.
Regression tests cover retained values, keyboard visibility, viewport position,
picker save/cancel and ordinary editing between inputs.

The proposed pond selection designs remain isolated in
`preview/start-cycle-pond-selection-design/` and a capture-only Flutter test.
They have not been connected to the app.
