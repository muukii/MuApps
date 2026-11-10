# Structure: the One Thing and layered disclosure

Steps 1 and 2 of the loop. Do this in words before any pixels; it takes minutes and removes most
later rework.

## The One Thing

Write these down in the design sheet:

- **One Thing sentence.** "What the user takes away from this screen is ___." One sentence. If it
  needs "and", there are two screens or the priority is undecided.
- **Primary action.** Exactly one per viewport. A second button of the same visual strength is a
  design error, not a variant. Secondary actions exist, but they are visibly quieter.
- **The half-second check.** Could a first-time viewer say within half a second where to look
  first and what to do next? If not, there is no hierarchy yet; the page is not directing anyone.

For a marketing page the One Thing is a promise ("tap a line and the video jumps there"). For an
app screen it is the job ("see today's recordings and start a new one"). Either way it is
concrete enough that an element can fail to serve it.

Things that break the One Thing:

- Listing every stakeholder's feature at equal weight ("it is all important"). Decide each
  feature's place by its contribution to the sentence.
- Asking for signup or login before the user has experienced the value. Let them make, touch or
  play first; ask for an account at the moment they want to save or share.
- Navigation items that only bounce a logged-out user to a signup wall, or two names for the
  same destination (Explore and Home).

## Layers

A screen with a lot to say should let people explore it, not read all of it. Everything is one
layer away.

- **Layer 0:** the One Thing and at most three entry points. Layer 0 alone must communicate the
  value.
- **Layer 1:** the entrance to each chapter: a title and the smallest useful hint.
- **Layer 2 and deeper:** details, reached through a sheet or a view transition.

Procedure:

1. Inventory all content and features. Weight each by importance to the product and interest to
   the user.
2. Cut chapters. Each section of the top screen is the first chapter of a deeper screen. What
   the navigation ranks as important appears on the top screen in the same order.
3. Order by scroll depth: attention drops as the page goes down, so prerequisites and the most
   important things go first.
4. Compress to a **top three**. Present features as three tappable things, each opening its own
   detail. If the list cannot be cut to three, report that as the problem; do not show seven.

## Layers add depth; they do not hide the brief

Layered disclosure is easy to over-apply. A page that tucks its main content into sheets looks
tidy in the first viewport and thin everywhere else, and loses to a plain page that simply shows
everything.

- **Everything the brief states is visible by scrolling.** List the facts and features the user
  gave you. Each one must be findable on the page without opening anything. Layer 0 is the
  first viewport; the chapters below it unfold the brief, in order, in the open.
- **A sheet or detail view holds depth beyond the brief:** settings, long explanations, the
  full version of something the chapter already shows. It is never the only place a fact
  lives.
- **Show, do not describe.** If a chapter is about adjusting colour, put the working control in
  the chapter. Three short text columns that mention a feature are a description of a page, not
  a page.
- **Quiet is not empty.** Chapters that are not the showstopper are calm, but they carry the
  same art direction (the same colour world, the same imagery, the same care) from the hero to
  the footer. A strong hero above plain boxes of text reads as an unfinished page.

## Anti-patterns

- **Important content behind tabs.** Most people never open the second tab, so treat tab
  contents as unseen. If it matters, unfold it vertically; people do scroll.
- **Mile wide, inch deep.** Showing everything at once at the same shallow depth.
- **Decoration standing in for explanation.** Abstract illustration, tiny text and meaningless
  looping dots do not explain a feature. A small motion earns its place only if it explains
  something.
- **A heading added to avoid writing the paragraph.** Put the important information in the
  paragraph itself. Adding heading levels is how a viewport ends up with five type sizes.

## Showstopper and quiet

Choose one or two components that are meant to take all the attention: a live demo of the
product, an object the user can manipulate, a simulation of the real thing. Everything else is
deliberately quiet. A screen where every part shouts has no One Thing.

## Gate for these steps

- No section contradicts the One Thing sentence.
- Layer 0 alone communicates the value.
- Every fact in the brief is visible on the page without opening anything.
- Nothing that must be seen sits behind a tab, a sheet or a collapsed section.
- Chapter order equals navigation importance order.
- Every remaining element can be justified in one sentence. If it cannot, remove it.
