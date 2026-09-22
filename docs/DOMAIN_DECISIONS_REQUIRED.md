# Domain decisions required before production calculations are enabled

These are intentionally not invented by the implementation because the source product blueprint requires domain-owner validation:

- Exact operational definition of count (the blueprint says shrimp/kg is common, but must be confirmed).
- Complete Vannamei feed percentage rules.
- Complete Tiger feed percentage rules.
- Whether feed rules use ABW, count, DOC or a combination.
- Whether Pond Insights uses 3 or 4 completed feed days and whether today can be included.
- Exact FCR convention, especially around partial harvests.
- Whether reference shrimp price is location-specific.
- Whether harvests can contain multiple count grades.
- Whether one pond can sell to multiple buyers in the same culture cycle.
- Hatchery price unit (per PL, per 1,000 PL, packet or flexible).
- Whether farms can override platform feed reference price with actual purchase price.
- Final manager/worker financial visibility matrix.

Until these are signed off, the calculation layer fails closed for rules it cannot justify.
