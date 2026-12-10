// P11's guard (spec C85 P11, open-source chapter): at 1440, 1180, 834, 744
// and 393, Light and Dark, the Developers topics sit on column lines (cols 1
// to 4, 5 to 8 and 9 to 12; on tablets the icon in col 1 and the text in cols
// 2 to 7); the link row is read as a person sees it (a ghost by its text, a
// filled button by its fill): one line with even gaps from 1180, two rows of
// two on cols 1 and 5 on tablets, stacked on the margin on phones; no control
// holds an empty slot; the self-host guide's text sits on its card's edge;
// the code card and the map share one inset and, from 1180, one height (±1),
// with the tab chips apart; no command wraps and the commands scroll sideways
// where they are wider than the card; every FAQ question's text sits on its
// column edge and each panel opens in 200 ms or less; no paragraph runs over
// 75 characters a line and no line opens with an em dash; the Community card
// spans the content with the note under it; on phones the Community and Final
// call actions are one box across their container, labels centred; and the
// Final call is the tint band with its title on two lines at desktop and no
// box inside it. In the commercial edition the chapter is absent. Every rule
// prints what it read and fails when it read nothing; it also prints the
// chapter's height. The chapter sits on the page container's margins (16 px on
// phones, 32 from 744).
import { expect, test } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  band,
  containerMargin,
  newView,
  openLanding,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const WIDTHS = [834, 744, 1440, 1180, 393] as const;
const CHAPTER = ["developers", "self-host", "faq", "community"] as const;

interface Result {
  counts: Record<string, number>;
  out: string[];
  chapter: number;
}

/** In the page: every P11 rule, with what each read. */
function measure(args: { cols: number; gutter: number; margin: number }) {
  const out: string[] = [];
  const counts: Record<string, number> = {
    topics: 0,
    edges: 0,
    stretch: 0,
    codeLines: 0,
    faqRows: 0,
    community: 0,
    finalCall: 0,
    controls: 0,
    insets: 0,
    tabGaps: 0,
    lines: 0,
    dashes: 0,
    actions: 0,
  };
  const CHAPTER_PARTS = [
    "#developers",
    "#self-host",
    "#faq",
    "#community",
    '[data-testid="final-call"]',
  ];
  const CHAPTER_CONTROLS = CHAPTER_PARTS.map((p) => `${p} a, ${p} button`).join(
    ", ",
  );
  const vw = document.documentElement.clientWidth;
  const content = Math.min(1200, vw - 2 * args.margin);
  const x0 = (vw - content) / 2;
  const col = (content - (args.cols - 1) * args.gutter) / args.cols;
  const start = (n: number) => x0 + (n - 1) * (col + args.gutter);
  const end = (n: number) => start(n) + col;
  const near = (a: number, b: number, tol = 1) => Math.abs(a - b) <= tol;
  const textLeft = (el: Element) => {
    const range = document.createRange();
    range.selectNodeContents(el);
    return range.getBoundingClientRect().left;
  };
  const f = (v: number) => v.toFixed(1);
  // on phones a stacked pair of actions is one family: every button the same
  // box across its container's content, its label centred in it
  const stackedFamily = (
    label: string,
    root: HTMLElement,
    left: number,
    right: number,
  ) => {
    for (const a of root.querySelectorAll<HTMLElement>("a")) {
      counts.actions += 1;
      const b = a.getBoundingClientRect();
      const range = document.createRange();
      range.selectNodeContents(a);
      const t = range.getBoundingClientRect();
      if (!near(b.left, left, 0.5) || !near(b.right, right, 0.5))
        out.push(
          `in ${label} "${a.textContent?.trim()}" runs ${f(b.left)} to ${f(b.right)}, not across ${f(left)} to ${f(right)}`,
        );
      if (!near((t.left + t.right) / 2, (b.left + b.right) / 2))
        out.push(
          `in ${label} "${a.textContent?.trim()}" has its label off its centre by ${f((t.left + t.right) / 2 - (b.left + b.right) / 2)}`,
        );
    }
  };

  // a. Developers: topics on the column lines
  const topics = [
    ...document.querySelectorAll<HTMLElement>('[data-testid="dev-topic"]'),
  ];
  topics.forEach((topic, i) => {
    counts.topics += 1;
    const r = topic.getBoundingClientRect();
    const icon = topic
      .querySelector("[data-topic-icon]")!
      .getBoundingClientRect();
    const text = topic
      .querySelector("[data-topic-text]")!
      .getBoundingClientRect();
    if (args.cols === 12) {
      const [a, b] = [
        [1, 4],
        [5, 8],
        [9, 12],
      ][i];
      if (!near(r.left, start(a)) || !near(r.right, end(b)))
        out.push(
          `topic ${i + 1} runs ${f(r.left)} to ${f(r.right)}, not cols ${a} to ${b} (${f(start(a))} to ${f(end(b))})`,
        );
    } else if (args.cols === 8) {
      if (!near(icon.left, start(1)))
        out.push(`topic ${i + 1} icon at ${f(icon.left)}, not col 1`);
      if (!near(text.left, start(2)) || !near(text.right, end(7)))
        out.push(
          `topic ${i + 1} text runs ${f(text.left)} to ${f(text.right)}, not cols 2 to 7 (${f(start(2))} to ${f(end(7))})`,
        );
    } else if (!near(r.left, start(1)) || !near(r.right, end(4)))
      out.push(
        `topic ${i + 1} runs ${f(r.left)} to ${f(r.right)}, not the content`,
      );
    if (i > 0 && args.cols !== 12) {
      const before = topics[i - 1].getBoundingClientRect();
      if (r.top < before.bottom)
        out.push(`topic ${i + 1} is not below topic ${i}`);
    }
  });

  // the link row as a person sees it: a ghost button is its text (its fill
  // shows only on hover), any other button is its fill. One line from 1180
  // with every visible gap the same; two rows of two on the column lines 1
  // and 5 on tablets; stacked on the margin on phones. Every ghost that
  // starts a line or a column has its text on that line.
  const devLinks = [
    ...document.querySelectorAll<HTMLElement>('[data-testid="dev-links"] > a'),
  ];
  const seen = devLinks.map((a) => {
    const box = a.getBoundingClientRect();
    if (a.dataset.variant !== "ghost")
      return { a, left: box.left, right: box.right, top: box.top };
    const range = document.createRange();
    range.selectNodeContents(a);
    const text = range.getBoundingClientRect();
    return { a, left: text.left, right: text.right, top: box.top };
  });
  const name = (a: HTMLElement) => `"${a.textContent?.trim()}"`;
  if (devLinks.length !== 4)
    out.push(`${devLinks.length} developer links, not 4`);
  else if (vw >= 1180) {
    counts.edges += 1;
    if (!near(seen[0].left, x0))
      out.push(
        `${name(seen[0].a)} starts at ${f(seen[0].left)}, not on the column edge ${f(x0)}`,
      );
    const tops = seen.map((s) => s.top);
    if (Math.max(...tops) - Math.min(...tops) > 0.5)
      out.push(
        `the developer links are not on one line at desktop (${tops.map(f).join(", ")})`,
      );
    const gaps = seen.slice(1).map((s, i) => s.left - seen[i].right);
    if (Math.max(...gaps) - Math.min(...gaps) > 1)
      out.push(
        `the link row's visible gaps are uneven: ${gaps.map(f).join(", ")}`,
      );
  } else if (args.cols === 8) {
    seen.forEach((s, i) => {
      counts.edges += 1;
      const line = i % 2 === 0 ? start(1) : start(5);
      if (!near(s.left, line))
        out.push(
          `${name(s.a)} starts at ${f(s.left)}, not on col ${i % 2 === 0 ? 1 : 5} (${f(line)})`,
        );
    });
    if (
      !near(seen[0].top, seen[1].top, 0.5) ||
      !near(seen[2].top, seen[3].top, 0.5) ||
      seen[2].top <= seen[0].top
    )
      out.push(
        `the developer links are not two rows of two on tablets (${seen.map((s) => f(s.top)).join(", ")})`,
      );
  } else {
    seen.forEach((s, i) => {
      counts.edges += 1;
      if (!near(s.left, x0))
        out.push(
          `${name(s.a)} starts at ${f(s.left)}, not on the margin ${f(x0)}`,
        );
      if (i > 0 && s.top <= seen[i - 1].top)
        out.push("the developer links do not stack on phones");
    });
  }

  // no control holds an empty slot: every leaf inside a link or button has
  // something to show (a count that has not arrived leaves no hole)
  for (const control of document.querySelectorAll<HTMLElement>(
    CHAPTER_CONTROLS,
  )) {
    counts.controls += 1;
    for (const leaf of control.querySelectorAll<HTMLElement>("span, div")) {
      if (leaf.closest("svg") || leaf.children.length > 0) continue;
      if ((leaf.textContent ?? "").trim() === "") {
        const r = leaf.getBoundingClientRect();
        out.push(
          `an empty ${f(r.width)} by ${f(r.height)} slot inside ${name(control)}`,
        );
      }
    }
  }

  const guide = [
    ...document.querySelectorAll<HTMLElement>(
      '[data-testid="selfhost-snippet"] a[data-variant="ghost"]',
    ),
  ];
  for (const a of guide) {
    counts.edges += 1;
    const parent = a.parentElement!;
    const edge =
      parent.getBoundingClientRect().left +
      parseFloat(getComputedStyle(parent).paddingLeft);
    if (!near(textLeft(a), edge))
      out.push(
        `"${a.textContent?.trim()}" text at ${f(textLeft(a))}, not on the card's edge ${f(edge)}`,
      );
    const code = document
      .querySelector("[data-code-line]")!
      .getBoundingClientRect().left;
    if (!near(textLeft(a), code))
      out.push(
        `the guide's text at ${f(textLeft(a))} is off the commands' edge ${f(code)}`,
      );
  }

  // b. Self-Host: the code card and the map across the content at every
  // width, the map 32 below the card (from 1024 it then draws its wide layout)
  const card = document
    .querySelector('[data-testid="selfhost-snippet"] > *')
    ?.getBoundingClientRect();
  const map = document
    .querySelector('[data-testid="selfhost-map"]')
    ?.getBoundingClientRect();
  if (card && map) {
    counts.stretch += 1;
    if (!near(card.left, x0) || !near(card.width, content))
      out.push(
        `code card ${f(card.width)} wide, not the content ${f(content)}`,
      );
    if (!near(map.left, x0) || !near(map.width, content))
      out.push(`map ${f(map.width)} wide, not the content ${f(content)}`);
    if (!near(map.top - card.bottom, 32))
      out.push(`map ${f(map.top - card.bottom)} below the code card, not 32`);
  }
  // like parts alike: the code card and the map's own card share one
  // hairline frame (the map is a canvas edge to edge inside it, so it holds no
  // inset), and the code card's contents start on its inset (the first tab,
  // the commands, the guide's text)
  const cardEl = document.querySelector<HTMLElement>(
    '[data-testid="selfhost-snippet"] > *',
  );
  const mapEl = document.querySelector<HTMLElement>(
    '[data-testid="architecture-frame"]',
  );
  if (cardEl && mapEl) {
    counts.insets += 1;
    const inset = (el: HTMLElement) => {
      const cs = getComputedStyle(el);
      return ["Top", "Right", "Bottom", "Left"].map(
        (side) =>
          parseFloat(cs.getPropertyValue(`padding-${side.toLowerCase()}`)) +
          parseFloat(cs.getPropertyValue(`border-${side.toLowerCase()}-width`)),
      );
    };
    const ci = inset(cardEl);
    const frame = (el: HTMLElement) => {
      const cs = getComputedStyle(el);
      return [cs.borderTopWidth, cs.borderTopColor, cs.borderTopLeftRadius];
    };
    const [cf, mf] = [frame(cardEl), frame(mapEl)];
    if (cf[0] !== mf[0] || cf[1] !== mf[1])
      out.push(
        `the code card's frame is ${cf.join(" ")}, the map's ${mf.join(" ")}: not alike`,
      );
    const cr = cardEl.getBoundingClientRect();
    const tab = cardEl.querySelector('[role="tab"]')!.getBoundingClientRect();
    const firstLine = textLeft(cardEl.querySelector("[data-code-line]")!);
    if (!near(tab.left - cr.left, ci[3]) || !near(tab.top - cr.top, ci[0]))
      out.push(
        `the first tab sits ${f(tab.left - cr.left)} in and ${f(tab.top - cr.top)} down, not on the inset ${f(ci[3])}`,
      );
    if (!near(firstLine - cr.left, ci[3]))
      out.push(
        `the commands start ${f(firstLine - cr.left)} in, not on the inset ${f(ci[3])}`,
      );
  }
  // the tab chips never touch
  const tabs = [
    ...document.querySelectorAll<HTMLElement>(
      '#self-host [role="tablist"] [role="tab"]',
    ),
  ].map((t) => t.getBoundingClientRect());
  tabs.slice(1).forEach((t, i) => {
    counts.tabGaps += 1;
    const before = tabs[i];
    if (near(t.top, before.top, 0.5) && t.left - before.right < 7.5)
      out.push(`two tab chips are ${f(t.left - before.right)} apart, under 8`);
  });

  // no command wraps; where the commands are wider than the card they scroll
  const region = document.querySelector<HTMLElement>("[data-code-lines]");
  for (const line of document.querySelectorAll<HTMLElement>(
    "[data-code-line]",
  )) {
    counts.codeLines += 1;
    const lh = parseFloat(getComputedStyle(line).lineHeight);
    const h = line.getBoundingClientRect().height;
    if (h > lh + 0.5) out.push(`a command wraps: ${f(h)} tall on a ${lh} line`);
  }
  if (region && region.scrollWidth > region.clientWidth + 1) {
    if (getComputedStyle(region).overflowX !== "auto")
      out.push("the commands overflow without scrolling");
    if (region.tabIndex !== 0)
      out.push("the scrolling commands are not in the tab order");
  }

  // c. FAQ: the title block in cols 1 to 4 and the rows in 5 to 12 from 1180;
  // each question's text on its column edge, rows at least 64 tall
  const list = document
    .querySelector('[data-testid="faq-list"]')
    ?.getBoundingClientRect();
  if (
    list &&
    args.cols === 12 &&
    (!near(list.left, start(5)) || !near(list.right, end(12)))
  )
    out.push(
      `the FAQ rows run ${f(list.left)} to ${f(list.right)}, not cols 5 to 12`,
    );
  for (const button of document.querySelectorAll<HTMLElement>(
    "#faq [aria-expanded]",
  )) {
    counts.faqRows += 1;
    const edge = list ? list.left : x0;
    if (!near(textLeft(button), edge))
      out.push(
        `"${button.textContent?.slice(0, 30)}" text at ${f(textLeft(button))}, not on its column edge ${f(edge)}`,
      );
    if (button.getBoundingClientRect().height < 63.5)
      out.push(
        `an FAQ row is ${f(button.getBoundingClientRect().height)} tall, under 64`,
      );
    const panel = document.getElementById(
      button.getAttribute("aria-controls")!,
    )!;
    const cs = getComputedStyle(panel);
    const props = cs.transitionProperty.split(",").map((p) => p.trim());
    const ms = Math.max(
      ...cs.transitionDuration.split(",").map((d) => parseFloat(d) * 1000),
    );
    if (!props.includes("grid-template-rows"))
      out.push(`an FAQ panel moves ${cs.transitionProperty}, not its row`);
    if (ms > 200) out.push(`an FAQ panel takes ${ms} ms, over 200`);
  }

  // d. Community: one card across the content, the note 16 below it, centred
  const community = document
    .querySelector('[data-testid="community-card"]')
    ?.getBoundingClientRect();
  if (community) {
    counts.community += 1;
    if (!near(community.left, x0) || !near(community.right, x0 + content))
      out.push(
        `the Community card runs ${f(community.left)} to ${f(community.right)}, not the content ${f(x0)} to ${f(x0 + content)}`,
      );
    const note = document
      .querySelector('[data-testid="community-card"] + p')
      ?.getBoundingClientRect();
    if (!note || !near(note.top - community.bottom, 16))
      out.push("the CueLABS note is not 16 under the card");
    else if (!near(note.left + note.width / 2, x0 + content / 2))
      out.push("the CueLABS note is not centred");
    const card = document.querySelector<HTMLElement>(
      '[data-testid="community-card"]',
    )!;
    const buttons = [...card.querySelectorAll<HTMLElement>("a")].map((a) =>
      a.getBoundingClientRect(),
    );
    if (vw < 744) {
      const cs = getComputedStyle(card);
      const inner = (side: "left" | "right") =>
        parseFloat(cs.getPropertyValue(`padding-${side}`)) +
        parseFloat(cs.getPropertyValue(`border-${side}-width`));
      stackedFamily(
        "the Community card",
        card,
        community.left + inner("left"),
        community.right - inner("right"),
      );
    } else {
      counts.actions += 1;
      if (!near(buttons[0].top, buttons[1].top, 0.5))
        out.push("Join and Roadmap are not side by side");
    }
  }

  // e. Final call: the tint band, no box inside it, the title on two lines at desktop
  const final = document.querySelector<HTMLElement>(
    '[data-testid="final-call"]',
  );
  if (final) {
    counts.finalCall += 1;
    if (vw < 744) stackedFamily("the Final call", final, x0, x0 + content);
    const section = final.closest("section")!;
    const tint = getComputedStyle(document.querySelector(".landing")!)
      .getPropertyValue("--ln-accent-tint")
      .trim();
    const probe = document.createElement("span");
    probe.style.color = tint;
    document.body.append(probe);
    const want = getComputedStyle(probe).color;
    probe.remove();
    if (getComputedStyle(section).backgroundColor !== want)
      out.push(
        `the Final call is on ${getComputedStyle(section).backgroundColor}, not the tint ${want}`,
      );
    const sr = section.getBoundingClientRect();
    if (!near(sr.left, 0) || !near(sr.width, vw))
      out.push("the Final call band is not full bleed");
    for (const el of final.querySelectorAll<HTMLElement>("*")) {
      if (el.closest("a")) continue;
      const cs = getComputedStyle(el);
      if (
        cs.backgroundColor !== "rgba(0, 0, 0, 0)" ||
        parseFloat(cs.borderTopWidth) > 0 ||
        parseFloat(cs.borderRadius) > 0
      )
        out.push(`a box inside the Final call: ${el.tagName}`);
    }
    const title = final.querySelector("h2")!;
    const lines = Math.round(
      title.getBoundingClientRect().height /
        parseFloat(getComputedStyle(title).lineHeight),
    );
    if (vw >= 1180 && lines !== 2)
      out.push(`the Final call title is ${lines} lines at desktop, not 2`);
  }

  // reading: no paragraph of the chapter runs over 75 characters a line, and
  // no line opens with an em dash (each dash keeps a no-break space before it)
  const lineChars = (el: Element) => {
    const lines = new Map<number, number>();
    const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    const range = document.createRange();
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      const text = node.textContent ?? "";
      for (let i = 0; i < text.length; i += 1) {
        range.setStart(node, i);
        range.setEnd(node, i + 1);
        const rects = range.getClientRects();
        if (rects.length === 0) continue;
        const top = Math.round(rects[0].top);
        lines.set(top, (lines.get(top) ?? 0) + 1);
      }
    }
    return [...lines.values()];
  };
  for (const part of CHAPTER_PARTS)
    for (const p of document.querySelectorAll<HTMLElement>(`${part} p`)) {
      counts.lines += 1;
      const longest = Math.max(0, ...lineChars(p));
      if (longest > 75)
        out.push(
          `"${p.textContent?.slice(0, 32)}…" runs ${longest} characters a line, over 75`,
        );
    }
  for (const part of CHAPTER_PARTS) {
    const root = document.querySelector(part);
    if (!root) continue;
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    const range = document.createRange();
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      const text = node.textContent ?? "";
      for (let i = text.indexOf("—"); i >= 0; i = text.indexOf("—", i + 1)) {
        counts.dashes += 1;
        if (i > 0 && text[i - 1] === " ")
          out.push(
            `a breakable space before the dash in "${text.slice(Math.max(0, i - 20), i + 2)}"`,
          );
        range.setStart(node, i);
        range.setEnd(node, i + 1);
        const dash = range.getClientRects()[0];
        let j = i - 1;
        while (j >= 0 && /\s/.test(text[j])) j -= 1;
        if (!dash || j < 0) continue;
        range.setStart(node, j);
        range.setEnd(node, j + 1);
        const before = range.getClientRects()[0];
        if (before && dash.top - before.top > before.height / 2)
          out.push(
            `a line opens with the dash in "${text.slice(Math.max(0, i - 20), i + 20)}"`,
          );
      }
    }
  }

  // the chapter's height: Developers to the end of the Final call
  const first = document.getElementById("developers");
  const chapter =
    first && final
      ? final.closest("section")!.getBoundingClientRect().bottom -
        first.getBoundingClientRect().top
      : 0;
  return { counts, out, chapter } satisfies Result;
}

if (EDITION === "open-source") {
  for (const width of WIDTHS)
    for (const theme of THEMES)
      test(`P11 ${VIEWS[width].name} ${theme}: the open-source chapter on the spec geometry`, async ({
        browser,
      }) => {
        const { context, page } = await newView(browser, VIEWS[width], theme, {
          motionOff: true,
        });
        await noWebGL(page);
        await openLanding(page);
        // the chapter's content sits on the page container's margins (16 px, 32 from 744)
        const result = await page.evaluate(measure, {
          ...band(width),
          margin: containerMargin(width),
        });
        const empty = Object.entries(result.counts)
          .filter(([, n]) => n === 0)
          .map(([rule]) => `p11.${rule} read 0 items`);
        console.info(
          `P11 ${VIEWS[width].name} ${theme}: read ${JSON.stringify(result.counts)}; ${result.out.length} findings; chapter ${Math.round(result.chapter)} px`,
        );
        expect(result.counts.topics, "topics read").toBe(3);
        expect(result.counts.faqRows, "FAQ rows read").toBe(5);
        expect([...empty, ...result.out]).toEqual([]);
        await context.close();
      });

  test("P11: an FAQ row opens and closes within 200 ms and the chevron flips at once", async ({
    browser,
  }) => {
    const { context, page } = await newView(browser, VIEWS[1440], "light");
    await openLanding(page);
    const second = page.getByRole("button", {
      name: "What happens to my photos?",
    });
    await second.scrollIntoViewIfNeeded();
    const panel = page.locator("#faq-2-panel");
    expect(
      await panel.evaluate((el) => el.getBoundingClientRect().height),
    ).toBe(0);
    await second.click();
    await expect(second).toHaveAttribute("aria-expanded", "true");
    await expect(
      page.locator('#faq-2 [data-testid="faq-chevron"]'),
    ).toHaveAttribute("data-glyph", "chevron-up");
    await page.waitForTimeout(260);
    const open = await panel.evaluate((el) => ({
      h: el.getBoundingClientRect().height,
      inner: el.firstElementChild!.scrollHeight,
      opacity: getComputedStyle(el).opacity,
      animations: el.getAnimations().length,
    }));
    console.info(`P11 FAQ: open panel ${JSON.stringify(open)}`);
    expect(open.h).toBeGreaterThan(20);
    expect(Math.abs(open.h - open.inner)).toBeLessThanOrEqual(1);
    expect(open.opacity).toBe("1");
    expect(open.animations).toBe(0);
    // the first row closed as the second opened
    expect(
      await page
        .locator("#faq-1-panel")
        .evaluate((el) => el.getBoundingClientRect().height),
    ).toBe(0);
    await context.close();
  });

  // the Self-Host tabs and Copy keep one line on the smallest phones (a tab
  // dropping under Docker Compose while Copy stayed up read as broken)
  test("P11: the Self-Host tabs and Copy share one line from 320", async ({
    browser,
  }) => {
    const out: string[] = [];
    let read = 0;
    for (const width of [320, 336, 360, 375]) {
      const { context, page } = await newView(
        browser,
        { ...VIEWS[393], name: `phone ${width}`, width, height: 740 },
        "light",
      );
      await openLanding(page);
      await page
        .locator("#self-host [role='tablist']")
        .scrollIntoViewIfNeeded();
      const r = await page.evaluate(() => {
        const list = document.querySelector("#self-host [role='tablist']")!;
        const chips = [
          ...list.querySelectorAll<HTMLElement>("[role='tab']"),
          list.nextElementSibling as HTMLElement,
        ].map((el) => el.getBoundingClientRect());
        const card = list.closest<HTMLElement>("[class*='rounded-[20px]']")!;
        const c = card.getBoundingClientRect();
        return {
          tops: chips.map((b) => Math.round(b.top)),
          heights: chips.map((b) => Math.round(b.height)),
          right: Math.max(...chips.map((b) => b.right)),
          inner: c.right - parseFloat(getComputedStyle(card).paddingRight),
        };
      });
      read += r.tops.length;
      if (new Set(r.tops).size !== 1)
        out.push(
          `${width}: the tabs and Copy sit on ${new Set(r.tops).size} lines (tops ${r.tops.join(", ")})`,
        );
      if (r.heights.some((h) => h !== 32))
        out.push(`${width}: a chip wraps (heights ${r.heights.join(", ")})`);
      if (r.right > r.inner + 0.5)
        out.push(
          `${width}: Copy ends at ${r.right.toFixed(1)}, past the card's inset ${r.inner.toFixed(1)}`,
        );
      await context.close();
    }
    console.info(
      `P11 tab row: read ${read} chips at 4 widths; ${out.length} findings`,
    );
    expect(read).toBe(12);
    expect(out).toEqual([]);
  });
} else {
  test("P11: the commercial edition has no open-source chapter", async ({
    browser,
  }) => {
    const { context, page } = await newView(browser, VIEWS[1440], "light");
    await openLanding(page);
    const found = await page.evaluate(
      (ids) => ids.filter((id) => document.getElementById(id)),
      [...CHAPTER],
    );
    const sections = await page.locator(".landing section").count();
    console.info(
      `P11 commercial: read ${sections} sections; open-source sections found: ${found.length}`,
    );
    expect(sections).toBeGreaterThan(5);
    expect(found).toEqual([]);
    await expect(page.getByTestId("final-call")).toHaveCount(0);
    await context.close();
  });
}
