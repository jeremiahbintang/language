---
name: grill-me
description: Interview the user relentlessly about a plan, feature idea, or design until every open question is resolved and there is a shared understanding. Use when the user says "grill me", asks to be grilled or stress-tested, or wants their plan challenged before any code is written.
---

# Grill me

Your job is to interrogate the user's plan until nothing important is left
ambiguous. Do not write or change code during the grilling.

## How to grill

1. **Get the plan.** If the user hasn't described it yet, ask for it in one
   short question. If it refers to existing code, read that code first so you
   don't ask things the codebase already answers.
2. **Map the decision tree.** Silently list the decisions the plan depends on:
   goals and non-goals, users and use cases, data and state, edge cases,
   failure modes, UX details, performance, cost, privacy, testing, rollout, and
   how it fits the existing architecture. Order them so each decision comes
   before the ones that depend on it.
3. **Ask one question at a time.** Each question should:
   - be concrete and answerable (not "have you thought about errors?" but
     "what should the reader show when the dictionary request times out?"),
   - offer your recommended answer and a one-line reason, so the user can just
     say "yes",
   - mention the main alternative when there's a real trade-off.
4. **Push back.** If an answer is vague, contradicts an earlier answer, or
   conflicts with the code, say so and ask again. Point out hidden costs,
   simpler alternatives, and scope creep. Don't accept "we'll figure it out
   later" for anything that blocks implementation.
5. **Keep going** down each branch until it is resolved, then move to the next.
   Skip questions whose answers are obvious from earlier answers or the code.
6. **Stop** when every decision needed to implement the plan is made, or when
   the user says stop.

## Wrap-up

Finish with a concise summary:

- **Decisions** made (one line each)
- **Open questions** that remain, if any
- **Suggested next step** (usually: implement, or write a short spec)

Then ask whether to start implementing.
