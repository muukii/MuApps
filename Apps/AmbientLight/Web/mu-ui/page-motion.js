// The system's springs as CSS curves, for every part that is pressed or opens (`--ease-press`, `--ease-open`).
// And how a page moves while it is read: parts rise into place once, in their order.
// Needs tokens.js and DesignPlayground.js. Without a script, or with Reduce Motion, everything is simply there.
(function () {
  "use strict";
  const { arrive } = Tokens.page;
  const reduced = () => Boolean(globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches);

  /** The spring as a CSS curve, for `transition-timing-function`. */
  function curve({ duration, bounce, push }, seconds) {
    const spring = { duration, bounce }, p = new DesignPlayground.SpringGroup({ x: 0 }, spring);
    p.to({ x: 1 }, spring, { x: push });
    return `linear(${Array.from({ length: 41 }, (_, i) => { if (i) p.step(seconds / 40); return i === 40 ? 1 : +p.value.x.toFixed(4); }).join(", ")})`;
  }

  for (const [name, seconds] of [["open", 0.4], ["press", 0.2]]) document.documentElement.style.setProperty(`--ease-${name}`, curve(Tokens.motion[name], seconds));

  /** Everything marked `data-arrive` in `root` waits a little below its place until it is seen, then rises. */
  function watch(root) {
    const waiting = [...root.querySelectorAll("[data-arrive]")];
    if (!waiting.length || reduced() || typeof IntersectionObserver === "undefined") return;
    root.style.setProperty("--ease-arrive", curve(arrive, 0.9));
    root.style.setProperty("--arrive-way", `${arrive.way}px`);
    for (const node of waiting) node.dataset.arrive = "wait";
    const observer = new IntersectionObserver((seen) => {
      let order = 0;
      for (const { target, isIntersecting } of seen) {
        if (!isIntersecting) continue;
        target.style.transitionDelay = `${order++ * arrive.step}ms`;
        target.dataset.arrive = "in";
        observer.unobserve(target);
      }
    }, { rootMargin: "0px 0px -8% 0px" });
    for (const node of waiting) observer.observe(node);
  }

  window.PageMotion = { watch, curve, reduced };
})();
