// Runs once in the app's isolated WebKit world. Keep the original nodes (including
// entry and sound links), and leave unrecognised dictionary formats alone.
function styleArticle(term, english) {
  const heading = {};
  const text = node => node?.textContent.trim() || "";
  const normal = word => word.normalize().toLowerCase().replace(/[’‘]/g, "'").replace(/\s+/g, " ").trim();
  const matches = node => normal(text(node).replace(/[·‧]/g, "")) === normal(term);
  const hide = node => node.classList.add("folio-merged");

  // Only transfer simple, unambiguous metadata. Retain variant pronunciations,
  // numbered homographs, audio links, inflections and multi-POS headings in place.
  function transfer(node, key, limit) {
    if (!node || node.childElementCount || !text(node) || text(node).length > limit) return;
    heading[key] = text(node);
    hide(node);
  }

  function chineseFirst(en, zh) {
    const tail = zh.lastChild;
    if (tail?.nodeType === Node.TEXT_NODE) {
      tail.data = tail.data.replace(/[：。]\s*$/, "").replace(/;\s*(?=[（\p{Script=Han}])/gu, "；");
    }
    zh.classList.add("folio-gloss");
    if (/^[（〈【〔]/.test(text(zh))) zh.classList.add("folio-hang");
    en.before(zh);
  }

  function hint(sense) {
    const gloss = text(sense.querySelector(".def"));
    // Separate alternative qualifiers before splitting glosses. Punctuation in a
    // qualifier, e.g. （书报、杂志的）, is not a boundary between translations.
    const qualifiers = Array.from(gloss.matchAll(/（([^（）]{1,6})的）/g), m => m[1]);
    if (qualifiers.length === 2) return qualifiers.join("与");
    const core = gloss.replace(/^（[^（）]+）(?=.)/, "").replace(/（([^（）]+)）/g, "$1");
    const summary = core.split(/[;,；，、。]/)[0].trim();
    return summary.length <= 14 && !/[（）]/.test(summary) ? summary : "";
  }

  function fold(first) {
    // Group only adjacent subsenses of the same definition.
    const group = [];
    let next = first;
    while (next?.classList.contains("sub_defs")) {
      group.push(next);
      next = next.nextElementSibling;
    }
    const details = document.createElement("details");
    details.className = "folio-subsenses";
    const label = document.createElement("summary");
    const count = group.length;
    label.textContent = english ? count + (count === 1 ? " subsense" : " subsenses") : count + " 个细分义项";
    const snippets = group.slice(0, 3).map(hint).filter(Boolean);
    if (snippets.length) {
      const peek = document.createElement("span");
      peek.textContent = snippets.join(" · ") + (count > 3 ? " …" : "");
      label.append(peek);
    }
    first.before(details);
    details.append(label, ...group);
  }

  const entries = document.querySelectorAll(".ODECN");
  for (const entry of entries) {
    const word = entry.querySelector(":scope > .headword > h2, :scope > .extras > h2");
    if (entries.length === 1 && word && !word.childElementCount && matches(word)) {
      hide(word);
      transfer(entry.querySelector(":scope > .headword > .pron"), "pronunciation", 54);
      const pos = entry.querySelectorAll(":scope > .main > .content > .cont-list > .pos");
      if (pos.length === 1) transfer(pos[0], "partOfSpeech", 24);
    }
    for (const zh of entry.querySelectorAll("dt > .odef + .def")) {
      if (text(zh)) chineseFirst(zh.previousElementSibling, zh);
    }
    // Two variants exist in the same book, with and without an .item wrapper.
    for (const defs of entry.querySelectorAll(".cont-list > .snum + .defs")) {
      const item = document.createElement("div");
      item.className = "item";
      const number = defs.previousElementSibling;
      number.before(item);
      item.append(number, defs);
      while (item.nextElementSibling?.classList.contains("sub_defs")) defs.append(item.nextElementSibling);
    }
    for (const first of entry.querySelectorAll(".defs > dl + .sub_defs, .cont-list > dl + .sub_defs")) {
      if (text(first.previousElementSibling)) fold(first);
    }
  }

  const advanced = document.querySelectorAll(".oald-entry");
  if (advanced.length === 1) {
    const word = advanced[0].querySelector(".o-head-main");
    if (word && matches(word) && !word.querySelector("a, sup")) {
      hide(word);
      const panels = advanced[0].querySelectorAll(".o-pos-panel");
      if (panels.length === 1) {
        const pos = panels[0].querySelector(".o-pos-tag");
        if (pos && text(pos) && text(pos).length <= 24 && !pos.querySelector("a")) {
          heading.partOfSpeech = text(pos);
          hide(pos);
        }
        const sounds = Array.from(advanced[0].querySelectorAll(".o-pron-phon"));
        if (sounds.length && sounds.every(s => text(s) === text(sounds[0]))) {
          transfer(sounds[0], "pronunciation", 54);
          if (heading.pronunciation) sounds.forEach(hide);
        }
      }
    }
  }
  for (const zh of document.querySelectorAll(".oald-entry .o-sense-define > .o-def-eng + .o-def-simp")) {
    if (text(zh)) chineseFirst(zh.previousElementSibling, zh);
  }
  const longman = document.querySelectorAll(".lm6 > .entry > .entryhead");
  if (longman.length === 1 && !longman[0].querySelector(":scope > .homnum")) {
    const head = longman[0];
    const word = head.querySelector(":scope > .hwd");
    if (word && matches(word) && !word.querySelector("a, sup")) {
      hide(word);
      const syllables = head.querySelector(":scope > .hyphenation");
      if (syllables && matches(syllables)) hide(syllables);
      const sounds = head.querySelector(":scope > .proncodes");
      if (sounds && !sounds.querySelector("a") && text(sounds).length <= 42) {
        heading.pronunciation = text(sounds);
        hide(sounds);
      }
      const pos = head.querySelectorAll(":scope > .pos");
      if (pos.length === 1) transfer(pos[0], "partOfSpeech", 24);
    }
  }
  for (const zh of document.querySelectorAll(".lm6 :is(.sense, .subsense) > .def + .defcn")) {
    if (!text(zh)) continue;
    const separator = zh.nextElementSibling;
    if (separator?.classList.contains("neutral") && /^[:：]$/.test(text(separator))) hide(separator);
    chineseFirst(zh.previousElementSibling, zh);
  }

  // Highlight exact words, including phrases and punctuation, without replacing markup.
  if (term.trim() && term.length <= 128) {
    const literal = term.trim().replace(/[.*+?^$()|[\]{}\\]/g, "\\$&").replace(/['’]/g, "['’]").replace(/\s+/g, "\\s+");
    const pattern = new RegExp("(?<![\\p{L}\\p{N}])" + literal + "(?![\\p{L}\\p{N}])", "giu");
    const examples = ".ODECN .example .en, .oald-entry .o-example-eng, .lm6 .sense expen, .collins_en_cn li p:first-child";
    for (const example of document.querySelectorAll(examples)) {
      const walker = document.createTreeWalker(example, NodeFilter.SHOW_TEXT);
      const nodes = [];
      while (walker.nextNode()) nodes.push(walker.currentNode);
      for (const node of nodes) {
        const parts = [];
        let offset = 0;
        for (const match of node.data.matchAll(pattern)) {
          const mark = document.createElement("span");
          mark.className = "folio-keyword";
          mark.textContent = match[0];
          parts.push(node.data.slice(offset, match.index), mark);
          offset = match.index + match[0].length;
        }
        if (parts.length) node.replaceWith(...parts, node.data.slice(offset));
      }
    }
  }
  return heading;
}
