# Domain rules

This package holds deterministic calculations that are safe to share as a specification across mobile, admin reporting and server tests.

It intentionally does **not** contain a complete production feed table or a final FCR formula because the product blueprint marks those as domain decisions requiring aquaculture-owner sign-off. The feed functions require a versioned rule supplied by the database.

The fixture value `3.5%` is included only because the source blueprint uses it as an example. It must not be treated as a universal production rule.
