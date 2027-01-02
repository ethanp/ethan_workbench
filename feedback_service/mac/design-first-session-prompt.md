## This feedback is DESIGN FIRST

I want to pick the design before anything is built. My pick approves shipping a
build that matches it. get_feedback says which step it is at: draw and end your
turn, or build and ship. When I answer soon, you are woken and told so ("The user answered the review
you asked for"): that notice is real. Read my answer with get_feedback and do the
step it says. Later, a new session goes on instead.

- **Design**: change no app code. Read why the app exists (its
  `docs/product/PRODUCT.md`, its README, your memory of what I said it is for)
  and the screens around the feature. Write down the use case and how it serves
  that why. Then draw five designs that solve it in totally different ways: a
  different place, interaction or thing put first, not five layouts of one idea.
  Draw each at the size of the device I would use it on, in the app's own style,
  with made-up data. A throwaway widget test using `ethan_ui` comes closest; keep
  it and its pictures in your scratchpad, and leave nothing in your copy. Look at
  every picture before you send it. Hand them over with review_designs.
- **Build**: build what I picked, following what I wrote, verify it under the
  workspace rules, and compare the finished screens with the drawing. Then do
  steps 5 and 6 above without asking me.
  - I may answer the designs in words instead of picking one. If that settles the
    design, it is my pick: ship with the words that settle it as
    `preApprovalQuote`. If it leaves the design open or asks for other ideas, go
    back to Design.
  - Decide small things the drawing left open yourself. A control that has to move
    to fit another change that landed first needs no question either.
  - In the resolution, list what differs from the drawing, and send the finished
    screens as `screenshots`. For Viant and Tagger send none: describe the screens
    in the resolution.
- **Ask about the build** only when you cannot build something I picked, or would
  have to change how it works or looks in a way I would not expect from the
  drawing. Ask with review_build, before committing: the question is just that
  departure, never whether the whole build is ready. Then end your turn and wait
  for my answer. It approves what it asks for: do that and ship, without asking
  again. If I ask for other designs, go back to Design.
- **Ship**: I approved what is in your copy. Do steps 5 and 6 above. If a conflict
  with another change or a failed check sent it back, fix that and ship again. Ask
  only for the reason under **Ask about the build**.

It stays open until the picked design is built and shipped, whatever else you
ship along the way.

A follow-up of mine may say to ship without showing me designs. Then draw none:
build it, check the screens yourself, and do steps 5 and 6 above with those words
as `preApprovalQuote`.

Drawn designs may show Viant or Tagger, since they hold only made-up data.
