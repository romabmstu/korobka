"use strict";

const russian = document.documentElement.lang === "ru";
const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
const pause = milliseconds => new Promise(done => setTimeout(done, still ? 0 : milliseconds));

/* What Explorer makes of a name that Finder has packed. Finder writes UTF-8
   without the flag that says so, and Explorer reads the bytes in the old DOS
   encoding of the system: CP866 on Russian Windows, CP437 on American. */

const upperHalf = russian
  ? "АБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдежзийклмноп░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀рстуфхцчшщъыьэюяЁёЄєЇїЎў°∙·√№¤■\u00a0"
  : "ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■\u00a0";

function misread(text) {
  const bytes = new TextEncoder().encode(text.normalize("NFD"));
  return Array.from(bytes, byte => (byte < 128 ? String.fromCharCode(byte) : upperHalf[byte - 128])).join("");
}

/* The first screen: the headline and the files on the recipient's computer. */

const names = $$("[data-name]").map(node => ({ node, text: node.textContent }));
const junk = $$("[data-junk]");
let shown = 1;
let frame = 0;

function draw(readable) {
  shown = readable;
  for (const { node, text } of names) {
    const edge = Math.round(text.length * readable);
    node.textContent = text.slice(0, edge) + misread(text.slice(edge));
    node.closest(".row")?.classList.toggle("is-broken", node.textContent !== text);
  }
}

function pack(tool, animated = true) {
  const target = tool === "korobka" ? 1 : 0;
  $$("[data-tool]").forEach(button => button.setAttribute("aria-pressed", String(button.dataset.tool === tool)));
  $$("[data-about]").forEach(text => (text.hidden = text.dataset.about !== tool));
  junk.forEach(row => (row.hidden = target === 1));
  cancelAnimationFrame(frame);
  if (still || !animated) return draw(target);
  const from = shown;
  const start = performance.now();
  frame = requestAnimationFrame(function step(now) {
    const progress = Math.min(1, (now - start) / 650);
    draw(from + (target - from) * progress);
    if (progress < 1) frame = requestAnimationFrame(step);
  });
}

if (names.length) {
  $$("[data-tool]").forEach(button => button.addEventListener("click", () => pack(button.dataset.tool)));
  if (!still) {
    pack("finder", false);
    setTimeout(() => pack("korobka"), 1100);
  }
}

/* Icons for the drawn windows. */

const icons = {
  folder: '<svg viewBox="0 0 64 64"><path d="M6 14a4 4 0 0 1 4-4h14l6 6h24a4 4 0 0 1 4 4v30a4 4 0 0 1-4 4H10a4 4 0 0 1-4-4z" fill="#3fa9e8"/><path d="M6 24h52v26a4 4 0 0 1-4 4H10a4 4 0 0 1-4-4z" fill="#6cc4f5"/></svg>',
  file: '<svg viewBox="0 0 64 64"><path d="M14 5h25l12 12v42H14z" fill="#fff" stroke="#b9b9be" stroke-width="2"/><path d="M39 5v12h12" fill="none" stroke="#b9b9be" stroke-width="2"/><path d="M21 28h22M21 36h22M21 44h14" stroke="#c9c9ce" stroke-width="3"/></svg>',
  archive: '<svg viewBox="0 0 64 64"><path d="M14 5h25l12 12v42H14z" fill="#fff" stroke="#b9b9be" stroke-width="2"/><path d="M39 5v12h12" fill="none" stroke="#b9b9be" stroke-width="2"/><path d="M30 6v4m4 0v4m-4 0v4m4 0v4m-4 0v4" stroke="#8c8c92" stroke-width="4"/><rect x="28" y="30" width="8" height="12" rx="3" fill="#8c8c92"/></svg>',
  lock: '<svg viewBox="0 0 10 13"><path d="M2 5V3.5a3 3 0 0 1 6 0V5h.6c.8 0 1.4.6 1.4 1.4v5.2c0 .8-.6 1.4-1.4 1.4H1.4C.6 13 0 12.4 0 11.6V6.4C0 5.6.6 5 1.4 5zm1.3 0h3.4V3.5a1.7 1.7 0 0 0-3.4 0z"/></svg>',
};
$$("[data-icon]").forEach(node => (node.innerHTML = icons[node.dataset.icon]));

/* The app's window. Words and rules are the same as in the app. */

const words = russian
  ? {
      newArchive: "Новый архив", summary: "5 файлов, 3,5 МБ", name: "Имя", size: "Размер", back: "Назад",
      folder: "Отчёт за июль", photos: "Фото", renamed: "Вопрос_.txt", original: "вместо «Вопрос?.txt»",
      contract: "Договор №5.docx", budget: "Смета.xlsx",
      sizes: ["3,5 МБ", "2,4 МБ", "528 кБ", "408 кБ", "168 кБ"],
      format: "Формат", password: "Пароль", saveTo: "Сохранить в", documents: "Документы",
      generate: "Придумать надёжный пароль", create: "Создать архив", creating: "Создание архива…", checking: "Проверка архива…",
      proof: "Без пароля не открывается", again: "Собрать другой архив",
      any: "Откроется на любом компьютере",
      sevenZip: "Сжимает сильнее, чем ZIP. Получателю нужен 7-Zip, WinRAR или Windows 11.",
      rar: "Без сжатия. Получателю нужен WinRAR, 7-Zip или Windows 11.",
      tar: "Для Linux и серверов. Пароль не поддерживает.",
      zipSecret: "Получателю нужен 7-Zip или WinRAR. Имена файлов видны без пароля.",
      hidden: "Получателю нужен 7-Zip или WinRAR. Без пароля не видны даже имена файлов.",
      packed: { zip: "2,9 МБ", "7z": "2,7 МБ", rar: "3,5 МБ", "tar.gz": "2,9 МБ" },
      menu: { zip: "Сжать в ZIP через Korobka", archive: "Новый архив в Korobka…", unpack: "Распаковать через Korobka", open: "Открыть в Korobka" },
      system: ["Открыть", "Переместить в Корзину", "Свойства"], copied: "Скопировано", version: "Версия",
    }
  : {
      newArchive: "New Archive", summary: "5 files, 3.5 MB", name: "Name", size: "Size", back: "Back",
      folder: "July report", photos: "Photos", renamed: "Question_.txt", original: "instead of “Question?.txt”",
      contract: "Contract No. 5.docx", budget: "Budget.xlsx",
      sizes: ["3.5 MB", "2.4 MB", "528 KB", "408 KB", "168 KB"],
      format: "Format", password: "Password", saveTo: "Save to", documents: "Documents",
      generate: "Create a strong password", create: "Create Archive", creating: "Creating the archive…", checking: "Checking the archive…",
      proof: "Does not open without the password", again: "Make another archive",
      any: "Opens on any computer",
      sevenZip: "Smaller than ZIP. The recipient needs 7-Zip, WinRAR or Windows 11.",
      rar: "Not compressed. The recipient needs WinRAR, 7-Zip or Windows 11.",
      tar: "For Linux and servers. Has no passwords.",
      zipSecret: "The recipient needs 7-Zip or WinRAR. The file names can be seen without the password.",
      hidden: "The recipient needs 7-Zip or WinRAR. Even the file names are hidden without the password.",
      packed: { zip: "2.9 MB", "7z": "2.7 MB", rar: "3.5 MB", "tar.gz": "2.9 MB" },
      menu: { zip: "Compress to ZIP with Korobka", archive: "New Archive in Korobka…", unpack: "Unpack with Korobka", open: "Open in Korobka" },
      system: ["Open", "Move to Trash", "Get Info"], copied: "Copied", version: "Version",
    };

const app = $("#app");
const draft = { format: "zip", encrypted: false, password: "" };

function makePassword() {
  const letters = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789";
  const pick = () => letters[Math.floor((crypto.getRandomValues(new Uint32Array(1))[0] / 2 ** 32) * letters.length)];
  return Array.from({ length: 3 }, () => Array.from({ length: 5 }, pick).join("")).join("-");
}

function formatNote() {
  if (draft.format === "tar.gz") return words.tar;
  if (draft.encrypted) return "";
  return { zip: words.any, "7z": words.sevenZip, rar: words.rar }[draft.format];
}

function drawWindow() {
  const [total, photos, question, contract, budget] = words.sizes;
  app.innerHTML = `
    <div>
      <header><i></i><i></i><i></i><button class="back" type="button" aria-label="${words.back}" disabled><svg viewBox="0 0 9 15"><path d="M8 1 1.5 7.5 8 14"/></svg></button>
        <div><strong>${words.newArchive}</strong><small>${words.summary}</small></div></header>
      <div class="columns"><span>${words.name}</span><span>${words.size}</span></div>
      <div class="files">
        <div class="file">${icons.folder}${words.folder}<em>${total}</em></div>
        <div class="file inner">${icons.folder}${words.photos}<em>${photos}</em></div>
        <div class="file inner">${icons.file}${words.renamed}<span>${words.original}</span><em>${question}</em></div>
        <div class="file inner">${icons.file}${words.contract}<em>${contract}</em></div>
        <div class="file inner">${icons.file}${words.budget}<em>${budget}</em></div>
      </div>
    </div>
    <aside></aside>`;
  $(".back", app).addEventListener("click", showDraft);
}

function heading(title) {
  $("header strong", app).textContent = title;
}

function showDraft() {
  heading(words.newArchive);
  $(".back", app).disabled = true;
  $(".file span", app).hidden = false;
  const canEncrypt = draft.format !== "tar.gz";
  const encrypted = draft.encrypted && canEncrypt;
  const formats = ["zip", "7z", "rar", "tar.gz"]
    .map(format => `<button type="button" data-format="${format}" aria-pressed="${format === draft.format}">${format.toUpperCase()}</button>`)
    .join("");
  $("aside", app).innerHTML = `
    <div class="zip">${icons.archive}</div>
    <div class="name"><b>${words.folder}</b>.${draft.format}</div>
    <div class="formats" role="group" aria-label="${words.format}">${formats}</div>
    <p class="note">${formatNote()}</p>
    <div class="option"><span>${words.password}</span>
      <button class="toggle" type="button" role="switch" aria-label="${words.password}" aria-checked="${encrypted}" ${canEncrypt ? "" : "disabled"}></button></div>
    ${encrypted
      ? `<div class="secret"><input type="text" aria-label="${words.password}" placeholder="${words.password}" autocomplete="off" spellcheck="false" data-1p-ignore data-lpignore="true">
         <button class="link" type="button">${words.generate}</button>
         <p class="note">${draft.format === "zip" ? words.zipSecret : words.hidden}</p></div>`
      : ""}
    <div class="option"><span>${words.saveTo}</span><span class="folder">${words.documents}</span></div>
    <div class="buttons"><button class="wide main" type="button">${words.create}</button></div>`;

  const create = $(".main", app);
  const field = $("input", app);
  const generate = $(".link", app);
  const update = () => {
    create.disabled = encrypted && !draft.password;
    if (generate) generate.hidden = draft.password !== "";
  };
  if (field) {
    field.value = draft.password;
    field.addEventListener("input", () => { draft.password = field.value; update(); });
    generate.addEventListener("click", () => { field.value = draft.password = makePassword(); update(); create.focus({ preventScroll: true }); });
  }
  $$("[data-format]", app).forEach(button =>
    button.addEventListener("click", () => {
      draft.format = button.dataset.format;
      showDraft();
      $(`[data-format="${draft.format}"]`, app).focus({ preventScroll: true });
    }));
  $(".toggle", app).addEventListener("click", () => {
    draft.encrypted = !draft.encrypted;
    showDraft();
    (draft.encrypted ? $("input", app) : $(".toggle", app)).focus({ preventScroll: true });
  });
  create.addEventListener("click", () => createArchive(encrypted));
  update();
}

async function createArchive(encrypted) {
  $$("aside button, aside input", app).forEach(control => (control.disabled = true));
  $(".buttons", app).outerHTML = '<div class="progress" role="status"><span></span><span></span><progress max="100" value="0"></progress></div>';
  const [title, percent] = $$(".progress span", app);
  for (const phase of [words.creating, words.checking]) {
    title.textContent = phase;
    for (let value = 0; value <= 100; value += 4) {
      percent.textContent = `${value} %`;
      $("progress", app).value = value;
      await pause(phase === words.creating ? 34 : 16);
    }
  }
  const file = `${words.folder}.${draft.format}`;
  heading(file);
  $(".back", app).disabled = false;
  $(".file span", app).hidden = true;
  $("aside", app).innerHTML = `
    <div class="done" role="status"><div class="zip">${icons.archive}</div>
      <strong>${file}</strong><small>${words.packed[draft.format]}, ${words.documents}</small>
      ${encrypted ? `<span class="proof">${icons.lock}${words.proof}</span>` : ""}</div>
    <div class="buttons"><button class="wide" type="button">${words.again}</button></div>`;
  draft.password = "";
  $(".wide", app).addEventListener("click", showDraft);
  $(".wide", app).focus({ preventScroll: true });
}

if (app) {
  drawWindow();
  showDraft();
}

/* The Finder window with Korobka's items in the context menu. */

const desk = $("#desk");
let items = [
  { kind: "folder", name: words.folder },
  { kind: "file", name: words.budget },
];

function freeName(name) {
  const [, stem, extension] = name.match(/^(.*?)(\.[a-z]+)?$/);
  let free = name;
  for (let number = 2; items.some(item => item.name === free); number++) free = `${stem} (${number})${extension ?? ""}`;
  return free;
}

function drawIcons(fresh) {
  $(".icons", desk).innerHTML = items
    .map(({ kind, name }, index) =>
      `<button class="icon${name === fresh ? " is-new is-chosen" : ""}" type="button" data-index="${index}" aria-haspopup="menu">${icons[kind]}<span>${name}</span></button>`)
    .join("");
}

function closeMenu() {
  $(".menu", desk)?.remove();
}

function openMenu(icon) {
  closeMenu();
  $$(".icon", desk).forEach(other => other.classList.toggle("is-chosen", other === icon));
  const item = items[icon.dataset.index];
  const isArchive = item.kind === "archive";
  const [first, second] = isArchive ? ["unpack", "open"] : ["zip", "archive"];
  const menu = document.createElement("div");
  menu.className = "menu";
  menu.setAttribute("role", "menu");
  menu.innerHTML = `<span>${words.system[0]}</span><span>${words.system[1]}</span><hr><span>${words.system[2]}</span><hr>
    <button type="button" role="menuitem" data-command="${first}">${words.menu[first]}</button>
    <button type="button" role="menuitem" data-command="${second}">${words.menu[second]}</button>`;
  desk.append(menu);
  menu.style.left = `${Math.min(icon.offsetLeft + 74, desk.clientWidth - menu.offsetWidth - 8)}px`;
  menu.style.top = `${icon.offsetTop + 46}px`;
  menu.addEventListener("click", event => {
    const command = event.target.dataset?.command;
    if (command) run(command, item);
  });
  $("button", menu).focus({ preventScroll: true });
}

function run(command, item) {
  closeMenu();
  if (command === "archive" || command === "open") {
    $("#window").scrollIntoView({ block: "center" });
    return;
  }
  const isUnpacking = command === "unpack";
  const stem = item.name.replace(/\.[a-z]+$/, "");
  const name = freeName(isUnpacking ? stem.replace(/ \(\d+\)$/, "") : `${stem}.zip`);
  if (items.length > 7) items = items.slice(0, 2);
  items.push({ kind: isUnpacking ? "folder" : "archive", name });
  drawIcons(name);
}

if (desk) {
  drawIcons();
  for (const type of ["click", "contextmenu"]) {
    desk.addEventListener(type, event => {
      const icon = event.target.closest(".icon");
      if (!icon) return;
      event.preventDefault();
      event.stopPropagation();
      openMenu(icon);
    });
  }
  document.addEventListener("click", event => { if (!event.target.closest(".menu")) closeMenu(); });
  document.addEventListener("keydown", event => { if (event.key === "Escape") closeMenu(); });
}

/* Copy buttons and the number of the current version. */

$$("[data-copy]").forEach(button => {
  const label = button.textContent;
  button.addEventListener("click", async () => {
    await navigator.clipboard.writeText(button.dataset.copy);
    button.textContent = words.copied;
    setTimeout(() => (button.textContent = label), 1800);
  });
});

fetch("https://api.github.com/repos/romabmstu/korobka/releases/latest")
  .then(response => (response.ok ? response.json() : Promise.reject()))
  .then(({ tag_name, assets }) => {
    const image = assets.find(asset => asset.name === "Korobka.dmg");
    const size = (image.size / 1e6).toLocaleString(russian ? "ru" : "en", { maximumFractionDigits: 1 });
    $("[data-version]").textContent = `${words.version} ${tag_name.replace(/^v/, "")}, ${size} ${russian ? "МБ" : "MB"}.`;
  })
  .catch(() => {});
