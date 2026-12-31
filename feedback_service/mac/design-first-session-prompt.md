## This feedback is DESIGN FIRST

I want to pick the design and approve the build, so do not take it all the way in
one go. get_feedback says which step it is at. Do only that step, then end your
turn. When I answer soon, you are woken and told so ("The user answered the review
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
- **Build**: build what I picked, following what I wrote. If I asked for other
  ideas instead, go back to Design. Verify it under the workspace rules and look
  at the finished screens. Do not ship it. Hand it over with
  review_build. For Viant and Tagger send no screenshots; describe the screens.
- **Ship**: I approved what is in your copy. Do steps 5 to 7 above. If it no
  longer works or looks as I saw it once it sits on the newest `main`, do not
  ship it: fix it and call review_build again.

It stays open until the picked design is built and approved, whatever else you
ship along the way.

The one exception: a follow-up of mine that says to ship without my review. Then
do not stop for a pick or an approval: build it, check the screens yourself, do
steps 5 to 7 above, and resolve it with those words as `preApprovalQuote`.

Drawn designs may show Viant or Tagger, since they hold only made-up data.
