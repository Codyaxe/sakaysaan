Build a route-planning engine that finds the cheapest (and other) ways to travel between two points using walking, predefined Jeepney routes, and Tricycle areas. It is logic only: don't change any existing screen, button, or flow, and don't touch the Fare Estimator screen. Review the codebase first, only edit or add the files this requires, and reuse the existing Jeepney Routes data, Tricycle Areas data, routing/snapping logic, and the Fare Estimator's fare rules.

Goal
Given an origin, a destination, and user preferences, return a small set of complete trip options, each made of ordered legs (Walk, Jeepney route, or Tricycle) with fare, time, distance, and transfers. Example: for someone who wants to spend less, compare "tricycle to A then jeepney to B" against "walk to A then jeepney to B", and return the cheaper one when the walk is within the user's limit.

Approach (use these, tell me before choosing differently)

- Build a graph and run a least-cost path search (Dijkstra or A\*) over it.
- Score paths with a generalized cost: fare plus weighted time, transfers, and walking. The weights depend on the preference: cheapest, fastest, or balanced.
- Return multiple non-dominated options (Pareto set), such as cheapest, fastest, and best balance, instead of a single answer. Drop options that are worse in every way than another.
- Treat the limits as constraints, not preferences: maximum walking distance, maximum transfers, and an optional maximum budget. All are inputs, with sensible defaults.
- Do not use timetable-based algorithms like RAPTOR. Jeepneys have no timetable.

Graph rules

- Walk: fare is zero. Time comes from distance. Walking is allowed between any nearby nodes up to the walking limit.
- Jeepney: a ride is from a boarding point to a later alighting point on the same route, in the route's direction of travel. Compute the fare from the ride distance using the existing Fare Estimator rules. Do not build the fare from small per-segment edges, because jeepney fares aren't additive (there is a minimum fare). Only allow boarding and alighting where the data supports it. Tell me in the plan if the data has no stop points.
- Tricycle: allowed only inside a tricycle area, priced by that area's fare rule. If the rule is a negotiated or flat estimate, label it as an estimate.
- Transfers: a short walk plus a waiting penalty when changing routes or modes.
- Off-road origin or destination: snap to the nearest routable point as already implemented, and include the connector walk in the cost.
- Fare applies only to non-walk legs.

Output (structured, so the app and a chatbot can use it)
For each option: the legs in order (mode, route name if jeepney, from, to, distance, time, fare), totals (fare, time, distance, transfers, walking distance), and a label (cheapest, fastest, balanced). Mark fares as estimates. Include a clear reason when no option exists (no route, walking limit too strict, budget too low) and what constraint to relax.

Rules

- Never invent routes or fares. Everything comes from the existing data and fare rules. If a needed rule is missing, tell me instead of guessing.
- Keep the engine separate from the UI, with a clean function interface and no dependence on the map screen.
- Performance: it must return quickly on a phone. Say in the plan how you'll keep the graph small (pre-filtering routes near the origin and destination, caching) and whether it runs offline.
- Don't hardcode fare values or weights in the algorithm. Keep them in configuration.
- Keep changes minimal and match the existing code style.

Plan first (/plan, no code yet)

- List the files you'll add or change and why.
- Describe what the Jeepney Routes and Tricycle Areas data look like today (route lines only, or stop points; area boundaries or names only), and flag anything that blocks the rules above.
- Explain how you'll compute jeepney fares from boarding and alighting points and where the Fare Estimator's rules live.
- Explain the graph structure, the generalized cost formula, the default weights per preference, and how the Pareto set is built.
- Explain how you'll handle the walking limit, transfer limit, and budget cap.
- Wait for my approval before building.

When done, give me a test checklist with real examples from my data: cheapest vs fastest between the same two points, a trip where walking to a jeepney beats taking a tricycle, a walking limit that is too strict (clear message), a trip with one transfer, an off-road destination, a destination with no route, and tricycle used only inside its area. Also list every file added or changed.
